package top.anticraft.campus_service

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.params.MeteringRectangle
import android.media.Image
import android.media.ImageReader
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.util.Base64
import android.util.Size
import android.view.Gravity
import android.view.MotionEvent
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import android.graphics.drawable.GradientDrawable
import java.io.File
import java.io.ByteArrayOutputStream
import java.io.FileOutputStream
import java.lang.ref.WeakReference

/**
 * 文档取景拍照页（「扫描件」拓展的原生快门）。
 *
 * 三件事：
 * 1. **镜头跟着手机转**：Activity 用 fullSensor。TextureView 自己会按 SENSOR_ORIENTATION
 *    把传感器帧转正，预览矩阵只补偿 displayRotation（0/90/180/270）与视图缩放，自然竖屏
 *    时矩阵就是单位矩阵；照片的 JPEG_ORIENTATION 仍用「传感器方向 − 屏幕旋转」，所以屏幕
 *    归一化坐标和照片归一化坐标始终一一对应。
 * 2. **取景框自由框选**：四角可单独拖动、框内可整体平移、双击复位成 A4；用户拖成什么
 *    形状就回传什么四边形——拓展拿它当裁边先验，比固定 A4 框准得多。
 * 3. **点按对焦**：点画面触发一次 AF（带测光区），拍出来的纸更实，后续边缘检测更稳。
 * 4. **串流给拓展**：拓展传 `stream=true` 时另开一路低分辨率 YUV 预览帧，摆正、降到
 *    最长边不超过 streamMaxSide 后压成灰度 JPEG，按 streamIntervalMs 推给拓展；检测算法
 *    放在拓展里，拓展用 `camera.setGuide` 把检测到的归一化四边形传回来，叠层实时画出
 *    并自动跟随（拖动四角转手动并保留绿线，双击恢复自动）。不传 stream 时这一路不开启。
 *
 * 约定：
 * - 只选后置相机；照片写 cacheDir/capture/doc-*.jpg，由 ExtCameraBridge 压缩后交给拓展，拍完即删；
 * - 任何相机相关的失败都回 RESULT_FALLBACK，由桥回落到系统相机，不让用户卡在黑屏。
 */
class DocCameraActivity : Activity() {
    companion object {
        const val RESULT_FALLBACK = Activity.RESULT_FIRST_USER
        const val RESULT_FAILED = Activity.RESULT_FIRST_USER + 1
        const val EXTRA_PATH = "path"
        /** 归一化四角，TL,TR,BR,BL 各 x,y 共 8 个 float。 */
        const val EXTRA_QUAD = "quad"
        /** 兼容旧拓展：四角的外接矩形（x,y,w,h）。 */
        const val EXTRA_FRAME = "frame"
        const val EXTRA_MESSAGE = "message"
        /** 串流选项（Intent extras，来自 ctx.camera.scan 的 stream 参数）。 */
        const val EXTRA_STREAM = "stream"
        const val EXTRA_STREAM_MAX_SIDE = "streamMaxSide"
        const val EXTRA_STREAM_INTERVAL_MS = "streamIntervalMs"
        /** 转屏重建时接回「是否仍在自动跟随实时切边」。 */
        private const val EXTRA_AUTO_FRAME = "autoFrame"

        private const val REQ_PERM = 4471
        /** A4 长宽比（竖放）：高 / 宽。 */
        private const val A4 = 1.4142f
        /** 角点之间至少留这么多（相对内容区短边），防拖成一条线。 */
        private const val MIN_GAP = 0.06f
        /** 手指离角点多近算抓住它（dp）。 */
        private const val HANDLE_DP = 36f
        const val DEFAULT_STREAM_MAX_SIDE = 320
        const val DEFAULT_STREAM_INTERVAL_MS = 180
        /** 拓展发帧的回调与当前取景页引用（ExtCameraBridge 注册/使用）。 */
        @Volatile private var frameSink: ((Map<String, Any>) -> Unit)? = null
        @Volatile private var activeRef: WeakReference<DocCameraActivity>? = null

        fun setFrameSink(sink: ((Map<String, Any>) -> Unit)?) {
            frameSink = sink
        }

        fun hasActive(): Boolean = activeRef?.get()?.let { !it.finished && !it.isFinishing } == true

        /** 拓展检测到的四边形（归一化 TL,TR,BR,BL 各 x,y，屏幕/照片摆正方向）；null 清空。 */
        fun pushExternalGuide(quad: FloatArray?) {
            val a = activeRef?.get() ?: return
            a.main.post { a.applyExternalGuide(quad) }
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private lateinit var root: FrameLayout
    private lateinit var texture: TextureView
    private lateinit var overlay: GuideOverlay
    private lateinit var hint: TextView
    private lateinit var shutter: View
    private lateinit var torchButton: TextView

    private var bgThread: HandlerThread? = null
    private var bg: Handler? = null
    private var camera: CameraDevice? = null
    private var session: CameraCaptureSession? = null
    private var reader: ImageReader? = null
    private var analysisReader: ImageReader? = null
    private var analysisSize: Size? = null
    private var analysisThread: HandlerThread? = null
    private var analysisHandler: Handler? = null
    @Volatile private var streamActive = false
    @Volatile private var streamRequested = false
    private var analysisFailed = false
    private var streamMaxSide = DEFAULT_STREAM_MAX_SIDE
    private var streamIntervalMs = DEFAULT_STREAM_INTERVAL_MS.toLong()
    private var frameSeq = 0
    @Volatile private var dragActive = false
    private var lastAnalyzeAt = 0L
    private var lastLiveAt = 0L
    private var lastLiveQuad: FloatArray? = null
    private var autoFrame = true
    private var previewSurface: Surface? = null
    private var previewSize: Size? = null
    private var jpegSize: Size? = null
    private var sensorOrientation = 90
    private var activeArray: Rect? = null
    private var cameraId = "0"
    private var torchOn = false
    private var capturing = false
    private var finished = false

    /** 转屏重建时接回来的四角（归一化 8 个 float）。 */
    private var pendingQuad: FloatArray? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pendingQuad = savedInstanceState?.getFloatArray(EXTRA_QUAD)
        autoFrame = savedInstanceState?.getBoolean(EXTRA_AUTO_FRAME, true) ?: true
        streamRequested = intent?.getBooleanExtra(EXTRA_STREAM, false) == true
        streamMaxSide = (intent?.getIntExtra(EXTRA_STREAM_MAX_SIDE, DEFAULT_STREAM_MAX_SIDE) ?: DEFAULT_STREAM_MAX_SIDE)
            .coerceIn(160, 480)
        streamIntervalMs = (intent?.getIntExtra(EXTRA_STREAM_INTERVAL_MS, DEFAULT_STREAM_INTERVAL_MS) ?: DEFAULT_STREAM_INTERVAL_MS)
            .toLong().coerceIn(120L, 1000L)
        activeRef = WeakReference(this)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
        if (!ensurePermission()) return
        startCamera()
    }

    // ---------------- 界面 ----------------

    private fun buildUi() {
        root = FrameLayout(this)
        root.setBackgroundColor(Color.BLACK)

        texture = TextureView(this)
        root.addView(
            texture,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
                Gravity.CENTER,
            ),
        )

        overlay = GuideOverlay()
        root.addView(
            overlay,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )

        val top = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        val cancel = pillText("取消")
        cancel.setOnClickListener { finishCanceled() }
        top.addView(cancel)
        root.addView(
            top,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.TOP or Gravity.START,
            ).also { it.setMargins(dp(12), dp(20), 0, 0) },
        )

        hint = TextView(this).apply {
            setTextColor(0xFFEDEDED.toInt())
            textSize = 13f
            text = "拖动四角框住纸张 · 双击复位 · 点画面对焦"
            setShadowLayer(6f, 0f, 2f, Color.BLACK)
        }
        root.addView(
            hint,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL,
            ).also { it.setMargins(0, 0, 0, dp(146)) },
        )

        val bottom = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
        }
        torchButton = pillText("闪光灯")
        torchButton.setOnClickListener { toggleTorch() }
        bottom.addView(torchButton)

        shutter = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
                setStroke(dp(3), 0x66FFFFFF)
            }
            contentDescription = "拍照"
        }
        shutter.setOnClickListener { capture() }
        bottom.addView(
            shutter,
            LinearLayout.LayoutParams(dp(72), dp(72)).also { it.setMargins(dp(28), 0, dp(28), 0) },
        )

        val spacer = TextView(this).apply {
            text = "     "
            textSize = 13f
        }
        bottom.addView(spacer)
        root.addView(
            bottom,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL,
            ).also { it.setMargins(0, 0, 0, dp(48)) },
        )

        texture.addOnLayoutChangeListener { _, l, t, r, b, _, _, _, _ ->
            overlay.content.set(l.toFloat(), t.toFloat(), r.toFloat(), b.toFloat())
            // 转屏后 Activity 会重建：把用户拖好的框从 Bundle 里接回来，别让他白拖。
            val saved = pendingQuad
            if (saved != null) {
                overlay.setQuad(saved)
                pendingQuad = null
            } else {
                overlay.resetToA4()
            }
            applyPreviewTransform()
        }

        setContentView(root)
        overlay.setAutoMode(autoFrame)
        updateHintText()
    }

    private fun pillText(label: String): TextView = TextView(this).apply {
        text = label
        setTextColor(Color.WHITE)
        textSize = 14f
        gravity = Gravity.CENTER
        setPadding(dp(16), dp(9), dp(16), dp(9))
        background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(20).toFloat()
            setColor(0x73000000)
            setStroke(dp(1), 0x55FFFFFF)
        }
    }

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density + 0.5f).toInt()

    private fun setBusy(busy: Boolean) {
        shutter.isEnabled = !busy
        shutter.alpha = if (busy) 0.4f else 1f
        updateHintText()
    }

    private fun updateHintText() {
        if (!::hint.isInitialized) return
        hint.text = when {
            capturing -> "正在保存…"
            !streamRequested || !streamActive -> "拖动四角框住纸张 · 双击复位 · 点画面对焦"
            autoFrame -> if (overlay.isFollowingDetected()) "已自动切边 · 可拖四角手动调整 · 双击恢复自动" else "自动切边中 · 可拖四角手动调整 · 双击恢复自动"
            else -> "手动框选 · 双击恢复自动切边 · 点画面对焦"
        }
    }

    /** 用户开始拖四角/整体平移：退出自动跟随，检测到的纸边改画成绿色参考线。 */
    private fun onManualFrameEdit() {
        if (!autoFrame) return
        autoFrame = false
        overlay.setAutoMode(false)
        overlay.setFollowDetected(false)
        val fresh = lastLiveQuad != null && SystemClock.uptimeMillis() - lastLiveAt <= 1000L
        if (fresh) overlay.setLiveQuad(lastLiveQuad) else overlay.setLiveQuad(null)
        updateHintText()
    }

    /** 双击：恢复自动跟随实时切边；暂时没有可信检测结果就先回到 A4 框。 */
    private fun onOverlayDoubleTap() {
        autoFrame = true
        overlay.setAutoMode(true)
        val fresh = lastLiveQuad != null && SystemClock.uptimeMillis() - lastLiveAt <= 1000L
        if (fresh && lastLiveQuad != null) {
            overlay.setQuad(lastLiveQuad!!)
            overlay.setLiveQuad(null)
            overlay.setFollowDetected(true)
        } else {
            overlay.setLiveQuad(null)
            overlay.setFollowDetected(false)
            overlay.resetToA4()
        }
        updateHintText()
    }

    /** 拓展通过 camera.setGuide 传来的四边形：上屏并（自动模式下）作为当前取景框。 */
    private fun applyExternalGuide(raw: FloatArray?) {
        if (finished) return
        if (raw == null || raw.size < 8) {
            lastLiveQuad = null
            val changed = overlay.isFollowingDetected()
            overlay.setFollowDetected(false)
            if (!autoFrame) overlay.setLiveQuad(null)
            if (changed) updateHintText()
            return
        }
        val q = FloatArray(8)
        for (i in 0 until 8) {
            val v = raw[i]
            if (v.isNaN() || v.isInfinite() || v < -0.001f || v > 1.001f) return
            q[i] = v.coerceIn(0f, 1f)
        }
        if (Math.abs(signedAreaOf(q)) < 0.002f) return
        lastLiveQuad = q
        lastLiveAt = SystemClock.uptimeMillis()
        if (autoFrame) {
            if (!overlay.isDraggingQuad()) {
                overlay.setQuad(q)
                val changed = !overlay.isFollowingDetected()
                overlay.setFollowDetected(true)
                overlay.setLiveQuad(null)
                if (changed) updateHintText()
            }
        } else {
            overlay.setLiveQuad(q)
        }
    }

    private fun signedAreaOf(q: FloatArray): Float {
        var sum = 0f
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            sum += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1]
        }
        return sum / 2f
    }

    // ---------------- 权限 ----------------

    private fun ensurePermission(): Boolean {
        val granted = ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        if (granted) return true
        ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.CAMERA), REQ_PERM)
        return false
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_PERM) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        if (granted) startCamera() else
            fail("没有相机权限：请在系统设置里允许 AntiSIT 使用相机")
    }

    // ---------------- 相机 ----------------

    private fun startCamera() {
        bgThread = HandlerThread("doc-camera").also { it.start() }
        bg = Handler(bgThread!!.looper)
        val manager = getSystemService(CAMERA_SERVICE) as? CameraManager
        if (manager == null) {
            fallback()
            return
        }
        try {
            cameraId = pickBackCamera(manager)
            val characteristics = manager.getCameraCharacteristics(cameraId)
            sensorOrientation =
                characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
            activeArray = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
            if (map == null) {
                fallback()
                return
            }
            val previews = map.getOutputSizes(SurfaceTexture::class.java)
            val jpegs = map.getOutputSizes(ImageFormat.JPEG)
            if (previews == null || previews.isEmpty() || jpegs == null || jpegs.isEmpty()) {
                fallback()
                return
            }
            val chosen = choosePreview(previews)
            previewSize = chosen
            jpegSize = chooseJpeg(jpegs, chosen)
            analysisSize = if (streamRequested) {
                try {
                    chooseAnalysis(map.getOutputSizes(ImageFormat.YUV_420_888), chosen)
                } catch (e: Exception) {
                    null
                }
            } else null
            layoutTexture(chosen)
            texture.surfaceTextureListener = surfaceListener
            if (texture.isAvailable) startCameraIfNeeded()
        } catch (e: Exception) {
            fallback()
        }
    }

    private val surfaceListener = object : TextureView.SurfaceTextureListener {
        override fun onSurfaceTextureAvailable(st: SurfaceTexture, width: Int, height: Int) {
            startCameraIfNeeded()
        }

        override fun onSurfaceTextureSizeChanged(st: SurfaceTexture, width: Int, height: Int) {
            applyPreviewTransform()
        }

        override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean = true

        override fun onSurfaceTextureUpdated(st: SurfaceTexture) = Unit
    }

    /** 后置相机：优先 LENS_FACING_BACK；设备没有后置时退回第一颗。 */
    private fun pickBackCamera(manager: CameraManager): String {
        val ids = manager.cameraIdList
        for (id in ids) {
            val facing = manager.getCameraCharacteristics(id)
                .get(CameraCharacteristics.LENS_FACING)
            if (facing == CameraCharacteristics.LENS_FACING_BACK) return id
        }
        return ids.firstOrNull() ?: "0"
    }

    private fun startCameraIfNeeded() {
        if (finished || camera != null) return
        val manager = getSystemService(CAMERA_SERVICE) as? CameraManager ?: return
        val size = previewSize ?: return
        val st = texture.surfaceTexture ?: return
        st.setDefaultBufferSize(size.width, size.height)
        val surface = Surface(st)
        previewSurface = surface
        reader = ImageReader.newInstance(
            jpegSize!!.width,
            jpegSize!!.height,
            ImageFormat.JPEG,
            2,
        ).also { r -> r.setOnImageAvailableListener({ onJpegReady(it) }, bg) }
        // 串流用的低分辨率 YUV 预览帧：仅在拓展传 stream=true 时开启，独立线程取帧
        if (streamRequested && analysisSize != null && analysisThread == null) {
            analysisThread = HandlerThread("doc-camera-live").also { it.start() }
            analysisHandler = Handler(analysisThread!!.looper)
        }
        val aSize = analysisSize
        if (streamRequested && aSize != null && analysisReader == null) {
            try {
                val ar = ImageReader.newInstance(aSize.width, aSize.height, ImageFormat.YUV_420_888, 2)
                ar.setOnImageAvailableListener({ r -> onAnalysisImage(r) }, analysisHandler)
                analysisReader = ar
            } catch (e: Exception) {
                analysisReader = null
            }
        }
        try {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                return
            }
            manager.openCamera(cameraId, object : CameraDevice.StateCallback() {
                override fun onOpened(device: CameraDevice) {
                    camera = device
                    createSession(device, surface)
                }

                override fun onDisconnected(device: CameraDevice) {
                    device.close()
                    camera = null
                }

                override fun onError(device: CameraDevice, error: Int) {
                    device.close()
                    camera = null
                    main.post { fallback() }
                }
            }, bg)
        } catch (e: Exception) {
            fallback()
        }
    }

    private fun createSession(device: CameraDevice, surface: Surface) {
        val imageReader = reader ?: run { fallback(); return }
        val analysis = if (streamRequested && !analysisFailed) analysisReader else null
        // 只开两路输出：串流时 = 预览 + YUV（拍静帧前再切到 预览 + JPEG）；
        // 不串流 / YUV 不可用时 = 预览 + JPEG（所有 Camera2 机型都保证支持）。
        // 以前三路（预览 + JPEG + YUV）在部分机型上整条会话配置失败，导致没有串流也没有自动切边。
        val usingAnalysis = analysis != null
        val outputs = ArrayList<Surface>(2)
        outputs.add(surface)
        outputs.add(if (usingAnalysis) analysis!!.surface else imageReader.surface)
        try {
            device.createCaptureSession(
                outputs,
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        session = s
                        streamActive = usingAnalysis
                        try {
                            val request = device
                                .createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                                .apply {
                                    addTarget(surface)
                                    if (usingAnalysis) addTarget(analysis!!.surface)
                                    set(
                                        CaptureRequest.CONTROL_AF_MODE,
                                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                                    )
                                    if (torchOn) {
                                        set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                                    }
                                }.build()
                            s.setRepeatingRequest(request, null, bg)
                            main.post { applyPreviewTransform(); updateHintText() }
                        } catch (e: Exception) {
                            main.post { fallback() }
                        }
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) {
                        if (usingAnalysis) {
                            // 这台设备不支持 预览 + YUV 两路：改用 预览 + JPEG，串流关闭，手动取景照常
                            analysisFailed = true
                            streamActive = false
                            try { s.close() } catch (_: Exception) {}
                            main.post { updateHintText() }
                            createSession(device, surface)
                        } else {
                            main.post { fallback() }
                        }
                    }
                },
                bg,
            )
        } catch (e: Exception) {
            if (usingAnalysis) {
                analysisFailed = true
                streamActive = false
                try { createSession(device, surface) } catch (e2: Exception) { fallback() }
            } else {
                fallback()
            }
        }
    }

    /** 实时切边分析帧尺寸：与预览同比例、面积接近 640×480。 */
    private fun chooseAnalysis(sizes: Array<Size>?, preview: Size): Size? {
        if (sizes == null || sizes.isEmpty()) return null
        val previewAspect = preview.width.toDouble() / preview.height
        val target = 640.0 * 480.0
        var best: Size? = null
        var bestScore = Double.MAX_VALUE
        for (size in sizes) {
            val aspect = size.width.toDouble() / size.height
            if (Math.abs(aspect - previewAspect) > 0.06) continue
            val longSide = Math.max(size.width, size.height)
            if (longSide > 960 || longSide < 240) continue
            val area = size.width.toDouble() * size.height
            val score = Math.abs(Math.log(area / target))
            if (score < bestScore) {
                bestScore = score
                best = size
            }
        }
        return best
    }

    /** 串流帧回调（分析线程）：取 Y 平面 → 摆正 + 降采样 → 灰度 JPEG base64 → 推给拓展。 */
    private fun onAnalysisImage(reader: ImageReader) {
        val image: Image = try { reader.acquireLatestImage() } catch (e: Exception) { null } ?: return
        try {
            if (finished || capturing || dragActive || !streamRequested) return
            val now = SystemClock.uptimeMillis()
            if (now - lastAnalyzeAt < streamIntervalMs) return
            lastAnalyzeAt = now
            val w = image.width
            val h = image.height
            if (w <= 0 || h <= 0) return
            val plane = image.planes[0]
            val buf = plane.buffer
            val rowStride = plane.rowStride
            val pixelStride = plane.pixelStride
            val src = ByteArray(w * h)
            val limit = buf.limit()
            if (pixelStride == 1) {
                for (y in 0 until h) {
                    val rowStart = y * rowStride
                    val dst = y * w
                    for (x in 0 until w) {
                        val idx = rowStart + x
                        src[dst + x] = if (idx < limit) buf.get(idx) else 0
                    }
                }
            } else {
                for (y in 0 until h) {
                    val rowStart = y * rowStride
                    val dst = y * w
                    for (x in 0 until w) {
                        val idx = rowStart + x * pixelStride
                        src[dst + x] = if (idx < limit) buf.get(idx) else 0
                    }
                }
            }
            val frame = DocFrameSampler.sampleUpright(src, w, h, rotationDegrees(), streamMaxSide)
            val pixels = IntArray(frame.width * frame.height)
            for (i in pixels.indices) {
                val g = frame.gray[i].toInt() and 0xFF
                pixels[i] = (0xFF shl 24) or (g shl 16) or (g shl 8) or g
            }
            val bmp = Bitmap.createBitmap(pixels, frame.width, frame.height, Bitmap.Config.ARGB_8888)
            val out = ByteArrayOutputStream()
            val ok = bmp.compress(Bitmap.CompressFormat.JPEG, 72, out)
            bmp.recycle()
            if (!ok) return
            val bytes = out.toByteArray()
            val payload = mapOf<String, Any>(
                "width" to frame.width,
                "height" to frame.height,
                "mime" to "image/jpeg",
                "base64" to Base64.encodeToString(bytes, Base64.NO_WRAP),
                "seq" to frameSeq++, 
            )
            main.post { if (!finished) frameSink?.invoke(payload) }
        } catch (_: Exception) {
        } finally {
            try { image.close() } catch (_: Exception) {}
        }
    }

    /** 预览尺寸：优先 4:3、离 1440x1080 最近；没有再挑最接近的任意尺寸。 */
    private fun choosePreview(sizes: Array<Size>): Size {
        val target = 1440.0 * 1080.0
        var best = sizes[0]
        var bestScore = Double.MAX_VALUE
        for (size in sizes) {
            val aspect = size.width.toDouble() / size.height
            val fourThree = Math.abs(aspect - 4.0 / 3.0) < 0.02
            val score = Math.abs(size.width.toDouble() * size.height - target) +
                if (fourThree) 0.0 else 1e9
            if (score < bestScore) {
                bestScore = score
                best = size
            }
        }
        return best
    }

    /** 照片尺寸：与预览同比例、长边不超过 4096（再大只会撑爆 WebView 的内存）。 */
    private fun chooseJpeg(sizes: Array<Size>, preview: Size): Size {
        val previewAspect = preview.width.toDouble() / preview.height
        var best: Size? = null
        var bestArea = 0.0
        for (size in sizes) {
            val aspect = size.width.toDouble() / size.height
            if (Math.abs(aspect - previewAspect) > 0.02) continue
            if (Math.max(size.width, size.height) > 4096) continue
            val area = size.width.toDouble() * size.height
            if (area > bestArea) {
                bestArea = area
                best = size
            }
        }
        if (best != null) return best
        var closest = sizes[0]
        var delta = Double.MAX_VALUE
        for (size in sizes) {
            val d = Math.abs(size.width.toDouble() / size.height - previewAspect)
            if (Math.max(size.width, size.height) > 4096) continue
            if (d < delta) {
                delta = d
                closest = size
            }
        }
        return closest
    }

    // ---------------- 旋转 ----------------

    /** 当前 display 旋转（0/90/180/270）。 */
    private fun displayDegrees(): Int = when (windowManager.defaultDisplay.rotation) {
        Surface.ROTATION_90 -> 90
        Surface.ROTATION_180 -> 180
        Surface.ROTATION_270 -> 270
        else -> 0
    }

    /** 让画面摆正需要顺时针转的角度（后置相机），照片的 JPEG_ORIENTATION 也用这个值。 */
    private fun rotationDegrees(): Int = ((sensorOrientation - displayDegrees()) % 360 + 360) % 360

    /**
     * 预览矩阵。
     *
     * TextureView 自己会按 SENSOR_ORIENTATION 把传感器帧转正到设备自然方向
     *（SurfaceTexture 的 buffer transform 已带上这个旋转，不用应用再转一次），
     * 它不管的是「屏幕相对自然方向转了多少」和缩放。所以这里：
     * 1) 先把 TextureView 默认的「拉伸到视图」S₀ = diag(Vw/cw, Vh/ch) 去掉；
     *    其中 cw×ch 是转正后的内容尺寸（sensorOrientation 为 90/270 时宽高互换）；
     * 2) 乘上显示方向补偿 R(displayDegrees)（自然竖屏时是 0，不再多转 90°）；
     * 3) 乘上铺满视图所需的统一缩放 k，再绕视图中心旋转与平移。
     * 合起来 M = T(c) · k·R·S₀⁻¹ · T(-c)；视图比例按摆正后的帧比例排版，正好铺满不留边。
     */
    private fun applyPreviewTransform() {
        val size = previewSize ?: return
        val w = texture.width.toFloat()
        val h = texture.height.toFloat()
        if (w <= 0f || h <= 0f) return
        val pw = size.width.toFloat()
        val ph = size.height.toFloat()
        // TextureView 已按 sensorOrientation 转正的内容尺寸
        val contentTurn = ((sensorOrientation % 360) + 360) % 360
        val contentSwap = contentTurn == 90 || contentTurn == 270
        val cw = if (contentSwap) ph else pw
        val ch = if (contentSwap) pw else ph
        // 只补偿屏幕相对自然方向的旋转：display 90 → 逆 90（顺时针 270），display 270 → 顺时针 90
        val rotation = (360 - displayDegrees()) % 360
        val rotatedSwap = rotation == 90 || rotation == 270
        val rotW = if (rotatedSwap) ch else cw
        val rotH = if (rotatedSwap) cw else ch
        // 铺满视图的统一缩放（视图比例已按当前 display 摆正；max 兜住取整误差）
        val k = maxOf(w / rotW, h / rotH)
        val invSx = cw / w
        val invSy = ch / h
        val a = Matrix()
        when (rotation) {
            90 -> a.setValues(
                floatArrayOf(
                    0f, -k * invSy, 0f,
                    k * invSx, 0f, 0f,
                    0f, 0f, 1f,
                ),
            )

            180 -> a.setValues(
                floatArrayOf(
                    -k * invSx, 0f, 0f,
                    0f, -k * invSy, 0f,
                    0f, 0f, 1f,
                ),
            )

            270 -> a.setValues(
                floatArrayOf(
                    0f, k * invSy, 0f,
                    -k * invSx, 0f, 0f,
                    0f, 0f, 1f,
                ),
            )

            else -> a.setValues(
                floatArrayOf(
                    k * invSx, 0f, 0f,
                    0f, k * invSy, 0f,
                    0f, 0f, 1f,
                ),
            )
        }
        val cx = w / 2f
        val cy = h / 2f
        val matrix = Matrix()
        matrix.postTranslate(-cx, -cy)
        matrix.postConcat(a)
        matrix.postTranslate(cx, cy)
        texture.setTransform(matrix)
        overlay.rebuild()
    }

    private fun layoutTexture(size: Size) {
        if (root.width <= 0 || root.height <= 0) {
            root.post { layoutTexture(size) }
            return
        }
        // 视图比例 = 摆正后的帧比例：90/270 时横竖互换。
        val swap = rotationDegrees() == 90 || rotationDegrees() == 270
        val uprightW = if (swap) size.height.toFloat() else size.width.toFloat()
        val uprightH = if (swap) size.width.toFloat() else size.height.toFloat()
        val aspect = uprightW / uprightH
        val maxWidth = root.width
        val maxHeight = root.height
        var width = maxWidth
        var height = (width / aspect).toInt()
        if (height > maxHeight) {
            height = maxHeight
            width = (height * aspect).toInt()
        }
        texture.layoutParams = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
        texture.requestLayout()
        overlay.rebuild()
        root.post { applyPreviewTransform() }
    }

    // ---------------- 对焦 / 闪光 ----------------

    /** 点画面：把点击位置换算成传感器坐标的测光区，触发一次 AF。 */
    private fun autoFocus(nx: Float, ny: Float) {
        val device = camera ?: return
        val active = activeArray ?: return
        val surface = previewSurface ?: return
        val region = afRegion(nx, ny, active)
        try {
            val trigger = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(surface)
                set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_AUTO)
                if (region != null) {
                    set(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(region))
                    set(CaptureRequest.CONTROL_AE_REGIONS, arrayOf(region))
                }
                set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_START)
            }.build()
            session?.capture(trigger, null, bg)
            // 触发后回到连续对焦，否则下一次拍摄可能停在锁定状态。
            val resume = device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(surface)
                set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
                if (region != null) {
                    set(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(region))
                    set(CaptureRequest.CONTROL_AE_REGIONS, arrayOf(region))
                }
                set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_CANCEL)
            }.build()
            session?.capture(resume, null, bg)
        } catch (e: Exception) {
            // 对焦失败不影响拍照，静默忽略。
        }
    }

    /** 屏幕归一化点 → 传感器 active array 里的正方形测光区。 */
    private fun afRegion(nx: Float, ny: Float, active: Rect): MeteringRectangle? {
        if (active.width() <= 0 || active.height() <= 0) return null
        val u = nx.coerceIn(0f, 1f)
        val v = ny.coerceIn(0f, 1f)
        // 反向旋转：屏幕（摆正）坐标 → 传感器坐标
        val s = when (rotationDegrees()) {
            90 -> Pair(v, 1f - u)
            180 -> Pair(1f - u, 1f - v)
            270 -> Pair(1f - v, u)
            else -> Pair(u, v)
        }
        val side = (Math.min(active.width(), active.height()) * 0.18f).toInt().coerceAtLeast(40)
        if (active.width() <= side * 2 || active.height() <= side * 2) return null
        val cx = active.left + (s.first * active.width()).toInt()
        val cy = active.top + (s.second * active.height()).toInt()
        val left = (cx - side / 2).coerceIn(active.left, active.right - side)
        val top = (cy - side / 2).coerceIn(active.top, active.bottom - side)
        return MeteringRectangle(left, top, side, side, MeteringRectangle.METERING_WEIGHT_MAX)
    }

    private fun toggleTorch() {
        val manager = getSystemService(CAMERA_SERVICE) as? CameraManager ?: return
        try {
            torchOn = !torchOn
            manager.setTorchMode(cameraId, torchOn)
            torchButton.text = if (torchOn) "闪光开" else "闪光灯"
        } catch (e: Exception) {
            torchOn = false
            torchButton.text = "闪光灯"
        }
    }

    private fun capture() {
        if (capturing) return
        val device = camera ?: return
        val activeSession = session ?: return
        val imageReader = reader ?: return
        capturing = true
        setBusy(true)
        // 串流模式的会话只有 预览 + YUV，没有 JPEG 输出：先切到 预览 + JPEG 两路再拍静帧
        if (streamActive) {
            startStillSession(device)
            return
        }
        sendStillCapture(device, activeSession, imageReader)
    }

    private fun sendStillCapture(device: CameraDevice, activeSession: CameraCaptureSession, imageReader: ImageReader) {
        try {
            val request = device
                .createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
                .apply {
                    addTarget(imageReader.surface)
                    set(
                        CaptureRequest.CONTROL_AF_MODE,
                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                    )
                    set(CaptureRequest.JPEG_ORIENTATION, rotationDegrees())
                    if (torchOn) set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                }.build()
            activeSession.capture(request, null, bg)
        } catch (e: Exception) {
            capturing = false
            setBusy(false)
            fail("拍照失败：" + (e.message ?: "相机不响应"))
        }
    }

    /** 串流会话（预览+YUV）切到「预览+JPEG」两路，配置好后立刻发静帧拍照请求。 */
    private fun startStillSession(device: CameraDevice) {
        val surface = previewSurface
        val imageReader = reader
        if (surface == null || imageReader == null) {
            capturing = false
            setBusy(false)
            fail("拍照失败：相机不响应")
            return
        }
        try {
            try { session?.close() } catch (_: Exception) {}
            session = null
            streamActive = false
            val outputs = listOf(surface, imageReader.surface)
            device.createCaptureSession(
                outputs,
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        session = s
                        try {
                            val previewRequest = device
                                .createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                                .apply {
                                    addTarget(surface)
                                    set(
                                        CaptureRequest.CONTROL_AF_MODE,
                                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                                    )
                                    if (torchOn) set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                                }.build()
                            s.setRepeatingRequest(previewRequest, null, bg)
                            main.post { applyPreviewTransform() }
                            sendStillCapture(device, s, imageReader)
                        } catch (e: Exception) {
                            main.post {
                                capturing = false
                                setBusy(false)
                                fail("拍照失败：" + (e.message ?: "相机不响应"))
                            }
                        }
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) {
                        main.post {
                            capturing = false
                            setBusy(false)
                            fail("拍照失败：相机不响应")
                        }
                    }
                },
                bg,
            )
        } catch (e: Exception) {
            capturing = false
            setBusy(false)
            fail("拍照失败：" + (e.message ?: "相机不响应"))
        }
    }

    /** 静帧没拿成（极少数机型）时把会话切回串流模式，别让实时切边就此消失。 */
    private fun resumeStreamingIfNeeded() {
        if (finished || !streamRequested || analysisFailed || streamActive) return
        val device = camera ?: return
        val surface = previewSurface ?: return
        createSession(device, surface)
    }

    private fun onJpegReady(imageReader: ImageReader) {
        val image = imageReader.acquireNextImage()
        if (image == null) {
            main.post {
                capturing = false
                setBusy(false)
                resumeStreamingIfNeeded()
            }
            return
        }
        try {
            val buffer = image.planes[0].buffer
            val bytes = ByteArray(buffer.remaining())
            buffer.get(bytes)
            val dir = File(cacheDir, "capture").apply { mkdirs() }
            val file = File(dir, "doc-" + System.currentTimeMillis() + ".jpg")
            FileOutputStream(file).use { out -> out.write(bytes) }
            val quad = overlay.quadNormalized()
            val frame = overlay.frameNormalized()
            main.post { finishWithPath(file, quad, frame) }
        } catch (e: Exception) {
            main.post { fail("保存照片失败：" + (e.message ?: "写不进缓存")) }
        } finally {
            image.close()
        }
    }

    // ---------------- 结果 ----------------

    private fun finishWithPath(file: File, quad: FloatArray?, frame: FloatArray?) {
        if (finished) return
        finished = true
        val data = Intent().putExtra(EXTRA_PATH, file.absolutePath)
        if (quad != null) data.putExtra(EXTRA_QUAD, quad)
        if (frame != null) data.putExtra(EXTRA_FRAME, frame)
        setResult(RESULT_OK, data)
        finish()
    }

    private fun finishCanceled() {
        if (finished) return
        finished = true
        setResult(RESULT_CANCELED)
        finish()
    }

    private fun fallback() {
        if (finished) return
        finished = true
        setResult(RESULT_FALLBACK)
        finish()
    }

    private fun fail(message: String) {
        if (finished) return
        finished = true
        setResult(RESULT_FAILED, Intent().putExtra(EXTRA_MESSAGE, message))
        finish()
    }

    // ---------------- 生命周期 ----------------

    override fun onPause() {
        closeCamera()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (finished) return
        if (!ensurePermission()) return
        if (camera == null && texture.isAvailable && previewSize != null) startCameraIfNeeded()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        val quad = overlay.takeIf { ::overlay.isInitialized }?.quadNormalized()
        if (quad != null) outState.putFloatArray(EXTRA_QUAD, quad)
        outState.putBoolean(EXTRA_AUTO_FRAME, autoFrame)
    }

    override fun onDestroy() {
        closeCamera()
        bgThread?.quitSafely()
        bgThread = null
        analysisThread?.quitSafely()
        analysisThread = null
        analysisHandler = null
        if (activeRef?.get() === this) activeRef = null
        super.onDestroy()
    }

    private fun closeCamera() {
        try {
            session?.close()
        } catch (e: Exception) {
        }
        session = null
        try {
            camera?.close()
        } catch (e: Exception) {
        }
        camera = null
        try {
            reader?.close()
        } catch (e: Exception) {
        }
        reader = null
        try {
            analysisReader?.close()
        } catch (e: Exception) {
        }
        analysisReader = null
        streamActive = false
        analysisFailed = false
        dragActive = false
        lastLiveQuad = null
        lastLiveAt = 0L
        lastAnalyzeAt = 0L
        if (::overlay.isInitialized) {
            overlay.setLiveQuad(null)
            overlay.setFollowDetected(false)
        }
        previewSurface = null
        capturing = false
    }

    // ---------------- 取景框（自由四角） ----------------

    private inner class GuideOverlay : View(this@DocCameraActivity) {
        val content = RectF()
        /** 归一化四角：TL,TR,BR,BL → x0,y0,x1,y1,...（相对 content）。 */
        private val quad = FloatArray(8)
        private var dragCorner = -1
        private var dragWhole = false
        private var lastX = 0f
        private var lastY = 0f
        private var downX = 0f
        private var downY = 0f
        private var moved = false
        private var lastTapAt = 0L
        private var liveQuad: FloatArray? = null
        private var autoMode = true
        private var followDetected = false
        private var manualNotified = false

        private val dim = Paint().apply { color = 0x8C000000.toInt() }
        private val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFF2F2F2.toInt()
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(2f)
        }
        private val handleFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
        }
        private val handleRing = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF7C5CFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(3f)
        }
        private val dimPath = Path()
        private val quadPath = Path()
        private val livePath = Path()
        private val livePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF57E389.toInt()
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(2.5f)
        }
        private val liveFill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x2257E389
            style = Paint.Style.FILL
        }
        private val liveCorner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF57E389.toInt()
        }

        init {
            isClickable = true
        }

        fun resetToA4() {
            if (content.width() <= 0f || content.height() <= 0f) return
            var w = content.width() * 0.86f
            var h = w * A4
            val maxHeight = content.height() * 0.78f
            if (h > maxHeight) {
                h = maxHeight
                w = h / A4
            }
            val cx = content.centerX()
            val cy = content.centerY()
            val l = cx - w / 2f
            val r = cx + w / 2f
            val t = cy - h / 2f
            val b = cy + h / 2f
            val pts = floatArrayOf(l, t, r, t, r, b, l, b)
            for (i in 0 until 4) {
                quad[i * 2] = ((pts[i * 2] - content.left) / content.width()).coerceIn(0f, 1f)
                quad[i * 2 + 1] = ((pts[i * 2 + 1] - content.top) / content.height()).coerceIn(0f, 1f)
            }
            invalidate()
        }

        fun rebuild() {
            invalidate()
        }

        /** 从 Bundle 恢复的四角（顺序 TL/TR/BR/BL，各 x,y）。 */
        fun setQuad(source: FloatArray) {
            if (source.size < 8) return
            System.arraycopy(source, 0, quad, 0, 8)
            invalidate()
        }

        /** 手动模式下用绿线实时显示检测到的纸边（与当前取景框分开）。 */
        fun setLiveQuad(q: FloatArray?) {
            liveQuad = q?.copyOf()
            invalidate()
        }

        fun setFollowDetected(v: Boolean) {
            if (followDetected != v) {
                followDetected = v
                invalidate()
            }
        }

        fun setAutoMode(auto: Boolean) {
            autoMode = auto
            invalidate()
        }

        fun isDraggingQuad(): Boolean = dragCorner >= 0 || dragWhole

        fun isFollowingDetected(): Boolean = followDetected

        private fun screenPoint(i: Int, out: FloatArray) {
            out[0] = content.left + quad[i * 2] * content.width()
            out[1] = content.top + quad[i * 2 + 1] * content.height()
        }

        fun quadNormalized(): FloatArray? {
            if (content.width() <= 0f || content.height() <= 0f) return null
            val copy = quad.copyOf()
            for (i in 0 until 4) {
                copy[i * 2] = copy[i * 2].coerceIn(0f, 1f)
                copy[i * 2 + 1] = copy[i * 2 + 1].coerceIn(0f, 1f)
            }
            return if (Math.abs(signedArea(copy)) < 0.008f) null else copy
        }

        fun frameNormalized(): FloatArray? {
            val q = quadNormalized() ?: return null
            var minX = 1f
            var minY = 1f
            var maxX = 0f
            var maxY = 0f
            for (i in 0 until 4) {
                val x = q[i * 2]
                val y = q[i * 2 + 1]
                minX = Math.min(minX, x)
                minY = Math.min(minY, y)
                maxX = Math.max(maxX, x)
                maxY = Math.max(maxY, y)
            }
            return floatArrayOf(minX, minY, maxX - minX, maxY - minY)
        }

        private fun signedArea(q: FloatArray): Float {
            var sum = 0f
            for (i in 0 until 4) {
                val j = (i + 1) % 4
                sum += q[i * 2] * q[j * 2 + 1] - q[j * 2] * q[i * 2 + 1]
            }
            return sum / 2f
        }

        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (capturing || finished) return false
            if (content.width() <= 0f || content.height() <= 0f) return false
            val x = event.x
            val y = event.y
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = x
                    downY = y
                    moved = false
                    manualNotified = false
                    val handle = 44f * resources.displayMetrics.density
                    val pt = FloatArray(2)
                    var nearest = -1
                    var best = handle
                    for (i in 0 until 4) {
                        screenPoint(i, pt)
                        val d = Math.hypot((x - pt[0]).toDouble(), (y - pt[1]).toDouble()).toFloat()
                        if (d < best) {
                            best = d
                            nearest = i
                        }
                    }
                    if (nearest >= 0) {
                        dragCorner = nearest
                        dragWhole = false
                    } else if (insideQuad(x, y)) {
                        dragCorner = -1
                        dragWhole = true
                        lastX = x
                        lastY = y
                    } else if (content.contains(x, y)) {
                        // 画面空白处：交给「点按对焦」，但不拖框
                        dragCorner = -1
                        dragWhole = false
                    } else {
                        return false
                    }
                    dragActive = dragCorner >= 0 || dragWhole
                    return true
                }

                MotionEvent.ACTION_MOVE -> {
                    if (Math.abs(x - downX) > dp(6) || Math.abs(y - downY) > dp(6)) moved = true
                    if (moved && !manualNotified && (dragCorner >= 0 || dragWhole)) {
                        manualNotified = true
                        onManualFrameEdit()
                    }
                    if (dragCorner >= 0) {
                        moveCorner(dragCorner, x, y)
                        invalidate()
                    } else if (dragWhole) {
                        moveWhole(x - lastX, y - lastY)
                        lastX = x
                        lastY = y
                        invalidate()
                    }
                    return true
                }

                MotionEvent.ACTION_UP -> {
                    if (!moved) {
                        val now = System.currentTimeMillis()
                        if (now - lastTapAt < 320L) {
                            onOverlayDoubleTap()
                            lastTapAt = 0L
                        } else {
                            lastTapAt = now
                            autoFocus(
                                ((x - content.left) / content.width()).coerceIn(0f, 1f),
                                ((y - content.top) / content.height()).coerceIn(0f, 1f),
                            )
                        }
                    }
                    dragCorner = -1
                    dragWhole = false
                    dragActive = false
                    return true
                }

                MotionEvent.ACTION_CANCEL -> {
                    dragCorner = -1
                    dragWhole = false
                    dragActive = false
                    return true
                }
            }
            return false
        }

        private fun insideQuad(x: Float, y: Float): Boolean {
            val pt = FloatArray(2)
            val px = FloatArray(4)
            val py = FloatArray(4)
            for (i in 0 until 4) {
                screenPoint(i, pt)
                px[i] = pt[0]
                py[i] = pt[1]
            }
            // 凹四边形也按「同侧」判断；本页只允许凸，所以够用。
            var positive = 0
            var negative = 0
            for (i in 0 until 4) {
                val j = (i + 1) % 4
                val cross = (px[j] - px[i]) * (y - py[i]) - (py[j] - py[i]) * (x - px[i])
                if (cross > 0) positive++ else if (cross < 0) negative++
            }
            return positive == 0 || negative == 0
        }

        private fun moveCorner(index: Int, x: Float, y: Float) {
            val nx = ((x - content.left) / content.width()).coerceIn(0f, 1f)
            val ny = ((y - content.top) / content.height()).coerceIn(0f, 1f)
            val minGapX = MIN_GAP * content.height() / content.width()
            val minGapY = MIN_GAP
            val prev = (index + 3) % 4
            val next = (index + 1) % 4
            var cx = nx
            var cy = ny
            // 保持与两个相邻角的最小距离，避免拖成自交 / 一条线
            cx = keepDistance(cx, cy, quad[prev * 2], quad[prev * 2 + 1], minGapX, minGapY, true, false)
            cx = keepDistance(cx, cy, quad[next * 2], quad[next * 2 + 1], minGapX, minGapY, true, true)
            cy = keepDistance(cx, cy, quad[prev * 2], quad[prev * 2 + 1], minGapX, minGapY, false, false)
            cy = keepDistance(cx, cy, quad[next * 2], quad[next * 2 + 1], minGapX, minGapY, false, true)
            quad[index * 2] = cx
            quad[index * 2 + 1] = cy
        }

        /** 只调一个轴，避免把另一个轴也拽走；越界就夹到最小间距。 */
        private fun keepDistance(
            x: Float,
            y: Float,
            ox: Float,
            oy: Float,
            minGapX: Float,
            minGapY: Float,
            horizontal: Boolean,
            forward: Boolean,
        ): Float {
            if (horizontal) {
                if (Math.abs(y - oy) >= minGapY) return x
                return if (forward) Math.max(x, ox + minGapX) else Math.min(x, ox - minGapX)
            }
            if (Math.abs(x - ox) >= minGapX) return y
            return if (forward) Math.max(y, oy + minGapY) else Math.min(y, oy - minGapY)
        }

        private fun moveWhole(dx: Float, dy: Float) {
            val nx = dx / content.width()
            val ny = dy / content.height()
            var minX = 1f
            var minY = 1f
            var maxX = 0f
            var maxY = 0f
            for (i in 0 until 4) {
                minX = Math.min(minX, quad[i * 2])
                minY = Math.min(minY, quad[i * 2 + 1])
                maxX = Math.max(maxX, quad[i * 2])
                maxY = Math.max(maxY, quad[i * 2 + 1])
            }
            val shiftX = nx.coerceIn(-minX, 1f - maxX)
            val shiftY = ny.coerceIn(-minY, 1f - maxY)
            for (i in 0 until 4) {
                quad[i * 2] = (quad[i * 2] + shiftX).coerceIn(0f, 1f)
                quad[i * 2 + 1] = (quad[i * 2 + 1] + shiftY).coerceIn(0f, 1f)
            }
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (content.isEmpty || quad[2] <= quad[0]) return
            quadPath.reset()
            val pt = FloatArray(2)
            for (i in 0 until 4) {
                screenPoint(i, pt)
                if (i == 0) quadPath.moveTo(pt[0], pt[1]) else quadPath.lineTo(pt[0], pt[1])
            }
            quadPath.close()

            // 框外压暗：外框 + 内框，EVEN_ODD 挖洞
            dimPath.reset()
            dimPath.fillType = Path.FillType.EVEN_ODD
            dimPath.addRect(content, Path.Direction.CW)
            dimPath.addPath(quadPath)
            canvas.drawPath(dimPath, dim)

            border.color = if (autoMode && followDetected) 0xFF57E389.toInt() else 0xFFF2F2F2.toInt()
            canvas.drawPath(quadPath, border)

            // 手动框选时，把实时检测到的纸边画成绿色参考线
            val live = liveQuad
            if (!autoMode && live != null && live.size >= 8) {
                livePath.reset()
                val lp = FloatArray(2)
                for (i in 0 until 4) {
                    lp[0] = content.left + live[i * 2].coerceIn(0f, 1f) * content.width()
                    lp[1] = content.top + live[i * 2 + 1].coerceIn(0f, 1f) * content.height()
                    if (i == 0) livePath.moveTo(lp[0], lp[1]) else livePath.lineTo(lp[0], lp[1])
                }
                livePath.close()
                canvas.drawPath(livePath, liveFill)
                canvas.drawPath(livePath, livePaint)
                for (i in 0 until 4) {
                    lp[0] = content.left + live[i * 2].coerceIn(0f, 1f) * content.width()
                    lp[1] = content.top + live[i * 2 + 1].coerceIn(0f, 1f) * content.height()
                    canvas.drawCircle(lp[0], lp[1], dpFloat(4f), liveCorner)
                }
            }

            // 每条边三等分的小刻度：对齐纸边时好估位置
            val tick = Paint(handleFill)
            tick.color = 0xCCFFFFFF.toInt()
            val radius = dpFloat(2.5f)
            for (i in 0 until 4) {
                screenPoint(i, pt)
                val ax = pt[0]
                val ay = pt[1]
                screenPoint((i + 1) % 4, pt)
                val bx = pt[0]
                val by = pt[1]
                for (k in 1..2) {
                    val f = k / 3f
                    canvas.drawCircle(ax + (bx - ax) * f, ay + (by - ay) * f, radius, tick)
                }
            }

            for (i in 0 until 4) {
                screenPoint(i, pt)
                canvas.drawCircle(pt[0], pt[1], dpFloat(13f), handleFill)
                canvas.drawCircle(pt[0], pt[1], dpFloat(13f), handleRing)
            }
        }

        private fun dpFloat(value: Float): Float = value * resources.displayMetrics.density
    }
}
