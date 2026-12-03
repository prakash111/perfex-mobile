"""Validate App Builder inputs and prepare artwork on the release runner."""
import ipaddress
import os
from pathlib import Path
import re
import socket
import struct
import subprocess
import sys
from urllib.parse import urlsplit


def checked(name, pattern):
    value = os.environ[name]
    if not re.fullmatch(pattern, value, flags=re.ASCII):
        raise SystemExit(f"Invalid {name}")
    return value


def https(name):
    value = checked(name, r"[!-~]{1,2048}")
    url = urlsplit(value)
    if (url.scheme != "https" or url.username is not None or url.password is not None
            or not url.hostname or url.fragment or url.port not in (443, None)
            or "\\" in value or not re.fullmatch(r"[a-zA-Z0-9.-]+", url.hostname)
            or (name == "SERVER_URL" and url.query)):
        raise SystemExit(f"Invalid {name}")
    return url


def artwork(url):
    # Pin a public address for this transfer and reject redirects.
    addresses = socket.getaddrinfo(url.hostname, 443, socket.AF_INET, socket.SOCK_STREAM)
    if not addresses or not all(ipaddress.ip_address(a[4][0]).is_global for a in addresses):
        raise SystemExit("Logo host must resolve to a public address")
    path = Path(os.environ["RUNNER_TEMP"]) / "branding-logo.png"
    status = subprocess.check_output([
        "curl", "--silent", "--show-error", "--fail", "--noproxy", "*",
        "--proto", "=https", "--max-time", "20", "--max-filesize", "4194304",
        "--resolve", f"{url.hostname}:443:{addresses[0][4][0]}",
        "--output", str(path), "--write-out", "%{http_code}", "--", url.geturl(),
    ])
    if status != b"200":
        raise SystemExit("Logo download did not return HTTP 200")
    with path.open("rb") as file:
        header = file.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        raise SystemExit("A PNG logo is required")
    width, height = struct.unpack(">II", header[16:24])
    if not (0 < width <= 4096 and 0 < height <= 4096):
        raise SystemExit("Invalid logo dimensions")
    config = Path(os.environ["RUNNER_TEMP"]) / "branding.yaml"
    config.write_text(f"""flutter_launcher_icons:
  android: ic_launcher
  ios: false
  image_path: '{path}'
flutter_native_splash:
  android: true
  ios: false
  web: false
  color: '{os.environ["ACCENT_COLOR"]}'
  image: '{path}'
  android_12:
    color: '{os.environ["ACCENT_COLOR"]}'
    image: '{path}'
""")


if __name__ == "__main__":
    checked("BUILD_ID", r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
    checked("APP_NAME", r"[A-Za-z0-9][A-Za-z0-9 ._-]{0,49}")
    checked("PACKAGE_ID", r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+")
    checked("BUILD_TYPE", r"apk|aab")
    if checked("SPLIT_APKS", r"true|false") == "true" and os.environ["BUILD_TYPE"] != "apk":
        raise SystemExit("Per-architecture builds require APK output")
    checked("ACCENT_COLOR", r"#[a-fA-F0-9]{6}")
    checked("VERSION", r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)\+[1-9]\d{0,9}")
    if int(os.environ["VERSION"].split("+")[1]) > 2100000000:
        raise SystemExit("Android version code exceeds the Play limit")
    https("SERVER_URL")
    logo = https("LOGO_URL")
    if sys.argv[1:] == ["--artwork"]:
        artwork(logo)
