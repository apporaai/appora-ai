# APPORA Native Private Storage

Customer files are stored in each generated APK's private internal `filesDir/native-private/` directory, not in Supabase Database or Supabase Storage.

- Maximum individual file size: **1 GB (1,073,741,824 bytes)**.
- Android upload and read operations use 256 KiB chunks; no single 1 GB Base64 bridge message is created.
- Uploads write to a temporary file, verify the exact expected byte count, sync it, and then replace the previous file. Incomplete uploads are aborted.
- Browser preview uses a separate local-only IndexedDB store with the same 1 GB per-file limit.
- Actual capacity remains subject to available device/browser storage and memory.

JavaScript API: `APPORA.files.save(file)`, `read(name)`, `readStream(name, onChunk)` for memory-bounded reads, `list()`, `export(name)` (Android document picker / browser download), and `delete(name)`.

The Android bridge remains origin-restricted to the trusted appassets origin and main frame. End-to-end testing with large files is required before deployment.
