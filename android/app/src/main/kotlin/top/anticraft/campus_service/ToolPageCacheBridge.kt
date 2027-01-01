package top.anticraft.campus_service

import android.content.Context
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/** 每页一个应用私有文件。旧 XML 里的 JSON 在原生端直接落盘，不经过 Flutter 通道。 */
internal class ToolPageCacheBridge(private val context: Context) {
    companion object {
        // 与 ToolPageCache.androidPrefix 保持一致。
        private const val PREFIX = "flutter.tool_page_cache_v1_"
        private val lock = Any()
    }

    private val directory get() = File(context.noBackupFilesDir, "tool_page_cache_v1")
    private val legacy get() = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    fun register(messenger: BinaryMessenger) {
        MethodChannel(
            messenger, "antisit/tool_page_cache", StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                // Activity 重建时旧队列可能尚未结束，换账号清空和迁移也要互斥。
                synchronized(lock) {
                    when (call.method) {
                        "migrate" -> migrate()
                        "read" -> {
                            val key = call.arguments as String
                            val file = fileFor(key)
                            val value = if (file.exists()) {
                                file.bufferedReader().use { it.readText() }
                            } else {
                                legacy.getString(PREFIX + key, null)
                            }
                            result.success(value)
                            return@setMethodCallHandler
                        }
                        "write" -> {
                            val args = call.arguments as List<*>
                            write(fileFor(args[0] as String), args[1] as String)
                        }
                        "clear" -> {
                            val prefs = legacy
                            val editor = prefs.edit()
                            prefs.all.keys.filter { it.startsWith(PREFIX) }.forEach { editor.remove(it) }
                            editor.commit()
                            directory.deleteRecursively()
                        }
                        else -> {
                            result.notImplemented()
                            return@setMethodCallHandler
                        }
                    }
                }
                result.success(null)
            } catch (e: Exception) {
                result.error("tool_cache", e.javaClass.simpleName, null)
            }
        }
    }

    private fun migrate() {
        val prefs = legacy
        val editor = prefs.edit()
        var migrated = 0
        for ((key, value) in prefs.all) {
            if (!key.startsWith(PREFIX) || value !is String) continue
            val file = fileFor(key.removePrefix(PREFIX))
            // 先前迁移被中断或页面已经写入新值时，以文件为准。
            try {
                if (!file.exists()) write(file, value)
                editor.remove(key)
                migrated++
            } catch (_: IOException) {
                Log.w("ToolPageCache", "Deferred cache migration")
            }
        }
        if (migrated > 0 && !editor.commit()) {
            Log.w("ToolPageCache", "Could not persist legacy cache cleanup")
        }
    }

    private fun fileFor(key: String): File {
        // 查询参数不直接用于路径，避免泄露学号或出现斜杠、超长文件名。
        val digest = MessageDigest.getInstance("SHA-256").digest(key.toByteArray())
        return File(directory, digest.joinToString("") { "%02x".format(it) })
    }

    private fun write(file: File, value: String) {
        // 同目录原子替换。只有确定改名成功，迁移逻辑才可以删除旧值。
        val dir = directory
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException()
        val temp = File(dir, ".pending")
        try {
            temp.outputStream().use { stream ->
                val writer = stream.bufferedWriter()
                writer.write(value)
                writer.flush()
                stream.fd.sync()
            }
            if (!temp.renameTo(file)) throw IOException()
        } finally {
            temp.delete()
        }
    }
}
