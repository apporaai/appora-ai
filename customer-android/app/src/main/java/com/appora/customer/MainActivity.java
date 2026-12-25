package com.appora.customer;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import androidx.webkit.WebViewAssetLoader;
import androidx.webkit.WebViewAssetLoader.AssetsPathHandler;

public class MainActivity extends Activity {
    private static final String APP_ASSET_ORIGIN = "https://appassets.androidplatform.net";
    private WebView webView;
    private WebViewAssetLoader assetLoader;
    private NativeStorageBridge nativeStorageBridge;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        webView = new WebView(this);
        setContentView(webView);

        assetLoader = new WebViewAssetLoader.Builder()
            .addPathHandler("/assets/", new AssetsPathHandler(this))
            .build();

        webView.getSettings().setJavaScriptEnabled(true);
        webView.getSettings().setDomStorageEnabled(true);
        webView.getSettings().setDatabaseEnabled(true);
        webView.getSettings().setMixedContentMode(android.webkit.WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        webView.setWebChromeClient(new WebChromeClient());

        try {
            // Only the packaged appassets origin receives the narrowly scoped bridge.
            nativeStorageBridge = new NativeStorageBridge(webView, getFilesDir());
        } catch (Exception error) {
            // Fail closed: the app still opens, but native file storage is unavailable.
            Log.e("APPORA-NativeStorage", "Secure native storage bridge unavailable", error);
        }

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return assetLoader.shouldInterceptRequest(request.getUrl());
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                if ((APP_ASSET_ORIGIN + "/assets/index.html").equals(url)) {
                    String loader = "(function(){var s=document.createElement('script');" +
                        "s.src='" + APP_ASSET_ORIGIN + "/assets/appora-native-storage.js';" +
                        "s.async=false;document.head.appendChild(s);})();";
                    view.evaluateJavascript(loader, null);
                }
            }
        });

        if (savedInstanceState == null) {
            webView.loadUrl(APP_ASSET_ORIGIN + "/assets/index.html");
        } else {
            webView.restoreState(savedInstanceState);
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        if (webView != null) webView.saveState(outState);
    }

    @Override
    protected void onDestroy() {
        if (nativeStorageBridge != null) {
            nativeStorageBridge.close();
            nativeStorageBridge = null;
        }
        if (webView != null) {
            webView.stopLoading();
            webView.destroy();
            webView = null;
        }
        super.onDestroy();
    }

    @Override
    public void onBackPressed() {
        if (webView != null && webView.canGoBack()) webView.goBack();
        else super.onBackPressed();
    }
}
