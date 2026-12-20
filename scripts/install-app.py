#!/usr/bin/env python3
import argparse
import ctypes
import os
import plistlib
import shutil
import subprocess
import tempfile
from pathlib import Path


RENAME_SWAP = 2
RENAME_EXCL = 4
TARGET = Path("/Applications/Quota.app")


def rename(source: Path, target: Path, flags: int):
    operation = ctypes.CDLL(None, use_errno=True).renamex_np
    operation.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    operation.restype = ctypes.c_int
    if operation(os.fsencode(source), os.fsencode(target), flags):
        code = ctypes.get_errno()
        raise OSError(code, os.strerror(code), target)


def check_bundle(path: Path):
    info = path / "Contents/Info.plist"
    if path.is_symlink() or not path.is_dir() or info.is_symlink():
        raise ValueError(f"Expected a Quota app bundle at {path}")
    with info.open("rb") as stream:
        metadata = plistlib.load(stream)
    if metadata.get("CFBundleIdentifier") != "com.yuhanwang.quota" or metadata.get("CFBundleExecutable") != "Quota":
        raise ValueError(f"Unexpected app identity at {path}")


def verify(path: Path):
    check_bundle(path)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", path], check=True)


def install(source: Path, target: Path, replace: bool, validate=verify):
    existing = os.path.lexists(target)
    if existing:
        previous = target.lstat()
        if not replace:
            raise FileExistsError(f"{target} already exists. Use --install --replace to replace it.")
        check_bundle(target)
    verify(source)
    stage = Path(tempfile.mkdtemp(dir=target.parent, prefix=".Quota-install-"))
    staged = stage / target.name
    cleanup = True
    try:
        subprocess.run(["/usr/bin/ditto", "--norsrc", "--noextattr", source, staged], check=True)
        verify(staged)
        cleanup = False
        try:
            rename(staged, target, RENAME_SWAP if existing else RENAME_EXCL)
        except OSError:
            cleanup = True
            raise
        try:
            if existing and not os.path.samestat(previous, staged.lstat()):
                raise RuntimeError("The existing app changed during installation")
            validate(target)
        except BaseException:
            try:
                rename(target, staged, RENAME_SWAP if existing else RENAME_EXCL)
            except OSError as error:
                raise RuntimeError(f"Rollback failed. Inspect {stage} before continuing.") from error
            cleanup = True
            raise
        cleanup = True
    finally:
        if cleanup:
            shutil.rmtree(stage)


def self_test(source: Path):
    with tempfile.TemporaryDirectory() as directory:
        root = Path(directory)
        target = root / "Quota.app"
        install(source, target, False)
        identity = target.stat().st_ino
        try:
            install(source, target, False)
        except FileExistsError:
            pass
        else:
            raise AssertionError("Replaced a bundle without permission")

        def refuse(_path):
            raise ValueError("Simulated post-install check failure")

        try:
            install(source, target, True, validate=refuse)
        except ValueError as error:
            assert str(error) == "Simulated post-install check failure"
        else:
            raise AssertionError("Expected validation failure")
        assert target.stat().st_ino == identity
        verify(target)
        install(source, target, True)
        assert target.stat().st_ino != identity
        alias = root / "Alias.app"
        alias.symlink_to(target)
        try:
            install(source, alias, True)
        except ValueError:
            pass
        else:
            raise AssertionError("Replaced a symlink")
        assert alias.is_symlink()
        unrelated = root / "Other.app"
        unrelated.mkdir()
        try:
            install(source, unrelated, True)
        except FileNotFoundError:
            pass
        else:
            raise AssertionError("Replaced an unidentified app")
        assert unrelated.is_dir()
        assert not list(root.glob(".Quota-install-*"))
    print("Installer self-test passed")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--replace", action="store_true")
    modes.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    if args.self_test:
        self_test(args.source)
    else:
        install(args.source, TARGET, args.replace)
        print(f"Installed {TARGET}")


if __name__ == "__main__":
    main()
