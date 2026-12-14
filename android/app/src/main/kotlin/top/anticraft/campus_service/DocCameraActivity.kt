package top.anticraft.campus_service

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.util.Size
import android.view.Gravity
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
import java.io.FileOutputStream

/**
 * 文档取景拍照页（不带界面跳转的「扫描相机」）。
 *
 * 为什么要有这一页：系统相机（ACTION_IMAGE_CAPTURE）给不了取景框——用户在取景时看不到
 * 「纸张该放在哪」，拍完才知道裁歪了。这里用 Camera2 自己画一路预览，叠一个 A4 比例的
 * 取景框，拍完把**取景框在照片里的归一化矩形**一并带回去，拓展据此做裁边先验。
 *
 * 约定：
 * - 只选后置相机、竖屏；预览与照片同比例，取景框矩形在两套坐标系里一一对应；
 * - 照片写 cacheDir/capture/doc-*.jpg，由 ExtCameraBridge 读出来压缩再交给拓展，拍完即删；
 * - 任何相机相关的失败都回 RESULT_FALLBACK，由桥回落到系统相机，不让用户卡在黑屏。
 */
class DocCameraActivity : Activity() {
    companion object {
        /** 这台机器的 Camera2 用不起来：桥应当回落到系统相机。 */
        const val RESULT_FALLBACK = Activity.RESULT_FIRST_USER
        /** 明确的失败（没权限 / 用户可见的错误）。 */
        const val RESULT_FAILED = Activity.RESULT_FIRST_USER + 1
        const val EXTRA_PATH = "path"
        const val EXTRA_FRAME = "frame"
        const val EXTRA_MESSAGE = "message"

        private const val REQ_PERM = 4471
        /** A4 长宽比（竖放）：高 / 宽。 */
        private const val A4 = 1.4142f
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
    private var previewSize: Size? = null
    private var jpegSize: Size? = null
    private var sensorOrientation = 90
    private var cameraId = "0"
    private var torchOn = false
    private var capturing = false
    private var finished = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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

        // 顶部：取消。返回键同样退回（结果按「用户取消」处理）。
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
            text = "把纸张放进框内，尽量铺平"
            setShadowLayer(6f, 0f, 2f, Color.BLACK)
        }
        root.addView(
            hint,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.WRAP_CONTENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL,
            ).also { it.setMargins(0, 0, 0, dp(150)) },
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

        // 右下角占位：与左侧「闪光灯」等宽，保证快门居中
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
            ).also { it.setMargins(0, 0, 0, dp(52)) },
        )

        texture.addOnLayoutChangeListener { _, l, t, r, b, _, _, _, _ ->
            overlay.content.set(l.toFloat(), t.toFloat(), r.toFloat(), b.toFloat())
            overlay.rebuild()
        }

        setContentView(root)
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
        hint.text = if (busy) "正在保存…" else "把纸张放进框内，尽量铺平"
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

    private fun startCameraIfNeeded() {
        if (finished || camera != null) return
        val manager = getSystemService(CAMERA_SERVICE) as? CameraManager ?: return
        val size = previewSize ?: return
        val st = texture.surfaceTexture ?: return
        st.setDefaultBufferSize(size.width, size.height)
        val surface = Surface(st)
        reader = ImageReader.newInstance(
            jpegSize!!.width,
            jpegSize!!.height,
            ImageFormat.JPEG,
            2,
        ).also { r -> r.setOnImageAvailableListener({ onJpegReady(it) }, bg) }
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

    private fun createSession(device: CameraDevice, previewSurface: Surface) {
        val imageReader = reader ?: run { fallback(); return }
        try {
            device.createCaptureSession(
                listOf(previewSurface, imageReader.surface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        session = s
                        try {
                            val request = device
                                .createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW)
                                .apply {
                                    addTarget(previewSurface)
                                    set(
                                        CaptureRequest.CONTROL_AF_MODE,
                                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                                    )
                                    if (torchOn) {
                                        set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                                    }
                                }.build()
                            s.setRepeatingRequest(request, null, bg)
                            main.post { applyPreviewTransform() }
                        } catch (e: Exception) {
                            main.post { fallback() }
                        }
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) {
                        main.post { fallback() }
                    }
                },
                bg,
            )
        } catch (e: Exception) {
            fallback()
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
        // 没有同比例的：退到最接近预览比例的一档，取景框先验会略微失真但不致命。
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

    /** 把预览画面按传感器方向摆正：竖屏下把横向帧旋转 90°，并让画面正好铺满 TextureView。 */
    private fun applyPreviewTransform() {
        val size = previewSize ?: return
        val w = texture.width.toFloat()
        val h = texture.height.toFloat()
        if (w <= 0f || h <= 0f) return
        val pw = size.width.toFloat()
        val ph = size.height.toFloat()
        val rotation = sensorOrientation
        val matrix = Matrix()
        matrix.postTranslate(-w / 2f, -h / 2f)
        when (rotation) {
            90 -> {
                val a = Matrix()
                a.setValues(
                    floatArrayOf(
                        0f, -ph / pw, 0f,
                        pw / ph, 0f, 0f,
                        0f, 0f, 1f,
                    ),
                )
                matrix.postConcat(a)
            }

            270 -> {
                val a = Matrix()
                a.setValues(
                    floatArrayOf(
                        0f, ph / pw, 0f,
                        -pw / ph, 0f, 0f,
                        0f, 0f, 1f,
                    ),
                )
                matrix.postConcat(a)
            }

            180 -> matrix.postRotate(180f)
            else -> {
            }
        }
        matrix.postTranslate(w / 2f, h / 2f)
        texture.setTransform(matrix)
        overlay.rebuild()
    }

    private fun layoutTexture(size: Size) {
        val rootWidth = root.width
        if (rootWidth <= 0) {
            root.post { layoutTexture(size) }
            return
        }
        // 竖屏（传感器 90 / 270）时画面是旋转后的比例：宽:高 = 短边:长边。
        val portrait = sensorOrientation == 90 || sensorOrientation == 270
        val aspect = if (portrait) {
            size.height.toFloat() / size.width
        } else {
            size.width.toFloat() / size.height
        }
        val width = rootWidth
        val height = (width / aspect).toInt()
        val params = FrameLayout.LayoutParams(width, height, Gravity.CENTER)
        texture.layoutParams = params
        texture.requestLayout()
        overlay.rebuild()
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

    private fun jpegOrientation(): Int {
        val displayRotation = when (windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        return (sensorOrientation + displayRotation) % 360
    }

    private fun capture() {
        if (capturing) return
        val device = camera ?: return
        val activeSession = session ?: return
        val imageReader = reader ?: return
        capturing = true
        setBusy(true)
        try {
            val request = device
                .createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
                .apply {
                    addTarget(imageReader.surface)
                    set(
                        CaptureRequest.CONTROL_AF_MODE,
                        CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE,
                    )
                    set(CaptureRequest.JPEG_ORIENTATION, jpegOrientation())
                    if (torchOn) set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_TORCH)
                }.build()
            activeSession.capture(request, null, bg)
        } catch (e: Exception) {
            capturing = false
            setBusy(false)
            fail("拍照失败：" + (e.message ?: "相机不响应"))
        }
    }

    private fun onJpegReady(imageReader: ImageReader) {
        val image = imageReader.acquireNextImage()
        if (image == null) {
            main.post {
                capturing = false
                setBusy(false)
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
            val frame = overlay.frameNormalized()
            main.post { finishWithPath(file, frame) }
        } catch (e: Exception) {
            main.post { fail("保存照片失败：" + (e.message ?: "写不进缓存")) }
        } finally {
            image.close()
        }
    }

    // ---------------- 结果 ----------------

    private fun finishWithPath(file: File, frame: FloatArray?) {
        if (finished) return
        finished = true
        val data = Intent().putExtra(EXTRA_PATH, file.absolutePath)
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

    override fun onDestroy() {
        closeCamera()
        bgThread?.quitSafely()
        bgThread = null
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
        capturing = false
    }

    /** 取景框：A4 竖放比例，居中，最多占内容区 88% 宽 / 80% 高。 */
    private inner class GuideOverlay : View(this@DocCameraActivity) {
        val content = RectF()
        private val frame = RectF()
        private val dim = Paint().apply { color = 0x8C000000.toInt() }
        private val border = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFF2F2F2.toInt()
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(2.5f)
        }
        private val grid = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x4DFFFFFF
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(1f)
        }
        private val corner = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFFFFFFFF.toInt()
            style = Paint.Style.STROKE
            strokeWidth = dpFloat(4f)
            strokeCap = Paint.Cap.ROUND
        }

        fun rebuild() {
            computeFrame()
            invalidate()
        }

        private fun computeFrame() {
            if (content.width() <= 0f || content.height() <= 0f) {
                frame.setEmpty()
                return
            }
            var w = content.width() * 0.88f
            var h = w * A4
            val maxHeight = content.height() * 0.80f
            if (h > maxHeight) {
                h = maxHeight
                w = h / A4
            }
            val cx = content.centerX()
            val cy = content.centerY()
            frame.set(cx - w / 2f, cy - h / 2f, cx + w / 2f, cy + h / 2f)
        }

        fun frameNormalized(): FloatArray? {
            if (content.width() <= 0f || content.height() <= 0f || frame.isEmpty) return null
            val left = (frame.left - content.left) / content.width()
            val top = (frame.top - content.top) / content.height()
            val right = (frame.right - content.left) / content.width()
            val bottom = (frame.bottom - content.top) / content.height()
            if (right <= left || bottom <= top) return null
            return floatArrayOf(left, top, right, bottom)
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (frame.isEmpty) return
            // 框外压暗：四块矩形，比整屏半透明再挖洞更省事，也不用 BlendMode。
            canvas.drawRect(0f, 0f, width.toFloat(), frame.top, dim)
            canvas.drawRect(0f, frame.bottom, width.toFloat(), height.toFloat(), dim)
            canvas.drawRect(0f, frame.top, frame.left, frame.bottom, dim)
            canvas.drawRect(frame.right, frame.top, width.toFloat(), frame.bottom, dim)

            canvas.drawRect(frame, border)
            // 三分线：对齐纸张时的参照
            for (i in 1..2) {
                val x = frame.left + frame.width() * i / 3f
                val y = frame.top + frame.height() * i / 3f
                canvas.drawLine(x, frame.top, x, frame.bottom, grid)
                canvas.drawLine(frame.left, y, frame.right, y, grid)
            }
            // 四角加粗的角标（CS 扫描王那种引导感）
            val arm = Math.min(frame.width(), frame.height()) * 0.14f
            drawCorner(canvas, frame.left, frame.top, arm, 1f, 1f)
            drawCorner(canvas, frame.right, frame.top, arm, -1f, 1f)
            drawCorner(canvas, frame.left, frame.bottom, arm, 1f, -1f)
            drawCorner(canvas, frame.right, frame.bottom, arm, -1f, -1f)
        }

        private fun drawCorner(canvas: Canvas, x: Float, y: Float, arm: Float, sx: Float, sy: Float) {
            canvas.drawLine(x, y, x + arm * sx, y, corner)
            canvas.drawLine(x, y, x, y + arm * sy, corner)
        }

        private fun dpFloat(value: Float): Float = value * resources.displayMetrics.density
    }
}
