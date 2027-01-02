package top.anticraft.campus_service

import android.content.Context
import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors

/**
 * 其他应用分享给「AntiSIT」的单附件入口。只负责安全收件，不解析课表、不碰业务数据。
 *
 * 系统给的是临时 content:// 授权；这里立刻复制到私有缓存，再把文件信息交给 Dart。
 * 原生在 Dart 说 ready 前缓存结果，冷启动不丢；每个 intent 只投递一次。分享文字不传。
 */
class ShareIntakeBridge private constructor(
    context: Context,
    messenger: BinaryMessenger,
) {
    private val appContext = context.applicationContext
    private val channel = MethodChannel(messenger, CHANNEL)
    private var dartReady = false
    private val queued = ArrayDeque<Map<String, Any>>()
    private val main = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "markReady" -> {
                    dartReady = true
                    drain()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun emit(payload: Map<String, Any>) {
        main.post { if (dartReady) channel.invokeMethod("onShare", payload) else queued.addLast(payload) }
    }

    private fun drain() {
        while (queued.isNotEmpty()) channel.invokeMethod("onShare", queued.removeFirst())
    }

    private fun accept(intent: Intent) {
        pool.execute {
            val payload = try {
                readShare(intent)
            } catch (_: SecurityException) {
                failure("unreadable")
            } catch (_: Exception) {
                failure("unreadable")
            }
            emit(payload)
        }
    }

    private fun readShare(intent: Intent): Map<String, Any> {
        if (intent.action == Intent.ACTION_SEND_MULTIPLE) return failure("multiple")
        if (intent.action != Intent.ACTION_SEND) return failure("unsupported")
        if ((intent.clipData?.itemCount ?: 0) > 1) return failure("multiple")
        val rawType = intent.type?.lowercase(Locale.ROOT).orEmpty()

        @Suppress("DEPRECATION")
        val fromExtra = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
        val uri = fromExtra
            ?: intent.clipData?.takeIf { it.itemCount == 1 }?.getItemAt(0)?.uri
        if (uri == null || uri.scheme?.lowercase(Locale.ROOT) != "content") {
            return failure(if (uri == null) "empty" else "unsupported")
        }

        if (uri.authority == "${appContext.packageName}.fileprovider") return failure("unsupported")
        val type = if (rawType.isEmpty() || rawType == "application/octet-stream" || '*' in rawType) {
            runCatching { appContext.contentResolver.getType(uri) }.getOrNull()
                ?.lowercase(Locale.ROOT)?.takeIf { it.isNotBlank() } ?: rawType
        } else rawType
        val isImageType = type.startsWith("image/")
        val isXlsxType = type == XLSX_MIME
        val displayName = queryText(uri, OpenableColumns.DISPLAY_NAME)
            ?.let(::safeName)
            ?.takeIf { it.isNotEmpty() }
            ?: if (isImageType) "分享的图片" else if (isXlsxType) "分享的课表.xlsx" else "分享的文件"
        val xlsxByName = displayName.lowercase(Locale.ROOT).endsWith(".xlsx")
        val isXlsx = isXlsxType || xlsxByName

        val maxBytes = if (isXlsx) XLSX_MAX_BYTES else FILE_MAX_BYTES
        val declared = querySize(uri)
        if (declared > maxBytes) return failure("too_large")

        val dir = File(appContext.cacheDir, "shared_intake/${UUID.randomUUID()}")
        if (!dir.mkdirs()) return failure("unreadable")
        val ext = if (isXlsx) ".xlsx" else ".bin"
        val target = File(dir, "incoming$ext")
        var kind = "file"
        var mime = if (isXlsx) XLSX_MIME else type.ifBlank { "application/octet-stream" }
        try {
            val input = appContext.contentResolver.openInputStream(uri)
                ?: throw IllegalStateException("stream")
            input.use { copyLimited(it, target, maxBytes) }
            val actual = sniff(target)
            if (isXlsx) {
                if (!actual.zip) throw UnsafeContent()
                kind = "xlsx"
            } else if (actual.imageMime != null) {
                kind = "image"
                mime = actual.imageMime
            }
            return mapOf(
                "kind" to kind,
                "path" to target.absolutePath,
                "name" to displayName,
                "mime" to mime,
            )
        } catch (_: FileTooLarge) {
            dir.deleteRecursively()
            return failure("too_large")
        } catch (_: UnsafeContent) {
            dir.deleteRecursively()
            return failure("unsupported")
        } catch (_: Exception) {
            dir.deleteRecursively()
            return failure("unreadable")
        }
    }

    private fun queryText(uri: Uri, column: String): String? =
        try {
            appContext.contentResolver.query(uri, arrayOf(column), null, null, null)?.use { c: Cursor ->
                if (c.moveToFirst()) c.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }

    private fun querySize(uri: Uri): Long =
        try {
            appContext.contentResolver.query(uri, arrayOf(OpenableColumns.SIZE), null, null, null)?.use { c: Cursor ->
                if (!c.moveToFirst() || c.isNull(0)) -1L else c.getLong(0)
            } ?: -1L
        } catch (_: Exception) {
            -1L
        }

    private fun safeName(raw: String): String = raw
        .substringAfterLast('/')
        .substringAfterLast('\\')
        .replace(Regex("[\\u0000-\\u001f\\u007f]"), "")
        .trim()
        .take(MAX_NAME_CHARS)

    private fun copyLimited(input: InputStream, target: File, limit: Long) {
        FileOutputStream(target).use { out ->
            val buf = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                total += n
                if (total > limit) throw FileTooLarge()
                if (n > 0) out.write(buf, 0, n)
            }
            if (total == 0L) throw IllegalStateException("empty")
        }
    }

    private data class Sniff(val zip: Boolean, val imageMime: String?)

    private fun sniff(file: File): Sniff {
        val b = ByteArray(12)
        val n = FileInputStream(file).use { it.read(b) }
        fun at(i: Int): Int = if (i < n) b[i].toInt() and 0xff else -1
        val zip = at(0) == 0x50 && at(1) == 0x4b
        val png = at(0) == 0x89 && at(1) == 0x50 && at(2) == 0x4e && at(3) == 0x47
        val jpg = at(0) == 0xff && at(1) == 0xd8 && at(2) == 0xff
        val webp = at(0) == 0x52 && at(1) == 0x49 && at(2) == 0x46 && at(3) == 0x46 &&
            at(8) == 0x57 && at(9) == 0x45 && at(10) == 0x42 && at(11) == 0x50
        return Sniff(zip, when {
            png -> "image/png"
            jpg -> "image/jpeg"
            webp -> "image/webp"
            else -> null
        })
    }

    private class FileTooLarge : Exception()
    private class UnsafeContent : Exception()

    private fun failure(code: String): Map<String, Any> = mapOf("error" to code)

    companion object {
        private const val CHANNEL = "antisit/share_intake"
        private const val XLSX_MIME =
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        private const val XLSX_MAX_BYTES = 10L * 1024 * 1024
        private const val FILE_MAX_BYTES = 20L * 1024 * 1024
        private const val MAX_NAME_CHARS = 120
        private val pool = Executors.newSingleThreadExecutor()
        private val waiting = ArrayDeque<Intent>()
        @Volatile private var active: ShareIntakeBridge? = null

        fun install(context: Context, messenger: BinaryMessenger): ShareIntakeBridge {
            pool.execute {
                File(context.applicationContext.cacheDir, "shared_intake")
                    .listFiles()?.forEach { it.deleteRecursively() }
            }
            val bridge = ShareIntakeBridge(context, messenger).also { active = it }
            while (waiting.isNotEmpty()) bridge.accept(waiting.removeFirst())
            return bridge
        }

        /** 消费 intent 中的分享动作，清掉动作避免 Activity 重建时重复投递。 */
        fun offer(context: Context, intent: Intent) {
            if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) return
            val copy = Intent(intent)
            intent.action = Intent.ACTION_MAIN
            intent.removeExtra(Intent.EXTRA_STREAM)
            intent.clipData = null
            val bridge = active
            if (bridge != null) bridge.accept(copy) else waiting.addLast(copy)
        }
    }
}
