package com.appora.customer;

import android.net.Uri;
import android.util.Base64;
import android.util.Log;
import android.webkit.WebView;
import android.webkit.WebResourceResponse;
import java.io.FilterInputStream;
import java.io.InputStream;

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
import java.io.OutputStream;
import java.io.RandomAccessFile;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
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
    private static final long MAX_FILE_BYTES = 1024L * 1024L * 1024L;
    private static final int MAX_CHUNK_BYTES = 256 * 1024;
    private final Map<String, Upload> uploads = new HashMap<>();
    private static final class Upload {
        final String name, mime; final long expected; final File temp; final RandomAccessFile stream; long written = 0;
        Upload(String name, String mime, long expected, File temp) throws IOException { this.name=name; this.mime=mime; this.expected=expected; this.temp=temp; this.stream=new RandomAccessFile(temp,"rw"); }
    }
    private static final Pattern SAFE_NAME = Pattern.compile("[^A-Za-z0-9._ -]");

    interface ExportListener { void onExportRequested(String name, String mimeType); }
    private final ExportListener exportListener;
    private final File storageDir;
    private final ExecutorService io = Executors.newSingleThreadExecutor();

    NativeStorageBridge(@NonNull WebView webView, @NonNull File filesDir, @NonNull ExportListener exportListener) throws IOException {
        this.exportListener = exportListener;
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
                        if ("export".equals(request.optString("action", ""))) {
                            String name = safeName(request.optString("name", ""));
                            String mime = mimeTypeForExport(name);
                            final String exportName = name;
                            final String exportMime = mime;
                            view.post(() -> exportListener.onExportRequested(exportName, exportMime));
                            JSONObject accepted = new JSONObject();
                            accepted.put("accepted", true);
                            JSONObject response = new JSONObject();
                            response.put("requestId", requestId);
                            response.put("ok", true);
                            response.put("result", accepted);
                            view.post(() -> replyProxy.postMessage(response.toString()));
                            return;
                        }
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
            case "saveStart": return saveStart(request);
            case "saveChunk": return saveChunk(request);
            case "saveFinish": return saveFinish(request);
            case "saveAbort": return saveAbort(request);
            case "readInfo": return readInfo(request);
            case "readChunk": return readChunk(request);
            case "list": return list();
            case "delete": return delete(request);
            default: throw new IllegalArgumentException("Unsupported storage operation");
        }
    }

    private JSONObject saveStart(JSONObject r) throws Exception {
        String name=safeName(r.optString("name","")), mime=r.optString("mimeType","application/octet-stream");
        long size=r.optLong("size",-1); if(size<1||size>MAX_FILE_BYTES) throw new IllegalArgumentException("File must be between 1 byte and 1 GB");
        String id=UUID.randomUUID().toString(); File temp=new File(storageDir,".upload-"+id+".tmp");
        uploads.put(id,new Upload(name,mime,size,temp)); JSONObject o=new JSONObject(); o.put("uploadId",id); o.put("chunkBytes",MAX_CHUNK_BYTES); return o;
    }
    private JSONObject saveChunk(JSONObject r) throws Exception {
        Upload u=uploads.get(r.optString("uploadId","")); if(u==null) throw new IllegalArgumentException("Upload session not found");
        long offset=r.optLong("offset",-1); byte[] b;
        try { b=Base64.decode(r.optString("data",""),Base64.DEFAULT); } catch(IllegalArgumentException e){ throw new IllegalArgumentException("Invalid chunk data"); }
        if(offset!=u.written||b.length<1||b.length>MAX_CHUNK_BYTES||u.written+b.length>u.expected) throw new IllegalArgumentException("Invalid file chunk or offset");
        u.stream.seek(offset); u.stream.write(b); u.written+=b.length; JSONObject o=new JSONObject(); o.put("written",u.written); return o;
    }
    private JSONObject saveFinish(JSONObject r) throws Exception {
        String id = r.optString("uploadId", "");
        Upload u = uploads.get(id);
        if (u == null) throw new IllegalArgumentException("Upload session not found");
        if (u.written != u.expected) throw new IOException("Upload is incomplete");

        u.stream.getFD().sync();
        u.stream.close();
        uploads.remove(id);

        File target = dataFile(u.name);
        File metaTarget = metadataFile(u.name);
        String transactionId = UUID.randomUUID().toString();
        File dataBackup = new File(storageDir, target.getName() + ".bak-" + transactionId);
        File metaBackup = new File(storageDir, metaTarget.getName() + ".bak-" + transactionId);
        File metaTemp = new File(storageDir, metaTarget.getName() + ".tmp-" + transactionId);

        JSONObject metadata = new JSONObject();
        metadata.put("name", u.name);
        metadata.put("mimeType", u.mime);
        metadata.put("size", u.expected);
        metadata.put("updatedAt", System.currentTimeMillis());

        boolean hadData = target.exists();
        boolean hadMeta = metaTarget.exists();
        boolean dataBackedUp = false;
        boolean metaBackedUp = false;
        boolean newDataInstalled = false;
        boolean newMetaInstalled = false;
        try {
            try (FileOutputStream stream = new FileOutputStream(metaTemp)) {
                stream.write(metadata.toString().getBytes(StandardCharsets.UTF_8));
                stream.flush();
                stream.getFD().sync();
            }

            if (hadData) {
                if (!target.renameTo(dataBackup)) throw new IOException("Could not preserve previous file");
                dataBackedUp = true;
            }
            if (hadMeta) {
                if (!metaTarget.renameTo(metaBackup)) throw new IOException("Could not preserve previous file metadata");
                metaBackedUp = true;
            }
            if (!u.temp.renameTo(target)) throw new IOException("Could not install new file");
            newDataInstalled = true;
            if (!metaTemp.renameTo(metaTarget)) throw new IOException("Could not install new file metadata");
            newMetaInstalled = true;
        } catch (Exception commitError) {
            if (newMetaInstalled && metaTarget.exists() && !metaTarget.delete()) {
                Log.e(TAG, "Could not remove uncommitted metadata during rollback");
            }
            if (newDataInstalled && target.exists() && !target.delete()) {
                Log.e(TAG, "Could not remove uncommitted file during rollback");
            }
            boolean restored = true;
            if (dataBackedUp && dataBackup.exists() && !dataBackup.renameTo(target)) restored = false;
            if (metaBackedUp && metaBackup.exists() && !metaBackup.renameTo(metaTarget)) restored = false;
            if (!restored) {
                throw new IOException("Replacement failed and previous-file rollback needs recovery", commitError);
            }
            throw commitError;
        } finally {
            if (metaTemp.exists()) metaTemp.delete();
            if (u.temp.exists()) u.temp.delete();
        }

        if (dataBackup.exists() && !dataBackup.delete()) Log.w(TAG, "Could not remove committed file backup");
        if (metaBackup.exists() && !metaBackup.delete()) Log.w(TAG, "Could not remove committed metadata backup");

        JSONObject result = new JSONObject();
        result.put("name", u.name);
        result.put("mimeType", u.mime);
        result.put("size", u.expected);
        return result;
    }
    private JSONObject saveAbort(JSONObject r) throws Exception {
        Upload u=uploads.remove(r.optString("uploadId","")); if(u!=null){try{u.stream.close();}finally{u.temp.delete();}}
        JSONObject o=new JSONObject(); o.put("aborted",u!=null); return o;
    }
    private JSONObject readInfo(JSONObject r) throws Exception {
        String name=safeName(r.optString("name","")); File f=dataFile(name); if(!f.isFile()) throw new IOException("File not found");
        if(f.length()>MAX_FILE_BYTES) throw new IOException("Stored file exceeds 1 GB"); JSONObject m=readMetadata(name);
        JSONObject o=new JSONObject(); o.put("name",name); o.put("mimeType",m.optString("mimeType","application/octet-stream")); o.put("size",f.length()); o.put("chunkBytes",MAX_CHUNK_BYTES); return o;
    }
    private JSONObject readChunk(JSONObject r) throws Exception {
        String name=safeName(r.optString("name","")); long offset=r.optLong("offset",-1); int length=r.optInt("length",0); File f=dataFile(name);
        if(!f.isFile()||offset<0||length<1||length>MAX_CHUNK_BYTES||offset>=f.length()||offset+length>f.length()) throw new IllegalArgumentException("Invalid file read range");
        byte[] b=new byte[length]; try(RandomAccessFile in=new RandomAccessFile(f,"r")){in.seek(offset);in.readFully(b);}
        JSONObject o=new JSONObject(); o.put("data",Base64.encodeToString(b,Base64.NO_WRAP)); return o;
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

    String mimeTypeForExport(String rawName) throws Exception {
        String name = safeName(rawName);
        File file = dataFile(name);
        if (!file.isFile()) throw new IOException("File not found");
        return readMetadata(name).optString("mimeType", "application/octet-stream");
    }

    void copyTo(String rawName, OutputStream output) throws Exception {
        String name = safeName(rawName);
        File file = dataFile(name);
        if (!file.isFile()) throw new IOException("File not found");
        if (file.length() > MAX_FILE_BYTES) throw new IOException("Stored file exceeds 1 GB");
        try (FileInputStream input = new FileInputStream(file)) {
            byte[] buffer = new byte[64 * 1024];
            int count;
            while ((count = input.read(buffer)) != -1) output.write(buffer, 0, count);
            output.flush();
        }
    }


    /**
     * Serves a private file through the app's same-origin WebView asset domain.
     * Supports HTTP byte ranges so HTML5 video can seek without loading a whole file.
     * Returns null for URLs outside this handler's private-file route.
     */
    WebResourceResponse interceptPrivateFile(Uri uri, Map<String, String> requestHeaders) {
        if (uri == null || !"https".equalsIgnoreCase(uri.getScheme())
                || !"appassets.androidplatform.net".equalsIgnoreCase(uri.getHost())
                || uri.getPort() != -1
                || uri.getPath() == null
                || !uri.getPath().startsWith("/native-private/")) return null;
        try {
            String rawName = uri.getLastPathSegment();
            String name = safeName(rawName);
            File file = dataFile(name);
            if (!file.isFile()) return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
                    java.util.Collections.singletonMap("Cache-Control", "no-store"),
                    new java.io.ByteArrayInputStream(new byte[0]));

            long size = file.length();
            if (size < 0 || size > MAX_FILE_BYTES) throw new IOException("Stored file size is invalid");
            String mime = readMetadata(name).optString("mimeType", "application/octet-stream");
            long start = 0;
            long end = Math.max(0, size - 1);
            boolean partial = false;
            String range = null;
            if (requestHeaders != null) {
                for (Map.Entry<String, String> entry : requestHeaders.entrySet()) {
                    if ("Range".equalsIgnoreCase(entry.getKey())) { range = entry.getValue(); break; }
                }
            }
            if (range != null && size > 0) {
                java.util.regex.Matcher matcher = Pattern.compile("bytes=(\\d*)-(\\d*)").matcher(range.trim());
                if (!matcher.matches() || (matcher.group(1).isEmpty() && matcher.group(2).isEmpty())) {
                    return rangeNotSatisfiable(size);
                }
                if (matcher.group(1).isEmpty()) {
                    long suffix = Long.parseLong(matcher.group(2));
                    if (suffix <= 0) return rangeNotSatisfiable(size);
                    start = Math.max(0, size - suffix);
                } else {
                    start = Long.parseLong(matcher.group(1));
                    if (!matcher.group(2).isEmpty()) end = Math.min(end, Long.parseLong(matcher.group(2)));
                }
                if (start >= size || end < start) return rangeNotSatisfiable(size);
                partial = true;
            }
            long remaining = size == 0 ? 0 : end - start + 1;
            FileInputStream input = new FileInputStream(file);
            long skipped = 0;
            while (skipped < start) {
                long count = input.skip(start - skipped);
                if (count <= 0) {
                    if (input.read() == -1) throw new IOException("Could not seek to requested video range");
                    count = 1;
                }
                skipped += count;
            }
            final long responseBytes = remaining;
            InputStream bounded = new FilterInputStream(input) {
                long left = responseBytes;
                @Override public int read() throws IOException {
                    if (left <= 0) return -1;
                    int value = super.read();
                    if (value != -1) left--;
                    return value;
                }
                @Override public int read(byte[] buffer, int offset, int length) throws IOException {
                    if (left <= 0) return -1;
                    int count = super.read(buffer, offset, (int)Math.min((long)length, left));
                    if (count > 0) left -= count;
                    return count;
                }
            };
            Map<String, String> headers = new HashMap<>();
            headers.put("Accept-Ranges", "bytes");
            headers.put("Content-Length", String.valueOf(remaining));
            headers.put("Cache-Control", "private, no-store");
            if (partial) headers.put("Content-Range", "bytes " + start + "-" + end + "/" + size);
            return new WebResourceResponse(mime, null, partial ? 206 : 200,
                    partial ? "Partial Content" : "OK", headers, bounded);
        } catch (Exception error) {
            Log.w(TAG, "Private media stream request failed", error);
            return new WebResourceResponse("text/plain", "UTF-8", 404, "Not Found",
                    java.util.Collections.singletonMap("Cache-Control", "no-store"),
                    new java.io.ByteArrayInputStream(new byte[0]));
        }
    }

    private WebResourceResponse rangeNotSatisfiable(long size) {
        Map<String, String> headers = new HashMap<>();
        headers.put("Content-Range", "bytes */" + size);
        headers.put("Accept-Ranges", "bytes");
        headers.put("Cache-Control", "no-store");
        return new WebResourceResponse("text/plain", "UTF-8", 416, "Range Not Satisfiable",
                headers, new java.io.ByteArrayInputStream(new byte[0]));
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
        // Queue cleanup behind all accepted I/O so the uploads map and streams are never
        // modified concurrently with an in-flight save request.
        io.execute(() -> {
            for (Upload u : uploads.values()) {
                try { u.stream.close(); } catch (IOException ignored) {}
                u.temp.delete();
            }
            uploads.clear();
        });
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
