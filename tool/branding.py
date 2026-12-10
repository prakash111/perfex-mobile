"""Validate App Builder inputs and prepare artwork on the release runner."""
import ipaddress
import json
import os
from pathlib import Path
import plistlib
import re
import socket
import shutil
import struct
import subprocess
import sys
import unicodedata
from xml.etree import ElementTree
from urllib.parse import urlsplit


def checked(name, pattern):
    value = os.environ[name]
    if not re.fullmatch(pattern, value, flags=re.ASCII):
        raise SystemExit(f"Invalid {name}")
    return value


def https(name, value=None):
    if value is None:
        value = os.environ[name]
    if not isinstance(value, str) or not re.fullmatch(r"[!-~]{1,2048}", value, flags=re.ASCII):
        raise SystemExit(f"Invalid {name}")
    url = urlsplit(value)
    if (url.scheme != "https" or url.username is not None or url.password is not None
            or not url.hostname or url.fragment or url.port not in (443, None)
            or "\\" in value or not re.fullmatch(r"[a-zA-Z0-9.-]+", url.hostname)
            or (name == "SERVER_URL" and url.query)):
        raise SystemExit(f"Invalid {name}")
    return url


def fetch_public(url, path, max_bytes):
    # Pin a public address for this transfer and reject redirects.
    addresses = socket.getaddrinfo(url.hostname, 443, socket.AF_INET, socket.SOCK_STREAM)
    if not addresses or not all(ipaddress.ip_address(a[4][0]).is_global for a in addresses):
        raise SystemExit("Branding host must resolve to a public address")
    status = subprocess.check_output([
        "curl", "--silent", "--show-error", "--fail", "--noproxy", "*",
        "--proto", "=https", "--max-time", "20", "--max-filesize", str(max_bytes),
        "--user-agent", "Mozilla/5.0",
        "--resolve", f"{url.hostname}:443:{addresses[0][4][0]}",
        "--output", str(path), "--write-out", "%{http_code}", "--", url.geturl(),
    ])
    if status != b"200":
        raise SystemExit("Branding download did not return HTTP 200")


def png(url, path):
    fetch_public(url, path, 4194304)
    with path.open("rb") as file:
        header = file.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise SystemExit("A PNG logo is required")
    width, height = struct.unpack(">II", header[16:24])
    if not (0 < width <= 4096 and 0 < height <= 4096):
        raise SystemExit("Invalid logo dimensions")


def workspace_brand(server, temp):
    file = temp / "mobile-brand-config.json"
    url = server._replace(path=server.path.rstrip("/") + "/api/flutter/v1/mobile/config")
    try:
        fetch_public(url, file, 262144)
        data = json.loads(file.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except (OSError, ValueError, subprocess.CalledProcessError, SystemExit):
        return {}


def artwork(url, platform, server):
    temp = Path(os.environ["RUNNER_TEMP"])
    path = temp / "branding-logo.png"
    brand = workspace_brand(server, temp)
    light = brand.get("logo_light_url")
    dark = brand.get("logo_dark_url")
    icon = brand.get("app_icon_url")
    # The builder input is the fallback for servers without branding variants.
    light_url = https("logo_light_url", light) if light else (
        https("logo_url", dark or icon) if dark or icon else url
    )
    icon_url = https("app_icon_url", icon) if icon else light_url
    png(icon_url, path)
    assets = Path("assets/branding")
    light_path = assets / "workspace-logo-light.png"
    if light_url == icon_url:
        shutil.copyfile(path, light_path)
    else:
        png(light_url, light_path)
    dark_path = assets / "workspace-logo-dark.png"
    if dark and https("logo_dark_url", dark) != light_url:
        png(https("logo_dark_url", dark), dark_path)
    else:
        shutil.copyfile(light_path, dark_path)
    config = Path(os.environ["RUNNER_TEMP"]) / "branding.yaml"
    targets = {
        "android": (
            "  android: ic_launcher\n  ios: false\n"
            "  adaptive_icon_background: '#0A0D1C'\n"
            f"  adaptive_icon_foreground: {json.dumps(path.as_posix())}\n"
            "  adaptive_icon_foreground_inset: 24\n"
        ),
        "ios": "  android: false\n  ios: true\n  remove_alpha_ios: true\n",
        "windows": (
            "  android: false\n  ios: false\n  windows:\n"
            f"    generate: true\n    image_path: {json.dumps(path.as_posix())}\n"
            "    icon_size: 256\n"
        ),
    }
    config.write_text(
        f"flutter_launcher_icons:\n{targets[platform]}  image_path: {json.dumps(path.as_posix())}\n",
        encoding="utf-8",
    )


def native_name(platform):
    name = os.environ["APP_NAME"]
    if platform == "android":
        strings = Path("android/app/src/main/res/values/strings.xml")
        resources = ElementTree.parse(strings)
        label = resources.find("./string[@name='app_name']")
        if label is None:
            raise SystemExit("Android app_name resource was not found")
        escaped = "".join("\\" + char if char in "\\\"'" else char for char in name)
        label.text = f'"{escaped}"'
        resources.write(strings, encoding="utf-8", xml_declaration=True)
    elif platform == "ios":
        plist = Path("ios/Runner/Info.plist")
        values = plistlib.loads(plist.read_bytes())
        values["CFBundleDisplayName"] = name
        values["CFBundleName"] = name
        plist.write_bytes(plistlib.dumps(values, sort_keys=False))
        project = Path("ios/Runner.xcodeproj/project.pbxproj")
        source = project.read_text(encoding="utf-8")
        source, replacements = re.subn(
            r"(PRODUCT_BUNDLE_IDENTIFIER = )com\.zoomnearby\.perfexMobile",
            lambda match: match[1] + os.environ["PACKAGE_ID"], source,
        )
        if replacements == 0:
            raise SystemExit("iOS bundle identifier was not found")
        project.write_text(source, encoding="utf-8")
    elif platform == "windows":
        runner = Path("windows/runner/main.cpp")
        source = runner.read_text(encoding="utf-8")
        wide_name = "".join(
            json.dumps(char)[1:-1] if ord(char) < 128
            else f"\\u{ord(char):04x}" if ord(char) <= 0xFFFF
            else f"\\U{ord(char):08x}"
            for char in name
        )
        source, replacements = re.subn(
            r'window\.Create\(L"perfex_mobile",',
            lambda _: f'window.Create(L"{wide_name}",', source,
        )
        if replacements == 0:
            raise SystemExit("Windows runner title was not found")
        runner.write_text(source, encoding="utf-8")


if __name__ == "__main__":
    platform = os.environ.get("BUILD_PLATFORM", "android")
    if platform not in {"android", "ios", "windows"}:
        raise SystemExit("Invalid BUILD_PLATFORM")
    checked("BUILD_ID", r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
    name = os.environ["APP_NAME"]
    if (not 1 <= len(name) <= 80 or name != name.strip()
            or name.casefold() in {"gradle", "app", "flutter"}
            or any(unicodedata.category(char).startswith("C")
                   or unicodedata.category(char) in {"Zl", "Zp"} for char in name)):
        raise SystemExit("Invalid APP_NAME")
    package_id = checked("PACKAGE_ID", r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+")
    if platform == "ios" and "_" in package_id:
        raise SystemExit("An iOS bundle identifier cannot contain underscores")
    checked("BUILD_TYPE", r"apk|aab")
    if checked("SPLIT_APKS", r"true|false") == "true" and os.environ["BUILD_TYPE"] != "apk":
        raise SystemExit("Per-architecture builds require APK output")
    checked("ACCENT_COLOR", r"#[a-fA-F0-9]{6}")
    checked("VERSION", r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\+[1-9]\d{0,9}")
    if int(os.environ["VERSION"].split("+")[1]) > 2100000000:
        raise SystemExit("Android version code exceeds the Play limit")
    server = https("SERVER_URL")
    logo = https("LOGO_URL")
    if sys.argv[1:] == ["--artwork"]:
        artwork(logo, platform, server)
        native_name(platform)
