#!/usr/bin/env python3
import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def source_names():
    swift = (ROOT / "Sources/QuotaCore/Models/QuotaModels.swift").read_text()
    kind = swift.split("public enum DataSourceKind:", 1)[1].split("\n}", 1)[0]
    cases = set(re.findall(r"^    case (\w+)", kind, re.M))
    display = kind.split("var localizedDisplayName:", 1)[1].split("\n    }", 1)[0]
    names = dict(re.findall(r'case \.(\w+):.*?(?:defaultValue|stringLiteral): "([^"]+)"', display))
    if not cases or names.keys() != cases:
        raise ValueError(f"Review DataSourceKind display names for {sorted(cases ^ names.keys())}")
    return sorted(names.values())


def verify(filename, language, heading, sources, version):
    text = (ROOT / filename).read_text()
    if not re.search(r"\[[^\]\n]*\b" + re.escape(version) + r"\b[^\]\n]*\]\(CHANGELOG\.md\)", text):
        raise ValueError(f"{filename} needs a release summary linking {version} to CHANGELOG.md")
    if "https://github.com/yuhanwang14/Quota/releases/latest" not in text:
        raise ValueError(f"{filename} must link to the current Mac download")
    table = text.partition(f"\n## {heading}\n")[2].strip().split("\n\n", 1)[0]
    rows = [line.split("|")[1].strip() for line in table.splitlines()[2:] if line.startswith("|")]
    listed = sorted(re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", name) for name in rows)
    if listed != sources:
        raise ValueError(f"{filename} source list {listed} must match {sources}")

    links = re.findall(r'\]\(([^)]+)\)|(?:src|srcset|href)="([^"]+)"', text)
    shots = {}
    for markdown, html in links:
        name = (markdown or html).split("#", 1)[0]
        if not name or name.startswith("https://"):
            continue
        path = ROOT / name
        if not path.is_file() or not path.resolve().is_relative_to(ROOT):
            raise ValueError(f"{filename} has a broken local link to {name}")
        if name.startswith("docs/assets/") and not path.name.startswith("quota-lockup"):
            if path.parent != ROOT / "docs/assets" / language:
                raise ValueError(f"{filename} has a screenshot outside {language}: {name}")
            with path.open("rb") as image:
                header = image.read(24)
            if not header.startswith(b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR") or len(header) != 24:
                raise ValueError(f"{filename} needs a valid PNG at {name}")
            shots[path.name] = struct.unpack(">II", header[16:])
    for device in ("mac", "phone", "watch"):
        if not any(name.startswith(device + "-") for name in shots):
            raise ValueError(f"{filename} needs a current {device} screenshot")
    return shots


def main():
    version = (ROOT / "VERSION").read_text().strip()
    changes = (ROOT / "CHANGELOG.md").read_text()
    if f"## [{version}] -" not in changes or f"[{version}]: https://github.com/yuhanwang14/Quota/releases/tag/v{version}" not in changes:
        raise ValueError(f"CHANGELOG.md needs an entry and a release link for {version}")
    sources = source_names()
    english = verify("README.md", "en", "Data sources", sources, version)
    chinese = verify("README.zh-CN.md", "zh", "数据来源", sources, version)
    if english != chinese:
        different = {name for name in english.keys() | chinese.keys() if english.get(name) != chinese.get(name)}
        raise ValueError(f"Match the localized screenshot names and dimensions for {sorted(different)}")
    print(f"Both READMEs cover {version}, {len(sources)} data sources and {len(english)} screenshot pairs.")


if __name__ == "__main__":
    try:
        main()
    except ValueError as error:
        raise SystemExit(str(error))
