package top.anticraft.campus_service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.IBinder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 只读 MCP 后台保活：只负责前台服务与可停止的常驻通知，不执行 MCP 协议或查询。
 *
 * MCP 服务仍在 Flutter 侧运行。服务被通知停止、任务被划掉或系统销毁时，
 * 通过 [onStopRequested] 通知 Dart 关闭 HTTP 服务并作废令牌。
 */
class PhoneMcpForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "phone_mcp"
        const val EXTRA_EXPIRES_AT = "expiresAtMs"
        const val ACTION_STOP = "top.anticraft.campus_service.action.STOP_PHONE_MCP"
        const val NOTIFICATION_ID = 0x5E4C // 避开拓展通知、上课提醒与拓展保活

        /** 由 PhoneMcpBackgroundBridge 注册；只回调，不持有 Activity。 */
        var onStopRequested: (() -> Unit)? = null

        fun startIntent(context: Context, expiresAtMs: Long): Intent =
            Intent(context, PhoneMcpForegroundService::class.java)
                .putExtra(EXTRA_EXPIRES_AT, expiresAtMs)
    }

    private var notifiedStop = false

    private fun notifyStopRequested() {
        if (notifiedStop) return
        notifiedStop = true
        runCatching { onStopRequested?.invoke() }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        val expiresAt = intent?.getLongExtra(EXTRA_EXPIRES_AT, 0L) ?: 0L
        return try {
            createChannel()
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            val launch = packageManager.getLaunchIntentForPackage(packageName)?.apply {
                this.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val open = launch?.let {
                PendingIntent.getActivity(
                    this,
                    0,
                    it,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            val stop = PendingIntent.getService(
                this,
                1,
                Intent(this, PhoneMcpForegroundService::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val until = if (expiresAt > 0) {
                SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(expiresAt))
            } else {
                null
            }
            builder.setContentTitle("AntiSIT 只读连接运行中")
                .setContentText(
                    if (until != null) "已授权本机只读 MCP · 有效至 $until"
                    else "已授权本机只读 MCP",
                )
                .setSmallIcon(R.mipmap.ic_launcher)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setCategory(Notification.CATEGORY_SERVICE)
                .addAction(android.R.drawable.ic_menu_close_clear_cancel, "停止", stop)
            if (open != null) builder.setContentIntent(open)
            startForeground(NOTIFICATION_ID, builder.build())
            START_NOT_STICKY
        } catch (_: Exception) {
            // 前台服务起不来就通知 Dart 关闭刚启动的 MCP，不留半活状态。
            notifyStopRequested()
            stopSelf()
            START_NOT_STICKY
        }
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "只读 MCP 连接",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "同一手机上的应用读取已授权校园数据时显示的常驻通知"
                setShowBadge(false)
            },
        )
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // 从最近任务划掉 App 时也立即撤销后台授权，不留下不可见的监听。
        notifyStopRequested()
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        notifyStopRequested()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }
}
