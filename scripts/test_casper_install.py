#!/usr/bin/env python3
"""Unit tests for Casper installer safety, quit handling, signing lock, and rollback."""

from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import casper_install


class CasperInstallTests(unittest.TestCase):
    def test_refuses_adhoc_or_wrong_team_for_install(self) -> None:
        with mock.patch.dict(os.environ, {"CASPER_TEAM_ID": "", "CASPER_ALLOW_ADHOC": ""}):
            args_adhoc = casper_install.parse_args(["--allow-adhoc"])
            with self.assertRaises(ValueError):
                casper_install.validate_signing_args(args_adhoc)

            args_wrong = casper_install.parse_args(["--team-id", "WRONGTEAM1"])
            with self.assertRaises(ValueError):
                casper_install.validate_signing_args(args_wrong)

            args_build_only = casper_install.parse_args(["--build-only", "--allow-adhoc"])
            casper_install.validate_signing_args(args_build_only)

            args_locked = casper_install.parse_args(["--team-id", casper_install.LOCKED_INSTALL_TEAM_ID])
            casper_install.validate_signing_args(args_locked)

    def test_refuses_running_from_inside_casper(self) -> None:
        with mock.patch.dict(os.environ, {"__CFBundleIdentifier": casper_install.BUNDLE_ID}):
            with self.assertRaises(RuntimeError):
                casper_install.ensure_not_running_inside_casper()

    def test_quit_timeout_aborts_instead_of_replacing(self) -> None:
        ok = subprocess.CompletedProcess(["osascript"], 0, stdout="", stderr="")
        with (
            mock.patch.object(casper_install.subprocess, "run", return_value=ok),
            mock.patch.object(casper_install, "is_casper_running", return_value=True),
        ):
            with self.assertRaises(RuntimeError):
                casper_install.quit_running_casper(timeout_seconds=0.05)

    def test_failed_running_query_raises(self) -> None:
        err = subprocess.CompletedProcess(["osascript"], 1, stdout="", stderr="denied")
        with mock.patch.object(casper_install.subprocess, "run", return_value=err):
            with self.assertRaises(RuntimeError):
                casper_install.is_casper_running()

        bad = subprocess.CompletedProcess(["osascript"], 0, stdout="nan", stderr="")
        with mock.patch.object(casper_install.subprocess, "run", return_value=bad):
            with self.assertRaises(RuntimeError):
                casper_install.is_casper_running()

        zero = subprocess.CompletedProcess(["osascript"], 0, stdout="0\n", stderr="")
        with mock.patch.object(casper_install.subprocess, "run", return_value=zero):
            self.assertFalse(casper_install.is_casper_running())

        one = subprocess.CompletedProcess(["osascript"], 0, stdout="1\n", stderr="")
        with mock.patch.object(casper_install.subprocess, "run", return_value=one):
            self.assertTrue(casper_install.is_casper_running())

    def test_failed_destination_verification_restores_old_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dest = root / "Casper.app"
            staging = root / "staging.app"
            backup = root / ".Casper.app.backup.test"

            dest.mkdir()
            (dest / "marker").write_text("old-version")
            staging.mkdir()
            (staging / "marker").write_text("new-version")

            with mock.patch.object(
                casper_install,
                "run",
                side_effect=subprocess.CalledProcessError(1, ["codesign"]),
            ):
                with self.assertRaises(subprocess.CalledProcessError):
                    casper_install.swap_and_verify_bundle(staging, dest, backup)

            self.assertTrue(dest.is_dir())
            self.assertEqual((dest / "marker").read_text(), "old-version")
            self.assertFalse(backup.exists())

    def test_failed_rollback_preserves_backup_directory(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dest = root / "Casper.app"
            staging = root / "staging.app"
            backup = root / ".Casper.app.backup.test"

            dest.mkdir()
            (dest / "marker").write_text("old-version")
            staging.mkdir()
            (staging / "marker").write_text("new-version")

            with (
                mock.patch.object(
                    casper_install,
                    "run",
                    side_effect=subprocess.CalledProcessError(1, ["codesign"]),
                ),
                mock.patch.object(
                    casper_install,
                    "restore_backup",
                    side_effect=OSError("competing dest"),
                ),
            ):
                with self.assertRaises(RuntimeError):
                    casper_install.swap_and_verify_bundle(staging, dest, backup)

            self.assertTrue(backup.is_dir())
            self.assertEqual((backup / "marker").read_text(), "old-version")

    def test_install_bundled_themes_copies_exact_bytes_and_preserves_upstream(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_themes = root / "src_themes"
            src_themes.mkdir()
            for name in casper_install.BUNDLED_THEME_NAMES:
                (src_themes / name).write_bytes(f"background = #0d151a\n# {name}\n".encode("utf-8"))

            resources = root / "Resources"
            upstream_dir = resources / "ghostty" / "themes"
            upstream_dir.mkdir(parents=True)
            upstream_theme = upstream_dir / "Catppuccin Frappe"
            upstream_theme.write_bytes(b"background = #303446\n")

            casper_install.install_bundled_themes(src_themes, resources)

            for name in casper_install.BUNDLED_THEME_NAMES:
                self.assertEqual(
                    (upstream_dir / name).read_bytes(),
                    (src_themes / name).read_bytes(),
                )
            self.assertEqual(upstream_theme.read_bytes(), b"background = #303446\n")

    def test_install_bundled_themes_fails_when_source_theme_missing(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src_themes = root / "src_themes"
            src_themes.mkdir()
            (src_themes / casper_install.BUNDLED_THEME_NAMES[0]).write_text("background = #0d151a\n")

            with self.assertRaises(FileNotFoundError):
                casper_install.install_bundled_themes(src_themes, root / "Resources")

    def test_main_stamps_themes_before_signing(self) -> None:
        events: list[str] = []
        with tempfile.TemporaryDirectory() as tmp:
            repo_root = Path(tmp).resolve()
            built_app = repo_root / "macos" / "build" / "ReleaseLocal" / "Ghostty.app"
            built_app.mkdir(parents=True)

            def fake_stamp(
                _src: Path,
                _dst: Path,
                stamp: casper_install.BundleStampSpec,
            ) -> None:
                self.assertEqual(stamp.themes_source_dir, repo_root / "macos" / "Casper" / "Themes")
                events.append("stamp")

            def fake_sign(_app: Path, _spec: casper_install.SigningSpec) -> None:
                events.append("sign")

            with (
                mock.patch.dict(os.environ, {"CASPER_TEAM_ID": "", "CASPER_ALLOW_ADHOC": ""}),
                mock.patch.object(casper_install, "__file__", str(repo_root / "scripts" / "casper_install.py")),
                mock.patch.object(casper_install, "ensure_xcframework"),
                mock.patch.object(casper_install, "build_xcode_app", return_value=built_app),
                mock.patch.object(casper_install, "read_codesign_metadata", return_value=("", "")),
                mock.patch.object(casper_install, "generate_icns"),
                mock.patch.object(casper_install, "stamp_casper_bundle", side_effect=fake_stamp),
                mock.patch.object(casper_install, "sign_and_verify_bundle", side_effect=fake_sign),
                mock.patch.object(casper_install, "git_commit_sha", return_value="abc123456"),
            ):
                rc = casper_install.main(["--build-only", "--allow-adhoc"])

            self.assertEqual(rc, 0)
            self.assertEqual(events, ["stamp", "sign"])

    def test_stamp_info_plist_rebrands_services_and_usage_descriptions(self) -> None:
        import plistlib

        with tempfile.TemporaryDirectory() as tmp:
            plist_path = Path(tmp) / "Info.plist"
            raw = {
                "CFBundleIdentifier": "com.mitchellh.ghostty",
                "NSAppleEventsUsageDescription": "A program running within Ghostty would like to use AppleScript.",
                "NSMicrophoneUsageDescription": "A program running within Ghostty would like to use your microphone.",
                "NSServices": [{"NSMenuItem": {"default": "New Ghostty Window Here"}}],
                "SUPublicEDKey": "stale-key",
            }
            with plist_path.open("wb") as fh:
                plistlib.dump(raw, fh, fmt=plistlib.FMT_XML)

            casper_install.stamp_info_plist(plist_path, "deadbeef1")

            with plist_path.open("rb") as fh:
                stamped = plistlib.load(fh)
            self.assertEqual(stamped["CFBundleIdentifier"], casper_install.BUNDLE_ID)
            self.assertEqual(stamped["CFBundleDisplayName"], "Casper")
            self.assertFalse(stamped["SUEnableAutomaticChecks"])
            self.assertNotIn("SUPublicEDKey", stamped)
            self.assertEqual(
                stamped["NSAppleEventsUsageDescription"],
                "A program running within Casper would like to use AppleScript.",
            )
            self.assertEqual(
                stamped["NSMicrophoneUsageDescription"],
                "A program running within Casper would like to use your microphone.",
            )
            self.assertEqual(
                stamped["NSServices"][0]["NSMenuItem"]["default"],
                "New Casper Window Here",
            )

    def test_stamp_casper_bundle_removes_source_app_and_dock_plugin(self) -> None:
        import plistlib

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root / "Ghostty.app"
            dst = root / "Casper.app"
            (src / "Contents" / "Resources").mkdir(parents=True)
            (src / "Contents" / "PlugIns" / "DockTilePlugin.plugin").mkdir(parents=True)
            (src / "Contents" / "Resources" / "Ghostty.icns").write_bytes(b"old")
            with (src / "Contents" / "Info.plist").open("wb") as fh:
                plistlib.dump({"CFBundleIdentifier": "com.mitchellh.ghostty"}, fh)
            icns = root / "Casper.icns"
            icns.write_bytes(b"new-icns")

            with mock.patch.object(casper_install, "unregister_from_launch_services") as mock_unreg:
                casper_install.stamp_casper_bundle(
                    src,
                    dst,
                    casper_install.BundleStampSpec(icns_path=icns, commit_sha="abc123456"),
                )

            mock_unreg.assert_any_call(
                src / "Contents" / "Frameworks" / "Sparkle.framework" / "Versions" / "B" / "Updater.app"
            )
            mock_unreg.assert_any_call(src)
            self.assertFalse(src.exists())
            self.assertTrue(dst.is_dir())
            self.assertFalse((dst / "Contents" / "PlugIns" / "DockTilePlugin.plugin").exists())
            self.assertFalse((dst / "Contents" / "Resources" / "Ghostty.icns").exists())
            self.assertEqual((dst / "Contents" / "Resources" / "Casper.icns").read_bytes(), b"new-icns")

    def test_swap_refuses_preexisting_backup_and_cleans_failed_first_install(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dest = root / "Casper.app"
            staging = root / "staging.app"
            backup = root / "backup.app"

            dest.mkdir()
            (dest / "marker").write_text("healthy")
            staging.mkdir()
            backup.mkdir()
            (backup / "marker").write_text("stale-backup")

            with self.assertRaises(RuntimeError):
                casper_install.swap_and_verify_bundle(staging, dest, backup)
            self.assertEqual((dest / "marker").read_text(), "healthy")

            # First install failure leaves no rejected bundle at destination.
            first_dest = root / "FreshCasper.app"
            fresh_backup = root / "fresh-backup.app"
            with mock.patch.object(
                casper_install,
                "run",
                side_effect=subprocess.CalledProcessError(1, ["codesign"]),
            ):
                with self.assertRaises(subprocess.CalledProcessError):
                    casper_install.swap_and_verify_bundle(staging, first_dest, fresh_backup)
            self.assertFalse(first_dest.exists())

    def test_clean_launch_env_strips_ghostty_vars_and_paths(self) -> None:
        raw = {
            "HOME": "/Users/ulf",
            "GHOSTTY_RESOURCES_DIR": "/Applications/Ghostty.app/Contents/Resources/ghostty",
            "GHOSTTY_BIN_DIR": "/Applications/Ghostty.app/Contents/MacOS",
            "TERMINFO": "/Applications/Ghostty.app/Contents/Resources/terminfo",
            "PATH": "/opt/homebrew/bin:/Applications/Ghostty.app/Contents/MacOS:/usr/bin",
            "MANPATH": ":/Applications/Ghostty.app/Contents/Resources/man",
            "XDG_DATA_DIRS": "/usr/local/share:/Applications/Ghostty.app/Contents/Resources",
        }
        cleaned = casper_install.clean_launch_env(raw)
        self.assertNotIn("GHOSTTY_RESOURCES_DIR", cleaned)
        self.assertNotIn("GHOSTTY_BIN_DIR", cleaned)
        self.assertNotIn("TERMINFO", cleaned)
        self.assertEqual(cleaned["PATH"], "/opt/homebrew/bin:/usr/bin")
        self.assertNotIn("MANPATH", cleaned)
        self.assertEqual(cleaned["XDG_DATA_DIRS"], "/usr/local/share")


if __name__ == "__main__":
    unittest.main()
