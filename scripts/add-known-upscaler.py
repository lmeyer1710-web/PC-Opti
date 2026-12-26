#!/usr/bin/env python3
"""Hash an official upscaler DLL and add it to crates/pcopti-win/assets/known-upscalers.json.

    python3 -I scripts/add-known-upscaler.py KIND VERSION SOURCE_URL FILE [--list PATH] [--date YYYY-MM-DD]

KIND is one of the names the app reads (dlss-super-resolution, dlss-frame-generation,
dlss-ray-reconstruction, fsr, xess ...; see `kind_of` in crates/pcopti-core/src/upscalers.rs).
SOURCE_URL must be an https address on a vendor's own site or repository (the same prefixes the
app enforces). Take FILE from the vendor's official download, never from a game or a third-party site.
The app refuses the whole list if any entry breaks the rules, so this script checks them first and
prints the entry it adds. It never overwrites an entry; a repeated hash or version is an error.
"""
import argparse, datetime, hashlib, json, re, sys

PREFIXES = [
    "https://github.com/NVIDIA/", "https://github.com/GPUOpen-LibrariesAndSDKs/",
    "https://github.com/GPUOpen-Effects/", "https://github.com/intel/",
    "https://developer.nvidia.com/", "https://download.nvidia.com/", "https://gpuopen.com/",
]
DEFAULT_LIST = "crates/pcopti-win/assets/known-upscalers.json"


def sha256_of(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    a = argparse.ArgumentParser()
    a.add_argument("kind")
    a.add_argument("version")
    a.add_argument("source")
    a.add_argument("file")
    a.add_argument("--list", default=DEFAULT_LIST)
    a.add_argument("--date", default=datetime.date.today().isoformat())
    a = a.parse_args()
    if not any(a.source.startswith(p) and len(a.source) > len(p) for p in PREFIXES) or re.search(r"\s", a.source):
        sys.exit("source must be an https address on a vendor's own site or repository")
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", a.date):
        sys.exit("date must be YYYY-MM-DD")
    if not re.fullmatch(r"\d+(\.\d+){1,3}", a.version):
        sys.exit("version must look like 310.2.1.0")
    entry = {"kind": a.kind, "version": a.version, "sha256": sha256_of(a.file), "source": a.source, "added": a.date}
    with open(a.list, encoding="utf-8") as f:
        items = json.load(f)
    for e in items:
        if e["sha256"] == entry["sha256"]:
            sys.exit("this hash is already listed")
        if e["kind"] == a.kind and e["version"] == a.version:
            sys.exit("this kind and version is already listed with a different hash; check the download")
    items.append(entry)
    with open(a.list, "w", encoding="utf-8") as f:
        json.dump(items, f, indent=2)
        f.write("\n")
    print(json.dumps(entry, indent=2))


if __name__ == "__main__":
    main()
