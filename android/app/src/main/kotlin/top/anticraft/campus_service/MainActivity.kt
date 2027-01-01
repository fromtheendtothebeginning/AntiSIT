package top.anticraft.campus_service

import android.app.ActivityManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.window.BackEvent
import android.window.OnBackAnimationCallback
import android.window.OnBackInvokedDispatcher
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.security.MessageDigest

/**
 * 「上课提醒」与「应用内更新」的系统级入口。
 *
 * 提醒能不能弹出来，除了 App 自己排期，还取决于三件系统级的事：通知权限、精确闹钟、
 * 后台不被省电策略掐死。前两件通知插件自己能申请，第三件（以及「通知被关了」之后的补救）
 * 系统只给设置页、没有 API 能直接改——所以在这儿开一个极小的 MethodChannel：
 * 读状态 + 跳设置页 + 把下载好的 APK 交给系统安装器，不碰业务逻辑。
 */
class MainActivity : FlutterActivity() {
    private val channelName = "antisit/system"

    /** Dart ↔ native 的通道：安装会话的异步结果也走它回传（installResult）。 */
    private var channel: MethodChannel? = null

    /** 最近一次安装的 APK 路径：系统没给确认界面时用它走 FileProvider 兜底。 */
    private var lastApkPath: String? = null

    /** 拓展文件保存：ACTION_CREATE_DOCUMENT 的结果从这里转回 Dart。 */
    private var extFilesBridge: ExtFilesBridge? = null

    /** 拓展拍照：系统相机的结果与相机权限都从这里转回 Dart。 */
    private var extCameraBridge: ExtCameraBridge? = null

    /** 分享目标：实例由 Flutter engine 的通道持有，Activity 重建时重新绑定。 */
    private var shareBridge: ShareIntakeBridge? = null

    /** 语音输入：麦克风运行时权限的回调要从这里转给桥。 */
    private var voiceBridge: VoiceInputBridge? = null

    /** 只读 MCP 后台保活与通知权限：回调从这里转给桥。 */
    private var phoneMcpBridge: PhoneMcpBackgroundBridge? = null

    /** 课表导出的 .ics 交给系统日历打开：只借 FileProvider 生成 content://。 */
    private var calendarFileBridge: CalendarFileBridge? = null

    /** Android 17 / ColorOS 17 的返回桥：把系统手势事件转发给 Flutter。 */
    private var flutterEngineRef: FlutterEngine? = null
    private var android17BackCallback: OnBackAnimationCallback? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngineRef = flutterEngine
        ToolPageCacheBridge(applicationContext).register(flutterEngine.dartExecutor.binaryMessenger)
        // 流体云 / 原子通知 / 焦点通知：课程常驻通知与闹钟排期（无厂商 SDK，走系统通知）
        FluidCloudBridge(this).register(flutterEngine.dartExecutor.binaryMessenger)
        // 桌面卡片：同步今日课程 / 校园卡余额，点卡片回到对应页面
        HomeWidgetBridge(this).register(flutterEngine.dartExecutor.binaryMessenger)
        // 通用登录页：用户声明域名的 Cookie 读取（只在用户同意后打开）
        CookieBridge(flutterEngine.dartExecutor.binaryMessenger).register()
        // 拓展后台保活：前台服务 + 常驻通知（不执行隐藏页面）
        ExtBackgroundBridge(this, flutterEngine.dartExecutor.binaryMessenger).register()
        // 手机只读 MCP 的显式后台保活：前台服务 + 可停止的常驻通知
        phoneMcpBridge = PhoneMcpBackgroundBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        ).also { it.register() }
        // 拓展文件保存：系统「保存到」选择器（无存储权限）
        extFilesBridge = ExtFilesBridge(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.register() }
        // 拓展拍照：拉起系统相机，降采样压缩后把 JPEG 交给拓展（扫描件用）
        extCameraBridge = ExtCameraBridge(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.register() }
        // 网页下载：把 WebView 的下载链接交给系统 DownloadManager
        ExtWebViewFilesBridge(
            this,
            flutterEngine,
            flutterEngine.dartExecutor.binaryMessenger,
        ).register()
        // WebView 进程级代理：服务器模式的评教页经校园隧道打开
        WebViewProxyBridge(this, flutterEngine.dartExecutor.binaryMessenger).register()
        // 网页里的应用 scheme（收银台拉起支付宝 / 微信）：WebView 不认，交给系统
        AppLaunchBridge(this, flutterEngine.dartExecutor.binaryMessenger).register()
        // 外部分享：收件后立刻安全复制到私有缓存，等 Dart 就绪再投递一次。
        shareBridge = ShareIntakeBridge.install(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
        // 语音输入：系统 SpeechRecognizer → 拓展输入框（录音不落盘）
        voiceBridge = VoiceInputBridge(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.register() }
        // 课表导出：.ics 经 FileProvider 交给系统日历 App 导入（不申请日历权限）
        calendarFileBridge = CalendarFileBridge(this, flutterEngine.dartExecutor.binaryMessenger)
            .also { it.register() }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .also { ch ->
                ch.setMethodCallHandler { call, result ->
                    when (call.method) {
                        // 只读查询，不需要任何权限
                        "recentProcessExits" -> recentProcessExits(result)
                        "isIgnoringBatteryOptimizations" -> {
                            val power = getSystemService(POWER_SERVICE) as PowerManager
                            result.success(power.isIgnoringBatteryOptimizations(packageName))
                        }
                        // 系统「电池优化」列表页：不申请 REQUEST_IGNORE_BATTERY_OPTIMIZATIONS 权限，
                        // 也就没有上架政策风险；用户在里面把 AntiSIT 选成「不优化 / 无限制」。
                        "openBatteryOptimizationSettings" ->
                            result.success(open(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        // 应用信息页：各家 ROM 的省电策略 / 自启动开关都在这里，兜底用
                        "openAppInfoSettings" -> result.success(
                            open(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri())
                        )
                        // 通知设置页（Android 8+ 有本应用专属页；没有就退到应用信息页）
                        "openNotificationSettings" -> {
                            val shown = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                open(Settings.ACTION_APP_NOTIFICATION_SETTINGS, null, packageName)
                            result.success(
                                shown || open(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, packageUri())
                            )
                        }
                        // 应用内更新的最后一步：把下载好并校验过的 APK 交给系统安装器。
                        // path 兼容 Map {"path": ...} 与裸字符串：call.argument 遇到非 Map
                        // 会抛 ClassCastException，通道里抛出去整条安装就废了。
                        "installApk" -> result.success(
                            installApk((call.arguments as? String) ?: call.argument<String>("path").orEmpty())
                        )
                        // 应用内更新：先确认下载包的包名 / 签名与当前安装版本一致，
                        // 再交给安装器（返回 true = 通过，字符串 = 拒绝原因）。
                        "verifyApkSignature" -> result.success(
                            verifyApkSignature(
                                (call.arguments as? Map<*, *>)?.get("path")?.toString()
                                    ?: call.argument<String>("path").orEmpty()
                            )
                        )
                        else -> result.notImplemented()
                    }
                }
            }
    }

    /** 仅在用户查看时查询本应用主进程。不读取堆栈或可能含用户数据的描述。 */
    private fun recentProcessExits(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success(null)
            return
        }
        val app = applicationContext
        Thread {
            try {
                val manager = app.getSystemService(ActivityManager::class.java)
                val records = manager.getHistoricalProcessExitReasons(app.packageName, 0, 12)
                    .filter { it.processName == app.packageName }
                    .take(6)
                    .map {
                        mapOf(
                            "time" to it.timestamp,
                            "reason" to it.reason,
                            "status" to it.status,
                            "importance" to it.importance,
                            "pss" to it.pss,
                        )
                    }
                result.success(records)
            } catch (_: Exception) {
                result.success(null)
            }
        }.start()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ShareIntakeBridge.offer(this, intent)
        // 安装状态 PendingIntent 把 MainActivity 直接拉起来时（进程可能刚重建），
        // 也要把状态处理掉；否则确认页永远出不来。
        handleInstallStatus(intent)
        // 长按图标快捷方式 / 桌面卡片点进来：记下入口动作，Flutter 起来后切页
        HomeWidget.routeOf(intent)?.let { HomeWidget.setLaunch(this, it) }
        if (Build.VERSION.SDK_INT >= 37) installAndroid17BackBridge()
    }

    override fun onPostResume() {
        super.onPostResume()
        // 配置变更 / 回前台后重新挂一次，保证同优先级下最后注册的是我们。
        if (Build.VERSION.SDK_INT >= 37) installAndroid17BackBridge()
    }

    /**
     * Android 17 / ColorOS 17：引擎注册的 OnBackAnimationCallback 在部分 ROM 上收不到
     * 侧滑手势（三键返回却正常）。这里由 Activity 自己注册并转发到 Flutter 的
     * flutter/backgesture 通道，复用 Dart 侧现有的跟手动画与 pop 逻辑。
     */
    override fun setFrameworkHandlesBack(frameworkHandlesBack: Boolean) {
        if (Build.VERSION.SDK_INT >= 37) return
        super.setFrameworkHandlesBack(frameworkHandlesBack)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        ShareIntakeBridge.offer(this, intent)
        handleInstallStatus(intent)
        HomeWidget.routeOf(intent)?.let { HomeWidget.setLaunch(this, it) }
    }

    /** 麦克风权限：回给语音桥，允许后它自己接着开识别。 */
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        voiceBridge?.onRequestPermissionsResult(requestCode, granted)
        extCameraBridge?.onRequestPermissionsResult(requestCode, granted)
        phoneMcpBridge?.onRequestPermissionsResult(requestCode, granted)
    }

    /** 拓展拍照（ACTION_IMAGE_CAPTURE）的结果：交给 ExtCameraBridge 回填 Dart。 */
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (extCameraBridge?.handleActivityResult(requestCode, resultCode, data) == true) return
        if (extFilesBridge?.handleActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= 37) uninstallAndroid17BackBridge()
        voiceBridge = null
        calendarFileBridge = null
        phoneMcpBridge?.release()
        phoneMcpBridge = null
        super.onDestroy()
    }

    @RequiresApi(34)
    private fun installAndroid17BackBridge() {
        if (Build.VERSION.SDK_INT < 37) return
        val engine = flutterEngineRef ?: return
        val callback = android17BackCallback ?: run {
            val created = object : OnBackAnimationCallback {
                override fun onBackStarted(backEvent: BackEvent) {
                    sendBackGesture(engine, "startBackGesture", backEvent)
                }

                override fun onBackProgressed(backEvent: BackEvent) {
                    sendBackGesture(engine, "updateBackGestureProgress", backEvent)
                }

                override fun onBackCancelled() {
                    sendBackGesture(engine, "cancelBackGesture", null)
                }

                override fun onBackInvoked() {
                    sendBackGesture(engine, "commitBackGesture", null)
                }
            }
            android17BackCallback = created
            created
        }
        // 同优先级下最后注册的回调生效；先注销自己再注册，避免被引擎的注册压住。
        try {
            onBackInvokedDispatcher.unregisterOnBackInvokedCallback(callback)
        } catch (_: Exception) {
        }
        try {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                callback,
            )
        } catch (e: Exception) {
            Log.w("AntiSIT", "register Android 17 back bridge failed", e)
        }
    }

    @RequiresApi(34)
    private fun uninstallAndroid17BackBridge() {
        if (Build.VERSION.SDK_INT < 37) return
        val callback = android17BackCallback ?: return
        try {
            onBackInvokedDispatcher.unregisterOnBackInvokedCallback(callback)
        } catch (_: Exception) {
        }
        android17BackCallback = null
    }

    /** 把系统 BackEvent 转成与引擎一致的 flutter/backgesture 消息。 */
    @RequiresApi(34)
    private fun sendBackGesture(engine: FlutterEngine, method: String, event: BackEvent?) {
        val arguments: Any? = if (event == null) {
            null
        } else {
            val touchX = event.touchX
            val touchY = event.touchY
            val offset = if (touchX.isNaN() || touchY.isNaN()) {
                null
            } else {
                listOf(touchX.toDouble(), touchY.toDouble())
            }
            mapOf(
                "touchOffset" to offset,
                "progress" to event.progress.coerceIn(0f, 1f).toDouble(),
                // EDGE_NONE（2）也按左边缘处理，避免 Dart 侧 SwipeEdge 越界。
                "swipeEdge" to if (event.swipeEdge == BackEvent.EDGE_RIGHT) 1 else 0,
            )
        }
        try {
            val message = StandardMethodCodec.INSTANCE.encodeMethodCall(
                MethodCall(method, arguments)
            )
            engine.dartExecutor.binaryMessenger.send("flutter/backgesture", message, null)
        } catch (e: Exception) {
            Log.w("AntiSIT", "send back gesture failed: $method", e)
        }
    }

    private fun packageUri(): Uri = Uri.fromParts("package", packageName, null)

    /**
     * 处理 PackageInstaller 送回来的安装状态。
     *
     * **关键**：普通 App 提交安装会话后，系统不会自己弹安装确认页——它会回一个
     * [PackageInstaller.STATUS_PENDING_USER_ACTION]，要求状态接收方自己启动
     * [Intent.EXTRA_INTENT] 里的确认 Activity。以前这里只 commit 不接状态，
     * 所以安装界面永远不出现（ColorOS 上表现为「点安装没反应」）。
     *
     * 安装结果统一回传 Dart（installResult）：pending / success / failed。
     */
    private fun handleInstallStatus(intent: Intent?) {
        if (intent?.action != ACTION_INSTALL_STATUS) return
        if (!intent.hasExtra(PackageInstaller.EXTRA_STATUS)) return

        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        val confirm = if (status == PackageInstaller.STATUS_PENDING_USER_ACTION)
            confirmIntent(intent) else null

        // 消费掉状态：Activity 重建 / 旋转时不要把同一次安装结果再报一遍
        intent.removeExtra(PackageInstaller.EXTRA_STATUS)
        intent.removeExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        intent.removeExtra(Intent.EXTRA_INTENT)

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val shown = confirm != null && runCatching { startActivity(confirm) }.isSuccess
                // 极少数 ROM 的安装器没有确认 Activity / 确认页被后台启动限制挡住：
                // 退回 FileProvider 的安装意图，至少别让用户卡在原地。
                val fallback = !shown &&
                    (lastApkPath?.let { startFirstInstallerIntent(it) } ?: false)
                if (shown || fallback) {
                    emitInstallResult("pending", status, null)
                } else {
                    emitInstallResult(
                        "failed",
                        status,
                        if (confirm == null) "系统没有提供安装确认界面" else "无法打开安装确认界面"
                    )
                }
            }
            PackageInstaller.STATUS_SUCCESS -> emitInstallResult("success", status, null)
            else -> emitInstallResult("failed", status, message)
        }
    }

    /** API 33+ 必须用带 Class 的 getParcelableExtra，低版本走旧接口。 */
    private fun confirmIntent(intent: Intent): Intent? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }

    private fun emitInstallResult(status: String, code: Int, message: String?) {
        runCatching {
            channel?.invokeMethod(
                "installResult",
                mapOf("status" to status, "code" to code, "message" to message)
            )
        }
    }

    /** 确认页拉不起来时的兜底：用 FileProvider 把 APK 交给系统安装器。 */
    private fun startFirstInstallerIntent(path: String): Boolean {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return false
        val uri = runCatching {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        }.getOrNull() ?: return false
        for (intent in installerIntents(uri)) {
            if (runCatching { startActivity(intent) }.isSuccess) return true
        }
        return false
    }

    private fun installerIntents(uri: Uri): List<Intent> = listOf(
        Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
            setData(uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        },
        Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        },
    )

    /** 把下载好的 APK 交给系统安装。按兼容性依次尝试：
     *  ① PackageInstaller 会话（API 21+，系统安装服务直装，不走 intent 解析，
     *     各 ROM 拦截差异最小）；② ACTION_INSTALL_PACKAGE；③ ACTION_VIEW。
     *  返回 true = 已拉起；"settings" = Android 8+ 还没授予「安装未知应用」，已跳到
     *  授权页（授权回来 Dart 侧再点一次「安装」）；"missing" / "error: 原因" =
     *  文件不在 / 拉起失败（带上真实原因，便于定位各 ROM 的差异）。 */
    private fun installApk(path: String): Any {
        lastApkPath = path
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return "missing"
        // 个别 ROM 查询授权状态本身也会抛：别让它吞掉后面的安装尝试
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                !packageManager.canRequestPackageInstalls()
            ) {
                open(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, packageUri())
                return "settings"
            }
        } catch (_: Exception) {
        }
        var last: Exception? = null

        // ① PackageInstaller 会话：APK 流式写进系统安装会话，commit 后由系统
        //    弹安装确认。不经过 intent 解析，ColorOS / MIUI 上的拦截差异最小。
        try {
            val installer = packageManager.packageInstaller
            val session = installer.openSession(installer.createSession(
                PackageInstaller.SessionParams(
                    PackageInstaller.SessionParams.MODE_FULL_INSTALL)))
            try {
                session.openWrite("AntiSIT", 0, file.length()).use { out ->
                    file.inputStream().use { it.copyTo(out) }
                    session.fsync(out)
                }
                // Android 12+ 的 commit 必须带可变的 PendingIntent（系统往里写安装结果）；
                // 状态回来后在 handleInstallStatus 里拉起 EXTRA_INTENT 的确认页。
                val intent = Intent(this, MainActivity::class.java).setAction(ACTION_INSTALL_STATUS)
                val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                else PendingIntent.FLAG_UPDATE_CURRENT
                session.commit(PendingIntent.getActivity(this, 0, intent, flags).intentSender)
                return true
            } finally {
                session.close()
            }
        } catch (e: Exception) {
            last = e
        }

        // ② / ③ intent 兜底：经 FileProvider 只读共享给系统安装器。
        val uri = try {
            FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        } catch (e: Exception) {
            return "error: FileProvider(${e.message})"
        }
        for (intent in installerIntents(uri)) {
            try {
                startActivity(intent)
                return true
            } catch (e: Exception) {
                last = e
            }
        }
        return "error: ${last?.message ?: "未知原因"}"
    }

    /**
     * 校验下载的 APK 是否可以作为当前安装版本的更新：
     * 包名必须一致，签名证书集合必须与当前 App 相同（等价于 Android 安装器的覆盖安装条件）。
     * 返回 true = 通过；字符串 = 给用户看的拒绝原因。
     */
    @Suppress("DEPRECATION")
    private fun verifyApkSignature(path: String): Any {
        val file = File(path)
        if (!file.exists() || file.length() == 0L) return "安装包不存在或为空"
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        return try {
            val archive = packageManager.getPackageArchiveInfo(path, flags)
                ?: return "无法读取安装包信息"
            if (archive.packageName != packageName) {
                return "安装包的包名与当前应用不一致（${archive.packageName}）"
            }
            val installed = packageManager.getPackageInfo(packageName, flags)
            val archiveSignatures = signaturesOf(archive)
            val installedSignatures = signaturesOf(installed)
            if (archiveSignatures.isEmpty()) {
                "安装包没有签名信息"
            } else if (archiveSignatures != installedSignatures) {
                "安装包签名与当前版本不一致（可能不是官方更新）"
            } else {
                true
            }
        } catch (e: Exception) {
            "签名校验失败：${e.message ?: e.javaClass.simpleName}"
        }
    }

    @Suppress("DEPRECATION")
    private fun signaturesOf(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners
        } else {
            info.signatures
        } ?: return emptySet()
        return signatures.mapTo(mutableSetOf()) { signature ->
            MessageDigest.getInstance("SHA-256")
                .digest(signature.toByteArray())
                .joinToString("") { "%02x".format(it) }
        }
    }

    /** 跳设置页；部分 ROM 没有对应页面，返回 false 让 Dart 侧走兜底。 */
    private fun open(action: String, data: Uri? = null, appPackage: String? = null): Boolean =
        try {
            startActivity(
                Intent(action).apply {
                    data?.let { this.data = it }
                    appPackage?.let { putExtra(Settings.EXTRA_APP_PACKAGE, it) }
                }
            )
            true
        } catch (_: Exception) {
            false
        }

    private companion object {
        /** 安装状态 PendingIntent 的动作：用来区分普通启动 / 深链。 */
        const val ACTION_INSTALL_STATUS = "top.anticraft.campus_service.INSTALL_STATUS"
    }
}
