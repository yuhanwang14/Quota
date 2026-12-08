---
name: delete-comment
description: Use when the user asks to audit, clean up, or delete code comments, or invokes /delete-comment to enforce the repository's zero-comment rule and migrate design decisions into ADRs or GitHub issues.
---

# Clean up code comments

First read `AGENTS.md` at the repository root and confirm the "No comments" rule and the read-only red lines.

## 1. Get the list of comments

The command below lists the comments in the whole repository or in the given paths. When several consecutive lines say the same thing, handle them as one item.

```sh
python3 scripts/lint-comments.py --list
```

To clean up only specific files or directories, pass their paths after `--list`. The only exceptions are `swift-tools-version` on the first line of `Package.swift` and the shebang on the first line of script files.

## 2. Classify

Put each comment into one of the four categories below.

- Tautology (`tautology`) restates what the code already says, for example section markers, paraphrased parameters or return values, and descriptions of obvious arithmetic or steps.
- Excuse (`excuse`) justifies a sloppy, temporary or known-defective implementation. Keeping it lets the bad practice get copied elsewhere.
- Stale (`stale`) mentions code, batch numbers, file paths or historical implementation details that no longer exist or no longer hold.
- Decision record (`decision`) records an important decision that the code does not reveal, for example why a threshold was chosen, why an upstream quirk is handled this way, or why a particular way of counting was chosen.

## 3. Handle each category

- Delete tautology and stale comments outright, together with any blank lines they leave behind. If a comment explains a magic number or an obscure expression, you can extract it into a clearly named constant or local variable, but you must not change any behaviour.
- For an excuse, delete the comment and file a GitHub issue to track the fix. Write the title and body in English. The body states the file and line number of the problem, why the current implementation is inadequate and how to fix it. Write the body to a temporary file first, then submit it with `--body-file` to avoid quote escaping errors.

```sh
BODY_FILE="$(mktemp)"
cat > "$BODY_FILE" << 'EOF'
...
EOF
gh issue create --title "..." --body-file "$BODY_FILE"
rm -f "$BODY_FILE"
```

- For a decision record, delete the comment and write its content into `docs/adr/`. Merge several decisions on the same topic into one ADR. Do not create one ADR per comment. Check the existing numbers in `docs/adr/` first and use the next four-digit number. Name the file `docs/adr/NNNN-english-kebab-case-title.md`. Write the body in English without semicolons, in the format below.

```markdown
# ADR-NNNN: Title

## Status

Accepted (YYYY-MM-DD)

## Context

## Decision

## Consequences
```

`## Decision` must name the types or functions involved, so that readers can trace from the code to the document later.

## 4. Update the baseline and verify

After the cleanup, run the checks below in order.

```sh
python3 scripts/lint-comments.py --update
python3 scripts/lint-comments.py --self-test
python3 scripts/lint-comments.py
./scripts/audit-readonly.sh
swift build
swift test
```

When all checks pass, report the number of deleted lines (`git diff --numstat` can count them for `.swift`, `.sh`, `.py` and `Package.swift`), the list of new ADR files, the list of GitHub issues filed, and whether any comments were kept.
