"""Read the packaged application's metadata using Android SDK badging."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def value(report, name):
    match = re.search(rf"^{name}:'(.*)'$", report, re.MULTILINE)
    if not match:
        raise SystemExit(f"APK has no {name}")
    return match[1]


def verify():
    aapt, apk, output = sys.argv[1:]
    report = subprocess.check_output([aapt, "dump", "badging", apk], text=True,
                                     encoding="utf-8")
    label = value(report, "application-label")
    package = re.search(r"^package: name='([^']+)'", report, re.MULTILINE)
    icon = value(report, r"application-icon-\d+")
    if label != os.environ["APP_NAME"]:
        raise SystemExit(f"APK label mismatch: expected {os.environ['APP_NAME']!r}, found {label!r}")
    if not package or package[1] != os.environ["PACKAGE_ID"]:
        raise SystemExit("APK package identifier mismatch")
    if not icon.startswith("res/"):
        raise SystemExit("APK launcher icon is missing")
    print(f"application-label:'{label}'")
    print(f"package: name='{package[1]}'")
    print(f"application-icon:'{icon}'")
    Path(output).write_text(json.dumps({"app_name": label, "package_id": package[1],
                                       "icon_resource": icon}, ensure_ascii=False) + "\n",
                            encoding="utf-8")


if __name__ == "__main__":
    verify()
