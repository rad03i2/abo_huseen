"""Publish an API-independent copy of the update metadata with the signed APKs."""
import hashlib
import json
import re
import sys
from pathlib import Path

tag = sys.argv[1]
if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+-build[1-9][0-9]*", tag):
    raise ValueError("Invalid version tag")
folder = Path(sys.argv[2])
assets = []
for role in ("manager", "worker"):
    apk = folder / f"sijil-{role}.apk"
    size = apk.stat().st_size
    if not 0 < size <= 200 * 1024 * 1024:
        raise ValueError(f"Unexpected size for {role}")
    with apk.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    assets.append({"name": apk.name, "size": size, "digest": f"sha256:{digest}"})
print(json.dumps({"tag_name": tag, "assets": assets}, indent=2))
