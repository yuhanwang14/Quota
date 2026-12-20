#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import subprocess
import sys

MAX_SHA256_FILE_SIZE = 4096
SHA256_LINE_RE = re.compile(r"([0-9A-Fa-f]{64})[ \t]+(.+?)[ \t]*")
NEWLINE_SPLIT_RE = re.compile(r"\r\n|[\n\r\x0b\x0c\x85\u2028\u2029]")


def parse_version(raw: str) -> tuple[int, ...] | None:
    trimmed = raw.strip()
    if trimmed.startswith("v"):
        trimmed = trimmed[1:]
    if not trimmed:
        return None
    parts = trimmed.split(".")
    parsed: list[int] = []
    for part in parts:
        if not part or not (part.isascii() and part.isdigit()):
            return None
        parsed.append(int(part))
    while len(parsed) > 1 and parsed[-1] == 0:
        parsed.pop()
    return tuple(parsed)


def parse_sha256_file(raw_bytes: bytes, expected_asset_name: str) -> str | None:
    if len(raw_bytes) > MAX_SHA256_FILE_SIZE:
        return None
    try:
        text = raw_bytes.decode("utf-8")
    except UnicodeDecodeError:
        return None
    lines = [line for line in NEWLINE_SPLIT_RE.split(text) if line.strip()]
    if len(lines) != 1:
        return None
    match = SHA256_LINE_RE.fullmatch(lines[0])
    if match is None:
        return None
    digest = match.group(1).lower()
    file_name = match.group(2)
    if file_name != expected_asset_name:
        return None
    return digest


def verify_sha256_against_file(sha_bytes: bytes, dmg_path: str, version: str) -> tuple[bool, str]:
    expected_name = f"Quota-{version}.dmg"
    expected_digest = parse_sha256_file(sha_bytes, expected_name)
    if expected_digest is None:
        return (
            False,
            f"Error: existing {expected_name}.sha256 failed updater checksum format validation (must be single-line UTF-8 <= {MAX_SHA256_FILE_SIZE} bytes matching {expected_name}); resolve Release v{version} manually.",
        )
    hasher = hashlib.sha256()
    with open(dmg_path, "rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            hasher.update(chunk)
    actual_digest = hasher.hexdigest().lower()
    if actual_digest != expected_digest:
        return (
            False,
            f"Error: SHA-256 mismatch for {expected_name} (checksum asset expects {expected_digest}, DMG digest is {actual_digest}). Refusing to publish or overwrite; resolve Release v{version} manually.",
        )
    return (True, f"Verified SHA-256 checksum for {expected_name}: {actual_digest}")


def should_mark_latest(version: str, releases: list[object]) -> bool:
    target = parse_version(version)
    if target is None:
        raise ValueError(f"Invalid release version: {version!r}")
    published: list[tuple[int, ...]] = []
    for rel in releases:
        if not isinstance(rel, dict):
            continue
        if rel.get("draft", False) or rel.get("prerelease", False):
            continue
        tag_name = rel.get("tag_name")
        if not isinstance(tag_name, str):
            continue
        parsed = parse_version(tag_name)
        if parsed is not None:
            published.append(parsed)
    if not published:
        return True
    return target >= max(published)


def find_release_for_tag(releases: list[object], tag_name: str) -> dict[str, object] | None:
    matches = [r for r in releases if isinstance(r, dict) and r.get("tag_name") == tag_name]
    if len(matches) > 1:
        raise RuntimeError(f"Multiple releases found for {tag_name}; resolve manually.")
    return matches[0] if matches else None


def inspect_release_assets(release_data: dict[str, object] | None, version: str) -> dict[str, object]:
    if release_data is None:
        return {
            "release_exists": False,
            "is_draft": False,
            "target_commitish": None,
            "dmg_present": False,
            "sha_present": False,
            "dmg_asset_url": None,
            "sha_asset_url": None,
            "is_complete": False,
            "needs_build": True,
        }
    assets = release_data.get("assets")
    if not isinstance(assets, list):
        raise RuntimeError(f"Release v{version} returned malformed assets metadata; resolve manually.")

    dmg_name = f"Quota-{version}.dmg"
    sha_name = f"Quota-{version}.dmg.sha256"

    def inspect_asset(target_name: str) -> tuple[bool, str | None]:
        matches = [a for a in assets if isinstance(a, dict) and a.get("name") == target_name]
        if len(matches) > 1:
            raise RuntimeError(
                f"Duplicate asset {target_name} found on Release v{version}; manual cleanup required before republishing."
            )
        if not matches:
            return (False, None)
        asset = matches[0]
        state = asset.get("state")
        size = asset.get("size")
        if state != "uploaded" or not (isinstance(size, int) and not isinstance(size, bool) and size > 0):
            raise RuntimeError(
                f"Existing asset {target_name} on Release v{version} is invalid (state={state!r}, size={size!r}); manual cleanup required, refusing to overwrite or delete."
            )
        url = asset.get("url")
        if not isinstance(url, str) or not url:
            raise RuntimeError(f"Existing asset {target_name} on Release v{version} is missing API URL; resolve manually.")
        return (True, url)

    dmg_present, dmg_asset_url = inspect_asset(dmg_name)
    sha_present, sha_asset_url = inspect_asset(sha_name)
    is_draft = bool(release_data.get("draft", False))
    target_commitish = release_data.get("target_commitish")
    if not isinstance(target_commitish, str) or not target_commitish:
        target_commitish = None
    is_complete = (not is_draft) and dmg_present and sha_present
    return {
        "release_exists": True,
        "is_draft": is_draft,
        "target_commitish": target_commitish,
        "dmg_present": dmg_present,
        "sha_present": sha_present,
        "dmg_asset_url": dmg_asset_url,
        "sha_asset_url": sha_asset_url,
        "is_complete": is_complete,
        "needs_build": not dmg_present,
    }


def evaluate_guard(
    mode: str,
    version: str,
    sha: str,
    asset_info: dict[str, object],
    is_latest: bool,
    tag_commit: str | None,
    main_commit: str | None,
) -> tuple[bool, int, str]:
    if asset_info["is_complete"]:
        return (
            False,
            0,
            f"Release v{version} already exists with uploaded non-empty Quota-{version}.dmg and Quota-{version}.dmg.sha256. Stopping without error.",
        )
    if tag_commit is not None and tag_commit != sha:
        return (
            False,
            1,
            f"Error: tag v{version} already exists at {tag_commit}, which differs from current commit {sha}. Manually rerun the workflow on tag commit {tag_commit}.",
        )
    if asset_info["is_draft"]:
        draft_target = asset_info.get("target_commitish")
        if draft_target != sha:
            origin_desc = draft_target if draft_target else "<unknown>"
            return (
                False,
                1,
                f"Error: existing draft Release v{version} originates from commit/target {origin_desc}, which differs from current commit {sha}. Refusing to reuse draft or assets; manual cleanup or rerunning on {origin_desc} is required.",
            )
    if tag_commit is not None:
        return (
            True,
            0,
            f"Tag v{version} points to {sha} with missing or incomplete release. Continuing recovery (latest={'true' if is_latest else 'false'}).",
        )
    if asset_info["is_draft"]:
        return (
            True,
            0,
            f"Draft Release v{version} matches commit {sha}. Continuing recovery (latest={'true' if is_latest else 'false'}).",
        )
    if main_commit != sha:
        return (
            False,
            0,
            f"main moved past {sha} (origin/main is {main_commit}). The run for the newer commit publishes v{version}.",
        )
    return (
        True,
        0,
        f"Release v{version} is ready to publish from {sha} (latest={'true' if is_latest else 'false'}).",
    )


def run_cmd(args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, capture_output=True, text=True, check=False)


def fetch_all_releases() -> list[object]:
    proc = run_cmd(
        ["gh", "api", "--paginate", "--slurp", "repos/{owner}/{repo}/releases?per_page=100"]
    )
    if proc.returncode != 0:
        combined = f"{proc.stderr}\n{proc.stdout}".strip()
        raise RuntimeError(f"Error listing GitHub Releases: {combined}")
    pages = json.loads(proc.stdout)
    releases: list[object] = []
    if isinstance(pages, list):
        for entry in pages:
            if isinstance(entry, list):
                releases.extend(entry)
            elif isinstance(entry, dict):
                releases.append(entry)
    return releases


def resolve_remote_tag_commit(version: str) -> str | None:
    ls_proc = run_cmd(
        ["git", "ls-remote", "--tags", "origin", f"refs/tags/v{version}", f"refs/tags/v{version}^{{}}"]
    )
    if ls_proc.returncode != 0:
        raise RuntimeError(f"Error listing remote tag v{version}: {ls_proc.stderr.strip()}")
    if not ls_proc.stdout.strip():
        return None
    fetch_proc = run_cmd(
        ["git", "fetch", "--quiet", "--force", "origin", f"refs/tags/v{version}:refs/tags/v{version}"]
    )
    if fetch_proc.returncode != 0:
        raise RuntimeError(f"Error fetching tag v{version}: {fetch_proc.stderr.strip()}")
    rev_proc = run_cmd(["git", "rev-parse", f"v{version}^{{commit}}"])
    if rev_proc.returncode != 0:
        raise RuntimeError(f"Error resolving tag v{version}: {rev_proc.stderr.strip()}")
    return rev_proc.stdout.strip()


def resolve_origin_main_commit() -> str:
    fetch_proc = run_cmd(["git", "fetch", "--quiet", "origin", "main"])
    if fetch_proc.returncode != 0:
        raise RuntimeError(f"Error fetching origin/main: {fetch_proc.stderr.strip()}")
    rev_proc = run_cmd(["git", "rev-parse", "origin/main"])
    if rev_proc.returncode != 0:
        raise RuntimeError(f"Error resolving origin/main: {rev_proc.stderr.strip()}")
    return rev_proc.stdout.strip()


def write_env_file(path: str, action: str, asset_info: dict[str, object], is_latest: bool) -> None:
    lines = [
        f"ACTION={action}",
        f"RELEASE_EXISTS={'true' if asset_info['release_exists'] else 'false'}",
        f"IS_DRAFT={'true' if asset_info['is_draft'] else 'false'}",
        f"IS_LATEST={'true' if is_latest else 'false'}",
        f"DMG_PRESENT={'true' if asset_info['dmg_present'] else 'false'}",
        f"SHA_PRESENT={'true' if asset_info['sha_present'] else 'false'}",
        f"DMG_ASSET_URL={asset_info['dmg_asset_url'] or ''}",
        f"SHA_ASSET_URL={asset_info['sha_asset_url'] or ''}",
    ]
    with open(path, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")


def run_self_test() -> int:
    import os
    import tempfile

    assert parse_version("v1.2.0") == (1, 2)
    assert parse_version("1.2.2") == (1, 2, 2)
    assert parse_version("v1.2.10") > parse_version("1.2.2")
    assert parse_version("bad-tag") is None

    valid_hex = "a" * 64
    assert parse_sha256_file(f"{valid_hex}  Quota-1.2.2.dmg\n".encode("utf-8"), "Quota-1.2.2.dmg") == valid_hex
    assert parse_sha256_file(f"\r\n{valid_hex.upper()}\tQuota-1.2.2.dmg  \r\n\r\n".encode("utf-8"), "Quota-1.2.2.dmg") == valid_hex
    assert parse_sha256_file(f"{valid_hex}  Quota-1.2.1.dmg\n".encode("utf-8"), "Quota-1.2.2.dmg") is None
    assert parse_sha256_file(f"{valid_hex} Quota-1.2.2.dmg\nextra line\n".encode("utf-8"), "Quota-1.2.2.dmg") is None
    assert parse_sha256_file(f"  {valid_hex}  Quota-1.2.2.dmg\n".encode("utf-8"), "Quota-1.2.2.dmg") is None
    assert parse_sha256_file(b"\xff\xfe", "Quota-1.2.2.dmg") is None
    assert parse_sha256_file(f"{valid_hex}  Quota-1.2.2.dmg".encode("utf-8") + b" " * 4096, "Quota-1.2.2.dmg") is None

    with tempfile.TemporaryDirectory() as tmp_dir:
        dmg_path = os.path.join(tmp_dir, "Quota-1.2.2.dmg")
        payload = b"synthetic-dmg-content"
        with open(dmg_path, "wb") as fh:
            fh.write(payload)
        actual_hex = hashlib.sha256(payload).hexdigest()
        ok, _ = verify_sha256_against_file(f"{actual_hex}  Quota-1.2.2.dmg\n".encode("utf-8"), dmg_path, "1.2.2")
        assert ok is True
        ok, msg = verify_sha256_against_file(f"{'b' * 64}  Quota-1.2.2.dmg\n".encode("utf-8"), dmg_path, "1.2.2")
        assert ok is False and "mismatch" in msg
        ok, msg = verify_sha256_against_file(f"{actual_hex}  Quota-1.2.2.dmg\n{actual_hex}  other.dmg\n".encode("utf-8"), dmg_path, "1.2.2")
        assert ok is False and "format validation" in msg

    valid_dmg = {"name": "Quota-1.2.2.dmg", "state": "uploaded", "size": 1024, "url": "https://api.github.com/assets/1"}
    valid_sha = {"name": "Quota-1.2.2.dmg.sha256", "state": "uploaded", "size": 80, "url": "https://api.github.com/assets/2"}

    complete = inspect_release_assets({"draft": False, "target_commitish": "sha-old", "assets": [valid_dmg, valid_sha]}, "1.2.2")
    assert complete["is_complete"] is True and complete["needs_build"] is False

    draft_complete = inspect_release_assets({"draft": True, "target_commitish": "sha-a", "assets": [valid_dmg, valid_sha]}, "1.2.2")
    assert draft_complete["is_complete"] is False and draft_complete["is_draft"] is True and draft_complete["needs_build"] is False and draft_complete["target_commitish"] == "sha-a"

    draft_only_dmg = inspect_release_assets({"draft": True, "target_commitish": "sha-a", "assets": [valid_dmg]}, "1.2.2")
    assert draft_only_dmg["dmg_present"] is True and draft_only_dmg["sha_present"] is False and draft_only_dmg["needs_build"] is False

    only_dmg = inspect_release_assets({"draft": False, "target_commitish": "sha-old", "assets": [valid_dmg]}, "1.2.2")
    assert only_dmg["dmg_present"] is True and only_dmg["sha_present"] is False and only_dmg["needs_build"] is False

    only_sha = inspect_release_assets({"draft": False, "target_commitish": "sha-old", "assets": [valid_sha]}, "1.2.2")
    assert only_sha["dmg_present"] is False and only_sha["sha_present"] is True and only_sha["needs_build"] is True

    empty_draft_a = inspect_release_assets({"draft": True, "target_commitish": "sha-a", "assets": []}, "1.2.2")
    assert empty_draft_a["needs_build"] is True and empty_draft_a["release_exists"] is True

    empty_draft_missing_target = inspect_release_assets({"draft": True, "assets": [valid_dmg]}, "1.2.2")
    assert empty_draft_missing_target["target_commitish"] is None

    absent = inspect_release_assets(None, "1.2.2")
    assert absent["needs_build"] is True and absent["release_exists"] is False

    for bad_assets in (
        [{"name": "Quota-1.2.2.dmg", "state": "uploaded", "size": 0, "url": "https://api.github.com/assets/1"}],
        [{"name": "Quota-1.2.2.dmg", "state": "starter", "size": 1024, "url": "https://api.github.com/assets/1"}],
        [{"name": "Quota-1.2.2.dmg.sha256", "state": "uploaded", "size": 0, "url": "https://api.github.com/assets/2"}],
        [valid_dmg, valid_dmg],
    ):
        failed = False
        try:
            inspect_release_assets({"draft": False, "assets": bad_assets}, "1.2.2")
        except RuntimeError:
            failed = True
        assert failed

    repo_releases = [
        {"tag_name": "v1.2.0", "draft": False, "prerelease": False},
        {"tag_name": "v1.3.0", "draft": False, "prerelease": False},
        {"tag_name": "v1.4.0", "draft": True, "prerelease": False},
        {"tag_name": "v1.5.0", "draft": False, "prerelease": True},
        {"tag_name": "notes-only", "draft": False, "prerelease": False},
    ]
    assert should_mark_latest("1.2.2", repo_releases) is False
    assert should_mark_latest("1.3.0", repo_releases) is True
    assert should_mark_latest("1.3.1", repo_releases) is True
    assert should_mark_latest("1.0.0", []) is True

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-old", only_dmg, False, "sha-old", "sha-new")
    assert should_pub is True and code == 0 and "latest=false" in msg

    should_pub, code, msg = evaluate_guard("preupload", "1.2.2", "sha-old", only_dmg, False, "sha-old", "sha-new")
    assert should_pub is True and code == 0 and "latest=false" in msg

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-new", absent, False, "sha-old", "sha-new")
    assert should_pub is False and code == 1 and "sha-old" in msg and "Manually rerun" in msg

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-b", draft_only_dmg, True, None, "sha-b")
    assert should_pub is False and code == 1 and "sha-a" in msg and "sha-b" in msg

    should_pub, code, msg = evaluate_guard("preupload", "1.2.2", "sha-b", draft_complete, True, None, "sha-b")
    assert should_pub is False and code == 1 and "sha-a" in msg and "sha-b" in msg

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-b", empty_draft_missing_target, True, None, "sha-b")
    assert should_pub is False and code == 1 and "<unknown>" in msg

    should_pub, code, msg = evaluate_guard("preupload", "1.2.2", "sha-a", draft_only_dmg, True, None, "sha-b")
    assert should_pub is True and code == 0 and "Draft Release" in msg

    should_pub, code, msg = evaluate_guard("preupload", "1.2.2", "sha-old", absent, True, None, "sha-new")
    assert should_pub is False and code == 0 and "main moved past" in msg

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-old", absent, True, None, "sha-new")
    assert should_pub is False and code == 0 and "main moved past" in msg

    should_pub, code, msg = evaluate_guard("precheck", "1.2.2", "sha-new", absent, True, None, "sha-new")
    assert should_pub is True and code == 0 and "latest=true" in msg

    should_pub, code, msg = evaluate_guard("preupload", "1.2.2", "sha-old", complete, False, "sha-old", "sha-old")
    assert should_pub is False and code == 0 and "Stopping without error" in msg

    print("release-guard self-test PASSED")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--self-test", action="store_true")
    subparsers = parser.add_subparsers(dest="mode")
    for mode_name in ("precheck", "preupload"):
        sub = subparsers.add_parser(mode_name)
        sub.add_argument("--version", required=True)
        sub.add_argument("--sha", required=True)
        sub.add_argument("--github-output")
        sub.add_argument("--env-out")
    verify_sub = subparsers.add_parser("verify-sha256")
    verify_sub.add_argument("--sha-file", required=True)
    verify_sub.add_argument("--dmg-file", required=True)
    verify_sub.add_argument("--version", required=True)

    args = parser.parse_args()
    if args.self_test:
        return run_self_test()
    if args.mode == "verify-sha256":
        try:
            with open(args.sha_file, "rb") as fh:
                sha_bytes = fh.read(MAX_SHA256_FILE_SIZE + 1)
            ok, message = verify_sha256_against_file(sha_bytes, args.dmg_file, args.version)
        except Exception as exc:
            print(f"Error: {exc}", file=sys.stderr)
            return 1
        print(message, file=sys.stdout if ok else sys.stderr)
        return 0 if ok else 1
    if args.mode not in ("precheck", "preupload"):
        parser.print_help(sys.stderr)
        return 2

    try:
        releases = fetch_all_releases()
        release_data = find_release_for_tag(releases, f"v{args.version}")
        asset_info = inspect_release_assets(release_data, args.version)
        is_latest = should_mark_latest(args.version, releases)
        tag_commit = None if asset_info["is_complete"] else resolve_remote_tag_commit(args.version)
        main_commit = None
        if (
            not asset_info["is_complete"]
            and tag_commit is None
            and not asset_info["is_draft"]
        ):
            main_commit = resolve_origin_main_commit()
    except Exception as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1

    should_publish, code, message = evaluate_guard(
        mode=args.mode,
        version=args.version,
        sha=args.sha,
        asset_info=asset_info,
        is_latest=is_latest,
        tag_commit=tag_commit,
        main_commit=main_commit,
    )
    print(message, file=sys.stderr if code != 0 else sys.stdout)
    if code != 0:
        return code

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as fh:
            fh.write(f"should_release={'true' if should_publish else 'false'}\n")
            fh.write(f"needs_build={'true' if (should_publish and asset_info['needs_build']) else 'false'}\n")
    if args.env_out:
        write_env_file(
            path=args.env_out,
            action="publish" if should_publish else "skip",
            asset_info=asset_info,
            is_latest=is_latest,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
