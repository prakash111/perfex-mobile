package com.zoomnearby.perfex_mobile

import android.app.Activity
import android.content.Intent
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var documentResult: MethodChannel.Result? = null
    private var exportBytes: ByteArray? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zoomcrm/documents").setMethodCallHandler { call, result ->
            if (documentResult != null) {
                result.error("busy", "A document picker is already open.", null)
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
        private const val MAX_BYTES = 25_000_000
    }
}
