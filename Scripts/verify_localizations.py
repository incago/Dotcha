"""Verify Dotcha translations, formatting arguments and privacy text offline."""

import json
import plistlib
import re
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "Dotcha"
LANGUAGES = ("en", "ko", "ja", "zh-Hans", "es")
# Keep this list independent of the tables. SDK references also trigger ITMS-90683.
REQUIRED_PURPOSES = {
    "NSBluetoothAlwaysUsageDescription", "NSCameraUsageDescription",
    "NSLocalNetworkUsageDescription", "NSMicrophoneUsageDescription",
    "NSPhotoLibraryAddUsageDescription", "NSSpeechRecognitionUsageDescription",
}
PLACEHOLDERS = re.compile(r"%(?:@|d|\.\d+f|%)|\$\{applicationName\}")


def check(ok, detail):
    if not ok:
        raise SystemExit(f"Localization check failed: {detail}")


def read_table(language, name):
    path = APP / f"{language}.lproj" / f"{name}.strings"
    entries = {}
    # In this project each entry uses one line with JSON-compatible quoted strings.
    for index, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        location = f"{path.name} ({language}, line {index})"
        check(line.endswith(";"), location)
        key, value = map(json.loads, line[:-1].split(" = ", 1))
        check(key not in entries, f"{location} duplicate {key!r}")
        check(value.strip(), f"{location} empty value")
        check(PLACEHOLDERS.findall(key) == PLACEHOLDERS.findall(value),
              f"{location} mismatched placeholders")
        check("%" not in PLACEHOLDERS.sub("", value), f"{location} unrecognized format")
        if language != "ko":
            check(not re.search("[가-힣]", value), f"{location} untranslated Korean text")
        entries[key] = value
    check(entries, path)
    return entries


def main():
    tables = {}
    for name in ("Localizable", "InfoPlist", "AppShortcuts"):
        base = read_table("en", name)
        tables[name] = base
        for language in LANGUAGES[1:]:
            other = read_table(language, name)
            diff = base.keys() ^ other.keys()
            check(not diff, f"{language} {name}: {diff}")
        print(f"{name} · {len(base)} entries in each of {len(LANGUAGES)} languages")

    missing = REQUIRED_PURPOSES - tables["InfoPlist"].keys()
    check(not missing, f"Missing privacy purpose strings: {sorted(missing)}")
    for variant in ("Aware", "SoftAP"):
        info = plistlib.loads((ROOT / "Config" / f"{variant}.plist").read_bytes())
        check(info["CFBundleDevelopmentRegion"] == "en", f"{variant} default language")
        permissions = {k: v for k, v in info.items() if k.endswith("UsageDescription")}
        check(permissions == tables["InfoPlist"], f"{variant} default privacy strings")

    # Catch missing new literal keys even when all five tables omit the same key.
    for path in APP.rglob("*.swift"):
        source = path.read_text(encoding="utf-8")
        for token in re.findall(r'\btr\(\s*("(?:\\.|[^"\\])*")', source):
            key = json.loads(token)
            check(key in tables["Localizable"], f"{path.name} missing {key!r}")


if __name__ == "__main__":
    main()
