# ADR-0006: No comments in code

## Status

Accepted (2026-12-07)

## Context

Agents wrote most of the code in this repository. Comments have three main problems. Comments that restate the code carry no information. Comments that excuse a temporary implementation lead agents to copy the same approach elsewhere. Comments that mention old batches, old files, and old implementations are outdated and mislead later readers. The valuable comments are the few that record design decisions, but they are scattered through the code and hard to find.

## Decision

- Code has no comments. Names, types, and structure express intent.
- Design decisions are written as ADRs in docs/adr/.
- Temporary implementations are tracked with GitHub issues.
- `scripts/lint-comments.py` runs a ratchet check against `scripts/comment-baseline.json`. The comment count of each file can only go down, and new files must have zero. CI runs this check on every push and pull request.
- Existing comments are handled with the `.agents/skills/delete-comment` skill, which sorts them into four categories: tautology, excuse, outdated, and decision record.

## Consequences

- To find the reason behind a design, read docs/adr/.
- The only exceptions are `swift-tools-version` in `Package.swift` and script shebangs.
