# APPORA AI Android wrapper

This Android app opens the official APPORA Production website in a WebView:
https://appora.streamlit.app/

## Build
From this directory, run:

    gradle assembleDebug

The debug APK is created at:

    app/build/outputs/apk/debug/app-debug.apk

The launcher icon is generated from the shared APPORA brand SVG in
assets/appora-icon.svg during the GitHub Actions build.
