#!/usr/bin/env python3
import argparse
import ast
import contextlib
import io
import json
import subprocess
import sys
import tempfile
import tokenize
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class CommentHit:
    line: int
    end_line: int
    col: int
    text: str


def _normalize_newlines(text: str) -> str:
    return text.replace("\r\n", "\n").replace("\r", "\n")


class _SwiftScanner:
    def __init__(self, source: str, rel_path: str) -> None:
        self.src = _normalize_newlines(source)
        self.n = len(self.src)
        self.rel_path = rel_path
        self.i = 0
        self.line = 1
        self.col = 1
        self.hits: list[CommentHit] = []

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

    def _record(self, start_line: int, start_col: int, end_line: int, text: str) -> None:
        if (
            self.rel_path == "Package.swift"
            and start_line == 1
            and text.lstrip().startswith("// swift-tools-version")
        ):
            return
        self.hits.append(CommentHit(line=start_line, end_line=end_line, col=start_col, text=text))

    def scan(self) -> list[CommentHit]:
        if self.src.startswith("#!"):
            while self.i < self.n and self.src[self.i] != "\n":
                self._advance(1)
        self._scan_code(end_on_rparen=False)
        return self.hits

    def _scan_code(self, end_on_rparen: bool) -> None:
        paren_depth = 0
        while self.i < self.n:
            ch = self.src[self.i]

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

            if self.src.startswith("//", self.i):
                start_idx = self.i
                start_line = self.line
                start_col = self.col
                self._advance(2)
                while self.i < self.n and self.src[self.i] != "\n":
                    self._advance(1)
                self._record(start_line, start_col, start_line, self.src[start_idx:self.i])
                continue

            if self.src.startswith("/*", self.i):
                start_idx = self.i
                start_line = self.line
                start_col = self.col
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
                self._record(start_line, start_col, self.line, self.src[start_idx:self.i])
                continue

            if ch == "#":
                hashes = 0
                j = self.i
                while j < self.n and self.src[j] == "#":
                    hashes += 1
                    j += 1
                if self.src.startswith('"""', j):
                    self._advance(hashes + 3)
                    self._scan_string(hash_count=hashes, is_multiline=True)
                    continue
                if j < self.n and self.src[j] == '"':
                    self._advance(hashes + 1)
                    self._scan_string(hash_count=hashes, is_multiline=False)
                    continue
                if j < self.n and self.src[j] == "/":
                    self._advance(hashes + 1)
                    self._scan_extended_regex(hash_count=hashes)
                    continue
                self._advance(hashes)
                continue

            if ch == '"':
                if self.src.startswith('"""', self.i):
                    self._advance(3)
                    self._scan_string(hash_count=0, is_multiline=True)
                else:
                    self._advance(1)
                    self._scan_string(hash_count=0, is_multiline=False)
                continue

            self._advance(1)

    def _scan_string(self, hash_count: int, is_multiline: bool) -> None:
        hash_suffix = "#" * hash_count
        while self.i < self.n:
            if (
                self.src[self.i] == "\\"
                and self.src.startswith(hash_suffix, self.i + 1)
            ):
                after = self.i + 1 + hash_count
                if after < self.n and self.src[after] == "(":
                    self._advance(1 + hash_count + 1)
                    self._scan_code(end_on_rparen=True)
                    continue
                if after < self.n:
                    self._advance(1 + hash_count + 1)
                else:
                    self._advance(1 + hash_count)
                continue

            if is_multiline:
                if self.src.startswith('"""' + hash_suffix, self.i):
                    self._advance(3 + hash_count)
                    return
                self._advance(1)
            else:
                if self.src.startswith('"' + hash_suffix, self.i):
                    self._advance(1 + hash_count)
                    return
                if self.src[self.i] == "\n":
                    self._advance(1)
                    return
                self._advance(1)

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


def scan_swift(source: str, rel_path: str) -> list[CommentHit]:
    return _SwiftScanner(source, rel_path).scan()


def scan_python(source: str, rel_path: str) -> list[CommentHit]:
    norm = _normalize_newlines(source)
    hits: list[CommentHit] = []
    lines = norm.splitlines()

    for tok in tokenize.generate_tokens(io.StringIO(norm).readline):
        if tok.type == tokenize.COMMENT:
            line_no, col = tok.start
            if line_no == 1 and col == 0 and tok.string.startswith("#!"):
                continue
            hits.append(CommentHit(line=line_no, end_line=line_no, col=col + 1, text=tok.string))

    tree = ast.parse(norm, filename=rel_path)
    for node in ast.walk(tree):
        if isinstance(node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)):
            if not node.body:
                continue
            first = node.body[0]
            if (
                isinstance(first, ast.Expr)
                and isinstance(first.value, ast.Constant)
                and isinstance(first.value.value, str)
            ):
                start_line = first.lineno
                end_line = first.end_lineno or start_line
                segment = "\n".join(lines[start_line - 1 : end_line])
                hits.append(
                    CommentHit(
                        line=start_line,
                        end_line=end_line,
                        col=first.col_offset + 1,
                        text=segment.strip(),
                    )
                )

    hits.sort(key=lambda h: (h.line, h.col))
    return hits


class _ShellScanner:
    _BOUNDARY_CHARS = frozenset({" ", "\t", "\n", ";", "&", "|", "(", ")", "{", "}"})

    def __init__(self, source: str) -> None:
        self.src = _normalize_newlines(source)
        self.n = len(self.src)
        self.i = 0
        self.line = 1
        self.col = 1
        self.hits: list[CommentHit] = []
        self.heredocs: list[tuple[str, bool]] = []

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

    def scan(self) -> list[CommentHit]:
        if self.src.startswith("#!"):
            while self.i < self.n and self.src[self.i] != "\n":
                self._advance(1)
        self._scan_chunk(stop_char=None)
        return self.hits

    def _consume_heredocs(self) -> None:
        pending = self.heredocs
        self.heredocs = []
        for delim, strip_tabs in pending:
            while self.i < self.n:
                line_start = self.i
                while self.i < self.n and self.src[self.i] != "\n":
                    self._advance(1)
                line_text = self.src[line_start:self.i]
                if self.i < self.n and self.src[self.i] == "\n":
                    self._advance(1)
                candidate = line_text.lstrip("\t") if strip_tabs else line_text
                if candidate == delim:
                    break

    def _read_heredoc_delim(self) -> str | None:
        while self.i < self.n and self.src[self.i] in (" ", "\t"):
            self._advance(1)
        if self.i >= self.n or self.src[self.i] in ("\n", ";", "&", "|", "<", ">"):
            return None
        chars: list[str] = []
        while self.i < self.n:
            ch = self.src[self.i]
            if ch in (" ", "\t", "\n", ";", "&", "|", "(", ")", "<", ">"):
                break
            if ch == "'":
                self._advance(1)
                while self.i < self.n and self.src[self.i] != "'":
                    chars.append(self.src[self.i])
                    self._advance(1)
                if self.i < self.n and self.src[self.i] == "'":
                    self._advance(1)
            elif ch == '"':
                self._advance(1)
                while self.i < self.n and self.src[self.i] != '"':
                    if self.src[self.i] == "\\" and self.i + 1 < self.n:
                        self._advance(1)
                    chars.append(self.src[self.i])
                    self._advance(1)
                if self.i < self.n and self.src[self.i] == '"':
                    self._advance(1)
            elif ch == "\\" and self.i + 1 < self.n:
                self._advance(1)
                chars.append(self.src[self.i])
                self._advance(1)
            else:
                chars.append(ch)
                self._advance(1)
        return "".join(chars) if chars else None

    def _scan_single_quote(self) -> None:
        self._advance(1)
        while self.i < self.n:
            if self.src[self.i] == "'":
                self._advance(1)
                return
            self._advance(1)

    def _scan_ansi_quote(self) -> None:
        self._advance(2)
        while self.i < self.n:
            if self.src[self.i] == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if self.src[self.i] == "'":
                self._advance(1)
                return
            self._advance(1)

    def _scan_double_quote(self) -> None:
        self._advance(1)
        while self.i < self.n:
            ch = self.src[self.i]
            if ch == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if ch == '"':
                self._advance(1)
                return
            if self.src.startswith("$((", self.i):
                self._advance(3)
                self._scan_arith()
                continue
            if self.src.startswith("$(", self.i):
                self._advance(2)
                self._scan_chunk(stop_char=")")
                continue
            if self.src.startswith("${", self.i):
                self._advance(2)
                self._scan_param_expansion()
                continue
            if ch == "`":
                self._scan_backtick()
                continue
            self._advance(1)

    def _scan_backtick(self) -> None:
        self._advance(1)
        while self.i < self.n:
            ch = self.src[self.i]
            if ch == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if ch == "`":
                self._advance(1)
                return
            self._advance(1)

    def _scan_param_expansion(self) -> None:
        brace_depth = 1
        while self.i < self.n and brace_depth > 0:
            ch = self.src[self.i]
            if ch == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if ch == "'":
                self._scan_single_quote()
                continue
            if self.src.startswith("$'", self.i):
                self._scan_ansi_quote()
                continue
            if ch == '"':
                self._scan_double_quote()
                continue
            if self.src.startswith("$((", self.i):
                self._advance(3)
                self._scan_arith()
                continue
            if self.src.startswith("$(", self.i):
                self._advance(2)
                self._scan_chunk(stop_char=")")
                continue
            if ch == "{":
                brace_depth += 1
                self._advance(1)
                continue
            if ch == "}":
                brace_depth -= 1
                self._advance(1)
                continue
            self._advance(1)

    def _scan_arith(self) -> None:
        paren_depth = 0
        while self.i < self.n:
            ch = self.src[self.i]
            if ch == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue
            if ch == "'":
                self._scan_single_quote()
                continue
            if ch == '"':
                self._scan_double_quote()
                continue
            if self.src.startswith("${", self.i):
                self._advance(2)
                self._scan_param_expansion()
                continue
            if ch == "(":
                paren_depth += 1
                self._advance(1)
                continue
            if ch == ")":
                if paren_depth == 0 and self.src.startswith("))", self.i):
                    self._advance(2)
                    return
                if paren_depth > 0:
                    paren_depth -= 1
                self._advance(1)
                continue
            self._advance(1)

    def _scan_chunk(self, stop_char: str | None) -> None:
        paren_depth = 0
        while self.i < self.n:
            ch = self.src[self.i]

            if stop_char == ")" and ch == ")" and paren_depth == 0:
                self._advance(1)
                return

            if ch == "\n":
                self._advance(1)
                if self.heredocs and stop_char is None:
                    self._consume_heredocs()
                continue

            if ch == "\\":
                self._advance(2 if self.i + 1 < self.n else 1)
                continue

            if ch == "'":
                self._scan_single_quote()
                continue

            if self.src.startswith("$'", self.i):
                self._scan_ansi_quote()
                continue

            if ch == '"':
                self._scan_double_quote()
                continue

            if self.src.startswith("$((", self.i):
                self._advance(3)
                self._scan_arith()
                continue

            if self.src.startswith("$(", self.i):
                self._advance(2)
                self._scan_chunk(stop_char=")")
                continue

            if self.src.startswith("${", self.i):
                self._advance(2)
                self._scan_param_expansion()
                continue

            if ch == "`":
                self._scan_backtick()
                continue

            if self.src.startswith("((", self.i):
                self._advance(2)
                self._scan_arith()
                continue

            if ch == "(" and stop_char == ")":
                paren_depth += 1
                self._advance(1)
                continue

            if ch == ")" and stop_char == ")" and paren_depth > 0:
                paren_depth -= 1
                self._advance(1)
                continue

            if stop_char is None and self.src.startswith("<<", self.i) and not self.src.startswith("<<<", self.i):
                strip_tabs = self.src.startswith("<<-", self.i)
                self._advance(3 if strip_tabs else 2)
                delim = self._read_heredoc_delim()
                if delim:
                    self.heredocs.append((delim, strip_tabs))
                continue

            if ch == "#":
                prev = self.src[self.i - 1] if self.i > 0 else "\n"
                if prev in self._BOUNDARY_CHARS:
                    start_idx = self.i
                    start_line = self.line
                    start_col = self.col
                    while self.i < self.n and self.src[self.i] != "\n":
                        self._advance(1)
                    self.hits.append(
                        CommentHit(
                            line=start_line,
                            end_line=start_line,
                            col=start_col,
                            text=self.src[start_idx:self.i],
                        )
                    )
                    continue

            self._advance(1)


def scan_shell(source: str) -> list[CommentHit]:
    return _ShellScanner(source).scan()


def scan_file(path: Path, rel_path: str) -> list[CommentHit]:
    text = path.read_text(encoding="utf-8")
    suffix = path.suffix
    if suffix == ".swift":
        return scan_swift(text, rel_path)
    if suffix == ".py":
        return scan_python(text, rel_path)
    if suffix == ".sh":
        return scan_shell(text)
    return []


def is_target_file(rel_path: str) -> bool:
    if rel_path == "Package.swift":
        return True
    if not rel_path.startswith(("Sources/", "Tests/", "scripts/", "iOS/")):
        return False
    return Path(rel_path).suffix in {".swift", ".sh", ".py"}


def discover_files(repo_root: Path) -> list[str]:
    result = subprocess.run(
        ["git", "-C", str(repo_root), "ls-files", "--cached", "--others", "--exclude-standard"],
        capture_output=True,
        text=True,
        check=True,
    )
    files: list[str] = []
    for raw in result.stdout.splitlines():
        rel = raw.strip()
        if not rel or not is_target_file(rel):
            continue
        if (repo_root / rel).is_file():
            files.append(rel)
    return sorted(set(files))


def format_hit_text(text: str) -> str:
    return text.replace("\n", "\\n")


def load_baseline(baseline_path: Path) -> dict[str, int]:
    if not baseline_path.exists():
        return {}
    data = json.loads(baseline_path.read_text(encoding="utf-8"))
    return {str(k): int(v) for k, v in data.items()}


def write_baseline(baseline_path: Path, counts: dict[str, int]) -> None:
    filtered = {k: v for k, v in sorted(counts.items()) if v > 0}
    baseline_path.write_text(json.dumps(filtered, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def run_check(repo_root: Path, baseline_path: Path) -> tuple[bool, dict[str, int]]:
    baseline = load_baseline(baseline_path)
    files = discover_files(repo_root)
    counts: dict[str, int] = {}
    violations: list[tuple[str, int, int, list[CommentHit]]] = []

    for rel in files:
        hits = scan_file(repo_root / rel, rel)
        counts[rel] = len(hits)
        allowed = baseline.get(rel, 0)
        if len(hits) > allowed:
            violations.append((rel, len(hits), allowed, hits))

    if violations:
        for rel, actual, allowed, hits in violations:
            print(f"FAIL {rel}: {actual} comments exceeds baseline {allowed}", file=sys.stderr)
            for hit in hits:
                print(f"  {rel}:{hit.line}: {format_hit_text(hit.text)}", file=sys.stderr)
        return False, counts

    total = sum(counts.values())
    print(f"PASS {len(files)} files checked, {total} comments (within baseline)")
    return True, counts


def run_list(repo_root: Path, paths: list[str]) -> int:
    if paths:
        target_rels: list[str] = []
        all_files = set(discover_files(repo_root))
        for raw in paths:
            p = Path(raw)
            abs_p = p if p.is_absolute() else (Path.cwd() / p)
            abs_p = abs_p.resolve()
            try:
                rel = abs_p.relative_to(repo_root.resolve()).as_posix()
            except ValueError:
                rel = raw
            target = repo_root / rel
            if target.is_dir():
                prefix = rel.rstrip("/") + "/"
                target_rels.extend(sorted(f for f in all_files if f.startswith(prefix)))
            elif target.is_file():
                target_rels.append(rel)
            else:
                print(f"Error: path not found: {raw}", file=sys.stderr)
                return 1
        target_rels = sorted(dict.fromkeys(target_rels))
    else:
        target_rels = discover_files(repo_root)

    total = 0
    for rel in target_rels:
        hits = scan_file(repo_root / rel, rel)
        total += len(hits)
        for hit in hits:
            line_label = str(hit.line) if hit.line == hit.end_line else f"{hit.line}-{hit.end_line}"
            print(f"{rel}:{line_label}: {format_hit_text(hit.text)}")
    print(f"Total: {total} comments across {len(target_rels)} files")
    return 0


def run_self_test() -> int:
    swift_url = 'let url = "https://example.com/a/b"\n'
    assert scan_swift(swift_url, "Sources/A.swift") == [], swift_url

    swift_multiline = (
        'let s = """\n'
        'https://example.com\n'
        '// not a comment\n'
        '/* not a comment */\n'
        '"""\n'
        'let x = 1 // real\n'
    )
    hits = scan_swift(swift_multiline, "Sources/A.swift")
    assert len(hits) == 1 and hits[0].line == 6 and hits[0].text == "// real", hits

    swift_raw = (
        'let r1 = #"// not comment /* no */ \\"# still"#\n'
        'let r2 = #"""\n'
        '// not comment\n'
        '"""#\n'
        'let r3 = ##"a "# b // c"##\n'
    )
    assert scan_swift(swift_raw, "Sources/A.swift") == []

    swift_interp = (
        'let a = "hello \\(name + " // inside nested string") // inside outer"\n'
        'let b = "hello \\(/* comment in interp */ value)"\n'
        'let c = #"raw \\(not interp) \\#("nested // ok") // still raw"#\n'
        'let d = #"raw \\#( // comment in raw interp\nvalue)"#\n'
    )
    hits = scan_swift(swift_interp, "Sources/A.swift")
    assert len(hits) == 2, hits
    assert hits[0].line == 2 and hits[0].text == "/* comment in interp */", hits
    assert hits[1].line == 4 and hits[1].text == "// comment in raw interp", hits

    swift_nested_block = (
        '/* outer\n'
        '   /* inner */\n'
        '   still outer // not separate\n'
        '*/\n'
        'let y = 2 /* inline */ + 3 // trailing\n'
    )
    hits = scan_swift(swift_nested_block, "Sources/A.swift")
    assert [h.line for h in hits] == [1, 5, 5], hits
    assert hits[1].text == "/* inline */" and hits[2].text == "// trailing", hits

    swift_escaped = 'let e = "" // trailing\nlet f = "x\\" // y"\nlet g = "x\\\\" // after escaped backslash\n'
    hits = scan_swift(swift_escaped, "Sources/A.swift")
    assert [(h.line, h.text) for h in hits] == [
        (1, "// trailing"),
        (3, "// after escaped backslash"),
    ], hits

    pkg_ok = "// swift-tools-version: 6.2\nimport PackageDescription\n"
    assert scan_swift(pkg_ok, "Package.swift") == []
    pkg_line2 = "// swift-tools-version: 6.2\n// bad comment\n"
    hits = scan_swift(pkg_line2, "Package.swift")
    assert len(hits) == 1 and hits[0].line == 2, hits
    non_pkg = "// swift-tools-version: 6.2\n"
    assert len(scan_swift(non_pkg, "Sources/A.swift")) == 1

    swift_shebang = "#!/usr/bin/env swift\nlet x = 1\n"
    assert scan_swift(swift_shebang, "scripts/run.swift") == []

    sh_src = (
        '#!/usr/bin/env bash\n'
        'echo "# not a comment" \'# also not\' $\'# ansi not\'\n'
        'echo ${#arr[@]} ${var#prefix} ${var##*/} $# foo#bar $((16#ff))\n'
        'cat << \'EOF\'\n'
        '# inside heredoc\n'
        'EOF\n'
        '# leading comment\n'
        'echo ok # trailing comment\n'
        'echo "$(echo hi # subshell comment\n)"\n'
    )
    sh_hits = scan_shell(sh_src)
    assert [(h.line, h.text) for h in sh_hits] == [
        (7, "# leading comment"),
        (8, "# trailing comment"),
        (9, "# subshell comment"),
    ], sh_hits

    py_src = (
        '#!/usr/bin/env python3\n'
        '"""module doc"""\n'
        'class Box:\n'
        '    """class doc"""\n'
        '    def run(self):\n'
        '        """fn doc"""\n'
        '        url = "http://x#frag"\n'
        '        return "# not a comment"  # trailing py\n'
        '# end comment\n'
    )
    py_hits = scan_python(py_src, "scripts/demo.py")
    assert [(h.line, h.text) for h in py_hits] == [
        (2, '"""module doc"""'),
        (4, '"""class doc"""'),
        (6, '"""fn doc"""'),
        (8, "# trailing py"),
        (9, "# end comment"),
    ], py_hits

    py_no_shebang = "# regular line 1\nx = 1\n"
    py_no_shebang_hits = scan_python(py_no_shebang, "scripts/demo.py")
    assert len(py_no_shebang_hits) == 1 and py_no_shebang_hits[0].line == 1

    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        subprocess.run(["git", "init", "-q"], cwd=root, check=True)
        (root / "Sources").mkdir()
        (root / "scripts").mkdir()
        (root / "Package.swift").write_text("// swift-tools-version: 6.2\n", encoding="utf-8")
        (root / "Sources/Main.swift").write_text("let a = 1 // one\n", encoding="utf-8")
        subprocess.run(["git", "add", "."], cwd=root, check=True)
        baseline = root / "scripts/comment-baseline.json"
        write_baseline(baseline, {"Sources/Main.swift": 1})
        sink = io.StringIO()
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            ok, _ = run_check(root, baseline)
        assert ok

        (root / "Sources/Main.swift").write_text("let a = 1 // one\nlet b = 2 // two\n", encoding="utf-8")
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            ok, _ = run_check(root, baseline)
        assert not ok

        (root / "Sources/New.swift").write_text("// unbaselined\n", encoding="utf-8")
        (root / "Sources/Main.swift").write_text("let a = 1\n", encoding="utf-8")
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            ok, _ = run_check(root, baseline)
        assert not ok

        (root / "Sources/New.swift").write_text("let x = 1\n", encoding="utf-8")
        with contextlib.redirect_stdout(sink), contextlib.redirect_stderr(sink):
            ok, counts = run_check(root, baseline)
        assert ok
        write_baseline(baseline, counts)
        assert json.loads(baseline.read_text(encoding="utf-8")) == {}

    print("Self-test PASSED.")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(prog="lint-comments.py")
    parser.add_argument("--update", action="store_true")
    parser.add_argument("--list", nargs="*", metavar="PATH")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return run_self_test()

    repo_root = Path(__file__).resolve().parent.parent
    baseline_path = repo_root / "scripts/comment-baseline.json"

    if args.list is not None:
        return run_list(repo_root, args.list)

    ok, counts = run_check(repo_root, baseline_path)
    if args.update:
        if not ok:
            print("Refusing to update baseline because comments exceed current baseline.", file=sys.stderr)
            return 1
        write_baseline(baseline_path, counts)
        remaining = sum(counts.values())
        print(f"Updated {baseline_path.relative_to(repo_root)} ({remaining} comments remaining)")
        return 0

    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
