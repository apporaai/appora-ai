package com.appora.customer;

import android.app.Activity;
import android.webkit.JavascriptInterface;
import android.widget.Toast;
import android.os.Bundle;
import android.content.Intent;
import android.net.Uri;
import android.util.Log;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.ValueCallback;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import androidx.webkit.WebViewAssetLoader;
import androidx.webkit.WebViewAssetLoader.AssetsPathHandler;

public class MainActivity extends Activity {
    private WebView webView;
    private WebViewAssetLoader assetLoader;
    private NativeStorageBridge nativeStorageBridge;
    private ValueCallback<Uri[]> fileChooserCallback;
    private static final int FILE_CHOOSER_REQUEST_CODE = 7104;
    private static final int EXPORT_FILE_REQUEST_CODE = 7105;
    private String pendingExportName;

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
        webView.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(
                WebView view,
                ValueCallback<Uri[]> callback,
                FileChooserParams params
            ) {
                if (fileChooserCallback != null) fileChooserCallback.onReceiveValue(null);
                fileChooserCallback = callback;
                Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                intent.addCategory(Intent.CATEGORY_OPENABLE);
                intent.setType("*/*");
                intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                try {
                    startActivityForResult(intent, FILE_CHOOSER_REQUEST_CODE);
                    return true;
                } catch (Exception error) {
                    Log.e("APPORA-FileChooser", "Could not open Android document picker", error);
                    fileChooserCallback.onReceiveValue(null);
                    fileChooserCallback = null;
                    return true;
                }
            }
        });

        if (isNativeStorageEnabled()) {
            try {
                // Native storage is enabled only for HTML carrying the explicit opt-in marker.
                nativeStorageBridge = new NativeStorageBridge(webView, getFilesDir());
                webView.addJavascriptInterface(new NativeExportInterface(), "ApporaNativeExport");
            } catch (Exception error) {
                // Fail closed: the app still opens, but native file storage is unavailable.
                Log.e("APPORA-NativeStorage", "Secure native storage bridge unavailable", error);
            }
        }

        webView.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                return assetLoader.shouldInterceptRequest(request.getUrl());
            }
        });

        if (savedInstanceState == null) {
            webView.loadUrl("https://appassets.androidplatform.net/assets/index.html");
        } else {
            webView.restoreState(savedInstanceState);
        }
    }


    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (requestCode == FILE_CHOOSER_REQUEST_CODE && fileChooserCallback != null) {
            Uri[] results = resultCode == RESULT_OK
                ? WebChromeClient.FileChooserParams.parseResult(resultCode, data)
                : null;
            fileChooserCallback.onReceiveValue(results);
            fileChooserCallback = null;
            return;
        }
        if (requestCode == EXPORT_FILE_REQUEST_CODE) {
            final String name = pendingExportName;
            pendingExportName = null;
            if (resultCode != RESULT_OK || data == null || data.getData() == null || name == null) {
                Toast.makeText(this, "Export cancelled.", Toast.LENGTH_SHORT).show();
                return;
            }
            final Uri destination = data.getData();
            new Thread(() -> {
                try (OutputStream output = getContentResolver().openOutputStream(destination, "w")) {
                    if (output == null) throw new java.io.IOException("Could not open selected destination");
                    nativeStorageBridge.copyTo(name, output);
                    runOnUiThread(() -> Toast.makeText(this, "File exported successfully.", Toast.LENGTH_LONG).show());
                } catch (Exception error) {
                    Log.e("APPORA-Export", "Could not export private file", error);
                    runOnUiThread(() -> Toast.makeText(this, "Export failed: " + error.getMessage(), Toast.LENGTH_LONG).show());
                }
            }, "appora-file-export").start();
        }
    }

    private final class NativeExportInterface {
        @JavascriptInterface
        public void exportFile(String rawName) {
            runOnUiThread(() -> {
                try {
                    if (nativeStorageBridge == null) throw new IllegalStateException("Native storage is unavailable");
                    String name = rawName == null ? "" : rawName.trim();
                    String mime = nativeStorageBridge.mimeTypeForExport(name);
                    Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    intent.addCategory(Intent.CATEGORY_OPENABLE);
                    intent.setType(mime);
                    intent.putExtra(Intent.EXTRA_TITLE, name);
                    pendingExportName = name;
                    startActivityForResult(intent, EXPORT_FILE_REQUEST_CODE);
                } catch (Exception error) {
                    Toast.makeText(MainActivity.this, "Cannot export file: " + error.getMessage(), Toast.LENGTH_LONG).show();
                }
            });
        }
    }

    private boolean isNativeStorageEnabled() {
        final String marker = "<meta name=\"appora-storage-mode\" content=\"native-private\">";
        try (InputStream input = getAssets().open("index.html");
             BufferedReader reader = new BufferedReader(new InputStreamReader(input, StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) {
                if (line.contains(marker)) return true;
            }
        } catch (Exception error) {
            Log.w("APPORA-NativeStorage", "Could not read Native Storage opt-in marker", error);
        }
        return false;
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
        if (fileChooserCallback != null) {
            fileChooserCallback.onReceiveValue(null);
            fileChooserCallback = null;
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
