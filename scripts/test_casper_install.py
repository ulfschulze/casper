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


if __name__ == "__main__":
    unittest.main()
