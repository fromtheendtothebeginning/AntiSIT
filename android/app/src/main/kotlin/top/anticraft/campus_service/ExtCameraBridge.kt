package top.anticraft.campus_service

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.hardware.camera2.CameraManager
import android.media.ExifInterface
import android.net.Uri
import android.provider.MediaStore as MediaStoreProvider
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * 拓展拍照（通道 `antisit/ext_camera`）：给「扫描件」这类拓展一个原生快门。
 *
 * 只做一件事——拉起系统相机、拍一张、**降采样压缩后**把 JPEG 的 base64 交给拓展。
 * 原图（4000px 以上）直接过通道会把 WebView 内存打满，所以这里先按最长边缩到
 * 拓展要的尺寸（默认 2000px）再压 JPEG；临时文件写在 cacheDir/capture/，
 * 回传后立即删除，不进相册、不留存。
 *
 * 权限：清单里声明了 CAMERA，Android 就要求调用 ACTION_IMAGE_CAPTURE 前自己
 * 持有该权限，所以未授权时先申请，授权后接着开相机；拒绝则明确回一句。
 */
class ExtCameraBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private data class Pending(
        val result: MethodChannel.Result,
        val maxSide: Int,
        val quality: Int,
        /** 0 = 系统相机（ACTION_IMAGE_CAPTURE），1 = 自绘取景框的文档相机。 */
        val mode: Int,
        val stream: Boolean = false,
        val streamMaxSide: Int = DocCameraActivity.DEFAULT_STREAM_MAX_SIDE,
        val streamIntervalMs: Int = DocCameraActivity.DEFAULT_STREAM_INTERVAL_MS,
    )

    private val channel = MethodChannel(messenger, "antisit/ext_camera")
    private var pending: Pending? = null
    private var pendingFile: File? = null

    fun register() {
        // 取景页把预览帧推给 Dart（再经事件通道推给拓展）
        DocCameraActivity.setFrameSink { payload -> channel.invokeMethod("camera.frame", payload) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(hasCameraApp() || hasCameraHardware())
                "capture" -> capture(call, result)
                "scan" -> scan(call, result)
                "setGuide" -> setGuide(call, result)
                else -> result.notImplemented()
            }
        }
    }

    /** 有没有能拍照的相机 App（部分定制机 / 车机没有，拓展据此隐藏入口）。 */
    private fun hasCameraApp(): Boolean = runCatching {
        activity.packageManager
            .queryIntentActivities(Intent(MediaStoreProvider.ACTION_IMAGE_CAPTURE), 0)
            .isNotEmpty()
    }.getOrDefault(false)

    /** 有没有相机硬件：scan 走 Camera2，不依赖「系统相机 App 是否存在」。 */
    private fun hasCameraHardware(): Boolean = runCatching {
        val manager = activity.getSystemService(Activity.CAMERA_SERVICE) as? CameraManager
        manager?.cameraIdList?.isNotEmpty() == true
    }.getOrDefault(false)

    private fun capture(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "正在拍另一张，请先完成或取消", null)
            return
        }
        if (!hasCameraApp()) {
            result.error("no_camera_app", "这台设备没有可用的相机应用", null)
            return
        }
        val maxSide = (call.argument<Int>("maxSide") ?: DEFAULT_MAX_SIDE)
            .coerceIn(MIN_MAX_SIDE, MAX_MAX_SIDE)
        val quality = (call.argument<Int>("quality") ?: DEFAULT_QUALITY)
            .coerceIn(40, 100)
        val request = Pending(result, maxSide, quality, MODE_CAPTURE)
        if (!hasCameraPermission()) {
            // 授权后要接着开相机：把这次请求记住，权限回调里再走一遍。
            pending = request
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERMISSION,
            )
            return
        }
        launch(request)
    }

    /**
     * 扫文档：打开自绘预览 + 取景框的 [DocCameraActivity]，拍完带回取景框矩形。
     *
     * Camera2 在这台机器上用不起来时（极老的 ROM / 相机被占用）它会回 FALLBACK，
     * 这里接着走系统相机——没有框，但至少能拍。
     */
    private fun scan(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "正在拍另一张，请先完成或取消", null)
            return
        }
        val maxSide = (call.argument<Int>("maxSide") ?: DEFAULT_MAX_SIDE)
            .coerceIn(MIN_MAX_SIDE, MAX_MAX_SIDE)
        val quality = (call.argument<Int>("quality") ?: DEFAULT_QUALITY)
            .coerceIn(40, 100)
        val stream = call.argument<Boolean>("stream") == true
        val streamMaxSide = (call.argument<Int>("streamMaxSide") ?: DocCameraActivity.DEFAULT_STREAM_MAX_SIDE)
            .coerceIn(MIN_STREAM_MAX_SIDE, MAX_STREAM_MAX_SIDE)
        val streamIntervalMs = (call.argument<Int>("streamIntervalMs") ?: DocCameraActivity.DEFAULT_STREAM_INTERVAL_MS)
            .coerceIn(MIN_STREAM_INTERVAL_MS, MAX_STREAM_INTERVAL_MS)
        val request = Pending(result, maxSide, quality, MODE_SCAN, stream, streamMaxSide, streamIntervalMs)
        if (!hasCameraPermission()) {
            pending = request
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERMISSION,
            )
            return
        }
        launchScan(request)
    }

    private fun launchScan(request: Pending) {
        pending = request
        pendingFile = null
        try {
            val intent = Intent(activity, DocCameraActivity::class.java)
            if (request.stream) {
                intent.putExtra(DocCameraActivity.EXTRA_STREAM, true)
                intent.putExtra(DocCameraActivity.EXTRA_STREAM_MAX_SIDE, request.streamMaxSide)
                intent.putExtra(DocCameraActivity.EXTRA_STREAM_INTERVAL_MS, request.streamIntervalMs)
            }
            activity.startActivityForResult(
                intent,
                REQ_SCAN,
            )
        } catch (e: Exception) {
            clearPending()
            request.result.error("start_failed", e.message ?: "打不开相机", null)
        }
    }

    private fun launch(request: Pending) {
        val dir = File(activity.cacheDir, "capture").apply { mkdirs() }
        val file = File(dir, "shot-" + System.currentTimeMillis() + ".jpg")
        val uri: Uri = try {
            FileProvider.getUriForFile(activity, activity.packageName + ".fileprovider", file)
        } catch (e: Exception) {
            request.result.error("no_provider", e.message ?: "无法为照片创建临时文件", null)
            return
        }
        // 相机 App 要在自己的进程里写这个 URI，必须显式授权（部分 ROM 不认
        // EXTRA_OUTPUT 的隐式授权）。
        val intent = Intent(MediaStoreProvider.ACTION_IMAGE_CAPTURE).apply {
            putExtra(MediaStoreProvider.EXTRA_OUTPUT, uri)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            clipData = android.content.ClipData.newRawUri("capture", uri)
        }
        pending = request
        pendingFile = file
        try {
            activity.startActivityForResult(intent, REQ_CAPTURE)
        } catch (e: ActivityNotFoundException) {
            clearPending()
            request.result.error("no_camera_app", "这台设备没有可用的相机应用", null)
        } catch (e: Exception) {
            clearPending()
            request.result.error("start_failed", e.message ?: "打不开相机", null)
        }
    }

    /** MainActivity.onRequestPermissionsResult 转发进来；返回 true = 由本通道消费。 */
    fun onRequestPermissionsResult(requestCode: Int, granted: Boolean): Boolean {
        if (requestCode != REQ_CAMERA_PERMISSION) return false
        val request = pending ?: return true
        if (!granted) {
            clearPending()
            request.result.error("denied", "没有相机权限：请在系统设置里允许 AntiSIT 使用相机", null)
            return true
        }
        if (request.mode == MODE_SCAN) launchScan(request) else launch(request)
        return true
    }

    /** MainActivity.onActivityResult 转发进来；返回 true = 这条结果由本通道消费。 */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQ_SCAN) return handleScanResult(resultCode, data)
        if (requestCode != REQ_CAPTURE) return false
        val request = pending ?: return true
        val file = pendingFile
        clearPending()
        if (resultCode != Activity.RESULT_OK) {
            file?.delete()
            // 用户取消：当面返回 null，拓展据此静默收场。
            request.result.success(null)
            return true
        }
        if (file == null || !file.exists() || file.length() <= 0L) {
            request.result.error("empty", "相机没有返回照片（可能被系统回收了内存）", null)
            return true
        }
        try {
            val shot = encode(file, request.maxSide, request.quality)
                ?: throw IllegalStateException("照片解码失败")
            request.result.success(shot)
        } catch (e: Exception) {
            request.result.error("decode_failed", e.message ?: "照片解码失败", null)
        } catch (e: OutOfMemoryError) {
            request.result.error("oom", "照片太大，内存不足：请降低像素后重试", null)
        } finally {
            file.delete()
        }
        return true
    }

    /** 文档相机的结果：成功带回 {path, frame}；FALLBACK 转系统相机；其余按取消 / 报错。 */
    private fun handleScanResult(resultCode: Int, data: Intent?): Boolean {
        val request = pending ?: return true
        when (resultCode) {
            Activity.RESULT_OK -> {
                clearPending()
                val path = data?.getStringExtra(DocCameraActivity.EXTRA_PATH)
                val file = if (path == null) null else File(path)
                if (file == null || !file.exists() || file.length() <= 0L) {
                    request.result.error("empty", "相机没有返回照片", null)
                    return true
                }
                val frame = data?.getFloatArrayExtra(DocCameraActivity.EXTRA_FRAME)
                val quad = data?.getFloatArrayExtra(DocCameraActivity.EXTRA_QUAD)
                try {
                    val shot = encode(file, request.maxSide, request.quality)
                        ?: throw IllegalStateException("照片解码失败")
                    val result = HashMap<String, Any>(shot)
                    if (quad != null && quad.size >= 8) {
                        result["quad"] = listOf(
                            mapOf("x" to quad[0].toDouble(), "y" to quad[1].toDouble()),
                            mapOf("x" to quad[2].toDouble(), "y" to quad[3].toDouble()),
                            mapOf("x" to quad[4].toDouble(), "y" to quad[5].toDouble()),
                            mapOf("x" to quad[6].toDouble(), "y" to quad[7].toDouble()),
                        )
                    }
                    if (frame != null && frame.size >= 4) {
                        result["frame"] = mapOf(
                            "x" to frame[0].toDouble(),
                            "y" to frame[1].toDouble(),
                            "w" to (frame[2] - frame[0]).toDouble(),
                            "h" to (frame[3] - frame[1]).toDouble(),
                        )
                    }
                    request.result.success(result)
                } catch (e: Exception) {
                    request.result.error("decode_failed", e.message ?: "照片解码失败", null)
                } catch (e: OutOfMemoryError) {
                    request.result.error("oom", "照片太大，内存不足：请降低像素后重试", null)
                } finally {
                    file.delete()
                }
                return true
            }
            DocCameraActivity.RESULT_FALLBACK -> {
                // Camera2 不可用：接着走系统相机（没有取景框，但功能不丢）。
                if (!hasCameraApp()) {
                    clearPending()
                    request.result.error("no_camera_app", "这台设备没有可用的相机应用", null)
                    return true
                }
                launch(request.copy(mode = MODE_CAPTURE, stream = false))
                return true
            }
            DocCameraActivity.RESULT_FAILED -> {
                clearPending()
                val message = data?.getStringExtra(DocCameraActivity.EXTRA_MESSAGE)
                request.result.error("camera_failed", message ?: "拍照失败", null)
                return true
            }
            else -> {
                clearPending()
                request.result.success(null)
                return true
            }
        }
    }

    /** 解码 → 按 EXIF 摆正 → 缩到最长边 maxSide → 压 JPEG → base64。 */
    private fun encode(file: File, maxSide: Int, quality: Int): Map<String, Any>? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        // 先按 2 的幂降采样到目标的两倍以内，再精确缩放：一次性解原图会 OOM。
        var sample = 1
        while (maxOf(bounds.outWidth / (sample * 2), bounds.outHeight / (sample * 2)) >= maxSide) {
            sample *= 2
        }
        val decoded = BitmapFactory.decodeFile(
            file.absolutePath,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null
        val upright = rotate(decoded, exifDegrees(file))
        val scaled = scaleToFit(upright, maxSide)
        val out = ByteArrayOutputStream()
        scaled.compress(Bitmap.CompressFormat.JPEG, quality, out)
        val bytes = out.toByteArray()
        val map = mapOf(
            "base64" to Base64.encodeToString(bytes, Base64.NO_WRAP),
            "mime" to "image/jpeg",
            "width" to scaled.width,
            "height" to scaled.height,
            "size" to bytes.size,
        )
        if (scaled !== upright) scaled.recycle()
        if (upright !== decoded) upright.recycle()
        decoded.recycle()
        return map
    }

    private fun exifDegrees(file: File): Int = runCatching {
        @Suppress("DEPRECATION")
        val exif = ExifInterface(file.absolutePath)
        when (exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90
            ExifInterface.ORIENTATION_ROTATE_180 -> 180
            ExifInterface.ORIENTATION_ROTATE_270 -> 270
            else -> 0
        }
    }.getOrDefault(0)

    private fun rotate(bitmap: Bitmap, degrees: Int): Bitmap {
        if (degrees == 0) return bitmap
        val matrix = Matrix().apply { postRotate(degrees.toFloat()) }
        return runCatching {
            Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        }.getOrDefault(bitmap)
    }

    private fun scaleToFit(bitmap: Bitmap, maxSide: Int): Bitmap {
        val longSide = maxOf(bitmap.width, bitmap.height)
        if (longSide <= maxSide) return bitmap
        val ratio = maxSide.toFloat() / longSide
        return runCatching {
            Bitmap.createScaledBitmap(
                bitmap,
                (bitmap.width * ratio).toInt().coerceAtLeast(1),
                (bitmap.height * ratio).toInt().coerceAtLeast(1),
                true,
            )
        }.getOrDefault(bitmap)
    }

    /** 拓展检测到的纸边四边形：转发给当前打开的 DocCameraActivity 叠画；没有取景页时返回 false。 */
    private fun setGuide(call: MethodCall, result: MethodChannel.Result) {
        if (!DocCameraActivity.hasActive()) {
            result.success(false)
            return
        }
        val args = call.arguments as? Map<*, *>
        val raw = args?.get("quad") as? List<*>
        if (raw == null) {
            DocCameraActivity.pushExternalGuide(null)
            result.success(true)
            return
        }
        if (raw.size < 4) {
            result.error("bad_quad", "quad 需要 4 个点", null)
            return
        }
        val q = FloatArray(8)
        for (i in 0 until 4) {
            val p = raw[i] as? Map<*, *>
            val x = (p?.get("x") as? Number)?.toFloat()
            val y = (p?.get("y") as? Number)?.toFloat()
            if (x == null || y == null) {
                result.error("bad_quad", "quad 点缺少 x / y", null)
                return
            }
            q[i * 2] = x
            q[i * 2 + 1] = y
        }
        DocCameraActivity.pushExternalGuide(q)
        result.success(true)
    }

    private fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    private fun clearPending() {
        pending = null
        pendingFile = null
    }

    private companion object {
        const val REQ_CAPTURE = 0x5A21
        const val REQ_SCAN = 0x5A22
        const val REQ_CAMERA_PERMISSION = 4452
        const val MODE_CAPTURE = 0
        const val MODE_SCAN = 1
        const val DEFAULT_MAX_SIDE = 2000
        const val MIN_MAX_SIDE = 640
        const val MAX_MAX_SIDE = 4096
        const val DEFAULT_QUALITY = 85
        const val MIN_STREAM_MAX_SIDE = 160
        const val MAX_STREAM_MAX_SIDE = 480
        const val MIN_STREAM_INTERVAL_MS = 120
        const val MAX_STREAM_INTERVAL_MS = 1000
    }
}
