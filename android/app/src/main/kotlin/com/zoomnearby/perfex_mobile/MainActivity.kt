package com.zoomnearby.perfex_mobile

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private var documentResult: MethodChannel.Result? = null
    private var exportBytes: ByteArray? = null
    private var previewFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zoomcrm/documents").setMethodCallHandler { call, result ->
            if (documentResult != null) {
                result.error("busy", "A document picker is already open.", null)
                return@setMethodCallHandler
            }
            if (call.method == "preview") {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || bytes.size > MAX_BYTES) {
                    result.error("document", "The PDF is unavailable or exceeds 25 MB.", null)
                    return@setMethodCallHandler
                }
                val directory = File(cacheDir, "document-preview").apply { mkdirs() }
                directory.listFiles()?.forEach { it.delete() }
                try {
                    val file = File.createTempFile("invoice-", ".pdf", directory)
                    previewFile = file
                    file.writeBytes(bytes)
                    val uri = FileProvider.getUriForFile(this, "$packageName.documents", file)
                    val intent = Intent(Intent.ACTION_VIEW)
                        .setDataAndType(uri, "application/pdf")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    documentResult = result
                    startActivityForResult(intent, PREVIEW_REQUEST)
                } catch (_: Exception) {
                    previewFile?.delete()
                    previewFile = null
                    documentResult = null
                    result.error("preview", "Couldn’t open the PDF. Use Download PDF to save it.", null)
                }
                return@setMethodCallHandler
            }
            val intent = when (call.method) {
                "pick" -> Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
                "save" -> Intent(Intent.ACTION_CREATE_DOCUMENT)
                    .setType(call.argument<String>("mime") ?: "application/octet-stream")
                    .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            try {
                exportBytes = call.argument<ByteArray>("bytes")
                documentResult = result
                startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), DOCUMENT_REQUEST)
            } catch (_: Exception) {
                documentResult = null
                exportBytes = null
                result.error("picker", "Unable to open the document picker.", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PREVIEW_REQUEST) {
            previewFile?.delete()
            previewFile = null
            val callback = documentResult
            documentResult = null
            callback?.success(true)
            return
        }
        if (requestCode != DOCUMENT_REQUEST) return
        val result = documentResult ?: return
        val bytes = exportBytes
        documentResult = null
        exportBytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        Thread {
            try {
                val response = if (bytes != null) {
                    val stream = requireNotNull(contentResolver.openOutputStream(uri, "w"))
                    stream.use { it.write(bytes) }
                    true
                } else {
                    var name = "attachment"
                    contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                        if (it.moveToFirst()) name = it.getString(0) ?: name
                    }
                    val source = requireNotNull(contentResolver.openInputStream(uri))
                    val contents = source.use { stream ->
                        val buffer = java.io.ByteArrayOutputStream()
                        val chunk = ByteArray(16384)
                        while (true) {
                            val length = stream.read(chunk)
                            if (length < 0) break
                            require(buffer.size() + length <= MAX_BYTES)
                            buffer.write(chunk, 0, length)
                        }
                        buffer.toByteArray()
                    }
                    mapOf("name" to name, "bytes" to contents)
                }
                runOnUiThread { result.success(response) }
            } catch (_: Exception) {
                runOnUiThread { result.error("document", "Couldn’t open the file or it exceeds 25 MB.", null) }
            }
        }.start()
    }

    companion object {
        private const val DOCUMENT_REQUEST = 8107
        private const val PREVIEW_REQUEST = 8108
        private const val MAX_BYTES = 25_000_000
    }
}
