package com.appora.ai;

import android.app.Activity;
import android.app.DownloadManager;
import android.content.ContentValues;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.MediaStore;
import android.webkit.CookieManager;
import android.webkit.JavascriptInterface;
import android.webkit.URLUtil;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.webkit.WebResourceRequest;
import android.webkit.DownloadListener;
import android.widget.Toast;

import java.io.OutputStream;
import android.util.Base64;

public class MainActivity extends Activity {
    private WebView webView;
    private static final String APP_URL = "https://appora.streamlit.app/";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        webView = new WebView(this);
        setContentView(webView);

        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setDatabaseEnabled(true);
        settings.setLoadsImagesAutomatically(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(true);
        settings.setSupportMultipleWindows(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);

        webView.addJavascriptInterface(new ApporaDownloadBridge(), "ApporaAndroid");
        webView.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return false;
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                super.onPageFinished(view, url);
                installBlobDownloadHandler(view);
            }
        });
        webView.setWebChromeClient(new WebChromeClient());
        webView.setDownloadListener(new DownloadListener() {
            @Override
            public void onDownloadStart(String url, String userAgent, String contentDisposition,
                                        String mimeType, long contentLength) {
                downloadHttpFile(url, userAgent, contentDisposition, mimeType);
            }
        });

        if (savedInstanceState == null) {
            webView.loadUrl(APP_URL);
        } else {
            webView.restoreState(savedInstanceState);
        }
    }

    private void installBlobDownloadHandler(WebView view) {
        String script = "(function(){"
                + "if(window.__apporaDownloadHandlerInstalled)return;"
                + "window.__apporaDownloadHandlerInstalled=true;"
                + "document.addEventListener('click',function(event){"
                + "var a=event.target&&event.target.closest?event.target.closest('a[download]'):null;"
                + "if(!a)return;"
                + "var href=a.href||'';"
                + "if(!(href.indexOf('blob:')===0||href.indexOf('data:')===0))return;"
                + "event.preventDefault();event.stopPropagation();"
                + "fetch(href).then(function(r){return r.blob();}).then(function(blob){"
                + "var reader=new FileReader();"
                + "reader.onloadend=function(){"
                + "var data=String(reader.result).split(',')[1]||'';"
                + "window.ApporaAndroid.saveBase64File(a.getAttribute('download')||'APPORA-app.html',"
                + "blob.type||'text/html',data);};"
                + "reader.readAsDataURL(blob);"
                + "}).catch(function(){window.ApporaAndroid.showDownloadError();});"
                + "},true);"
                + "})();";
        view.evaluateJavascript(script, null);
    }

    private void downloadHttpFile(String url, String userAgent, String contentDisposition, String mimeType) {
        try {
            if (url == null || !(url.startsWith("https://") || url.startsWith("http://"))) {
                Toast.makeText(this, "Is file ko download nahi kiya ja saka.", Toast.LENGTH_LONG).show();
                return;
            }
            DownloadManager.Request request = new DownloadManager.Request(Uri.parse(url));
            String fileName = URLUtil.guessFileName(url, contentDisposition, mimeType);
            request.setTitle(fileName);
            request.setDescription("APPORA AI se download ho raha hai");
            request.setMimeType(mimeType);
            request.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
            request.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, fileName);

            String cookie = CookieManager.getInstance().getCookie(url);
            if (cookie != null) request.addRequestHeader("Cookie", cookie);
            if (userAgent != null) request.addRequestHeader("User-Agent", userAgent);
            request.addRequestHeader("Referer", APP_URL);

            DownloadManager manager = (DownloadManager) getSystemService(DOWNLOAD_SERVICE);
            manager.enqueue(request);
            Toast.makeText(this, "Download shuru ho gaya. Downloads folder check karein.", Toast.LENGTH_LONG).show();
        } catch (Exception e) {
            Toast.makeText(this, "Download shuru nahi hua. Dobara koshish karein.", Toast.LENGTH_LONG).show();
        }
    }

    public class ApporaDownloadBridge {
        @JavascriptInterface
        public void saveBase64File(String requestedName, String mimeType, String base64Data) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
                showDownloadError();
                return;
            }
            try {
                String safeName = requestedName == null ? "APPORA-app.html" : requestedName;
                safeName = safeName.replaceAll("[^A-Za-z0-9._-]", "_");
                if (!safeName.toLowerCase().endsWith(".html")) safeName += ".html";
                String safeMime = (mimeType == null || mimeType.isEmpty()) ? "text/html" : mimeType;
                byte[] bytes = Base64.decode(base64Data, Base64.DEFAULT);

                ContentValues values = new ContentValues();
                values.put(MediaStore.Downloads.DISPLAY_NAME, safeName);
                values.put(MediaStore.Downloads.MIME_TYPE, safeMime);
                values.put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS);
                values.put(MediaStore.Downloads.IS_PENDING, 1);

                Uri fileUri = getContentResolver().insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
                if (fileUri == null) throw new Exception("Could not create download file");
                try (OutputStream output = getContentResolver().openOutputStream(fileUri)) {
                    if (output == null) throw new Exception("Could not open download file");
                    output.write(bytes);
                    output.flush();
                }
                ContentValues completed = new ContentValues();
                completed.put(MediaStore.Downloads.IS_PENDING, 0);
                getContentResolver().update(fileUri, completed, null, null);
                runOnUiThread(() -> Toast.makeText(MainActivity.this,
                        "HTML file Downloads folder mein save ho gayi.", Toast.LENGTH_LONG).show());
            } catch (Exception e) {
                showDownloadError();
            }
        }

        @JavascriptInterface
        public void showDownloadError() {
            runOnUiThread(() -> Toast.makeText(MainActivity.this,
                    "Download nahi ho paya. Dobara koshish karein.", Toast.LENGTH_LONG).show());
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle outState) {
        super.onSaveInstanceState(outState);
        webView.saveState(outState);
    }

    @Override
    public void onBackPressed() {
        if (webView != null && webView.canGoBack()) {
            webView.goBack();
        } else {
            super.onBackPressed();
        }
    }
}
