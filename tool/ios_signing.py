"""Install a single iOS signing identity and verify the IPA exported by Xcode."""
import base64
import binascii
from datetime import datetime, timezone
import hashlib
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import shutil
import subprocess
import sys


TEMP = Path(os.environ["RUNNER_TEMP"]) / "perfex-ios-signing"
KEYCHAIN = TEMP / "signing.keychain-db"
PROJECT = Path("ios/Runner.xcodeproj/project.pbxproj")


def security(*args):
    return subprocess.run(
        ["security", *args], capture_output=True, check=True,
    ).stdout


def profile_locations(uuid):
    for folder in ("Developer/Xcode/UserData/Provisioning Profiles", "MobileDevice/Provisioning Profiles"):
        yield Path.home() / "Library" / folder / f"{uuid}.mobileprovision"


def validate_profile(profile, bundle):
    uuid = profile.get("UUID", "")
    teams = profile.get("TeamIdentifier", [])
    expiry = profile.get("ExpirationDate")
    entitlements = profile.get("Entitlements", {})
    allowed_ids = {f"{prefix}.{bundle}" for prefix in profile.get("ApplicationIdentifierPrefix", [])}
    if (not re.fullmatch(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", uuid)
            or len(teams) != 1 or not re.fullmatch(r"[A-Z0-9]{10}", teams[0])
            or "iOS" not in profile.get("Platform", [])
            or not isinstance(expiry, datetime)
            or expiry.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc)):
        raise ValueError("An unexpired iOS provisioning profile is required.")
    if entitlements.get("application-identifier") not in allowed_ids:
        raise ValueError("The iOS provisioning profile must match the exact bundle identifier.")
    if profile.get("ProvisionsAllDevices"):
        method = "enterprise"
    elif not profile.get("ProvisionedDevices"):
        method = "app-store-connect"
    elif entitlements.get("get-task-allow"):
        method = "debugging"
    else:
        method = "release-testing"
    return uuid, teams[0], method


def prepare():
    build = re.fullmatch(r"perfex-([a-f0-9]{32})", os.environ["BUILD_ID"])
    bundle = os.environ["PACKAGE_ID"]
    mode = os.environ["IOS_SIGNING"]
    if mode == "uploaded" and build and os.environ["SIGNING_NAMESPACE"] == build[1].upper():
        source = "UPLOADED"
    elif mode == "default" and not os.environ["SIGNING_NAMESPACE"]:
        source = "DEFAULT"
    else:
        raise ValueError("Invalid iOS signing source.")
    password = os.environ[f"{source}_PASSWORD"]
    certificate = base64.b64decode(os.environ[f"{source}_CERTIFICATE"], validate=True)
    provisioning = base64.b64decode(os.environ[f"{source}_PROFILE"], validate=True)
    if not password or not certificate or not provisioning:
        raise ValueError("The selected iOS signing credentials are incomplete.")

    TEMP.mkdir(mode=0o700)
    cert_file = TEMP / "distribution.p12"
    profile_file = TEMP / "application.mobileprovision"
    cert_file.write_bytes(certificate)
    profile_file.write_bytes(provisioning)
    profile = plistlib.loads(security("cms", "-D", "-i", str(profile_file)))
    uuid, team, method = validate_profile(profile, bundle)

    keychain_password = secrets.token_hex(32)
    security("create-keychain", "-p", keychain_password, str(KEYCHAIN))
    security("unlock-keychain", "-p", keychain_password, str(KEYCHAIN))
    security("set-keychain-settings", "-lut", "3600", str(KEYCHAIN))
    previous = shlex.split(security("list-keychains", "-d", "user").decode())
    security("list-keychains", "-d", "user", "-s", str(KEYCHAIN), *previous)
    security("import", str(cert_file), "-P", password, "-k", str(KEYCHAIN),
             "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    cert_file.unlink()
    security("set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", keychain_password, str(KEYCHAIN))
    identities = set(re.findall(r"\b[A-F0-9]{40}\b", security("find-identity", "-v", "-p", "codesigning", str(KEYCHAIN)).decode()))
    allowed = {hashlib.sha1(item).hexdigest().upper() for item in profile.get("DeveloperCertificates", [])}
    matched = identities & allowed
    if len(matched) != 1:
        raise ValueError("The certificate must contain one signing identity authorized by the iOS profile.")
    identity = matched.pop()

    (TEMP / "profile-uuid").write_text(uuid, encoding="utf-8")
    (TEMP / "identity").write_text(identity, encoding="utf-8")
    for path in profile_locations(uuid):
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(profile_file, path)

    # Set the Runner target only. CocoaPods targets must not inherit this provisioning profile.
    target = re.compile(rf"(\s+PRODUCT_BUNDLE_IDENTIFIER = {re.escape(bundle)};)")
    settings = (
        f'\n\t\t\t\t"CODE_SIGN_IDENTITY[sdk=iphoneos*]" = "{identity}";'
        f'\n\t\t\t\tCODE_SIGN_STYLE = Manual;'
        f'\n\t\t\t\tDEVELOPMENT_TEAM = {team};'
        f'\n\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "{uuid}";'
    )
    source, count = target.subn(lambda match: settings + match[1], PROJECT.read_text(encoding="utf-8"))
    if count != 3:
        raise ValueError("The iOS Runner target is missing a signing configuration.")
    PROJECT.write_text(source, encoding="utf-8")
    (TEMP / "ExportOptions.plist").write_bytes(plistlib.dumps({
        "method": method,
        "signingStyle": "manual",
        "teamID": team,
        "signingCertificate": identity,
        "provisioningProfiles": {bundle: uuid},
        "manageAppVersionAndBuildNumber": False,
    }))


def verify():
    ipas = list(Path("build/ios/ipa").glob("*.ipa"))
    if len(ipas) != 1:
        raise ValueError("Xcode did not export exactly one signed IPA.")
    extracted = TEMP / "exported"
    subprocess.run(["ditto", "-x", "-k", str(ipas[0]), str(extracted)], check=True, capture_output=True)
    apps = list((extracted / "Payload").glob("*.app"))
    if len(apps) != 1:
        raise ValueError("The IPA does not contain one iOS app.")
    app = apps[0].resolve()
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info.get("CFBundleIdentifier") != os.environ["PACKAGE_ID"]:
        raise ValueError("The exported IPA does not match the requested bundle identifier.")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True, capture_output=True)
    subprocess.run(["codesign", "-d", "--extract-certificates", str(app)], cwd=TEMP, check=True, capture_output=True)
    identity = (TEMP / "identity").read_text(encoding="utf-8")
    if hashlib.sha1((TEMP / "codesign0").read_bytes()).hexdigest().upper() != identity:
        raise ValueError("The exported IPA did not use the selected signing identity.")
    distribution = Path("build/distribution")
    distribution.mkdir(exist_ok=True)
    shutil.copyfile(ipas[0], distribution / "perfex-ios-signed.ipa")
    print(f"iOS signature and bundle identifier verified. IPA size: {ipas[0].stat().st_size} bytes.")


def cleanup():
    subprocess.run(["security", "delete-keychain", str(KEYCHAIN)], capture_output=True)
    uuid_file = TEMP / "profile-uuid"
    if uuid_file.exists():
        for path in profile_locations(uuid_file.read_text(encoding="utf-8")):
            path.unlink(missing_ok=True)
    if TEMP.exists():
        shutil.rmtree(TEMP)


if __name__ == "__main__":
    try:
        os.umask(0o077)
        {"prepare": prepare, "verify": verify, "cleanup": cleanup}[sys.argv[1]]()
    except binascii.Error:
        raise SystemExit("Could not decode the selected iOS signing files.") from None
    except (plistlib.InvalidFileException, OSError, subprocess.SubprocessError, KeyError, TypeError):
        raise SystemExit("iOS signing failed. Check the certificate password, profile and bundle identifier.") from None
    except ValueError as error:
        raise SystemExit(str(error)) from None
