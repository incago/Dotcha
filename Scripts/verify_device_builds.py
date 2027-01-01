"""Check existing local iPhone builds without connecting to a device."""

import argparse
import json
import plistlib
import re
from pathlib import Path
import subprocess
import tempfile

from verify_localizations import LANGUAGES, REQUIRED_PURPOSES, read_table


ROOT = Path(__file__).resolve().parents[1]
RESOURCES = (
    "Voice/Signal.js", "Vision/Visual.js", "Voice/RemoteReady.wav",
    "Vision/HandsFreeReady.wav", "Vision/ConfirmPhoto.wav", "Vision/Capture.wav",
    "Vision/Sent.wav", "Vision/Stopped.wav",
)


def check(condition, detail):
    if not condition:
        raise SystemExit(f"검사 실패 · {detail}")


def inspect(products, configuration):
    app = products / f"{configuration}-iphoneos" / "Dotcha.app"
    return inspect_app(app, configuration)


def channel_config():
    path = ROOT / "Config/TestFlight.local.xcconfig"
    check(path.is_file(), "먼저 Config/TestFlight.local.xcconfig.example을 복사하세요.")
    lines = [line.strip() for line in path.read_text().splitlines()]
    values = {key.strip(): value.strip() for key, value in
              (line.split("=", 1) for line in lines if "=" in line and not line.startswith("//"))}
    app_id = values.get("DOTCHA_META_APP_ID", "")
    token = values.get("DOTCHA_META_CLIENT_TOKEN", "")
    host = values.get("DOTCHA_META_DOMAIN", "")
    check(re.fullmatch(r"[1-9][0-9]*", app_id), "Meta 프로젝트의 App ID가 필요합니다.")
    check(token and not re.search(r"[\s$<>]|//|^YOUR_|^CHANGE_ME", token, re.I), "Meta Client Token을 확인하세요.")
    check(re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", host)
          and not re.search(r"(^|\.)example\.(com|net|org)$|\.(example|invalid|test)$", host),
          "직접 관리하는 도메인 이름을 소문자로 입력하세요.")
    check('#include "MetaChannel.xcconfig"' in lines, "MetaChannel.xcconfig 포함 줄의 주석을 해제하세요.")
    return app_id, token, host


def verify_meta(meta, entitlements, require_channel):
    app_id, token = str(meta.get("MetaAppID", "")), meta.get("ClientToken", "")
    callback = meta.get("AppLinkURLScheme")
    check(meta.get("TeamID") and meta["TeamID"] == entitlements.get("com.apple.developer.team-identifier"),
          "Meta TeamID와 Apple 서명 팀이 다릅니다.")
    if app_id in ("", "0") and not token:
        check(not require_channel, "개발자 모드용 빌드는 일반 안경 테스터에게 배포할 수 없습니다.")
        check(callback == "dotglasses://", "Meta 개발자 모드 콜백")
        print("Meta 개발자 모드용 설정 · 일반 테스터용 채널 미설정")
        return
    expected_id, expected_token, host = channel_config()
    check((app_id, token) == (expected_id, expected_token), "Meta 프로젝트 설정 불일치")
    check(callback == f"https://{host}/wearables", "Meta Universal Link")
    check(f"applinks:{host}" in entitlements.get("com.apple.developer.associated-domains", []),
          "Associated Domains 서명 권한")
    print("Meta 로컬 설정 일치 · 실제 도메인 연결 및 채널 등록은 별도 확인이 필요합니다.")


def inspect_app(app, configuration, require_channel=False):
    check(app.is_dir(), f"{app} 빌드를 찾을 수 없습니다.")
    verification = subprocess.run(["codesign", "--verify", "--deep", "--strict", app])
    check(verification.returncode == 0, f"{configuration} 앱 서명과 Mac의 인증서 신뢰 상태를 확인하세요.")
    signed = subprocess.run(
        ["codesign", "-d", "--entitlements", ":-", app],
        check=True, capture_output=True,
    )
    entitlements = plistlib.loads(signed.stdout)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    check(info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "iPhoneOS 대상")
    check(info["CFBundleDevelopmentRegion"] == "en", "영어 기본 언어")
    # App Store Connect checks the bundle itself even with localized InfoPlist.strings.
    defaults = read_table("en", "InfoPlist")
    for key in sorted(REQUIRED_PURPOSES):
        check(key in defaults and info.get(key) == defaults[key],
              f"{configuration} · Info.plist · {key} 누락 또는 기본 문구 불일치")
    for language in LANGUAGES:
        for table in ("Localizable", "InfoPlist", "AppShortcuts"):
            packaged = app / f"{language}.lproj" / f"{table}.strings"
            check(packaged.is_file(), f"{language} · {table}")
            check(plistlib.loads(packaged.read_bytes()) == read_table(language, table),
                  f"{configuration} · {language} · {table} 번역 불일치")
    for name in ("CFBundleDisplayName", "CFBundleName"):
        check(info.get(name) == "Dotcha", f"{configuration} 앱 이름 · {name}")
    schemes = [scheme for entry in info.get("CFBundleURLTypes", [])
               for scheme in entry.get("CFBundleURLSchemes", [])]
    check("dotglasses" in schemes, "기존 앱 URL 스킴")
    verify_meta(info["MWDAT"], entitlements, require_channel)
    for name in ("HotspotConfiguration", "wifi-info"):
        check(entitlements.get("com.apple.developer.networking." + name) is True, name)
    key = "com.apple.developer.wifi-aware"
    if configuration in ("Debug", "Release"):
        check(entitlements.get(key) == ["Subscribe"], "Wi-Fi Aware 구독 권한")
        expected = plistlib.loads((ROOT / "Config/Aware.plist").read_bytes())
        check(info.get("WiFiAwareServices") == expected["WiFiAwareServices"], "Aware 서비스")
    else:
        check(key not in entitlements and "WiFiAwareServices" not in info, "SoftAP에 Aware 설정이 있습니다.")
    check(not any(app.rglob("*MWDATMock*")), "모의 SDK 포함 여부")
    metadata = app / "Metadata.appintents/extract.actionsdata"
    check(metadata.is_file() and metadata.stat().st_size > 0, "단축어")
    intents = json.loads(metadata.read_bytes())
    actions = intents["actions"]
    shortcuts = intents["autoShortcuts"]
    expected = {"CallPersonalDot": "Dot에 전화", "RestoreDotRemote": "안경 자동 연결"}
    check(set(actions) == set(expected), "단축어 동작 목록")
    check(len(shortcuts) == len(expected) and
          {s["actionIdentifier"]: s["shortTitle"]["key"] for s in shortcuts} == expected,
          "앱 단축어 이름")
    for identifier, title in expected.items():
        action = actions[identifier]
        # Preserve the Swift type names used by existing Shortcuts automations.
        check(action["fullyQualifiedTypeName"] == f"DotGlasses.{identifier}",
              f"{title} 단축어 타입 호환성")
        check(action["title"]["key"] == title and action["isDiscoverable"], title)
        check(action["openAppWhenRun"] is (identifier == "CallPersonalDot"), f"{title} 실행 방식")
    phrase_keys = {phrase["key"] for item in shortcuts for phrase in item["phraseTemplates"]}
    check(phrase_keys == set(read_table("en", "AppShortcuts")), "단축어 실행 문구")
    for resource in RESOURCES:
        source = ROOT / "Dotcha" / resource
        packaged = app / source.name
        check(packaged.is_file() and packaged.read_bytes() == source.read_bytes(), resource)
    version = info["CFBundleShortVersionString"], info["CFBundleVersion"]
    print(f"{info['CFBundleDisplayName']} · {configuration} · {version[0]} ({version[1]}) · 검사 통과")
    return info["CFBundleIdentifier"], version


def binary_uuids(path):
    result = subprocess.run(["xcrun", "dwarfdump", "--uuid", path],
                            check=True, capture_output=True, text=True)
    ids = set(re.findall(r"^UUID: ([0-9a-fA-F-]+) ", result.stdout, re.MULTILINE))
    check(ids, f"UUID 확인 실패 · {path.name}")
    return ids


def inspect_archive(archive, require_channel=False):
    app = archive / "Products" / "Applications" / "Dotcha.app"
    bundle, version = inspect_app(app, "Release", require_channel)
    record = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    check(bundle == record["CFBundleIdentifier"] and not bundle.startswith("com.example."), "아카이브 번들 ID")
    check(version == (record["CFBundleShortVersionString"], record["CFBundleVersion"]), "아카이브 버전")
    # Crash reports need the matching local dSYM when symbol upload is off.
    dwarf = archive / "dSYMs/Dotcha.app.dSYM/Contents/Resources/DWARF/Dotcha"
    check(dwarf.is_file() and binary_uuids(dwarf) == binary_uuids(app / "Dotcha"),
          "앱 실행 파일과 로컬 dSYM의 UUID가 일치해야 합니다.")
    check(not any(app.rglob("*.xctest")), "테스트 번들 포함 여부")
    check(not any(app.rglob("*.xcconfig")), "로컬 설정 파일 포함 여부")
    manifest = plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())
    check(any(item["NSPrivacyAccessedAPIType"] == "NSPrivacyAccessedAPICategoryUserDefaults"
              and "CA92.1" in item["NSPrivacyAccessedAPITypeReasons"]
              for item in manifest["NSPrivacyAccessedAPITypes"]), "앱 설정 API 사용 사유")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    check(info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon"), "앱 아이콘")
    print("로컬 아카이브 검사 통과")
    return bundle, version


def inspect_ipa(ipa, expected, require_channel):
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(["ditto", "-x", "-k", ipa, folder], check=True)
        app = Path(folder) / "Payload/Dotcha.app"
        bundle, version = inspect_app(app, "Release", require_channel)
        check((bundle, version) == expected, "아카이브와 IPA의 번들 ID 및 버전")
        ent = plistlib.loads(subprocess.run(["codesign", "-d", "--entitlements", ":-", app],
                                            check=True, capture_output=True).stdout)
        profile = plistlib.loads(subprocess.run(["security", "cms", "-D", "-i", app / "embedded.mobileprovision"],
                                                check=True, capture_output=True).stdout)
        check(not profile.get("ProvisionedDevices") and not profile.get("ProvisionsAllDevices")
              and ent.get("beta-reports-active") and not ent.get("get-task-allow"), "TestFlight 배포 서명")
        domains = "com.apple.developer.associated-domains"
        if domains in ent:
            check(profile["Entitlements"].get(domains), "배포 프로파일의 Associated Domains 권한")
        elif not profile["Entitlements"].get(domains):
            print("테스트 채널용 서명에는 Associated Domains 권한이 포함된 프로파일이 필요합니다.")
        app_id = ent["application-identifier"]
        check(app_id == profile["Entitlements"]["application-identifier"] and
              app_id.endswith("." + bundle), "배포 프로파일의 앱 ID")
        opts = plistlib.loads((ipa.parent / "ExportOptions.plist").read_bytes())
        check(opts["method"] == "app-store-connect" and not opts.get("testFlightInternalTestingOnly"),
              "외부 테스트용 내보내기")
        check(plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes()) ==
              plistlib.loads((ROOT / "Dotcha/PrivacyInfo.xcprivacy").read_bytes()), "IPA 개인정보 매니페스트")
        print("IPA 배포 서명 검사 통과 · Apple 업로드 및 심사 제외")
        return app_id


def write_upload_options(ipa):
    # Reuse the reviewed export policy. Do not inherit an older build's Upload.plist.
    options = plistlib.loads((ROOT / "Config/TestFlightExport.plist").read_bytes())
    exported = plistlib.loads((ipa.parent / "ExportOptions.plist").read_bytes())
    check(options["destination"] == "export" and options.get("uploadSymbols") is False
          and exported.get("uploadSymbols") is False, "심볼 업로드를 끈 설정으로 다시 내보내세요.")
    options["destination"] = "upload"
    output = ipa.parent / "Upload.plist"
    output.write_bytes(plistlib.dumps(options))
    print(f"업로드 설정 생성 · {output} · Apple 전송 전")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("products", nargs="?", type=Path, default=ROOT / ".build/DD/Build/Products")
    parser.add_argument("--archive", type=Path, help="Check a local Dotcha Release .xcarchive instead of device builds")
    parser.add_argument("--ipa", type=Path, help="Verify a local Xcode export against its archive")
    parser.add_argument("--require-meta-channel", action="store_true", help="Reject developer mode")
    parser.add_argument("--write-aasa", action="store_true", help="Prepare a local association file from the signed IPA")
    parser.add_argument("--write-upload-options", action="store_true",
                        help="Generate Upload.plist alongside the verified IPA without uploading it")
    args = parser.parse_args()
    if ((args.write_aasa or args.write_upload_options) and not args.ipa) or (args.ipa and not args.archive):
        parser.error("--write-aasa and --write-upload-options require --ipa. --ipa requires --archive.")
    if args.archive:
        expected = inspect_archive(args.archive, args.require_meta_channel)
        if args.ipa:
            app_id = inspect_ipa(args.ipa, expected, args.require_meta_channel)
            if args.write_upload_options:
                write_upload_options(args.ipa)
            if args.write_aasa:
                file = ROOT / ".build/testflight/site/.well-known/apple-app-site-association"
                file.parent.mkdir(parents=True, exist_ok=True)
                data = {"applinks": {"details": [{"appIDs": [app_id], "components": [{"/": "/wearables"}]}]}}
                file.write_text(json.dumps(data, indent=2) + "\n")
                print(f"로컬 도메인 연결 파일 생성 · {file}")
        raise SystemExit(0)
    if args.require_meta_channel:
        channel_config()
        print("Meta 로컬 설정 형식 검사 통과 · 빌드와 채널은 별도로 확인하세요.")
        raise SystemExit(0)
    aware = inspect(args.products, "Debug")
    soft_ap = inspect(args.products, "SoftAP")
    check(aware == soft_ap, "두 빌드의 번들 ID 또는 버전이 다릅니다.")
