#!/usr/bin/env python3
"""Build, brand, sign, verify, and atomically install Casper.app from Ghostty."""

from __future__ import annotations

import argparse
from dataclasses import dataclass
import hashlib
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BUNDLE_ID = "com.ulfschulze.casper"
APP_NAME = "Casper"
BUNDLED_THEME_NAMES = ("Casper Dark", "Casper Light")
STALE_GHOSTTY_APP_PREFIX = "/Applications/Ghostty.app"
LOCKED_INSTALL_TEAM_ID = "D3WB9BJRRB"
DEST_APP = Path("/Applications/Casper.app")
LSREGISTER_PATH = Path(
    "/System/Library/Frameworks/CoreServices.framework/Frameworks/"
    "LaunchServices.framework/Support/lsregister"
)
CORE_INPUT_PATHS = ("src", "pkg", "build.zig", "build.zig.zon")
ICON_SIZES = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]


@dataclass(frozen=True)
class SigningSpec:
    entitlements: Path
    identity: str
    expected_team_id: str
    allow_adhoc: bool


@dataclass(frozen=True)
class BundleStampSpec:
    icns_path: Path
    commit_sha: str
    themes_source_dir: Path | None = None


def run(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    capture: bool = False,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        text=True,
        capture_output=capture,
        check=True,
    )


def clean_xcode_env() -> dict[str, str]:
    return {
        "HOME": os.environ["HOME"],
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
    }


def compute_core_fingerprint(repo_root: Path) -> str:
    digest = hashlib.sha256()
    for rel in CORE_INPUT_PATHS:
        rev = subprocess.run(
            ["git", "-C", str(repo_root), "rev-parse", f"HEAD:{rel}"],
            text=True,
            capture_output=True,
            check=True,
        ).stdout.strip()
        digest.update(f"{rel}:{rev}\n".encode("utf-8"))
    dirty = subprocess.run(
        ["git", "-C", str(repo_root), "diff", "--", *CORE_INPUT_PATHS],
        text=True,
        capture_output=True,
        check=True,
    ).stdout
    digest.update(dirty.encode("utf-8"))
    return digest.hexdigest()


def ensure_xcframework(repo_root: Path, *, rebuild_core: bool) -> None:
    xcframework = repo_root / "macos" / "GhosttyKit.xcframework"
    stamp_file = repo_root / "macos" / "build" / ".casper-core-fingerprint"
    current_fp = compute_core_fingerprint(repo_root)
    recorded_fp = stamp_file.read_text().strip() if stamp_file.is_file() else ""

    if not rebuild_core and xcframework.exists():
        if recorded_fp == current_fp:
            return

    print("==> Building native ReleaseFast GhosttyKit.xcframework...")
    run(
        [
            "zig",
            "build",
            "-Doptimize=ReleaseFast",
            "-Dxcframework-target=native",
            "-Demit-macos-app=false",
        ],
        cwd=repo_root,
    )
    stamp_file.parent.mkdir(parents=True, exist_ok=True)
    stamp_file.write_text(f"{current_fp}\n")


def generate_icns(source_png: Path, out_icns: Path) -> None:
    if not source_png.is_file():
        raise FileNotFoundError(f"Missing Casper icon source PNG: {source_png}")
    with tempfile.TemporaryDirectory(prefix="casper-iconset-") as tmpdir:
        iconset = Path(tmpdir) / "Casper.iconset"
        iconset.mkdir()
        for px, filename in ICON_SIZES:
            run(
                [
                    "sips",
                    "-z",
                    str(px),
                    str(px),
                    str(source_png),
                    "--out",
                    str(iconset / filename),
                ],
                capture=True,
            )
        run(["iconutil", "-c", "icns", str(iconset), "-o", str(out_icns)], capture=True)


def build_xcode_app(
    repo_root: Path,
    *,
    configuration: str,
    team_id: str,
) -> Path:
    macos_dir = repo_root / "macos"
    build_dir = macos_dir / "build"
    cmd = [
        "xcodebuild",
        "-project",
        str(macos_dir / "Ghostty.xcodeproj"),
        "-scheme",
        "Ghostty",
        "-configuration",
        configuration,
        "-arch",
        "arm64",
        f"SYMROOT={build_dir}",
        f"PRODUCT_BUNDLE_IDENTIFIER={BUNDLE_ID}",
        f"INFOPLIST_KEY_CFBundleDisplayName={APP_NAME}",
    ]
    if team_id:
        cmd.extend(
            [
                f"DEVELOPMENT_TEAM={team_id}",
                "CODE_SIGN_STYLE=Automatic",
                "CODE_SIGN_IDENTITY=Apple Development",
            ]
        )
    cmd.append("build")

    print(f"==> Building macOS app ({configuration}, arm64)...")
    run(cmd, cwd=macos_dir, env=clean_xcode_env())

    built_app = build_dir / configuration / "Ghostty.app"
    if not built_app.is_dir():
        raise FileNotFoundError(f"Expected built app at {built_app}")
    return built_app


def read_codesign_metadata(app_path: Path) -> tuple[str, str]:
    proc = run(["codesign", "-dvv", str(app_path)], capture=True)
    authority = ""
    team_id = ""
    for line in proc.stderr.splitlines():
        if line.startswith("Authority=") and not authority:
            authority = line.split("=", 1)[1].strip()
        elif line.startswith("TeamIdentifier="):
            team_id = line.split("=", 1)[1].strip()
    return authority, team_id


def rewrite_service_titles(info: dict[str, object]) -> None:
    services = info.get("NSServices")
    if not isinstance(services, list):
        return
    for service in services:
        if not isinstance(service, dict):
            continue
        menu_item = service.get("NSMenuItem")
        if isinstance(menu_item, dict) and isinstance(menu_item.get("default"), str):
            menu_item["default"] = menu_item["default"].replace("Ghostty", APP_NAME)


def rewrite_usage_descriptions(info: dict[str, object]) -> None:
    for key, value in list(info.items()):
        if key.endswith("UsageDescription") and isinstance(value, str):
            info[key] = value.replace("Ghostty", APP_NAME)


def stamp_info_plist(plist_path: Path, commit_sha: str) -> None:
    with plist_path.open("rb") as fh:
        info = plistlib.load(fh)

    info["CFBundleIdentifier"] = BUNDLE_ID
    info["CFBundleName"] = APP_NAME
    info["CFBundleDisplayName"] = APP_NAME
    info["CFBundleIconFile"] = APP_NAME
    info["SUEnableAutomaticChecks"] = False
    info["GhosttyCommit"] = commit_sha
    info.pop("CFBundleIconName", None)
    info.pop("NSDockTilePlugIn", None)
    info.pop("SUPublicEDKey", None)
    rewrite_service_titles(info)
    rewrite_usage_descriptions(info)

    with plist_path.open("wb") as fh:
        plistlib.dump(info, fh, fmt=plistlib.FMT_XML)


def install_bundled_themes(themes_source_dir: Path, resources_dir: Path) -> None:
    target_themes_dir = resources_dir / "ghostty" / "themes"
    target_themes_dir.mkdir(parents=True, exist_ok=True)
    for name in BUNDLED_THEME_NAMES:
        source_file = themes_source_dir / name
        if not source_file.is_file():
            raise FileNotFoundError(f"Missing Casper theme file: {source_file}")
        shutil.copy2(source_file, target_themes_dir / name)


def stamp_casper_bundle(
    source_app: Path,
    dest_app: Path,
    stamp: BundleStampSpec,
) -> None:
    if dest_app.exists():
        shutil.rmtree(dest_app)
    run(["ditto", str(source_app), str(dest_app)])

    resources_dir = dest_app / "Contents" / "Resources"
    shutil.copy2(stamp.icns_path, resources_dir / f"{APP_NAME}.icns")
    ghostty_icns = resources_dir / "Ghostty.icns"
    if ghostty_icns.exists():
        ghostty_icns.unlink()

    if stamp.themes_source_dir is not None:
        install_bundled_themes(stamp.themes_source_dir, resources_dir)

    dock_plugin = dest_app / "Contents" / "PlugIns" / "DockTilePlugin.plugin"
    if dock_plugin.exists():
        shutil.rmtree(dock_plugin)

    stamp_info_plist(dest_app / "Contents" / "Info.plist", stamp.commit_sha)
    unregister_from_launch_services(
        source_app / "Contents" / "Frameworks" / "Sparkle.framework" / "Versions" / "B" / "Updater.app"
    )
    unregister_from_launch_services(source_app)
    # Remove the unstamped Xcode output bundle so its embedded DockTilePlugin.plugin
    # cannot linger on disk and trigger macOS Background/Login Item notifications.
    if source_app != dest_app and source_app.exists():
        shutil.rmtree(source_app)


def verify_codesign_identity(app_path: Path, spec: SigningSpec) -> None:
    _, actual_team = read_codesign_metadata(app_path)
    if spec.expected_team_id:
        if actual_team != spec.expected_team_id:
            raise RuntimeError(
                f"Expected TeamIdentifier={spec.expected_team_id}, got '{actual_team}'"
            )
        return

    is_adhoc = actual_team in ("", "not set")
    if is_adhoc and not spec.allow_adhoc:
        raise RuntimeError(
            "Refusing ad-hoc signed Casper.app "
            f"(pass CASPER_TEAM_ID={LOCKED_INSTALL_TEAM_ID} or --allow-adhoc with --build-only)"
        )


def verify_bundle_plist(app_path: Path) -> None:
    with (app_path / "Contents" / "Info.plist").open("rb") as fh:
        info = plistlib.load(fh)
    if info.get("CFBundleIdentifier") != BUNDLE_ID:
        raise RuntimeError(f"Unexpected CFBundleIdentifier: {info.get('CFBundleIdentifier')}")
    if info.get("SUEnableAutomaticChecks") is not False:
        raise RuntimeError("SUEnableAutomaticChecks must be false in Casper.app")


def sign_and_verify_bundle(app_path: Path, spec: SigningSpec) -> None:
    sign_identity = spec.identity or "-"
    sign_cmd = [
        "codesign",
        "--force",
        "--sign",
        sign_identity,
        "--entitlements",
        str(spec.entitlements),
        "--timestamp=none",
    ]
    if sign_identity != "-":
        sign_cmd.extend(["--options", "runtime"])
    sign_cmd.append(str(app_path))

    run(sign_cmd)
    run(["codesign", "--verify", "--deep", "--strict", "--verbose=1", str(app_path)], capture=True)
    verify_codesign_identity(app_path, spec)
    verify_bundle_plist(app_path)


def is_casper_running() -> bool:
    script = (
        'ObjC.import("AppKit"); '
        f'$.NSRunningApplication.runningApplicationsWithBundleIdentifier("{BUNDLE_ID}").count'
    )
    proc = subprocess.run(
        ["osascript", "-l", "JavaScript", "-e", script],
        text=True,
        capture_output=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Unable to query whether Casper is running (rc={proc.returncode}): {proc.stderr.strip()}"
        )
    raw_count = proc.stdout.strip()
    if not raw_count.isdigit():
        raise RuntimeError(f"Unexpected running-state response for Casper: '{raw_count}'")
    return int(raw_count) > 0


def quit_running_casper(*, timeout_seconds: float = 8.0) -> None:
    proc = subprocess.run(
        ["osascript", "-e", f'tell application id "{BUNDLE_ID}" to quit'],
        text=True,
        capture_output=True,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"Failed to request Casper quit (rc={proc.returncode}): {proc.stderr.strip()}"
        )
    deadline = time.monotonic() + timeout_seconds
    while time.monotonic() < deadline:
        if not is_casper_running():
            return
        time.sleep(0.25)
    raise RuntimeError(
        "Casper is still running after quit timeout (quit may have been cancelled); "
        "aborting installation to preserve the existing app."
    )


def restore_backup(dest_app: Path, backup: Path) -> None:
    if not backup.exists():
        return
    if dest_app.exists():
        shutil.rmtree(dest_app)
    backup.rename(dest_app)


def rollback_swap(dest_app: Path, backup: Path) -> None:
    try:
        restore_backup(dest_app, backup)
    except Exception as restore_err:
        raise RuntimeError(
            f"Install failed and rollback could not restore {backup}: {restore_err}"
        ) from restore_err


def _remove_tree_if_exists(path: Path) -> None:
    if path.exists():
        shutil.rmtree(path, ignore_errors=True)


def _recover_failed_swap(
    dest_app: Path,
    backup: Path,
    *,
    moved_old: bool,
    installed_new: bool,
) -> None:
    if moved_old:
        rollback_swap(dest_app, backup)
    elif installed_new:
        _remove_tree_if_exists(dest_app)


def swap_and_verify_bundle(staging: Path, dest_app: Path, backup: Path) -> None:
    if backup.exists():
        raise RuntimeError(f"Refusing to overwrite existing backup path: {backup}")

    moved_old = False
    installed_new = False
    try:
        if dest_app.exists():
            dest_app.rename(backup)
            moved_old = True
        staging.rename(dest_app)
        installed_new = True
        run(["codesign", "--verify", "--deep", "--strict", str(dest_app)], capture=True)
    except Exception:
        _recover_failed_swap(dest_app, backup, moved_old=moved_old, installed_new=installed_new)
        raise

    if moved_old:
        _remove_tree_if_exists(backup)


def register_with_launch_services(app_path: Path) -> None:
    if LSREGISTER_PATH.is_file():
        subprocess.run([str(LSREGISTER_PATH), "-f", str(app_path)], capture_output=True)


def unregister_from_launch_services(app_path: Path) -> None:
    if LSREGISTER_PATH.is_file() and app_path.exists():
        subprocess.run([str(LSREGISTER_PATH), "-u", str(app_path)], capture_output=True)


def ensure_not_running_inside_casper() -> None:
    if os.environ.get("__CFBundleIdentifier") == BUNDLE_ID:
        raise RuntimeError(
            "Refusing to install from inside a running Casper window (quitting Casper would "
            "terminate this installer). Run scripts/install-casper.sh from Terminal.app or another terminal."
        )


def _scrub_ghostty_paths(raw: str) -> str | None:
    parts = [p for p in raw.split(":") if not p.startswith(STALE_GHOSTTY_APP_PREFIX)]
    return ":".join(parts) if any(parts) else None


def clean_launch_env(env: dict[str, str]) -> dict[str, str]:
    drop_keys = {"GHOSTTY_RESOURCES_DIR", "GHOSTTY_BIN_DIR", "TERMINFO"}
    cleaned = {k: v for k, v in env.items() if k not in drop_keys}
    for key in ("PATH", "MANPATH", "XDG_DATA_DIRS"):
        raw = cleaned.get(key)
        if not raw or STALE_GHOSTTY_APP_PREFIX not in raw:
            continue
        scrubbed = _scrub_ghostty_paths(raw)
        if scrubbed is not None:
            cleaned[key] = scrubbed
        elif key != "PATH":
            cleaned.pop(key, None)
    return cleaned


def atomic_install_app(built_casper: Path, dest_app: Path, *, relaunch: bool) -> None:
    ensure_not_running_inside_casper()
    was_running = is_casper_running()

    backup_parent = Path(
        tempfile.mkdtemp(prefix=f".{APP_NAME}.backup.", dir=str(dest_app.parent))
    )
    backup = backup_parent / f"{APP_NAME}.app"
    try:
        with tempfile.TemporaryDirectory(
            prefix=f".{APP_NAME}.stage.", dir=str(dest_app.parent)
        ) as stage_parent:
            staging = Path(stage_parent) / f"{APP_NAME}.app"
            run(["ditto", str(built_casper), str(staging)])
            run(["codesign", "--verify", "--deep", "--strict", str(staging)], capture=True)
            unregister_from_launch_services(staging)
            if was_running:
                quit_running_casper()
            swap_and_verify_bundle(staging, dest_app, backup)
    finally:
        if not backup.exists():
            shutil.rmtree(backup_parent, ignore_errors=True)

    register_with_launch_services(dest_app)
    if relaunch or was_running:
        run(["open", "-a", str(dest_app)], env=clean_launch_env(dict(os.environ)))


def git_commit_sha(repo_root: Path) -> str:
    proc = subprocess.run(
        ["git", "-C", str(repo_root), "rev-parse", "--short=9", "HEAD"],
        text=True,
        capture_output=True,
    )
    return proc.stdout.strip() if proc.returncode == 0 else "dev"


def validate_build_only_signing(args: argparse.Namespace) -> None:
    if args.team_id or args.allow_adhoc:
        return
    raise ValueError(
        f"set CASPER_TEAM_ID={LOCKED_INSTALL_TEAM_ID} (or pass --allow-adhoc with --build-only)"
    )


def validate_install_signing(args: argparse.Namespace) -> None:
    if args.allow_adhoc and not args.team_id:
        raise ValueError(
            "--allow-adhoc is restricted to --build-only; installing to /Applications/Casper.app "
            f"requires CASPER_TEAM_ID={LOCKED_INSTALL_TEAM_ID}."
        )
    if args.team_id != LOCKED_INSTALL_TEAM_ID:
        raise ValueError(
            f"Installing to {DEST_APP} requires locked CASPER_TEAM_ID={LOCKED_INSTALL_TEAM_ID} "
            f"(got '{args.team_id or 'empty'}')."
        )


def validate_signing_args(args: argparse.Namespace) -> None:
    if args.build_only:
        validate_build_only_signing(args)
    else:
        validate_install_signing(args)


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Build, sign, and install Casper.app into /Applications/Casper.app.",
    )
    parser.add_argument(
        "--rebuild-core",
        action="store_true",
        help="Force rebuilding GhosttyKit.xcframework via zig build.",
    )
    parser.add_argument(
        "--configuration",
        default=os.environ.get("CASPER_CONFIG", "ReleaseLocal"),
        help="Xcode configuration (default: ReleaseLocal).",
    )
    parser.add_argument(
        "--team-id",
        default=os.environ.get("CASPER_TEAM_ID", ""),
        help=f"Apple Developer Team ID for stable TCC signing (install requires {LOCKED_INSTALL_TEAM_ID}).",
    )
    parser.add_argument(
        "--allow-adhoc",
        action="store_true",
        default=os.environ.get("CASPER_ALLOW_ADHOC") == "1",
        help="Allow ad-hoc signing (permitted only with --build-only).",
    )
    parser.add_argument(
        "--build-only",
        action="store_true",
        help="Build, brand, sign, and verify without installing to /Applications/Casper.app.",
    )
    parser.add_argument(
        "--relaunch",
        action="store_true",
        help="Launch /Applications/Casper.app after installing.",
    )
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    try:
        validate_signing_args(args)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2

    if not args.build_only:
        ensure_not_running_inside_casper()

    repo_root = Path(__file__).resolve().parent.parent
    ensure_xcframework(repo_root, rebuild_core=args.rebuild_core)

    built_ghostty = build_xcode_app(
        repo_root,
        configuration=args.configuration,
        team_id=args.team_id,
    )
    authority, resolved_team = read_codesign_metadata(built_ghostty)
    if args.team_id and resolved_team != args.team_id:
        raise RuntimeError(
            f"Xcode signed with TeamIdentifier='{resolved_team}', expected '{args.team_id}'"
        )

    out_casper = repo_root / "macos" / "build" / args.configuration / f"{APP_NAME}.app"
    spec = SigningSpec(
        entitlements=repo_root / "macos" / "GhosttyReleaseLocal.entitlements",
        identity=authority if args.team_id else "-",
        expected_team_id=args.team_id,
        allow_adhoc=args.allow_adhoc,
    )
    icon_png = repo_root / "macos" / "Casper" / "CasperIcon.png"
    themes_dir = repo_root / "macos" / "Casper" / "Themes"

    with tempfile.TemporaryDirectory(prefix="casper-icns-") as tmpdir:
        icns_path = Path(tmpdir) / f"{APP_NAME}.icns"
        generate_icns(icon_png, icns_path)
        stamp_casper_bundle(
            built_ghostty,
            out_casper,
            BundleStampSpec(
                icns_path=icns_path,
                commit_sha=git_commit_sha(repo_root),
                themes_source_dir=themes_dir,
            ),
        )

    sign_and_verify_bundle(out_casper, spec)
    print(f"==> Verified signed bundle: {out_casper} (TeamIdentifier={resolved_team or 'adhoc'})")

    if args.build_only:
        return 0

    atomic_install_app(out_casper, DEST_APP, relaunch=args.relaunch)
    print(f"==> Installed {DEST_APP}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
