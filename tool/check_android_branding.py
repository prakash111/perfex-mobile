"""Read the packaged application's metadata using Android SDK badging."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile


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
    icons = re.findall(r"^application-icon-(\d+):'(res/[^']+)'$", report, re.MULTILINE)
    icons.sort(key=lambda entry: int(entry[0]), reverse=True)
    icon = icons[0][1] if icons else None
    if label != os.environ["APP_NAME"]:
        raise SystemExit(f"APK label mismatch: expected {os.environ['APP_NAME']!r}, found {label!r}")
    if not package or package[1] != os.environ["PACKAGE_ID"]:
        raise SystemExit("APK package identifier mismatch")
    with zipfile.ZipFile(apk) as archive:
        if icon is None or icon not in archive.namelist():
            raise SystemExit("APK launcher icon is missing")
        preview = next(
            (path for _, path in icons if path.lower().endswith((".png", ".webp"))),
            None,
        )
        if preview is None:
            preview = next((
                path for density in ("xxxhdpi", "xxhdpi", "xhdpi", "hdpi", "mdpi")
                for path in archive.namelist()
                if re.fullmatch(rf"res/mipmap-{density}(?:-v\d+)?/ic_launcher\.(?:png|webp)", path)
            ), None)
        # Newer SDKs report only the adaptive XML, and Android can shorten
        # packaged resource paths. Use the generated raster for the same icon.
        if preview is not None:
            raster = archive.read(preview)
        else:
            generated = Path("android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png")
            raster = generated.read_bytes() if generated.is_file() else (
                Path(os.environ["RUNNER_TEMP"]) / "branding-logo.png"
            ).read_bytes()

    output = Path(output)
    png = subprocess.check_output(
        ["convert", "-", "-resize", "96x96", "-strip", "PNG32:-"], input=raster,
    )
    output.with_name("icon.png").write_bytes(png)
    print(f"application-label:'{label}'")
    print(f"package: name='{package[1]}'")
    print(f"application-icon:'{icon}'")
    output.write_text(json.dumps({"app_name": label, "package_id": package[1],
                                       "icon_resource": icon}, ensure_ascii=False) + "\n",
                            encoding="utf-8")


if __name__ == "__main__":
    verify()
