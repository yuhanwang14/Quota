# ADR-0012: Text redaction boundaries, tool discovery, and subprocess descriptor isolation

## Status

Accepted (2026-12-07)

## Context

Quota handles error summaries, paths, and account identifiers that come from external command-line tools and local logs. It also has to locate and run the `ocx`, `agy`, and `zstd` binaries in the user's environment. Careless handling can let partial credentials bypass length truncation, cause redaction collisions, follow malicious symbolic links, or let subprocesses inherit the parent's file descriptors and cause deadlocks or unauthorized execution.

## Decision

1. Text redaction boundaries (`TextSanitizer`)
   - `TextSanitizer.sanitizeErrorSummary(_:maxLength:)` runs full redaction first and only then collapses whitespace and truncates the length. This prevents a truncated email or key prefix from slipping past regex matching.
   - `TextSanitizer.safeAccountIDComponent(_:)` keeps valid hexadecimal or UUID values unchanged. For any other raw account ID that is sensitive or contains a path, it computes a deterministic SHA256 prefix hash (`id-...`). This prevents multiple sensitive accounts from all colliding into a single redacted placeholder (`TextSanitizer.redactedPlaceholder`) when merged or used as keys.
   - If `TextSanitizer.isLikelyStandaloneLocalPath(_:)` meets another path root prefix after whitespace, it hands the text to segment-by-segment free-text redaction.
   - The free-text path scan keeps English apostrophes inside single quotes (such as `Alice's` and `O'Brien`). When a scan inside an unclosed quote reaches a clause separator (`:` or `,`) followed by whitespace or end of line, it truncates the path so the trailing error message is kept. Network URL schemes other than `file://` (such as `https://`) pass through without local path replacement.
2. Read-only tool discovery and validation (`ToolLocator`)
   - `ToolLocator` discovers `ocx` and `agy` in a strict three-stage order. It tries the manual override path first, then a static directory scan without a shell, then a `/bin/zsh -lic` fallback with sentinel filtering.
   - `ToolLocator.resolveNvmAliasSpec(homeDirectory:)` follows at most 3 hops of indirect aliases. It keeps a visited set to prevent cycles, and it requires both the alias identifier and the resolved regular file to stay inside `~/.nvm/alias`.
   - `ToolLocator.validateManualPath(_:for:)` never runs the target binary. It checks only the file name, directory constraints (such as `opencodex/bin/ocx*`), and, for `agy`, the 4-byte Mach-O magic number at the start of the target file.
3. Subprocess execution and descriptor safety (`ProcessExecutor`, `CommandRunner`)
   - Before it configures `posix_spawn_file_actions_t`, `ProcessExecutor.run` raises all stdout/stderr pipe descriptors above `STDERR_FILENO` and sets `FD_CLOEXEC`. This prevents `dup2` and close actions from overwriting each other.
   - After the process group exits, the wait for pipe EOF has a time limit (`postExitReadMaxWaitSeconds`). This prevents orphaned descendant processes that hold the pipe's write end from blocking I/O forever.

## Consequences

Error text, caches, and `--dump-snapshot` do not leak local paths, emails, or keys. External tool discovery and subprocess cleanup are predictable, never depend on running an unknown binary, and never hang for a long time.
