import os
from datetime import datetime, timedelta, timezone
from tempfile import gettempdir
from unittest import TestCase

os.environ.setdefault("RUNNER_TEMP", gettempdir())

from ios_signing import validate_profile


class ProvisioningProfileTest(TestCase):
    def setUp(self):
        self.bundle = "com.example.crm"
        self.entitlements = {"application-identifier": f"EXAMPLE123.{self.bundle}"}
        self.profile = {
            "UUID": "11111111-2222-3333-4444-555555555555",
            "TeamIdentifier": ["EXAMPLE123"],
            "ApplicationIdentifierPrefix": ["EXAMPLE123"],
            "ExpirationDate": datetime.now(timezone.utc) + timedelta(days=1),
            "Entitlements": self.entitlements,
            "Platform": ["iOS"],
        }

    def test_profile_selects_the_export_method(self):
        cases = [
            ({}, "app-store-connect"),
            ({"ProvisionsAllDevices": True}, "enterprise"),
            ({"ProvisionedDevices": ["fixture-device"]}, "release-testing"),
            ({
                "Entitlements": {**self.entitlements, "get-task-allow": True},
                "ProvisionedDevices": ["fixture-device"],
            }, "debugging"),
        ]
        for fields, method in cases:
            with self.subTest(method=method):
                self.assertEqual(validate_profile({**self.profile, **fields}, self.bundle)[-1], method)

    def test_rejects_wrong_bundle_and_wildcard(self):
        for bundle in ("com.other.crm", "*"):
            with self.subTest(bundle=bundle), self.assertRaisesRegex(ValueError, "exact bundle identifier"):
                self.entitlements["application-identifier"] = f"EXAMPLE123.{bundle}"
                validate_profile(self.profile, self.bundle)

    def test_rejects_expired_and_non_ios_profiles(self):
        for fields in ({"ExpirationDate": datetime(2000, 1, 1)}, {"Platform": ["OSX"]}):
            with self.subTest(fields=fields), self.assertRaisesRegex(ValueError, "unexpired iOS"):
                validate_profile({**self.profile, **fields}, self.bundle)
