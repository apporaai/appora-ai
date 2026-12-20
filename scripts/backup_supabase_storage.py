#!/usr/bin/env python3
"""Export Supabase Storage objects to a local backup directory.

Requires SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY in the environment.
The caller is responsible for encrypting the resulting directory before upload.
"""
import json
import os
import sys
from pathlib import Path
from urllib.parse import quote

import requests

BASE = os.environ["SUPABASE_URL"].rstrip("/")
KEY = os.environ["SUPABASE_SERVICE_ROLE_KEY"]
OUT = Path(sys.argv[1] if len(sys.argv) > 1 else "backup/storage")
OUT.mkdir(parents=True, exist_ok=True)
HEADERS = {"Authorization": f"Bearer {KEY}", "apikey": KEY}
SESSION = requests.Session()
SESSION.headers.update(HEADERS)
manifest = []
errors = []

def api_url(path):
    return f"{BASE}/storage/v1/{path.lstrip('/')}"

def list_page(bucket, prefix, offset):
    response = SESSION.post(
        api_url(f"object/list/{quote(bucket, safe='')}"),
        json={"prefix": prefix, "limit": 100, "offset": offset,
              "sortBy": {"column": "name", "order": "asc"}},
        timeout=90,
    )
    response.raise_for_status()
    payload = response.json()
    if not isinstance(payload, list):
        raise RuntimeError(f"Unexpected Storage list response for bucket {bucket}")
    return payload

def download(bucket, object_path, destination):
    url = api_url(
        f"object/authenticated/{quote(bucket, safe='')}/"
        f"{quote(object_path, safe='/')}"
    )
    response = SESSION.get(url, timeout=180, stream=True)
    response.raise_for_status()
    destination.parent.mkdir(parents=True, exist_ok=True)
    with destination.open("wb") as handle:
        for chunk in response.iter_content(chunk_size=1024 * 1024):
            if chunk:
                handle.write(chunk)

try:
    response = SESSION.get(api_url("bucket"), timeout=60)
    response.raise_for_status()
    buckets = response.json()
    for bucket_info in buckets:
        bucket = bucket_info["name"]
        queue = [""]
        seen_prefixes = set()
        while queue:
            prefix = queue.pop(0)
            if prefix in seen_prefixes:
                continue
            seen_prefixes.add(prefix)
            offset = 0
            while True:
                items = list_page(bucket, prefix, offset)
                for item in items:
                    name = item.get("name")
                    if not name:
                        continue
                    object_path = f"{prefix}{name}"
                    if item.get("id") is None:
                        queue.append(object_path.rstrip("/") + "/")
                        continue
                    destination = OUT / bucket / object_path
                    download(bucket, object_path, destination)
                    manifest.append({
                        "bucket": bucket,
                        "path": object_path,
                        "bytes": destination.stat().st_size,
                    })
                if len(items) < 100:
                    break
                offset += len(items)

    (OUT / "manifest.json").write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )
    print(f"Storage backup complete: {len(manifest)} object(s)")
except Exception as exc:
    print(f"Storage backup failed: {exc}", file=sys.stderr)
    raise
