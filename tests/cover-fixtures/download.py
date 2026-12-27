#!/usr/bin/env python3
"""Fetch the camera-free replay photos into a separate directory on demand."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


def check(path, item):
    if hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256"]:
        raise SystemExit(f"SHA-256 mismatch for {item['file']}. No files overwritten.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="Local photo directory outside the app")
    output = parser.parse_args().output
    output.mkdir(parents=True, exist_ok=True)
    items = json.loads(Path(__file__).with_name("manifest.json").read_text())
    for item in items:
        target = output / item["file"]
        if target.exists():
            check(target, item)
        else:
            with tempfile.TemporaryDirectory(dir=output) as temp:
                photo = Path(temp) / "download"
                subprocess.run([
                    "curl", "--fail", "--silent", "--show-error", "--location",
                    "--proto", "=https", "--retry", "2", "--max-time", "45",
                    "--user-agent", "PopbackCoverReplay/1.0 (https://github.com/st651102064101-design/Games)",
                    "--output", str(photo), item["url"]
                ], check=True)
                check(photo, item)
                photo.rename(target)
        print(f"Verified {target.name}")


if __name__ == "__main__":
    main()
