package com.zoomnearby.perfex_mobile

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.view.View
import android.webkit.CookieManager
import android.webkit.JsResult
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class ZoomWebViewFactory(
    private val activity: Activity,
    private val messenger: BinaryMessenger,
    private val fileChooserLauncher: ((ValueCallback<Array<Uri>>) -> Unit),
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        @Suppress("UNCHECKED_CAST")
        val params = args as? Map<String, Any?> ?: emptyMap()
        return ZoomWebViewPlatform(activity, messenger, viewId, params, fileChooserLauncher)
    }
}

class ZoomWebViewPlatform(
    private val activity: Activity,
    messenger: BinaryMessenger,
    viewId: Int,
    params: Map<String, Any?>,
    private val fileChooserLauncher: ((ValueCallback<Array<Uri>>) -> Unit),
) : PlatformView, MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "zoomcrm/webview_$viewId")
    private val webView = WebView(activity)
    private var allowedHost: String = (params["allowedHost"] as? String ?: "").lowercase()
    private var authenticatedMode: Boolean = params["authenticated"] as? Boolean ?: true
    private var initialUrl: String = params["initialUrl"] as? String ?: ""

    init {
        channel.setMethodCallHandler(this)

        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
        settings.setSupportZoom(true)
        settings.builtInZoomControls = true
        settings.displayZoomControls = false
        settings.allowFileAccess = false
        settings.allowContentAccess = false
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW

        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, false)

        webView.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView?, newProgress: Int) {
                channel.invokeMethod("onProgress", mapOf("progress" to newProgress / 100.0))
            }

            override fun onReceivedTitle(view: WebView?, title: String?) {
                if (!title.isNullOrBlank()) {
                    channel.invokeMethod("onTitleChanged", mapOf("title" to title))
                }
            }

            override fun onJsAlert(
                view: WebView?,
                url: String?,
                message: String?,
                result: JsResult?,
            ): Boolean {
                AlertDialog.Builder(activity)
                    .setMessage(message ?: "")
                    .setPositiveButton(android.R.string.ok) { _, _ -> result?.confirm() }
                    .setOnCancelListener { result?.cancel() }
                    .show()
                return true
            }

            override fun onJsConfirm(
                view: WebView?,
                url: String?,
                message: String?,
                result: JsResult?,
            ): Boolean {
                AlertDialog.Builder(activity)
                    .setMessage(message ?: "")
                    .setPositiveButton(android.R.string.ok) { _, _ -> result?.confirm() }
                    .setNegativeButton(android.R.string.cancel) { _, _ -> result?.cancel() }
                    .setOnCancelListener { result?.cancel() }
                    .show()
                return true
            }

            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?,
            ): Boolean {
                if (filePathCallback == null) return false
                fileChooserLauncher(filePathCallback)
                return true
            }
        }

        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?,
            ): Boolean {
                val uri = request?.url ?: return true
                val scheme = (uri.scheme ?: "").lowercase()
                if (scheme == "file" || scheme == "intent" || scheme == "javascript" || scheme == "data") {
                    return true
                }
                if (scheme == "tel" || scheme == "mailto" || scheme == "sms" || scheme == "geo") {
                    channel.invokeMethod("onOsScheme", mapOf("url" to uri.toString()))
                    return true
                }
                if (scheme == "http" || scheme == "https") {
                    val host = (uri.host ?: "").lowercase()
                    if (allowedHost.isNotEmpty() && host != allowedHost) {
                        channel.invokeMethod("onBlockedNavigation", mapOf("url" to uri.toString()))
                        return true
                    }
                    if (scheme != "https") {
                        return true
                    }
                    return false
                }
                return true
            }

            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                channel.invokeMethod("onPageStarted", mapOf("url" to (url ?: "")))
            }

            override fun onPageFinished(view: WebView?, url: String?) {
                val current = url ?: ""
                channel.invokeMethod("onPageFinished", mapOf("url" to current))
                if (authenticatedMode && isLoginRedirect(current)) {
                    channel.invokeMethod("onSessionExpired", mapOf("url" to current))
                }
            }

            override fun onReceivedError(
                view: WebView?,
                request: WebResourceRequest?,
                error: WebResourceError?,
            ) {
                if (request?.isForMainFrame == true) {
                    channel.invokeMethod(
                        "onWebError",
                        mapOf(
                            "url" to request.url.toString(),
                            "code" to error?.errorCode,
                            "description" to (error?.description?.toString() ?: "Failed to load page"),
                        ),
                    )
                }
            }

            override fun onReceivedHttpError(
                view: WebView?,
                request: WebResourceRequest?,
                errorResponse: WebResourceResponse?,
            ) {
                if (request?.isForMainFrame == true) {
                    val status = errorResponse?.statusCode ?: 500
                    if (authenticatedMode && (status == 401 || status == 419)) {
                        channel.invokeMethod("onSessionExpired", mapOf("url" to request.url.toString()))
                    } else if (status >= 400) {
                        channel.invokeMethod(
                            "onWebError",
                            mapOf(
                                "url" to request.url.toString(),
                                "code" to status,
                                "description" to "HTTP $status",
                            ),
                        )
                    }
                }
            }
        }

        if (initialUrl.isNotEmpty()) {
            loadSafe(initialUrl, emptyMap())
        }
    }

    private fun isLoginRedirect(rawUrl: String): Boolean {
        val uri = runCatching { Uri.parse(rawUrl) }.getOrNull() ?: return false
        val path = (uri.path ?: "").lowercase()
        return path == "/admin/login" || path == "/login" || path.endsWith("/admin/login")
    }

    private fun loadSafe(url: String, headers: Map<String, String>) {
        val uri = runCatching { Uri.parse(url) }.getOrNull() ?: return
        if ((uri.scheme ?: "").lowercase() != "https") return
        if (headers.isEmpty()) {
            webView.loadUrl(url)
        } else {
            webView.loadUrl(url, headers)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadUrl" -> {
                val url = call.argument<String>("url") ?: ""
                @Suppress("UNCHECKED_CAST")
                val headers = call.argument<Map<String, String>>("headers") ?: emptyMap()
                loadSafe(url, headers)
                result.success(null)
            }
            "reload" -> {
                webView.reload()
                result.success(null)
            }
            "goBack" -> {
                if (webView.canGoBack()) {
                    webView.goBack()
                    result.success(true)
                } else {
                    result.success(false)
                }
            }
            "canGoBack" -> result.success(webView.canGoBack())
            "currentUrl" -> result.success(webView.url)
            "setAllowedHost" -> {
                allowedHost = (call.argument<String>("host") ?: "").lowercase()
                authenticatedMode = call.argument<Boolean>("authenticated") ?: authenticatedMode
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    override fun getView(): View = webView

    override fun dispose() {
        channel.setMethodCallHandler(null)
        webView.stopLoading()
        webView.destroy()
    }
}
