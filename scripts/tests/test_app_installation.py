import importlib.util
from pathlib import Path
import plistlib
import shutil
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("install_app", Path(__file__).resolve().parents[1] / "install-app.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class AppInstallationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name).resolve()
        self.source = root / "build/TypeSwitch.app"
        self.destination = root / "Applications/TypeSwitch.app"
        self.signatures = {}
        self.requirements = {}
        self.commands = []
        self.running = False
        self.bad_copy = False
        for app, version in ((self.source, "2"), (self.destination, "1")):
            (app / "Contents").mkdir(parents=True)
            (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "com.dmvishnyak.typeswitch", "CFBundleExecutable": "TypeSwitch",
                "CFBundleVersion": version,
            }))
            (app / "marker").write_text(version)
            self.signatures[str(app)] = "release"
            self.requirements[str(app)] = "release"
        self.run_patch = patch.object(installer, "run", side_effect=self.run_command)
        self.run_patch.start()
        self.addCleanup(self.run_patch.stop)
        running_patch = patch.object(installer, "is_running", side_effect=lambda _: self.running)
        running_patch.start()
        self.addCleanup(running_patch.stop)

    def run_command(self, *args):
        self.commands.append(args)
        app = str(args[-1])
        if args[0] == "ditto":
            shutil.copytree(args[1], args[2])
            self.signatures[args[2]] = "adhoc" if self.bad_copy else self.signatures[args[1]]
            self.requirements[args[2]] = self.requirements[args[1]]
        elif args[1:3] == ("-d", "--verbose=2"):
            channel = self.signatures[app]
            if channel == "release":
                return "Authority=Developer ID Application: Example\nTeamIdentifier=QNXZ898ZAB\n"
            if channel == "other-team":
                return "Authority=Developer ID Application: Other\nTeamIdentifier=OTHERTEAM\n"
            if channel == "development":
                return "Authority=Apple Development: Example\nTeamIdentifier=QNXZ898ZAB\n"
            return "Signature=adhoc\nTeamIdentifier=not set\n"
        elif args[1:3] == ("-d", "-r-"):
            return "designated => " + self.requirements[app] + "\n"
        elif any(arg.startswith("-R=") for arg in args):
            expected = next(arg[3:] for arg in args if arg.startswith("-R="))
            if self.requirements[app] != expected:
                raise installer.InstallationError("requirement mismatch")
        return ""

    def assert_preserved(self):
        self.assertEqual((self.destination / "marker").read_text(), "1")
        self.assertFalse(any(args[0] == "ditto" for args in self.commands))

    def test_same_identity_update_is_staged_and_installed(self):
        installer.install(self.source, self.destination)
        self.assertEqual((self.destination / "marker").read_text(), "2")
        self.assertTrue(any(args[0] == "ditto" for args in self.commands))
        self.assertFalse(list(self.destination.parent.glob(".typeswitch-install-*")))

    def test_development_certificate_cannot_replace_daily_release(self):
        self.signatures[str(self.source)] = "development"
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination)
        self.assert_preserved()

    def test_ad_hoc_and_another_team_are_refused(self):
        for signature in ("adhoc", "other-team"):
            with self.subTest(signature=signature):
                self.signatures[str(self.source)] = signature
                with self.assertRaises(installer.InstallationError):
                    installer.install(self.source, self.destination)
                self.assert_preserved()

    def test_changed_requirement_is_refused_before_replacement(self):
        self.requirements[str(self.source)] = "another identity"
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination)
        self.assert_preserved()

    def test_development_bundle_cannot_target_daily_app(self):
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination, development=True)
        self.assert_preserved()

    def test_wrong_metadata_preserves_existing_app(self):
        (self.source / "Contents/Info.plist").write_bytes(plistlib.dumps({"CFBundleIdentifier": "wrong"}))
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination)
        self.assert_preserved()

    def test_running_app_is_never_overwritten(self):
        self.running = True
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination)
        self.assert_preserved()

    def test_invalid_staged_copy_preserves_installed_app(self):
        self.bad_copy = True
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, self.destination)
        self.assertEqual((self.destination / "marker").read_text(), "1")

    def test_app_started_during_staging_is_preserved(self):
        with patch.object(installer, "is_running", side_effect=[False, True]):
            with self.assertRaises(installer.InstallationError):
                installer.install(self.source, self.destination)
        self.assertEqual((self.destination / "marker").read_text(), "1")

    def test_failed_final_rename_restores_previous_app(self):
        rename = Path.rename
        def fail_staged(path, target):
            if path.name == "TypeSwitch.app" and path.parent.name.startswith(".typeswitch-install-"):
                raise OSError("fixture rename failure")
            return rename(path, target)
        with patch.object(Path, "rename", fail_staged), self.assertRaises(OSError):
            installer.install(self.source, self.destination)
        self.assertEqual((self.destination / "marker").read_text(), "1")

    def test_failed_rollback_keeps_backup_for_recovery(self):
        rename = Path.rename
        def fail_move_and_rollback(path, target):
            if path.parent.name.startswith(".typeswitch-install-"):
                raise OSError("fixture volume failure")
            return rename(path, target)
        with patch.object(Path, "rename", fail_move_and_rollback), self.assertRaises(OSError):
            installer.install(self.source, self.destination)
        backups = list(self.destination.parent.glob(".typeswitch-install-*/previous.app/marker"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), "1")

    def test_symlink_cannot_redirect_update(self):
        link = self.destination.parent / "Alias.app"
        link.symlink_to(self.destination)
        with self.assertRaises(installer.InstallationError):
            installer.install(self.source, link)
        self.assert_preserved()


if __name__ == "__main__":
    unittest.main()
