package top.anticraft.campus_service

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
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
    )

    private val channel = MethodChannel(messenger, "antisit/ext_camera")
    private var pending: Pending? = null
    private var pendingFile: File? = null

    fun register() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(hasCameraApp())
                "capture" -> capture(call, result)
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
        if (!hasCameraPermission()) {
            // 授权后要接着开相机：把这次请求记住，权限回调里再走一遍。
            pending = Pending(result, maxSide, quality)
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                REQ_CAMERA_PERMISSION,
            )
            return
        }
        launch(Pending(result, maxSide, quality))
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
        launch(request)
        return true
    }

    /** MainActivity.onActivityResult 转发进来；返回 true = 这条结果由本通道消费。 */
    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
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

    private fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    private fun clearPending() {
        pending = null
        pendingFile = null
    }

    private companion object {
        const val REQ_CAPTURE = 0x5A21
        const val REQ_CAMERA_PERMISSION = 4452
        const val DEFAULT_MAX_SIDE = 2000
        const val MIN_MAX_SIDE = 640
        const val MAX_MAX_SIDE = 4096
        const val DEFAULT_QUALITY = 85
    }
}
