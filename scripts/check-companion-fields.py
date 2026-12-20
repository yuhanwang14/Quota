#!/usr/bin/env python3
import argparse
import difflib
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SHARED = ROOT / "Sources/QuotaShared"
DOC = ROOT / "docs/companion-data.md"
DECLARATION = re.compile(r"^( *)(?:public |private )?struct (\w+): [^{]*?\{ *$", re.M)
FIELD = re.compile(r"(?:public |private |internal |fileprivate )?(?:let|var) (\w+)\s*:\s*[^{\n]+$")
HEADER = "| Type | Serialized keys |\n| --- | --- |"


def body(source, name, indent=""):
    declaration = re.search(rf"^{indent}(?:public |private )?(?:struct|enum) {name}\b.*?\{{ *$", source, re.M)
    if not declaration:
        raise ValueError(f"Missing declaration for {name}")
    return source[declaration.end():].split("\n" + indent + "}", 1)[0]


def keys(source, name, indent=""):
    block = body(source, name, indent)
    level = indent + "    "
    stored = set()
    for line in block.splitlines():
        if line.startswith(level) and (match := FIELD.fullmatch(line[len(level):])):
            stored.add(match[1])
    if not stored:
        raise ValueError(f"Missing stored fields for {name}")
    if "enum CodingKeys" not in block:
        return sorted(stored)
    mapping = {}
    for line in body(block, "CodingKeys", level).splitlines():
        if line.strip().startswith("case "):
            for item in line.strip()[5:].split(","):
                field, _, renamed = item.strip().partition("=")
                mapping[field.strip()] = renamed.strip().strip('"') or field.strip()
    if stored != set(mapping):
        raise ValueError(f"Review {name} CodingKeys against stored properties: {sorted(stored ^ set(mapping))}")
    return sorted(mapping.values())


def inventory():
    fields = {}
    cloud = (SHARED / "CompanionCloudSchema.swift").read_text()
    fields["MacSnapshot"] = sorted(re.findall(r'let \w+Key = "([^"]+)"', cloud))
    for filename in ["CompanionSnapshot", "FamilyUsage", "WatchSummary", "CompanionSnapshotSelection"]:
        source = (SHARED / f"{filename}.swift").read_text()
        for match in DECLARATION.finditer(source):
            if "Codable" in match[0] and match[2] != "AdditionalFamilyTokens":
                fields[match[2]] = keys(source, match[2], match[1])
    value = (SHARED / "CompanionWindowValue.swift").read_text()
    fields["CompanionWindowValue"] = sorted(re.findall(r"^    case (\w+)", body(value, "CompanionWindowValue"), re.M))
    activity = (ROOT / "iOS/Shared/QuotaActivity.swift").read_text()
    fields["QuotaActivity"] = keys(activity, "QuotaActivity")
    fields["QuotaActivity.ContentState"] = keys(activity, "ContentState", "    ")
    return fields


def table(fields):
    rows = [HEADER]
    for name, names in fields.items():
        if not names:
            raise ValueError(f"No keys found for {name}")
        labels = ", ".join(f"`{key}`" for key in names)
        rows.append(f"| `{name}` | {labels} |")
    return "\n".join(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--print-table", action="store_true")
    args = parser.parse_args()
    expected = table(inventory())
    if args.print_table:
        print(expected)
        return
    text = DOC.read_text()
    if text.count(HEADER) != 1:
        raise SystemExit("Missing or repeated field inventory")
    current = text[text.index(HEADER):].split("\n\n", 1)[0].rstrip()
    if current != expected:
        print("\n".join(difflib.unified_diff(current.splitlines(), expected.splitlines(), "documented", "source", lineterm="")))
        raise SystemExit("Review the data boundary and update docs/companion-data.md")
    print("Companion field inventory matches the source")


if __name__ == "__main__":
    main()
