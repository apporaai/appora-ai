package com.appora.customer;

import android.net.Uri;
import android.util.Base64;
import android.util.Log;
import android.webkit.WebView;

import androidx.annotation.NonNull;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.regex.Pattern;

/**
 * App-private file storage for generated customer apps.
 * Files are kept under this APK's internal filesDir and are never synced to Supabase.
 */
final class NativeStorageBridge {
    private static final String TAG = "APPORA-NativeStorage";
    private static final String JS_OBJECT = "apporaNativeStorage";
    private static final String ALLOWED_ORIGIN = "https://appassets.androidplatform.net";
    private static final long MAX_FILE_BYTES = 20L * 1024L * 1024L;
    private static final Pattern SAFE_NAME = Pattern.compile("[^A-Za-z0-9._ -]");

    private final File storageDir;
    private final ExecutorService io = Executors.newSingleThreadExecutor();

    NativeStorageBridge(@NonNull WebView webView, @NonNull File filesDir) throws IOException {
        storageDir = new File(filesDir, "native-private");
        if (!storageDir.exists() && !storageDir.mkdirs()) {
            throw new IOException("Could not create private storage directory");
        }
        if (!storageDir.isDirectory()) throw new IOException("Private storage path is invalid");

        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)) {
            throw new IOException("This Android System WebView does not support secure native storage messaging");
        }

        WebViewCompat.addWebMessageListener(
            webView,
            JS_OBJECT,
            java.util.Collections.singleton(ALLOWED_ORIGIN),
            (view, message, sourceOrigin, isMainFrame, replyProxy) -> {
                if (!isMainFrame || !isAllowedOrigin(sourceOrigin)) {
                    replyProxy.postMessage(errorJson(null, "Untrusted frame or origin"));
                    return;
                }
                final String raw = message.getData();
                io.execute(() -> {
                    JSONObject request = null;
                    String requestId = null;
                    try {
                        request = new JSONObject(raw == null ? "{}" : raw);
                        requestId = request.optString("requestId", null);
                        JSONObject result = handle(request);
                        JSONObject response = new JSONObject();
                        response.put("requestId", requestId);
                        response.put("ok", true);
                        response.put("result", result);
                        view.post(() -> replyProxy.postMessage(response.toString()));
                    } catch (Exception error) {
                        Log.w(TAG, "Native storage request rejected", error);
                        final String response = errorJson(requestId, safeMessage(error));
                        view.post(() -> replyProxy.postMessage(response));
                    }
                });
            }
        );
    }

    private boolean isAllowedOrigin(Uri origin) {
        return origin != null
            && "https".equalsIgnoreCase(origin.getScheme())
            && "appassets.androidplatform.net".equalsIgnoreCase(origin.getHost())
            && (origin.getPort() == -1 || origin.getPort() == 443);
    }

    private JSONObject handle(JSONObject request) throws Exception {
        String action = request.optString("action", "");
        switch (action) {
            case "save": return save(request);
            case "read": return read(request);
            case "list": return list();
            case "delete": return delete(request);
            default: throw new IllegalArgumentException("Unsupported storage operation");
        }
    }

    private JSONObject save(JSONObject request) throws Exception {
        String name = safeName(request.optString("name", ""));
        String mime = request.optString("mimeType", "application/octet-stream");
        String encoded = request.optString("data", "");
        if (encoded.isEmpty()) throw new IllegalArgumentException("File data is empty");
        if (encoded.length() > ((MAX_FILE_BYTES + 2) / 3) * 4 + 16) {
            throw new IllegalArgumentException("File exceeds the 20 MB limit");
        }
        byte[] bytes;
        try { bytes = Base64.decode(encoded, Base64.DEFAULT); }
        catch (IllegalArgumentException e) { throw new IllegalArgumentException("Invalid file data"); }
        if (bytes.length == 0 || bytes.length > MAX_FILE_BYTES) {
            throw new IllegalArgumentException("File must be between 1 byte and 20 MB");
        }

        File target = dataFile(name);
        File temp = new File(storageDir, target.getName() + ".tmp");
        try (FileOutputStream stream = new FileOutputStream(temp)) {
            stream.write(bytes);
            stream.flush();
            stream.getFD().sync();
        }
        File backup = new File(storageDir, target.getName() + ".bak");
        if (backup.exists() && !backup.delete()) {
            temp.delete();
            throw new IOException("Could not prepare safe file replacement");
        }
        boolean hadPrevious = target.exists();
        if (hadPrevious && !target.renameTo(backup)) {
            temp.delete();
            throw new IOException("Could not preserve the previous file");
        }
        if (!temp.renameTo(target)) {
            if (hadPrevious) backup.renameTo(target);
            temp.delete();
            throw new IOException("Could not commit file safely");
        }
        if (backup.exists()) backup.delete();

        JSONObject metadata = new JSONObject();
        metadata.put("name", name);
        metadata.put("mimeType", mime);
        metadata.put("size", bytes.length);
        metadata.put("updatedAt", System.currentTimeMillis());
        writeMetadata(name, metadata);

        JSONObject result = new JSONObject();
        result.put("name", name);
        result.put("mimeType", mime);
        result.put("size", bytes.length);
        return result;
    }

    private JSONObject read(JSONObject request) throws Exception {
        String name = safeName(request.optString("name", ""));
        File file = dataFile(name);
        if (!file.isFile()) throw new IOException("File not found");
        if (file.length() > MAX_FILE_BYTES) throw new IOException("Stored file exceeds the supported size");
        byte[] bytes = new byte[(int) file.length()];
        try (FileInputStream stream = new FileInputStream(file)) {
            int offset = 0;
            while (offset < bytes.length) {
                int count = stream.read(bytes, offset, bytes.length - offset);
                if (count <= 0) throw new IOException("File read was incomplete");
                offset += count;
            }
        }
        JSONObject metadata = readMetadata(name);
        JSONObject result = new JSONObject();
        result.put("name", name);
        result.put("mimeType", metadata.optString("mimeType", "application/octet-stream"));
        result.put("size", bytes.length);
        result.put("data", Base64.encodeToString(bytes, Base64.NO_WRAP));
        return result;
    }

    private JSONObject list() throws Exception {
        JSONArray files = new JSONArray();
        File[] entries = storageDir.listFiles((dir, filename) ->
            filename.endsWith(".bin") && !filename.endsWith(".tmp"));
        if (entries != null) {
            for (File entry : entries) {
                String name = entry.getName().substring(0, entry.getName().length() - 4);
                JSONObject meta = readMetadata(name);
                JSONObject item = new JSONObject();
                item.put("name", name);
                item.put("mimeType", meta.optString("mimeType", "application/octet-stream"));
                item.put("size", entry.length());
                item.put("updatedAt", meta.optLong("updatedAt", entry.lastModified()));
                files.put(item);
            }
        }
        JSONObject result = new JSONObject();
        result.put("files", files);
        return result;
    }

    private JSONObject delete(JSONObject request) throws Exception {
        String name = safeName(request.optString("name", ""));
        File data = dataFile(name);
        File meta = metadataFile(name);
        boolean existed = data.exists();
        if (data.exists() && !data.delete()) throw new IOException("Could not delete file");
        if (meta.exists() && !meta.delete()) throw new IOException("Could not delete file metadata");
        JSONObject result = new JSONObject();
        result.put("deleted", existed);
        result.put("name", name);
        return result;
    }

    private String safeName(String raw) {
        String name = raw == null ? "" : raw.trim();
        name = name.replace("/", "_").replace("\\", "_");
        name = SAFE_NAME.matcher(name).replaceAll("_");
        if (name.length() > 120) name = name.substring(0, 120);
        if (name.isEmpty() || name.equals(".") || name.equals("..")) {
            throw new IllegalArgumentException("A valid file name is required");
        }
        return name;
    }

    private File dataFile(String name) throws IOException {
        File file = new File(storageDir, name + ".bin").getCanonicalFile();
        if (!file.getParentFile().equals(storageDir.getCanonicalFile())) {
            throw new IOException("Invalid file path");
        }
        return file;
    }

    private File metadataFile(String name) throws IOException {
        File file = new File(storageDir, name + ".meta.json").getCanonicalFile();
        if (!file.getParentFile().equals(storageDir.getCanonicalFile())) {
            throw new IOException("Invalid metadata path");
        }
        return file;
    }

    private void writeMetadata(String name, JSONObject metadata) throws Exception {
        File target = metadataFile(name);
        File temp = new File(storageDir, target.getName() + ".tmp");
        try (FileOutputStream stream = new FileOutputStream(temp)) {
            stream.write(metadata.toString().getBytes(StandardCharsets.UTF_8));
            stream.flush();
            stream.getFD().sync();
        }
        if (target.exists() && !target.delete()) {
            temp.delete();
            throw new IOException("Could not replace file metadata");
        }
        if (!temp.renameTo(target)) {
            temp.delete();
            throw new IOException("Could not commit file metadata safely");
        }
    }

    void close() {
        io.shutdown();
    }

    private JSONObject readMetadata(String name) throws Exception {
        File file = metadataFile(name);
        if (!file.isFile()) return new JSONObject();
        byte[] bytes = new byte[(int) Math.min(file.length(), 8192)];
        try (FileInputStream stream = new FileInputStream(file)) {
            int read = stream.read(bytes);
            return read > 0 ? new JSONObject(new String(bytes, 0, read, StandardCharsets.UTF_8)) : new JSONObject();
        } catch (JSONException e) {
            return new JSONObject();
        }
    }

    private static String errorJson(String requestId, String message) {
        JSONObject response = new JSONObject();
        try {
            response.put("requestId", requestId);
            response.put("ok", false);
            response.put("error", message);
        } catch (JSONException ignored) {}
        return response.toString();
    }

    private static String safeMessage(Exception error) {
        String message = error.getMessage();
        return message == null || message.trim().isEmpty() ? "Native storage operation failed" : message;
    }
}
