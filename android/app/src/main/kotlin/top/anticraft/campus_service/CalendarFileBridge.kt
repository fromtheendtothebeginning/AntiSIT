package top.anticraft.campus_service

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 把导出好的 .ics 交给系统日历打开（通道 `antisit/calendar`）。
 *
 * 不在应用里解析、也不申请日历权限：iCalendar 是系统日历原生认识的格式，
 * 由日历 App 自己弹它的导入页，用户看得到"要导入哪几条"，之后由它管理。
 * 本桥只做两件事——把缓存里的 .ics 经 FileProvider 变成可读的 content://，
 * 再用 ACTION_VIEW + text/calendar 交给系统挑处理方。
 *
 * 只放行本应用缓存目录里的 .ics：这条通道不代办任意文件，也不外泄范围。
 */
class CalendarFileBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL)

    fun register() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> result.success(open(call.argument<String>("path").orEmpty()))
                else -> result.notImplemented()
            }
        }
    }

    private fun open(path: String): Boolean {
        if (path.isEmpty()) return false
        val file = try {
            File(path).canonicalFile
        } catch (_: Exception) {
            return false
        }
        if (!file.isFile || file.length() == 0L) return false
        if (!file.name.endsWith(".ics", ignoreCase = true)) return false
        val cache = try {
            activity.cacheDir.canonicalFile
        } catch (_: Exception) {
            return false
        }
        if (!file.path.startsWith(cache.path)) return false
        return try {
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file,
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "text/calendar")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            // 设备上没有注册 text/calendar 的 App：Dart 侧提示改用"导出并分享"。
            false
        } catch (_: Exception) {
            false
        }
    }

    private companion object {
        const val CHANNEL = "antisit/calendar"
    }
}
