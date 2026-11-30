#!/usr/bin/env python3
"""Install a signed app without silently invalidating its macOS privacy identity."""

import argparse
import fcntl
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile


RELEASE_TEAM_ID = "QNXZ898ZAB"


class InstallationError(Exception):
    pass


def run(*args: str) -> str:
    result = subprocess.run(args, capture_output=True, text=True)
    if result.returncode:
        raise InstallationError(f"{args[0]} failed:\n{result.stdout}{result.stderr}")
    return result.stdout + result.stderr


def verify_signature(app: Path, development: bool) -> None:
    run("codesign", "--verify", "--deep", "--strict", str(app))
    signature = run("codesign", "-d", "--verbose=2", str(app))
    if not re.search(r"^Authority=", signature, re.MULTILINE):
        raise InstallationError("Installation requires a certificate signature. Ad-hoc signatures cannot preserve privacy grants across builds.")
    if not development and (
        "Authority=Developer ID Application:" not in signature
        or f"TeamIdentifier={RELEASE_TEAM_ID}\n" not in signature
    ):
        raise InstallationError("The daily app requires the existing release team's Developer ID Application signature. Use KeymapShift Dev for development builds.")


def requirement(app: Path) -> str:
    output = run("codesign", "-d", "-r-", str(app))
    for line in output.splitlines():
        if line.startswith("designated => "):
            return line.removeprefix("designated => ")
    raise InstallationError("Could not read the app's designated requirement; refusing to replace it.")


def verify_update(source: Path, installed: Path, development: bool) -> None:
    verify_signature(installed, development)
    try:
        # Evaluate requirements, rather than comparing text or binary hashes.
        # Both directions reject a different signer without relying on the
        # formatting of codesign's printed requirement.
        run("codesign", "--verify", "--strict", "-R=" + requirement(installed), str(source))
        run("codesign", "--verify", "--strict", "-R=" + requirement(source), str(installed))
    except InstallationError as error:
        raise InstallationError("Signing identity changed. The installed app was preserved to avoid losing Accessibility and Input Monitoring. Sign with its existing identity or install the separate development app.") from error


def is_running(app: Path) -> bool:
    pattern = "^" + re.escape(str(app / "Contents/MacOS")) + r"/(KeymapShift|TypeSwitch)([[:space:]]|$)"
    result = subprocess.run(["pgrep", "-f", pattern], capture_output=True, text=True)
    if result.returncode not in (0, 1):
        raise InstallationError("Could not check whether the installed app is running.")
    return result.returncode == 0


def verify_metadata(app: Path, bundle_id: str, executable: str = "KeymapShift") -> None:
    try:
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        raise InstallationError("Cannot read app metadata; installed app was preserved.") from error
    if info.get("CFBundleIdentifier") != bundle_id or info.get("CFBundleExecutable") != executable:
        raise InstallationError("App identity does not match the selected installation channel.")


def install(source: Path, destination: Path, development: bool = False) -> None:
    source = source.resolve()
    # Do not follow a destination symlink into another installation.
    if destination.is_symlink():
        raise InstallationError("The installation destination must not be a symlink.")
    destination = destination.resolve()
    name = "KeymapShift Dev.app" if development else "KeymapShift.app"
    bundle_id = "com.dmvishnyak.typeswitch.dev" if development else "com.dmvishnyak.typeswitch"
    if destination.name != name or source == destination:
        raise InstallationError(f"Use a separate {name} destination for this channel.")
    verify_metadata(source, bundle_id)
    verify_signature(source, development)
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Serialize simultaneous installers without leaving a lock file in Applications.
    descriptor = os.open(destination.parent, os.O_RDONLY)
    try:
        fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        replace_installation(source, destination, bundle_id, development)
    finally:
        os.close(descriptor)


def replace_installation(source: Path, destination: Path, bundle_id: str, development: bool) -> None:
    legacy = destination.with_name("TypeSwitch Dev.app" if development else "TypeSwitch.app")
    if legacy.is_symlink() or destination.is_symlink():
        raise InstallationError("Refusing to replace a linked app.")
    if legacy.exists() and destination.exists():
        raise InstallationError("Both app names are installed. Quit them and move the unwanted copy aside first.")
    previous = legacy if legacy.exists() else destination
    executable = "TypeSwitch" if previous == legacy else "KeymapShift"
    if previous.exists():
        verify_metadata(previous, bundle_id, executable)
        verify_update(source, previous, development)
    if is_running(previous):
        raise InstallationError("Quit the installed app before updating it.")
    directory = Path(tempfile.mkdtemp(prefix=".keymapshift-install-", dir=destination.parent))
    staged = directory / destination.name
    backup = directory / "previous.app"
    completed = False
    try:
        run("ditto", str(source), str(staged))
        verify_signature(staged, development)
        verify_metadata(staged, bundle_id)
        if previous.exists():
            verify_update(staged, previous, development)
        if is_running(previous):
            raise InstallationError("The app started during staging. Quit it and retry.")
        if previous.exists():
            previous.rename(backup)
        try:
            staged.rename(destination)
            completed = True
        except OSError:
            if backup.exists():
                backup.rename(previous)
            raise
    finally:
        # Preserve the prior app if even rollback fails (for example, a volume
        # becomes unavailable). Never let temporary-directory cleanup erase it.
        if backup.exists() and not completed:
            print(f"Previous app preserved for recovery at {backup}")
        else:
            shutil.rmtree(directory)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path, nargs="?")
    parser.add_argument("--development", action="store_true")
    parser.add_argument("--verify-only", action="store_true", help="Validate the channel identity without installing.")
    args = parser.parse_args()
    try:
        if args.verify_only:
            verify_metadata(args.source, "com.dmvishnyak.typeswitch.dev" if args.development else "com.dmvishnyak.typeswitch")
            verify_signature(args.source, args.development)
        elif args.destination is None:
            parser.error("destination is required unless --verify-only is used")
        else:
            install(args.source, args.destination, args.development)
    except (InstallationError, OSError) as error:
        parser.exit(1, f"{error}\n")
    print(args.source if args.verify_only else args.destination)


if __name__ == "__main__":
    main()
