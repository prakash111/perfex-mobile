package com.zoomnearby.perfex_mobile

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.PageRange
import android.print.PrintAttributes
import android.print.PrintDocumentAdapter
import android.print.PrintDocumentInfo
import android.print.PrintManager
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.ValueCallback
import android.webkit.WebStorage
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator

class MainActivity : FlutterFragmentActivity() {
    private var documentResult: MethodChannel.Result? = null
    private var exportBytes: ByteArray? = null
    private var fileChooserCallback: ValueCallback<Array<Uri>>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        flutterEngine.platformViewsController.registry.registerViewFactory(
            "zoomcrm/webview",
            ZoomWebViewFactory(this, flutterEngine.dartExecutor.binaryMessenger) { callback ->
                fileChooserCallback?.onReceiveValue(null)
                fileChooserCallback = callback
                try {
                    val pickerIntent = Intent(Intent.ACTION_GET_CONTENT)
                        .addCategory(Intent.CATEGORY_OPENABLE)
                        .setType("*/*")
                    @Suppress("DEPRECATION")
                    startActivityForResult(pickerIntent, WEBVIEW_FILE_REQUEST)
                } catch (_: Exception) {
                    fileChooserCallback?.onReceiveValue(null)
                    fileChooserCallback = null
                }
            },
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zoomcrm/security")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "deviceInfo" -> {
                        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        var deviceId = prefs.getString("device_id", null)
                        if (deviceId.isNullOrBlank()) {
                            deviceId = UUID.randomUUID().toString()
                            prefs.edit().putString("device_id", deviceId).apply()
                        }
                        val model = listOfNotNull(Build.MANUFACTURER, Build.MODEL)
                            .joinToString(" ")
                            .trim()
                        result.success(
                            mapOf(
                                "device_id" to deviceId,
                                "device_name" to if (model.isEmpty()) "Android" else model,
                                "platform" to "android",
                            ),
                        )
                    }
                    "setPrivacyScreen" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
                        result.success(true)
                    }
                    "ensureBiometricKey" -> {
                        result.success(ensureKeyStoreBiometricKey())
                    }
                    "verifyBiometricKeyValid" -> {
                        result.success(isKeyStoreBiometricKeyValid())
                    }
                    "clearBiometricKey" -> {
                        clearKeyStoreBiometricKey()
                        result.success(true)
                    }
                    "openSecuritySettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                                Intent(Settings.ACTION_BIOMETRIC_ENROLL)
                            } else {
                                Intent(Settings.ACTION_SECURITY_SETTINGS)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                startActivity(Intent(Settings.ACTION_SETTINGS))
                                result.success(true)
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "clearWebViewCookies" -> {
                        runOnUiThread {
                            CookieManager.getInstance().removeAllCookies(null)
                            CookieManager.getInstance().flush()
                            WebStorage.getInstance().deleteAllData()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zoomcrm/documents")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "renderPdfInfo" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.size > MAX_BYTES) {
                            result.error("document", "The PDF is unavailable or exceeds 25 MB.", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            var tempFile: File? = null
                            var fd: ParcelFileDescriptor? = null
                            var renderer: PdfRenderer? = null
                            try {
                                tempFile = File.createTempFile("pdf-info-", ".pdf", cacheDir).apply {
                                    writeBytes(bytes)
                                }
                                fd = ParcelFileDescriptor.open(tempFile, ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = PdfRenderer(fd)
                                val count = renderer.pageCount
                                runOnUiThread { result.success(mapOf("pageCount" to count)) }
                            } catch (_: Exception) {
                                runOnUiThread { result.error("pdf", "Couldn't read the PDF.", null) }
                            } finally {
                                runCatching { renderer?.close() }
                                runCatching { fd?.close() }
                                tempFile?.delete()
                            }
                        }.start()
                        return@setMethodCallHandler
                    }
                    "renderPdfPage" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val targetWidth = (call.argument<Int>("width") ?: 1200).coerceIn(320, 2400)
                        if (bytes == null || bytes.size > MAX_BYTES) {
                            result.error("document", "The PDF is unavailable or exceeds 25 MB.", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            var tempFile: File? = null
                            var fd: ParcelFileDescriptor? = null
                            var renderer: PdfRenderer? = null
                            var page: PdfRenderer.Page? = null
                            try {
                                tempFile = File.createTempFile("pdf-page-", ".pdf", cacheDir).apply {
                                    writeBytes(bytes)
                                }
                                fd = ParcelFileDescriptor.open(tempFile, ParcelFileDescriptor.MODE_READ_ONLY)
                                renderer = PdfRenderer(fd)
                                if (pageIndex < 0 || pageIndex >= renderer.pageCount) {
                                    runOnUiThread { result.error("pdf", "Invalid PDF page.", null) }
                                    return@Thread
                                }
                                page = renderer.openPage(pageIndex)
                                val ratio = targetWidth.toFloat() / page.width.coerceAtLeast(1)
                                val width = targetWidth
                                val height = (page.height * ratio).toInt().coerceAtLeast(1)
                                val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
                                Canvas(bitmap).drawColor(Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val stream = ByteArrayOutputStream()
                                bitmap.compress(Bitmap.CompressFormat.PNG, 92, stream)
                                bitmap.recycle()
                                val pngBytes = stream.toByteArray()
                                runOnUiThread { result.success(pngBytes) }
                            } catch (_: Exception) {
                                runOnUiThread { result.error("pdf", "Couldn't render the PDF page.", null) }
                            } finally {
                                runCatching { page?.close() }
                                runCatching { renderer?.close() }
                                runCatching { fd?.close() }
                                tempFile?.delete()
                            }
                        }.start()
                        return@setMethodCallHandler
                    }
                    "printPdf" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = call.argument<String>("name") ?: "document.pdf"
                        if (bytes == null || bytes.size > MAX_BYTES) {
                            result.error("document", "The file is unavailable or exceeds 25 MB.", null)
                            return@setMethodCallHandler
                        }
                        val manager = getSystemService(Context.PRINT_SERVICE) as? PrintManager
                        if (manager == null) {
                            result.error("print", "Print service is unavailable.", null)
                            return@setMethodCallHandler
                        }
                        val adapter = object : PrintDocumentAdapter() {
                            override fun onLayout(
                                oldAttributes: PrintAttributes?,
                                newAttributes: PrintAttributes,
                                cancellationSignal: CancellationSignal?,
                                callback: LayoutResultCallback,
                                extras: Bundle?,
                            ) {
                                if (cancellationSignal?.isCanceled == true) {
                                    callback.onLayoutCancelled()
                                    return
                                }
                                val info = PrintDocumentInfo.Builder(name)
                                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT)
                                    .build()
                                callback.onLayoutFinished(info, true)
                            }

                            override fun onWrite(
                                pages: Array<out PageRange>?,
                                destination: ParcelFileDescriptor,
                                cancellationSignal: CancellationSignal?,
                                callback: WriteResultCallback,
                            ) {
                                try {
                                    FileOutputStream(destination.fileDescriptor).use { out ->
                                        out.write(bytes)
                                    }
                                    callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                                } catch (e: Exception) {
                                    callback.onWriteFailed(e.message)
                                }
                            }
                        }
                        manager.print(name, adapter, null)
                        result.success(true)
                        return@setMethodCallHandler
                    }
                    "share" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val name = (call.argument<String>("name") ?: "document").replace(Regex("[^A-Za-z0-9._-]"), "_")
                        val mime = call.argument<String>("mime") ?: "application/octet-stream"
                        if (bytes == null || bytes.size > MAX_BYTES) {
                            result.error("document", "The file is unavailable or exceeds 25 MB.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val dir = File(cacheDir, "document-preview").apply { mkdirs() }
                            dir.listFiles()?.forEach { it.delete() }
                            val file = File(dir, name)
                            file.writeBytes(bytes)
                            val uri = FileProvider.getUriForFile(this, "$packageName.documents", file)
                            val sendIntent = Intent(Intent.ACTION_SEND)
                                .setType(mime)
                                .putExtra(Intent.EXTRA_STREAM, uri)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(Intent.createChooser(sendIntent, name))
                            result.success(true)
                        } catch (_: Exception) {
                            result.error("share", "Couldn't open share sheet.", null)
                        }
                        return@setMethodCallHandler
                    }
                }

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
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), DOCUMENT_REQUEST)
                } catch (_: Exception) {
                    documentResult = null
                    exportBytes = null
                    result.error("picker", "Unable to open the document picker.", null)
                }
            }
    }

    private fun ensureKeyStoreBiometricKey(): Boolean {
        return try {
            val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            if (keyStore.containsAlias(BIOMETRIC_KEY_ALIAS)) {
                keyStore.deleteEntry(BIOMETRIC_KEY_ALIAS)
            }
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            val builder = KeyGenParameterSpec.Builder(
                BIOMETRIC_KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setUserAuthenticationRequired(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                builder.setInvalidatedByBiometricEnrollment(true)
            }
            generator.init(builder.build())
            generator.generateKey()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun isKeyStoreBiometricKeyValid(): Boolean {
        return try {
            val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            val key = keyStore.getKey(BIOMETRIC_KEY_ALIAS, null) ?: return true
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
            true
        } catch (_: KeyPermanentlyInvalidatedException) {
            false
        } catch (_: Exception) {
            true
        }
    }

    private fun clearKeyStoreBiometricKey() {
        runCatching {
            val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
            if (keyStore.containsAlias(BIOMETRIC_KEY_ALIAS)) {
                keyStore.deleteEntry(BIOMETRIC_KEY_ALIAS)
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == WEBVIEW_FILE_REQUEST) {
            val callback = fileChooserCallback
            fileChooserCallback = null
            if (callback != null) {
                val uris = if (resultCode == Activity.RESULT_OK && data?.data != null) {
                    arrayOf(data.data!!)
                } else {
                    emptyArray()
                }
                callback.onReceiveValue(uris)
            }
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
                        val buffer = ByteArrayOutputStream()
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
        private const val WEBVIEW_FILE_REQUEST = 8109
        private const val MAX_BYTES = 25_000_000
        private const val PREFS_NAME = "zoomcrm_security_prefs"
        private const val BIOMETRIC_KEY_ALIAS = "zoomcrm_biometric_binding_v1"
    }
}
