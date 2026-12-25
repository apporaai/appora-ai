/* APPORA Native Private Storage API.
 * Android APK: app-specific private filesDir through an origin-scoped WebMessage bridge.
 * Browser preview: IndexedDB fallback, never cloud-synced.
 */
(() => {
  if (window.APPORA_NATIVE_FILES) return;

  const pending = new Map();
  let sequence = 0;
  const bridge = window.apporaNativeStorage;

  // If the secure bridge is unavailable, leave the browser IndexedDB API in place.
  if (!bridge || typeof bridge.postMessage !== "function") {
    console.warn("APPORA native storage bridge unavailable; keeping local-only browser storage.");
    return;
  }

  function request(action, fields = {}) {
    const requestId = "ns-" + Date.now() + "-" + (++sequence);
    return new Promise((resolve, reject) => {
      const timeout = setTimeout(() => {
        pending.delete(requestId);
        reject(new Error("Native storage request timed out."));
      }, 30000);
      pending.set(requestId, { resolve, reject, timeout });
      bridge.postMessage(JSON.stringify({ requestId, action, ...fields }));
    });
  }

  if (bridge) {
    bridge.onmessage = (event) => {
      let response;
      try { response = JSON.parse(event.data); } catch (_) { return; }
      const item = pending.get(response.requestId);
      if (!item) return;
      clearTimeout(item.timeout);
      pending.delete(response.requestId);
      if (response.ok) item.resolve(response.result);
      else item.reject(new Error(response.error || "Native storage operation failed."));
    };
  }

  const nativeApi = {
    mode: "native-private",
    available: Boolean(bridge),
    async save(file) {
      if (!(file instanceof Blob)) throw new Error("save() expects a File or Blob.");
      if (file.size < 1 || file.size > 20 * 1024 * 1024) throw new Error("File size must be between 1 byte and 20 MB.");
      const name = String(file.name || ("upload-" + Date.now())).slice(0, 120);
      const buffer = await file.arrayBuffer();
      const bytes = new Uint8Array(buffer);
      let binary = "";
      const chunkSize = 0x8000;
      for (let offset = 0; offset < bytes.length; offset += chunkSize) {
        binary += String.fromCharCode(...bytes.subarray(offset, offset + chunkSize));
      }
      const data = btoa(binary);
      return request("save", { name, mimeType: file.type || "application/octet-stream", data });
    },
    async read(name) {
      const result = await request("read", { name: String(name) });
      const binary = atob(result.data);
      const bytes = new Uint8Array(binary.length);
      for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
      return new Blob([bytes], { type: result.mimeType || "application/octet-stream" });
    },
    async list() {
      const result = await request("list");
      return result.files || [];
    },
    async delete(name) {
      return request("delete", { name: String(name) });
    }
  };

  window.APPORA_NATIVE_FILES = nativeApi;

  // The adapter is injected before the app's own scripts. Attach immediately if
  // APPORA exists, or intercept its later assignment so startup list() uses native files.
  let apporaValue = window.APPORA;
  try {
    Object.defineProperty(window, "APPORA", {
      configurable: true,
      enumerable: true,
      get() { return apporaValue; },
      set(value) {
        apporaValue = value;
        if (value && typeof value === "object") value.files = nativeApi;
      }
    });
  } catch (_) {
    if (apporaValue && typeof apporaValue === "object") apporaValue.files = nativeApi;
  }
  if (apporaValue && typeof apporaValue === "object") apporaValue.files = nativeApi;
  console.info("APPORA Native Storage API ready:", "native-private");
})();
