package top.anticraft.campus_service

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * 网页里的应用 scheme 交给系统处理（支付宝 / 微信 / 云闪付 / tel / mailto …）。
 *
 * WebView 不认识非 http(s) 方案，只会报 ERR_UNKNOWN_URL_SCHEME。按支付宝给 WebView 宿主
 * 的官方写法处理：`alipays://` 走 ACTION_VIEW + CATEGORY_BROWSABLE（知道包名就指定），
 * `intent://` 走 `Intent.parseUri(url, URI_INTENT_SCHEME)`，失败时再退 `S.browser_fallback_url`。
 * 本机文件 / 内联脚本这类方案一律拒绝，不让网页借这条通道启动任意组件。
 */
class AppLaunchBridge(
    private val appContext: Context,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, CHANNEL)

    fun register() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "open" -> {
                    val url = call.argument<String>("url")?.trim().orEmpty()
                    result.success(open(url))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun open(url: String): Boolean {
        if (url.isEmpty()) return false
        val uri = Uri.parse(url)
        val scheme = uri.scheme?.lowercase().orEmpty()
        if (scheme.isEmpty() || scheme in BLOCKED) return false
        return if (scheme == "intent") openIntent(url) else openScheme(uri, scheme)
    }

    private fun openScheme(uri: Uri, scheme: String): Boolean {
        val primary = viewIntent(uri)
        packageFor(scheme)?.let { primary.setPackage(it) }
        if (start(primary)) return true
        // 指定包名可能失配（应用商店版 / 海外版包名不同）：去掉包名再试一次。
        return start(viewIntent(uri))
    }

    private fun openIntent(url: String): Boolean {
        val intent = try {
            Intent.parseUri(url, Intent.URI_INTENT_SCHEME)
        } catch (_: Exception) {
            return false
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (intent.`package` == null) {
            packageFor(intent.data?.scheme?.lowercase().orEmpty())?.let {
                intent.setPackage(it)
            }
        }
        if (start(intent)) return true
        // 收银台在 intent 里带了兜底链接（没装支付宝时回落到 H5 / 应用商店）。
        val fallback = intent.getStringExtra("browser_fallback_url")
        if (!fallback.isNullOrEmpty()) {
            return start(viewIntent(Uri.parse(fallback)))
        }
        return false
    }

    private fun viewIntent(uri: Uri): Intent =
        Intent(Intent.ACTION_VIEW, uri).apply {
            addCategory(Intent.CATEGORY_BROWSABLE)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }

    private fun start(intent: Intent): Boolean =
        try {
            appContext.startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }

    private fun packageFor(scheme: String): String? =
        when (scheme.lowercase()) {
            "alipays", "alipay", "alipayqr" -> ALIPAY_PACKAGE
            "weixin", "wechat" -> WECHAT_PACKAGE
            else -> null
        }

    private companion object {
        const val CHANNEL = "antisit/app_launch"
        const val ALIPAY_PACKAGE = "com.eg.android.AlipayGphone"
        const val WECHAT_PACKAGE = "com.tencent.mm"
        val BLOCKED = setOf(
            "file", "content", "javascript", "data", "blob", "about",
            "chrome", "ws", "wss", "ftp", "ftps",
        )
    }
}
