package com.slotsun.slive

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.view.View
import android.webkit.ConsoleMessage
import android.webkit.CookieManager
import android.webkit.WebChromeClient
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.json.JSONArray

internal class LoginViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        LoginWebView(context, viewId, messenger, args as Map<*, *>)
}

/** Only this screen uses the sign-in profile. It never touches the search WebView's data. */
internal class LoginWebView(
    private val context: Context,
    id: Int,
    messenger: BinaryMessenger,
    private val options: Map<*, *>,
) : PlatformView {
    private val container = FrameLayout(context)
    private val channel = MethodChannel(messenger, "slive/login/$id")
    private val start = options["start"] as String
    private val hosts = (options["hosts"] as List<*>).filterIsInstance<String>().toSet()
    private val origins = (options["origins"] as List<*>).filterIsInstance<String>()
    private val fields = (options["fields"] as List<*>).filterIsInstance<String>().toSet()
    private val profile = "slive-login-$id"
    private var browser: WebView? = null
    private var store: CookieManager? = null
    private var disposed = false
    private var failed = false
    private var paused = false
    private var focusGeneration = 0
    private var normalScale: Float? = null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "open" -> open()
                    "reload" -> {
                        if (browser == null) open() else browser?.loadUrl(start)
                    }
                    "pause" -> {
                        paused = true
                        focusGeneration++
                        browser?.onPause()
                    }
                    "resume" -> { paused = false; browser?.onResume() }
                    "zoomIn", "zoomOut" -> {
                        focusGeneration++
                        browser?.zoomBy(if (call.method == "zoomIn") 1.4f else 1f / 1.4f)
                    }
                    "focusQr" -> focusQr(++focusGeneration)
                    "resetZoom" -> resetZoom()
                    "authorization" -> return@setMethodCallHandler result.success(authorization())
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            } catch (_: Exception) {
                if (call.method == "open" || call.method == "reload") closeBrowser()
                result.error("webview", "登录组件暂时不可用", null)
            }
        }
    }

    override fun getView(): View = container

    private fun allowed(uri: Uri): Boolean = uri.scheme == "https" && uri.userInfo == null &&
        (uri.port == -1 || uri.port == 443) && uri.host?.lowercase() in hosts

    private fun post(event: String, value: String? = null) {
        if (!disposed) channel.invokeMethod(event, value)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun open() {
        if (disposed || browser != null) return
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            post("unsupported")
            return
        }
        check(allowed(Uri.parse(start)))
        val view = WebView(context)
        browser = view
        // Set the profile before reading settings or loading any web content.
        WebViewCompat.setProfile(view, profile)
        val isolated = WebViewCompat.getProfile(view)
        check(isolated.name == profile)
        val cookies = isolated.cookieManager
        store = cookies
        cookies.setAcceptThirdPartyCookies(view, false)
        isolated.webStorage.deleteAllData()
        view.isSaveEnabled = false
        view.isSaveFromParentEnabled = false
        view.webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(message: ConsoleMessage): Boolean = true
        }
        view.settings.apply {
            setGeolocationEnabled(false)
            allowContentAccess = false
            allowFileAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            cacheMode = WebSettings.LOAD_NO_CACHE
            domStorageEnabled = true
            javaScriptEnabled = true
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            useWideViewPort = true
            loadWithOverviewMode = true
            if (options["desktop"] == true) {
                userAgentString = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
            }
        }
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return request.url.scheme != "https"
                if (allowed(request.url)) return false
                post("blocked")
                return true
            }

            override fun onPageStarted(view: WebView, url: String, favicon: android.graphics.Bitmap?) {
                if (view !== browser) return
                focusGeneration++
                normalScale = null
                val target = Uri.parse(url)
                failed = !allowed(target)
                if (failed) {
                    view.stopLoading()
                    post("blocked")
                } else {
                    post("loading", target.host)
                }
            }

            override fun onPageFinished(view: WebView, url: String) {
                if (view === browser && !failed && allowed(Uri.parse(url))) post("loaded")
            }

            private fun onFailure(request: WebResourceRequest) {
                if (!request.isForMainFrame) return
                failed = true
                post("failed")
            }

            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) =
                onFailure(request)

            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, error: WebResourceResponse) =
                onFailure(request)

            override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                if (view === browser) {
                    closeBrowser()
                    post("failed")
                }
                return true
            }
        }
        // Stop automatic centering as soon as the user starts interacting.
        view.setOnTouchListener { _, _ ->
            focusGeneration++
            false
        }
        container.addView(view, FrameLayout.LayoutParams(-1, -1))
        cookies.removeAllCookies {
            if (!disposed && browser === view) view.loadUrl(start)
        }
    }

    // Keep the actual QR and all verification steps in the official page. Only
    // measure layout rectangles, never read the image, text or form values.
    @Suppress("DEPRECATION")
    private fun focusQr(generation: Int, retries: Int = 8) {
        val view = browser ?: return
        fun active() = view === browser && !disposed && !failed && !paused && generation == focusGeneration &&
            view.url?.let { Uri.parse(it).host } == "creator.douyin.com"
        if (!active()) return
        val geometry = """
            (() => {
                const items = document.querySelectorAll('canvas, [class*="qr" i] img, img[class*="qr" i], [class*="qr" i] svg');
                for (const item of items) {
                    const r = item.getBoundingClientRect();
                    if (r.width >= 90 && r.width <= 360 && Math.abs(r.height - r.width) < 8 && r.bottom > 0 && r.right > 0) {
                        return [r.left + scrollX + r.width/2, r.top + scrollY + r.height/2, r.width];
                    }
                }
                return null;
            })()
        """.trimIndent()
        view.evaluateJavascript(geometry) { raw ->
            if (!active()) return@evaluateJavascript
            val rect = runCatching { JSONArray(raw) }.getOrNull()
            if (rect == null || view.width <= 0 || view.height <= 0) {
                if (retries > 0) view.postDelayed({ focusQr(generation, retries - 1) }, 450)
                return@evaluateJavascript
            }
            val size = rect.optDouble(2).toFloat()
            if (size !in 90f..360f || view.scale <= 0f) return@evaluateJavascript
            if (normalScale == null) normalScale = view.scale
            val target = minOf(view.width, view.height) * 0.68f / size
            view.zoomBy((target / view.scale).coerceIn(0.1f, 8f))
            view.postDelayed({
                if (active()) {
                    val x = (rect.optDouble(0) * view.scale).toInt() - view.width / 2
                    val y = (rect.optDouble(1) * view.scale).toInt() - view.height / 2
                    view.scrollTo(maxOf(x, 0), maxOf(y, 0))
                }
            }, 300)
        }
    }

    @Suppress("DEPRECATION")
    private fun resetZoom() {
        focusGeneration++
        val view = browser ?: return
        val scale = normalScale ?: return
        normalScale = null
        if (view.scale > 0f) view.zoomBy((scale / view.scale).coerceIn(0.1f, 8f))
        view.scrollTo(0, 0)
    }

    // No JavaScript interface, form access or global browser storage. Only the
    // configured first-party fields from this temporary profile can be verified.
    private fun authorization(): Map<String, String> {
        val cookies = store ?: return emptyMap()
        val current = browser?.url ?: return emptyMap()
        if (disposed || paused || failed || !allowed(Uri.parse(current))) return emptyMap()
        val result = mutableMapOf<String, String>()
        for (origin in origins) {
            val data = cookies.getCookie("https://$origin/") ?: continue
            for (pair in data.split(';')) {
                val name = pair.substringBefore('=').trim()
                val value = pair.substringAfter('=', "").trim()
                if (name in fields && value.isNotEmpty() && name !in result) result[name] = value
            }
        }
        return result
    }

    private fun closeBrowser() {
        val view = browser ?: return
        browser = null
        focusGeneration++
        normalScale = null
        container.removeView(view)
        if (store != null) runCatching { WebViewCompat.getProfile(view).webStorage.deleteAllData() }
        runCatching { store?.removeAllCookies(null) }
        store = null
        runCatching { view.destroy() }
        if (WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)) {
            runCatching { ProfileStore.getInstance().deleteProfile(profile) }
        }
    }

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        closeBrowser()
    }
}
