#!/usr/bin/env python3
"""Download all objects from every Supabase Storage bucket into a backup folder."""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path, PurePosixPath
from urllib.parse import quote

import requests

PAGE_SIZE = 1000
TIMEOUT = (20, 180)


def main() -> int:
    base_url = os.environ["SUPABASE_URL"].rstrip("/")
    key = os.environ["SUPABASE_SERVICE_ROLE_KEY"]
    destination = Path(sys.argv[1] if len(sys.argv) > 1 else "backup/storage")
    destination.mkdir(parents=True, exist_ok=True)

    session = requests.Session()
    session.headers.update({
        "apikey": key,
        "Authorization": f"Bearer {key}",
    })

    response = session.get(f"{base_url}/storage/v1/bucket", timeout=TIMEOUT)
    response.raise_for_status()
    buckets = response.json()
    manifest = []

    for bucket in buckets:
        bucket_name = bucket["name"]
        bucket_root = destination / bucket_name
        bucket_root.mkdir(parents=True, exist_ok=True)
        downloaded = 0

        def walk(prefix: str = "") -> None:
            nonlocal downloaded
            offset = 0
            while True:
                listing = session.post(
                    f"{base_url}/storage/v1/object/list/{quote(bucket_name, safe='')}",
                    json={
                        "prefix": prefix,
                        "limit": PAGE_SIZE,
                        "offset": offset,
                        "sortBy": {"column": "name", "order": "asc"},
                    },
                    timeout=TIMEOUT,
                )
                listing.raise_for_status()
                entries = listing.json()
                for entry in entries:
                    name = entry.get("name")
                    if not name or name in {".", ".."}:
                        continue
                    object_path = f"{prefix}{name}"
                    if entry.get("id") is None:
                        walk(object_path.rstrip("/") + "/")
                        continue

                    relative = PurePosixPath(object_path)
                    if relative.is_absolute() or ".." in relative.parts:
                        raise RuntimeError(f"Unsafe Storage object path returned: {object_path}")
                    target = bucket_root.joinpath(*relative.parts)
                    target.parent.mkdir(parents=True, exist_ok=True)
                    url = (
                        f"{base_url}/storage/v1/object/authenticated/"
                        f"{quote(bucket_name, safe='')}/{quote(object_path, safe='/')}"
                    )
                    with session.get(url, stream=True, timeout=TIMEOUT) as download:
                        download.raise_for_status()
                        with target.open("wb") as output:
                            for chunk in download.iter_content(chunk_size=1024 * 1024):
                                if chunk:
                                    output.write(chunk)
                    downloaded += 1

                offset += len(entries)
                if len(entries) < PAGE_SIZE:
                    break

        walk()
        manifest.append({
            "bucket": bucket_name,
            "public": bool(bucket.get("public", False)),
            "objects_downloaded": downloaded,
        })
        print(f"Backed up Storage bucket '{bucket_name}': {downloaded} objects")

    (destination / "storage-manifest.json").write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )
    print(f"Storage backup complete: {sum(item['objects_downloaded'] for item in manifest)} objects")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
