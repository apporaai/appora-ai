# APPORA Native Private Storage (Android APK)

This module stores customer-uploaded files inside the installed customer APK's private
internal `filesDir/native-private/` directory. It does not call Supabase Database
or Supabase Storage. Each customer APK is isolated by Android's application sandbox.

## JavaScript API

The Android WebView exposes `window.APPORA_NATIVE_FILES`:

- `await APPORA_NATIVE_FILES.save(file)` — save a File/Blob (maximum 20 MiB).
- `await APPORA_NATIVE_FILES.read(name)` — read as a Blob.
- `await APPORA_NATIVE_FILES.list()` — list saved file metadata.
- `await APPORA_NATIVE_FILES.delete(name)` — delete one saved file.

The API uses AndroidX WebKit's origin-allowlisted `addWebMessageListener`,
restricted to the appassets origin and main frame. It intentionally does not fall back
to `addJavascriptInterface`.

## Important rollout note

This is the native APK storage primitive only. The APPORA generation/edit prompt and
generated-app upload UI still need to be wired to call this API before a customer app
will automatically route its file picker uploads here. The production APK workflow
also needs to package the matching JavaScript adapter into generated HTML. Keep this
branch isolated; do not deploy until the backup restore drill and end-to-end tests pass.
