import argparse
import json
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SOURCE = REPO_ROOT / "pricing/sol-pricing.json"
DEFAULT_OUTPUT = REPO_ROOT / "Sources/QuotaCore/Pricing/ModelPriceCatalog+Entries.swift"

parser = argparse.ArgumentParser(prog="gen-price-catalog.py")
parser.add_argument("source", nargs="?", default=str(DEFAULT_SOURCE))
parser.add_argument("output", nargs="?", default=str(DEFAULT_OUTPUT))
args = parser.parse_args()

source_path = Path(args.source)
output_path = Path(args.output)
sol_entries = {entry["model"]: entry for entry in json.loads(source_path.read_text())}


def price(
    model,
    display,
    inp,
    cached,
    write,
    out,
    source,
    confidence,
    effective_from=None,
    effective_to=None,
    threshold=None,
    inclusive=False,
    lc=(None, None, None, None),
    provider_scope=None,
):
    return {
        "modelID": model,
        "providerScope": provider_scope,
        "displayName": display,
        "inputPerMTok": inp,
        "cachedInputPerMTok": cached,
        "cacheWritePerMTok": write,
        "outputPerMTok": out,
        "longContextThresholdTokens": threshold,
        "longContextInclusive": inclusive,
        "longContextInputPerMTok": lc[0],
        "longContextCachedInputPerMTok": lc[1],
        "longContextCacheWritePerMTok": lc[2],
        "longContextOutputPerMTok": lc[3],
        "effectiveFrom": effective_from,
        "effectiveTo": effective_to,
        "sourceURL": source,
        "confidence": confidence,
    }


def from_sol(entry, **dates):
    details = entry.get("rateDetails") or {}
    write = entry.get("cacheWrite5mPerMTok") or details.get("cacheWrite30mPerMTok")
    long_write = details.get("longContextCacheWrite5mPerMTok") or details.get("longContextCacheWrite30mPerMTok")
    return price(
        entry["model"],
        entry.get("displayName"),
        entry["inputPerMTok"],
        entry.get("cachedInputPerMTok"),
        write,
        entry["outputPerMTok"],
        entry.get("sourceURL"),
        entry.get("confidence"),
        threshold=entry.get("longContextThresholdTokens"),
        inclusive=details.get("longContextOperator") == ">=",
        lc=(
            entry.get("longContextInputPerMTok"),
            entry.get("longContextCachedInputPerMTok"),
            long_write,
            entry.get("longContextOutputPerMTok"),
        ),
        **dates,
    )


dated_starts = {
    "gemini-4-carbon": "2026-12-01",
    "gemini-4-argon": "2026-12-01",
    "gpt-5.6-sol": "2026-12-01",
    "claude-opus-5-6": sol_entries["claude-opus-5-6"]["effectiveDate"],
    "claude-sonnet-5-6": sol_entries["claude-sonnet-5-6"]["effectiveDate"],
}
dated_ends = {"gemini-3.8-flash": "2026-12-31"}
entries = []
for model, entry in sol_entries.items():
    if entry.get("currency") != "USD" or entry.get("inputPerMTok") is None or entry.get("outputPerMTok") is None:
        continue
    entries.append(from_sol(entry, effective_from=dated_starts.get(model), effective_to=dated_ends.get(model)))

google_pricing = "https://aistudio.google.com/docs/pricing"
for model, display in [("gemini-4-carbon", "Gemini 4 Carbon"), ("gemini-4-argon", "Gemini 4 Argon")]:
    entries.append(price(model, display, 2, 0.1, None, 10, google_pricing, "official", effective_to="2026-11-30"))
entries.append(
    price(
        "gemini-3.8-flash",
        "Gemini 3.8 Flash",
        1.5,
        0.15,
        None,
        7.5,
        google_pricing,
        "official-ambiguous",
        effective_from="2027-01-01",
    )
)
entries.append(
    price(
        "gpt-5.6-sol",
        "GPT-5.6 Sol",
        4,
        0.4,
        None,
        20,
        "https://developers.openai.com/api/docs/pricing",
        "official-ambiguous",
        effective_to="2026-11-30",
    )
)
sonnet45 = sol_entries["claude-sonnet-4-5"]["rateDetails"]["historicalStandard"]
entries.append(
    price(
        "claude-sonnet-4-5",
        "Claude Sonnet 4.5",
        sonnet45["inputPerMTok"],
        sonnet45["cachedInputPerMTok"],
        sonnet45["cacheWrite5mPerMTok"],
        sonnet45["outputPerMTok"],
        "https://platform.claude.com/docs/en/about-claude/pricing",
        "official",
        effective_to="2026-11-30",
    )
)
composer = sol_entries["grok-composer-2.5-fast"]["rateDetails"]["productRate"]
entries.append(
    price(
        "grok-composer-2.5-fast",
        "Grok Composer 2.5 Fast",
        composer["inputPerMTok"],
        composer["cachedInputPerMTok"],
        None,
        composer["outputPerMTok"],
        "https://docs.grok.com/build/agents-window/models/cursor-composer-2-5",
        "official-ambiguous",
        provider_scope="cursor",
    )
)
codex_history_path = source_path.parent / "sol-pricing-codex.json"
for entry in json.loads(codex_history_path.read_text()):
    entries.append(from_sol(entry))
for alias, base in [("gemini-4-argon-trial", "gemini-4-argon")]:
    for entry in [e for e in entries if e["modelID"] == base]:
        entries.append(dict(entry, modelID=alias, confidence="proxy-estimate"))


def swift_value(value):
    if value is None:
        return "nil"
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return repr(float(value))
    escaped = str(value).replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def swift_int(value):
    return "nil" if value is None else str(int(value))


fields = [
    "modelID",
    "providerScope",
    "displayName",
    "inputPerMTok",
    "cachedInputPerMTok",
    "cacheWritePerMTok",
    "outputPerMTok",
    "longContextThresholdTokens",
    "longContextInclusive",
    "longContextInputPerMTok",
    "longContextCachedInputPerMTok",
    "longContextCacheWritePerMTok",
    "longContextOutputPerMTok",
    "effectiveFrom",
    "effectiveTo",
    "sourceURL",
    "confidence",
]
lines = [
    "extension ModelPriceCatalog {",
    '    public static let version = "2026-12-24.1"',
    "",
    "    public static let entries: [ModelPrice] = [",
]
for entry in sorted(entries, key=lambda e: (e["modelID"], e["effectiveFrom"] or "")):
    lines.append("        ModelPrice(")
    for index, field in enumerate(fields):
        if field == "longContextThresholdTokens":
            value = swift_int(entry[field])
        elif field == "longContextInclusive":
            value = "true" if entry[field] else "false"
        else:
            value = swift_value(entry[field])
        comma = "," if index < len(fields) - 1 else ""
        lines.append(f"            {field}: {value}{comma}")
    lines.append("        ),")
lines += ["    ]", "}", ""]
output_path.write_text("\n".join(lines))
print(f"wrote {len(entries)} price rows for {len({e['modelID'] for e in entries})} models to {output_path}")
