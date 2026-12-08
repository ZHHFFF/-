package app.shiyin.podcast

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : AudioServiceActivity() {
    private companion object {
        const val CHANNEL = "app.shiyin.podcast/transcript_picker"
        const val PICK_TRANSCRIPT = 6142
        const val MAX_BYTES = 3 * 1024 * 1024
    }

    private val reader = Executors.newSingleThreadExecutor()
    private var bridge: MethodChannel? = null
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "pickTranscript") {
                    openTranscript(result)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bridge?.setMethodCallHandler(null)
        bridge = null
        pending?.success(null)
        pending = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun openTranscript(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "已有字幕文件正在选择或读取。", null)
            return
        }
        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            // Providers sometimes report SRT or VTT as a generic binary file.
            type = "*/*"
        }
        pending = result
        try {
            startActivityForResult(picker, PICK_TRANSCRIPT)
        } catch (_: Exception) {
            pending = null
            result.error("picker_unavailable", "无法打开系统文件选择器。", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK_TRANSCRIPT) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val callback = pending ?: return
        if (resultCode != Activity.RESULT_OK) {
            pending = null
            callback.success(null)
            return
        }
        val uri = data?.data
        if (uri?.scheme != "content") {
            pending = null
            callback.error("invalid_file", "系统未返回可读取的字幕文件。", null)
            return
        }
        reader.execute {
            val selection = runCatching { readTranscript(uri) }
            runOnUiThread {
                if (pending !== callback) return@runOnUiThread
                pending = null
                selection.fold(callback::success) { error ->
                    val message = (error as? SelectionError)?.message ?: "无法读取所选字幕文件。"
                    callback.error("unreadable_file", message, null)
                }
            }
        }
    }

    private fun readTranscript(uri: Uri): Map<String, Any> {
        var name: String? = null
        contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameIndex = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (nameIndex >= 0) name = cursor.getString(nameIndex)
                val sizeIndex = cursor.getColumnIndex(OpenableColumns.SIZE)
                if (sizeIndex >= 0 && !cursor.isNull(sizeIndex) && cursor.getLong(sizeIndex) > MAX_BYTES) {
                    throw SelectionError("字幕文件超过 3 MB。")
                }
            }
        }
        val fileName = name ?: throw SelectionError("请选择 .srt 或 .vtt 字幕文件。")
        if (!fileName.endsWith(".srt", ignoreCase = true) && !fileName.endsWith(".vtt", ignoreCase = true)) {
            throw SelectionError("请选择 .srt 或 .vtt 字幕文件。")
        }
        val output = ByteArrayOutputStream()
        val buffer = ByteArray(8192)
        val input = contentResolver.openInputStream(uri) ?: throw IOException()
        input.use {
            while (true) {
                val count = it.read(buffer, 0, minOf(buffer.size, MAX_BYTES + 1 - output.size()))
                if (count < 0) break
                if (count == 0) throw IOException("Empty chunk from document provider.")
                if (output.size() + count > MAX_BYTES) {
                    throw SelectionError("字幕文件超过 3 MB。")
                }
                output.write(buffer, 0, count)
            }
        }
        return mapOf("name" to fileName, "bytes" to output.toByteArray())
    }

    override fun onDestroy() {
        reader.shutdownNow()
        super.onDestroy()
    }

    private class SelectionError(message: String) : IOException(message)
}
