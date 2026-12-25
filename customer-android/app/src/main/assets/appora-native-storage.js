/* APPORA Native Private Storage API: chunked transfers, local-only. */
(() => {
  const MAX = 1024 * 1024 * 1024;
  const CHUNK_BYTES = 256 * 1024;
  const pending = new Map();
  let sequence = 0;
  let bridge = null;
  let bridgeWaitPromise = null;
  // Track Blobs returned by files.read() so older generated apps that still call
  // URL.createObjectURL(await files.read(name)) can use the native streaming URL.
  const privateMediaBlobs = new WeakMap();

  function attachBridge(candidate) {
    if (!candidate || typeof candidate.postMessage !== "function" ||
        typeof candidate.addEventListener !== "function") return false;
    if (bridge === candidate) return true;
    bridge = candidate;
    // AndroidX WebViewCompat.addWebMessageListener exposes message events via
    // addEventListener("message", ...); it is not a WebViewJavascriptBridge
    // object with a guaranteed onmessage property.
    bridge.addEventListener("message", (event) => {
      let response;
      try { response = JSON.parse(event.data); } catch (_) { return; }
      const item = pending.get(response.requestId);
      if (!item) return;
      clearTimeout(item.timeout);
      pending.delete(response.requestId);
      if (response.ok) item.resolve(response.result);
      else item.reject(new Error(response.error || "Native storage failed."));
    });
    window.APPORA_NATIVE_FILES_STATUS = "ready";
    window.dispatchEvent(new CustomEvent("appora:native-storage-ready"));
    console.info("APPORA Native Storage bridge ready (1 GB/file, chunked).");
    return true;
  }

  function waitForBridge(timeoutMs = 10000) {
    if (attachBridge(window.apporaNativeStorage)) return Promise.resolve(bridge);
    if (bridgeWaitPromise) return bridgeWaitPromise;
    window.APPORA_NATIVE_FILES_STATUS = "waiting";
    bridgeWaitPromise = new Promise((resolve, reject) => {
      const started = Date.now();
      const timer = window.setInterval(() => {
        if (attachBridge(window.apporaNativeStorage)) {
          window.clearInterval(timer);
          resolve(bridge);
        } else if (Date.now() - started >= timeoutMs) {
          window.clearInterval(timer);
          window.APPORA_NATIVE_FILES_STATUS = "unavailable";
          reject(new Error("Native Private Storage bridge is unavailable in this APK session. Check the APK bridge and Android System WebView."));
        }
      }, 50);
    }).finally(() => { bridgeWaitPromise = null; });
    return bridgeWaitPromise;
  }

  function request(action, fields = {}) {
    return waitForBridge().then((activeBridge) => new Promise((resolve, reject) => {
      const requestId = "ns-" + Date.now() + "-" + (++sequence);
      const timeout = window.setTimeout(() => {
        pending.delete(requestId);
        reject(new Error("Native storage request timed out."));
      }, 120000);
      pending.set(requestId, { resolve, reject, timeout });
      try {
        activeBridge.postMessage(JSON.stringify({ requestId, action, ...fields }));
      } catch (error) {
        window.clearTimeout(timeout);
        pending.delete(requestId);
        reject(error);
      }
    }));
  }

  const api = {
    mode: "native-private",
    get available() { return Boolean(bridge); },
    async save(file) {
      if (!(file instanceof Blob)) throw new Error("save() expects a File or Blob.");
      if (file.size < 1 || file.size > MAX) throw new Error("File size must be between 1 byte and 1 GB.");
      const name = String(file.name || ("upload-" + Date.now())).trim().slice(0, 120);
      const start = await request("saveStart", {
        name, mimeType: file.type || "application/octet-stream", size: file.size
      });
      const chunk = Math.min(start.chunkBytes || CHUNK_BYTES, CHUNK_BYTES);
      try {
        for (let offset = 0; offset < file.size; offset += chunk) {
          const bytes = new Uint8Array(await file.slice(offset, Math.min(offset + chunk, file.size)).arrayBuffer());
          let binary = "";
          for (let i = 0; i < bytes.length; i += 32768) {
            binary += String.fromCharCode(...bytes.subarray(i, i + 32768));
          }
          const result = await request("saveChunk", {
            uploadId: start.uploadId, offset, data: btoa(binary)
          });
          if (!result || result.written !== offset + bytes.length) {
            throw new Error("Native storage did not confirm the complete file chunk.");
          }
        }
        const saved = await request("saveFinish", { uploadId: start.uploadId });
        if (!saved || saved.size !== file.size || saved.name !== name) {
          throw new Error("Native storage file-size verification failed.");
        }
        return saved;
      } catch (error) {
        try { await request("saveAbort", { uploadId: start.uploadId }); } catch (_) {}
        throw error;
      }
    },
    async readStream(name, onChunk) {
      if (typeof onChunk !== "function") throw new Error("readStream() expects an onChunk callback.");
      const info = await request("readInfo", { name: String(name) });
      const chunk = Math.min(info.chunkBytes || CHUNK_BYTES, CHUNK_BYTES);
      let totalRead = 0;
      for (let offset = 0; offset < info.size; offset += chunk) {
        const length = Math.min(chunk, info.size - offset);
        const result = await request("readChunk", { name: String(name), offset, length });
        const binary = atob(result.data);
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
        await onChunk(bytes, offset, info);
        totalRead += bytes.byteLength;
      }
      if (totalRead !== info.size) throw new Error("Native storage read-back size verification failed.");
      return { name: info.name, size: totalRead, mimeType: info.mimeType || "application/octet-stream" };
    },
    async read(name) {
      const parts = [];
      const info = await api.readStream(name, (bytes) => { parts.push(bytes); });
      const blob = new Blob(parts, { type: info.mimeType });
      if (blob.size !== info.size) throw new Error("Read file size does not match stored file size.");
      privateMediaBlobs.set(blob, String(name));
      return blob;
    },
    getPlayableUrl(name) {
      const safeName = String(name || "").trim();
      if (!safeName) throw new Error("A file name is required.");
      return "https://appassets.androidplatform.net/native-private/" + encodeURIComponent(safeName);
    },
    async export(name) { return request("export", { name: String(name) }); },
    async list() {
      const result = await request("list");
      return result.files || [];
    },
    async delete(name) { return request("delete", { name: String(name) }); }
  };

  // Backward compatibility for already-generated storage apps (including Digital
  // Clock): when a private video/audio Blob is converted to an object URL, return
  // the same-origin native stream URL instead of a full in-memory Blob URL.
  // Images/documents continue using normal Blob URLs.
  try {
    const originalCreateObjectURL = URL.createObjectURL.bind(URL);
    URL.createObjectURL = function (object) {
      const name = object && privateMediaBlobs.get(object);
      const mime = object && typeof object.type === "string" ? object.type : "";
      if (name && /^(video|audio)\//i.test(mime)) return api.getPlayableUrl(name);
      return originalCreateObjectURL(object);
    };
  } catch (error) {
    console.warn("APPORA media URL compatibility hook unavailable:", error);
  }

  window.APPORA_NATIVE_FILES = api;
  window.APPORA_NATIVE_FILES_STATUS = window.apporaNativeStorage ? "ready" : "waiting";
  let current = window.APPORA;
  try {
    Object.defineProperty(window, "APPORA", {
      configurable: true,
      enumerable: true,
      get() { return current; },
      set(value) {
        current = value;
        if (value && typeof value === "object") value.files = api;
      }
    });
  } catch (_) {
    if (current && typeof current === "object") current.files = api;
  }
  if (current && typeof current === "object") current.files = api;

  // The native message object should be injected before page scripts, but wait briefly
  // rather than permanently disabling the API if WebView exposes it a moment later.
  waitForBridge().catch((error) => {
    console.error("APPORA Native Storage initialization failed:", error.message);
    window.dispatchEvent(new CustomEvent("appora:native-storage-error", { detail: { message: error.message } }));
  });
})();
