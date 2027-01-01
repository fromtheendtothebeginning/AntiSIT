package top.anticraft.campus_service

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** 手机 MCP 后台保活的 Flutter 入口（通道 `antisit/phone_mcp_background`）。 */
class PhoneMcpBackgroundBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    companion object {
        private const val REQ_NOTIFICATIONS = 0x4D43
    }

    private val channel = MethodChannel(messenger, "antisit/phone_mcp_background")
    private var pendingPermission: MethodChannel.Result? = null

    fun register() {
        // 服务与桥接在同一进程；通知停止时回传 Dart 关闭 HTTP 服务。
        PhoneMcpForegroundService.onStopRequested = {
            runCatching { channel.invokeMethod("stopRequested", null) }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureNotificationPermission" -> ensureNotificationPermission(result)
                "start" -> start(call, result)
                "stop" -> {
                    runCatching {
                        activity.applicationContext.stopService(
                            Intent(activity.applicationContext, PhoneMcpForegroundService::class.java),
                        )
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        // 同一时间只挂一个权限请求；重复调用直接返回 false，由页面提示重试。
        if (pendingPermission != null) {
            result.success(false)
            return
        }
        pendingPermission = result
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQ_NOTIFICATIONS,
        )
    }

    fun onRequestPermissionsResult(requestCode: Int, granted: Boolean) {
        if (requestCode != REQ_NOTIFICATIONS) return
        val result = pendingPermission ?: return
        pendingPermission = null
        result.success(granted)
    }

    fun release() {
        pendingPermission?.let { runCatching { it.success(false) } }
        pendingPermission = null
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        val expiresAt = call.argument<Number>("expiresAtMs")?.toLong() ?: 0L
        if (expiresAt <= System.currentTimeMillis()) {
            result.error("invalid_ttl", "expiresAtMs must be in the future", null)
            return
        }
        try {
            val context = activity.applicationContext
            val intent = PhoneMcpForegroundService.startIntent(context, expiresAt)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("start_failed", e.message ?: "无法启动后台服务", null)
        }
    }
}
