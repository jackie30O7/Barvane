#!/bin/bash
# Checks that every text the compiler finds in the source is translated in every language, with the
# same placeholders.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=".build/strings"; rm -rf "$OUT"; mkdir -p "$OUT/found" "$OUT/lang"
swiftc -swift-version 6 -parse-as-library -emit-library -emit-module -module-name BarvaneCore -package-name barvane -target arm64-apple-macos27.0 \
  -emit-localized-strings -emit-localized-strings-path "$OUT/found" -o "$OUT/libBarvaneCore.dylib" \
  -emit-module-path "$OUT/BarvaneCore.swiftmodule" Sources/BarvaneCore/*.swift
swiftc -swift-version 6 -module-name Barvane -package-name barvane -target arm64-apple-macos27.0 -I "$OUT" -L "$OUT" -lBarvaneCore \
  -emit-localized-strings -emit-localized-strings-path "$OUT/found" -o "$OUT/Barvane" Sources/Barvane/*.swift
for f in Resources/*.lproj/Localizable.strings; do
  lang="$(basename "$(dirname "$f")" .lproj)"
  [[ "$lang" == en ]] || plutil -convert json -o "$OUT/lang/$lang.json" "$f"
done
python3 -I - "$OUT" <<'PY'
import collections, glob, json, os, plistlib, re, sys
out = sys.argv[1]
used = {e["key"] for f in glob.glob(out + "/found/*.stringsdata") for t in json.load(open(f))["tables"].values() for e in t}
used -= {"", "%lld", "%@"}
# The English pronoun in this text is left out of every translation.
partial = "%@ turned on in System Settings, so Barvane shows %@ again."
def places(text):
    found = re.findall(r"%(?:(\d+)\$)?(@|lld|d)", text)
    return {int(n) if n else i + 1: kind for i, (n, kind) in enumerate(found)}, all(n for n, _ in found)
problems = 0
def report(*text):
    global problems
    problems += 1
    print(*text)
languages = sorted(glob.glob(out + "/lang/*.json"))
for path in languages:
    lang = os.path.basename(path)[:-5]
    texts = json.load(open(path))
    for k in sorted(used - set(texts)): report(lang, "missing:", k)
    for k in sorted(set(texts) - used): report(lang, "unused:", k)
    for k in used & set(texts):
        (want, _), (have, numbered) = places(k), places(texts[k])
        if k == partial: want = {1: "@"}
        if have != want or (len(want) > 1 and not numbered): report(lang, "placeholders:", k, "=>", texts[k])
        if k.count("**") != texts[k].count("**"): report(lang, "bold:", k, "=>", texts[k])
        if not texts[k].strip(): report(lang, "empty:", k)
listed = set(plistlib.load(open("Resources/Info.plist", "rb"))["CFBundleLocalizations"])
folders = {os.path.basename(p)[:-6] for p in glob.glob("Resources/*.lproj")}
if listed != folders: report("Info.plist lists", sorted(listed ^ folders), "differently")
print(f"{len(used)} texts, {len(languages)} translations, {problems} problems")
sys.exit(bool(problems))
PY
