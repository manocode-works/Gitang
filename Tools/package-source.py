"""Build the source archive consumed by the Gitang Homebrew formula."""

import gzip
import hashlib
from pathlib import Path
import re
import tarfile

root = Path(__file__).resolve().parents[1]
script = (root / "build-app.sh").read_text()
version = re.search(r"CFBundleShortVersionString</key><string>([0-9.]+)</string>", script)[1]
name = f"gitang-{version}"
archive = root / "dist" / f"{name}.tar.gz"
archive.parent.mkdir(exist_ok=True)
files = [root / path for path in ("build-app.sh", "Package.swift", "LICENSE", "Assets/Gitang.png")]
files.extend(sorted((root / "Sources/Gitang").rglob("*.swift")))

with archive.open("wb") as raw, gzip.GzipFile(fileobj=raw, filename="", mode="wb", mtime=0) as compressed:
    with tarfile.open(fileobj=compressed, mode="w") as tar:
        for path in files:
            data = tar.gettarinfo(str(path), arcname=f"{name}/{path.relative_to(root)}")
            if not data.isfile():
                raise ValueError(f"Expected a regular file: {path}")
            data.uid = data.gid = data.mtime = 0
            data.uname = data.gname = ""
            data.mode = 0o755 if path.name == "build-app.sh" else 0o644
            with path.open("rb") as source:
                tar.addfile(data, source)

print(f"{hashlib.sha256(archive.read_bytes()).hexdigest()}  {archive.name}")
