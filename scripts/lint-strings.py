#!/usr/bin/env python3
import contextlib
import io
import json
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
import argparse

ALLOWED_LEGACY_LITERALS: frozenset[str] = frozenset(
    {
        "周",
        "月",
        "日",
        "原生",
        "池",
        "槽",
        "槽1",
        "槽2",
        "Claude 与 GPT",
        "自定义",
        "子窗口",
        "窗口",
        "[已隐藏]",
        "本地路径",
        "失败",
        "错误",
        "报错",
        "异常",
        "超时",
        "拒绝",
        "权限",
        "不存在",
        "找不到",
        "未找到",
        "无法",
        "不能",
        "不可用",
        "不可读",
        "不可写",
        "被取消",
        "已退出",
        "退出码",
        "状态码",
        "说明",
        "原因",
        "警告",
        "无权",
    }
)


@dataclass(frozen=True)
class StringViolation:
    line: int
    col: int
    text: str


def _normalize_newlines(text: str) -> str:
    return text.replace("\r\n", "\n").replace("\r", "\n")


def is_han(ch: str) -> bool:
    code = ord(ch)
    return (
        0x3400 <= code <= 0x4DBF
        or 0x4E00 <= code <= 0x9FFF
        or 0xF900 <= code <= 0xFAFF
        or 0x20000 <= code <= 0x2EE5F
        or 0x2F800 <= code <= 0x2FA1F
        or 0x30000 <= code <= 0x323AF
    )


def contains_han(text: str) -> bool:
    return any(is_han(ch) for ch in text)


class _SwiftStringScanner:
    def __init__(self, source: str, allowed_literals: frozenset[str] = ALLOWED_LEGACY_LITERALS) -> None:
        self.src = _normalize_newlines(source)
        self.n = len(self.src)
        self.allowed_literals = allowed_literals
        self.i = 0
        self.line = 1
        self.col = 1
        self.violations: list[StringViolation] = []

    def _advance(self, count: int = 1) -> None:
        for _ in range(count):
            if self.i >= self.n:
                return
            ch = self.src[self.i]
            self.i += 1
            if ch == "\n":
                self.line += 1
                self.col = 1
            else:
                self.col += 1

    def scan(self) -> list[StringViolation]:
        if self.src.startswith("#!"):
            while self.i < self.n and self.src[self.i] != "\n":
                self._advance(1)
        self._scan_code(end_on_rparen=False)
        return self.violations

    def _scan_code(self, end_on_rparen: bool) -> None:
        paren_depth = 0
        while self.i < self.n:
            ch = self.src[self.i]

            if self.src.startswith("//", self.i):
                self._advance(2)
                while self.i < self.n and self.src[self.i] != "\n":
                    self._advance(1)
                continue

            if self.src.startswith("/*", self.i):
                depth = 1
                self._advance(2)
                while self.i < self.n and depth > 0:
                    if self.src.startswith("/*", self.i):
                        depth += 1
                        self._advance(2)
                    elif self.src.startswith("*/", self.i):
                        depth -= 1
                        self._advance(2)
                    else:
                        self._advance(1)
                continue

            if end_on_rparen:
                if ch == ")" and paren_depth == 0:
                    self._advance(1)
                    return
                if ch == "(":
                    paren_depth += 1
                    self._advance(1)
                    continue
                if ch == ")" and paren_depth > 0:
                    paren_depth -= 1
                    self._advance(1)
                    continue

            if ch == "#":
                hashes = 0
                j = self.i
                while j < self.n and self.src[j] == "#":
                    hashes += 1
                    j += 1
                if self.src.startswith('"""', j):
                    start_line, start_col = self.line, self.col
                    self._advance(hashes + 3)
                    self._scan_string(
                        hash_count=hashes,
                        is_multiline=True,
                        start_line=start_line,
                        start_col=start_col,
                    )
                    continue
                if j < self.n and self.src[j] == '"':
                    start_line, start_col = self.line, self.col
                    self._advance(hashes + 1)
                    self._scan_string(
                        hash_count=hashes,
                        is_multiline=False,
                        start_line=start_line,
                        start_col=start_col,
                    )
                    continue
                if j < self.n and self.src[j] == "/":
                    self._advance(hashes + 1)
                    self._scan_extended_regex(hash_count=hashes)
                    continue
                self._advance(hashes)
                continue

            if ch == '"':
                start_line, start_col = self.line, self.col
                if self.src.startswith('"""', self.i):
                    self._advance(3)
                    self._scan_string(
                        hash_count=0,
                        is_multiline=True,
                        start_line=start_line,
                        start_col=start_col,
                    )
                else:
                    self._advance(1)
                    self._scan_string(
                        hash_count=0,
                        is_multiline=False,
                        start_line=start_line,
                        start_col=start_col,
                    )
                continue

            self._advance(1)

    def _decode_unicode_escape(self, start_idx: int) -> tuple[str | None, int]:
        if not self.src.startswith("u{", start_idx):
            return None, 0
        hex_start = start_idx + 2
        hex_end = hex_start
        while hex_end < self.n and self.src[hex_end] not in ("}", "\n"):
            hex_end += 1
        if hex_end >= self.n or self.src[hex_end] != "}":
            return None, 0
        hex_digits = self.src[hex_start:hex_end]
        if not hex_digits or len(hex_digits) > 8:
            return None, 0
        try:
            cp = int(hex_digits, 16)
        except ValueError:
            return None, 0
        if cp < 0 or cp > 0x10FFFF or (0xD800 <= cp <= 0xDFFF):
            return None, 0
        return chr(cp), (hex_end + 1) - start_idx

    def _scan_string(
        self,
        hash_count: int,
        is_multiline: bool,
        start_line: int,
        start_col: int,
    ) -> None:
        hash_suffix = "#" * hash_count
        chars: list[str] = []
        has_interpolation = False
        simple_escapes = {
            "n": "\n",
            "r": "\r",
            "t": "\t",
            "0": "\0",
            "\\": "\\",
            '"': '"',
            "'": "'",
        }

        while self.i < self.n:
            if self.src[self.i] == "\\" and self.src.startswith(hash_suffix, self.i + 1):
                after = self.i + 1 + hash_count
                if after < self.n and self.src[after] == "(":
                    has_interpolation = True
                    self._advance(1 + hash_count + 1)
                    self._scan_code(end_on_rparen=True)
                    continue
                decoded_uni, consumed = self._decode_unicode_escape(after)
                if decoded_uni is not None:
                    chars.append(decoded_uni)
                    self._advance(1 + hash_count + consumed)
                    continue
                if after < self.n:
                    esc = self.src[after]
                    if esc == "\n" and is_multiline:
                        self._advance(1 + hash_count + 1)
                        continue
                    chars.append(simple_escapes.get(esc, esc))
                    self._advance(1 + hash_count + 1)
                else:
                    self._advance(1 + hash_count)
                continue

            if is_multiline:
                if self.src.startswith('"""' + hash_suffix, self.i):
                    self._advance(3 + hash_count)
                    break
                chars.append(self.src[self.i])
                self._advance(1)
            else:
                if self.src.startswith('"' + hash_suffix, self.i):
                    self._advance(1 + hash_count)
                    break
                if self.src[self.i] == "\n":
                    self._advance(1)
                    break
                chars.append(self.src[self.i])
                self._advance(1)

        literal_text = "".join(chars)
        if contains_han(literal_text):
            if not has_interpolation and literal_text in self.allowed_literals:
                return
            display = literal_text.replace("\n", "\\n")
            if has_interpolation:
                display = f"{display} (interpolated)"
            self.violations.append(StringViolation(line=start_line, col=start_col, text=display))

    def _scan_extended_regex(self, hash_count: int) -> None:
        end_delim = "/" + ("#" * hash_count)
        is_multiline = self.i < self.n and self.src[self.i] == "\n"
        while self.i < self.n:
            if self.src[self.i] == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if self.src.startswith(end_delim, self.i):
                self._advance(len(end_delim))
                return
            if not is_multiline and self.src[self.i] == "\n":
                self._advance(1)
                return
            self._advance(1)


def scan_swift_strings(
    source: str,
    allowed_literals: frozenset[str] = ALLOWED_LEGACY_LITERALS,
) -> list[StringViolation]:
    return _SwiftStringScanner(source, allowed_literals=allowed_literals).scan()


def is_non_test_swift_file(rel_path: str) -> bool:
    if not rel_path.startswith(("Sources/", "iOS/")):
        return False
    p = Path(rel_path)
    if p.suffix != ".swift":
        return False
    if p.name.endswith("Tests.swift"):
        return False
    return not any(part == "Tests" or part.endswith("Tests") for part in p.parts)


def is_xcstrings_file(rel_path: str) -> bool:
    return Path(rel_path).suffix == ".xcstrings"


def discover_repo_files(repo_root: Path) -> tuple[list[str], list[str]]:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files", "--cached", "--others", "--exclude-standard"],
        capture_output=True,
        text=True,
        check=True,
    )
    swift_files: list[str] = []
    xcstrings_files: list[str] = []
    for raw in result.stdout.splitlines():
        rel = raw.strip()
        if not rel or not (repo_root / rel).is_file():
            continue
        if is_non_test_swift_file(rel):
            swift_files.append(rel)
        elif is_xcstrings_file(rel):
            xcstrings_files.append(rel)
    return sorted(set(swift_files)), sorted(set(xcstrings_files))


def _validate_localization_node(
    node: object,
    key: str,
    lang: str,
    path_desc: str,
    errors: list[str],
) -> int:
    if not isinstance(node, dict):
        errors.append(f"key '{key}' ({lang}) {path_desc}: expected object")
        return 0

    unit_count = 0
    if "stringUnit" in node:
        su = node["stringUnit"]
        if not isinstance(su, dict):
            errors.append(f"key '{key}' ({lang}) {path_desc}.stringUnit: expected object")
        else:
            state = su.get("state")
            value = su.get("value")
            if state != "translated":
                errors.append(
                    f"key '{key}' ({lang}) {path_desc}.stringUnit: state is {state!r}, expected 'translated'"
                )
            if not isinstance(value, str):
                errors.append(f"key '{key}' ({lang}) {path_desc}.stringUnit: missing string value")
            unit_count += 1

    if "variations" in node:
        variations = node["variations"]
        if not isinstance(variations, dict) or not variations:
            errors.append(f"key '{key}' ({lang}) {path_desc}.variations: expected non-empty object")
        else:
            for category, branches in sorted(variations.items()):
                if not isinstance(branches, dict) or not branches:
                    errors.append(
                        f"key '{key}' ({lang}) {path_desc}.variations.{category}: expected non-empty object"
                    )
                    continue
                for variant, branch_node in sorted(branches.items()):
                    unit_count += _validate_localization_node(
                        branch_node,
                        key,
                        lang,
                        f"{path_desc}.variations.{category}.{variant}",
                        errors,
                    )

    if "substitutions" in node:
        substitutions = node["substitutions"]
        if not isinstance(substitutions, dict) or not substitutions:
            errors.append(f"key '{key}' ({lang}) {path_desc}.substitutions: expected non-empty object")
        else:
            for sub_name, sub_node in sorted(substitutions.items()):
                unit_count += _validate_localization_node(
                    sub_node,
                    key,
                    lang,
                    f"{path_desc}.substitutions.{sub_name}",
                    errors,
                )

    return unit_count


def validate_xcstrings_text(text: str, rel_path: str) -> list[str]:
    errors: list[str] = []
    try:
        data = json.loads(text)
    except json.JSONDecodeError as exc:
        return [f"{rel_path}: invalid JSON ({exc})"]

    if not isinstance(data, dict):
        return [f"{rel_path}: root JSON value must be an object"]

    source_language = data.get("sourceLanguage")
    if source_language != "en":
        errors.append(f"{rel_path}: sourceLanguage is {source_language!r}, expected 'en'")

    strings = data.get("strings")
    if not isinstance(strings, dict):
        errors.append(f"{rel_path}: missing 'strings' object")
        return errors

    for key, entry in sorted(strings.items()):
        if not isinstance(entry, dict):
            errors.append(f"{rel_path}: key '{key}' entry must be an object")
            continue
        localizations = entry.get("localizations")
        if not isinstance(localizations, dict):
            errors.append(f"{rel_path}: key '{key}' missing 'localizations'")
            continue
        for lang in ("en", "zh-Hans"):
            if lang not in localizations:
                errors.append(f"{rel_path}: key '{key}' missing '{lang}' localization")
                continue
            unit_errors: list[str] = []
            unit_count = _validate_localization_node(localizations[lang], key, lang, "localizations", unit_errors)
            for err in unit_errors:
                errors.append(f"{rel_path}: {err}")
            if unit_count == 0 and not unit_errors:
                errors.append(f"{rel_path}: key '{key}' ({lang}) has no stringUnit or variation entries")

    return errors


def run_check(repo_root: Path) -> bool:
    swift_files, xcstrings_files = discover_repo_files(repo_root)

    swift_violations: list[tuple[str, list[StringViolation]]] = []
    for rel in swift_files:
        text = (repo_root / rel).read_text(encoding="utf-8")
        hits = scan_swift_strings(text)
        if hits:
            swift_violations.append((rel, hits))

    catalog_errors: list[str] = []
    for rel in xcstrings_files:
        text = (repo_root / rel).read_text(encoding="utf-8")
        catalog_errors.extend(validate_xcstrings_text(text, rel))

    if swift_violations or catalog_errors:
        for rel, hits in swift_violations:
            print(f"FAIL {rel}: {len(hits)} Chinese string literal(s) found", file=sys.stderr)
            for hit in hits:
                print(f"  {rel}:{hit.line}:{hit.col}: {hit.text}", file=sys.stderr)
        for err in catalog_errors:
            print(f"FAIL {err}", file=sys.stderr)
        return False

    print(
        f"PASS {len(swift_files)} Swift files and {len(xcstrings_files)} String Catalogs checked"
    )
    return True


def run_self_test() -> int:
    assert scan_swift_strings('let ok = "Quota"\n') == []
    assert scan_swift_strings('// 中文注释\n/* 块注释 /* 嵌套 */ */\nlet r = #/正则中文/#\n') == []

    bad_plain = scan_swift_strings('let s = "额度"\n')
    assert len(bad_plain) == 1 and bad_plain[0].line == 1 and bad_plain[0].text == "额度", bad_plain

    bad_multiline = scan_swift_strings('let m = """\nhello\n用量\n"""\n')
    assert len(bad_multiline) == 1 and bad_multiline[0].line == 1, bad_multiline

    bad_raw = scan_swift_strings('let r = #"原始\\"测试"#\nlet r2 = #"a\\"#\nlet r3 = ##"中文"##\n')
    assert [(h.line, h.text) for h in bad_raw] == [(1, '原始\\"测试'), (3, "中文")], bad_raw

    bad_raw_backslash = scan_swift_strings('let tail = #"\\\\"#\nlet ok = #"abc\\"#\n')
    assert bad_raw_backslash == [], bad_raw_backslash

    bad_interp = scan_swift_strings('let a = "ok \\(flag ? "中文" : "no")"\nlet b = "额度 \\(x)"\n')
    assert [(h.line, h.text) for h in bad_interp] == [
        (1, "中文"),
        (2, "额度  (interpolated)"),
    ], bad_interp

    bad_unicode_escape = scan_swift_strings('let u = "\\u{989d}\\u{5ea6}"\n')
    assert len(bad_unicode_escape) == 1 and bad_unicode_escape[0].text == "额度", bad_unicode_escape

    allowed_ok = scan_swift_strings(
        "\n".join(f'let x{i} = "{lit}"' for i, lit in enumerate(sorted(ALLOWED_LEGACY_LITERALS))) + "\n"
    )
    assert allowed_ok == [], allowed_ok

    non_exact = scan_swift_strings(
        'let a = "周额度"\nlet b = "周 \\(n)"\nlet c = "槽\\(n)"\nlet d = "Claude 与 GPT 模型"\n'
    )
    assert len(non_exact) == 4, non_exact

    assert is_non_test_swift_file("Sources/Quota/App.swift")
    assert is_non_test_swift_file("iOS/QuotaPhone/RootView.swift")
    assert not is_non_test_swift_file("Tests/QuotaCoreTests/FooTests.swift")
    assert not is_non_test_swift_file("iOS/QuotaPhoneTests/BarTests.swift")
    assert not is_non_test_swift_file("Sources/Quota/Localizable.xcstrings")

    valid_catalog = json.dumps(
        {
            "sourceLanguage": "en",
            "strings": {
                "panel.tab.quota": {
                    "localizations": {
                        "en": {"stringUnit": {"state": "translated", "value": "Quota"}},
                        "zh-Hans": {"stringUnit": {"state": "translated", "value": "额度"}},
                    }
                },
                "usage.requests": {
                    "localizations": {
                        "en": {
                            "variations": {
                                "plural": {
                                    "one": {"stringUnit": {"state": "translated", "value": "%lld request"}},
                                    "other": {"stringUnit": {"state": "translated", "value": "%lld requests"}},
                                }
                            }
                        },
                        "zh-Hans": {
                            "variations": {
                                "plural": {
                                    "other": {"stringUnit": {"state": "translated", "value": "%lld 次请求"}}
                                }
                            }
                        },
                    }
                },
            },
            "version": "1.0",
        }
    )
    assert validate_xcstrings_text(valid_catalog, "Localizable.xcstrings") == []

    missing_zh = json.dumps(
        {
            "sourceLanguage": "en",
            "strings": {
                "k": {
                    "localizations": {
                        "en": {"stringUnit": {"state": "translated", "value": "OK"}},
                    }
                }
            },
        }
    )
    assert len(validate_xcstrings_text(missing_zh, "A.xcstrings")) == 1

    not_translated = json.dumps(
        {
            "sourceLanguage": "en",
            "strings": {
                "k": {
                    "localizations": {
                        "en": {"stringUnit": {"state": "translated", "value": "OK"}},
                        "zh-Hans": {"stringUnit": {"state": "needs_review", "value": "好"}},
                    }
                }
            },
        }
    )
    assert len(validate_xcstrings_text(not_translated, "A.xcstrings")) == 1

    plural_not_translated = json.dumps(
        {
            "sourceLanguage": "en",
            "strings": {
                "k": {
                    "localizations": {
                        "en": {
                            "variations": {
                                "plural": {
                                    "one": {"stringUnit": {"state": "translated", "value": "1 item"}},
                                    "other": {"stringUnit": {"state": "new", "value": "%lld items"}},
                                }
                            }
                        },
                        "zh-Hans": {"stringUnit": {"state": "translated", "value": "%lld 项"}},
                    }
                }
            },
        }
    )
    assert len(validate_xcstrings_text(plural_not_translated, "A.xcstrings")) == 1

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        (root / "Sources/Quota/Resources").mkdir(parents=True)
        (root / "iOS/QuotaPhone").mkdir(parents=True)
        (root / "Tests/QuotaTests").mkdir(parents=True)
        (root / "Sources/Quota/Resources/Localizable.xcstrings").write_text(valid_catalog, encoding="utf-8")
        (root / "Sources/Quota/Main.swift").write_text('let label = "周"\n', encoding="utf-8")
        (root / "iOS/QuotaPhone/View.swift").write_text('let title = "Quota"\n', encoding="utf-8")
        (root / "Tests/QuotaTests/Test.swift").write_text('let expected = "额度"\n', encoding="utf-8")
        subprocess.run(["git", "add", "."], cwd=root, check=True)
        sink = io.StringIO()
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            assert run_check(root)

        (root / "iOS/QuotaPhone/View.swift").write_text('let title = "额度"\n', encoding="utf-8")
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            assert not run_check(root)

        (root / "iOS/QuotaPhone/View.swift").write_text('let title = "Quota"\n', encoding="utf-8")
        (root / "Sources/Quota/Resources/Localizable.xcstrings").write_text(missing_zh, encoding="utf-8")
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            assert not run_check(root)

    print("Self-test PASSED.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="lint-strings.py")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    repo_root = Path(__file__).resolve().parent.parent
    return 0 if run_check(repo_root) else 1


if __name__ == "__main__":
    sys.exit(main())
