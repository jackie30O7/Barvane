#!/bin/bash
# Checks that every text the compiler finds in the source has a Traditional Chinese translation.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=".build/strings"; rm -rf "$OUT"; mkdir -p "$OUT/found"
swiftc -swift-version 6 -parse-as-library -emit-library -emit-module -module-name BarvaneCore -package-name barvane -target arm64-apple-macos27.0 \
  -emit-localized-strings -emit-localized-strings-path "$OUT/found" -o "$OUT/libBarvaneCore.dylib" \
  -emit-module-path "$OUT/BarvaneCore.swiftmodule" Sources/BarvaneCore/*.swift
swiftc -swift-version 6 -module-name Barvane -package-name barvane -target arm64-apple-macos27.0 -I "$OUT" -L "$OUT" -lBarvaneCore \
  -emit-localized-strings -emit-localized-strings-path "$OUT/found" -o "$OUT/Barvane" Sources/Barvane/*.swift
plutil -convert json -o "$OUT/zh.json" Resources/zh-Hant.lproj/Localizable.strings
python3 -I - "$OUT" <<'PY'
import glob, json, sys
out = sys.argv[1]
translated = json.load(open(out + "/zh.json"))
used = {e["key"] for f in glob.glob(out + "/found/*.stringsdata") for t in json.load(open(f))["tables"].values() for e in t}
skip = {"", "%lld", "%@"}
missing, unused = sorted(used - set(translated) - skip), sorted(set(translated) - used)
for k in missing: print("missing:", k)
for k in unused: print("unused:", k)
print(f"{len(used)} texts, {len(missing)} missing, {len(unused)} unused")
sys.exit(bool(missing))
PY
