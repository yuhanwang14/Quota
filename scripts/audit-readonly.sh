#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SEARCH_DIR="$ROOT_DIR/Sources"
if [[ ! -d "$SEARCH_DIR" ]]; then
    echo "Error: Sources directory not found at $SEARCH_DIR" >&2
    exit 1
fi

FAILED=0

check_forbidden() {
    local label="$1"
    local pattern="$2"
    local flags="${3:--rnE}"
    local matches
    matches="$(grep $flags -- "$pattern" "$SEARCH_DIR" || true)"
    if [[ -n "$matches" ]]; then
        echo "FAIL [$label]:"
        echo "$matches"
        FAILED=1
    else
        echo "PASS [$label]"
    fi
}

check_forbidden "admin-api-token" "admin-api-token"
check_forbidden "runtime-port.json" "runtime-port\.json"
check_forbidden "auth.json" "auth\.json"
check_forbidden "local-credentials.json" "local-credentials\.json"
check_forbidden "ItemTable" "ItemTable"
check_forbidden "cursorAuth" "cursorAuth"
check_forbidden "URLSession" "URLSession"
check_forbidden "NWConnection" "NWConnection"
check_forbidden "reset-credits" "reset-credits"
check_forbidden "account use" "account[[:space:]]+use|\"use\""
check_forbidden "account remove" "account[[:space:]]+remove|\"remove\""
check_forbidden "SQLITE_OPEN_READWRITE" "SQLITE_OPEN_READWRITE"
check_forbidden "SQLITE_OPEN_CREATE" "SQLITE_OPEN_CREATE"
check_forbidden "database copy primitives" "copyItem|copyfile|clonefile|sqlite3_backup|NSFileCoordinator|\\bditto\\b"
check_forbidden "SQL write statements" "INSERT[[:space:]]+INTO|CREATE[[:space:]]+TABLE|UPDATE[[:space:]]+[A-Za-z0-9_]+[[:space:]]+SET|DELETE[[:space:]]+FROM" "-rniE"
check_forbidden "macOS 27 effectIsInteractive" "effectIsInteractive"
check_forbidden "zsh fallback for zstd" "command[[:space:]]+-v[[:space:]]+zstd"

CODEX_SESSIONS_OUTSIDE="$(grep -rnE -- "\.codex/sessions|archived_sessions" "$SEARCH_DIR" | grep -v "^$SEARCH_DIR/QuotaCore/Providers/CodexRolloutReader\.swift:" || true)"
if [[ -n "$CODEX_SESSIONS_OUTSIDE" ]]; then
    echo "FAIL [codex sessions scan outside CodexRolloutReader.swift]:"
    echo "$CODEX_SESSIONS_OUTSIDE"
    FAILED=1
else
    echo "PASS [codex sessions scan restricted to CodexRolloutReader.swift]"
fi

ZSTD_COMMAND_RUNNER="$(grep -rnE -- "zstd" "$SEARCH_DIR/QuotaCore/Process/CommandRunner.swift" || true)"
if [[ -n "$ZSTD_COMMAND_RUNNER" ]]; then
    echo "FAIL [zstd referenced in CommandRunner.swift]:"
    echo "$ZSTD_COMMAND_RUNNER"
    FAILED=1
else
    echo "PASS [no zstd in CommandRunner.swift]"
fi

ZSTD_DC_OUTSIDE="$(grep -rnE -- "\"-dc\"" "$SEARCH_DIR" | grep -v "^$SEARCH_DIR/QuotaCore/Providers/CodexRolloutReader\.swift:" || true)"
if [[ -n "$ZSTD_DC_OUTSIDE" ]]; then
    echo "FAIL [zstd -dc flag outside CodexRolloutReader.swift]:"
    echo "$ZSTD_DC_OUTSIDE"
    FAILED=1
else
    echo "PASS [zstd -dc restricted to CodexRolloutReader.swift]"
fi

SPAWN_OUTSIDE="$(grep -rnE -- "posix_spawn|ProcessExecutor|NSTask|\bProcess\(" "$SEARCH_DIR" | grep -vE "^$SEARCH_DIR/QuotaCore/Process/(CommandRunner|ToolLocator)\.swift:|^$SEARCH_DIR/QuotaCore/Providers/CodexRolloutReader\.swift:" || true)"
if [[ -n "$SPAWN_OUTSIDE" ]]; then
    echo "FAIL [process execution outside allowed files]:"
    echo "$SPAWN_OUTSIDE"
    FAILED=1
else
    echo "PASS [process execution restricted to CommandRunner, ToolLocator, CodexRolloutReader]"
fi

COMMAND_RUNNER_FILE="$SEARCH_DIR/QuotaCore/Process/CommandRunner.swift"

extract_block() {
    local header="$1"
    local closing="$2"
    awk -v header="$header" -v closing="$closing" '
        $0 == header { in_block=1 }
        in_block { print }
        in_block && $0 == closing { exit }
    ' "$COMMAND_RUNNER_FILE"
}

check_exact_text() {
    local label="$1"
    local expected="$2"
    local actual="$3"
    if [[ "$actual" == "$expected" ]]; then
        echo "PASS [$label]"
    else
        echo "FAIL [$label]:"
        diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") || true
        FAILED=1
    fi
}

EXPECTED_INVOCATION_CASES="$(cat <<'EOF'
    case ocxAccountList(refresh: Bool)
    case ocxUsage(range: UsageRange, surface: UsageSurface)
    case agyUsage
    case agyAccountUsage(AgyExtraAccount)
EOF
)"
ACTUAL_INVOCATION_CASES="$(extract_block "public enum WhitelistedInvocation: Sendable {" "}" | grep -E '^    case ' || true)"
check_exact_text "subprocess allow-list: invocation cases" "$EXPECTED_INVOCATION_CASES" "$ACTUAL_INVOCATION_CASES"

EXPECTED_ARGUMENTS_BLOCK="$(cat <<'EOF'
    public var arguments: [String] {
        switch self {
        case .ocxAccountList(let refresh):
            var args = ["account", "list", "--quota", "--json"]
            if refresh {
                args.append("--refresh")
            }
            return args
        case .ocxUsage(let range, let surface):
            return ["usage", "--range", range.rawValue, "--surface", surface.rawValue, "--json"]
        case .agyUsage, .agyAccountUsage:
            return ["usage", "--json"]
        }
    }
EOF
)"
check_exact_text "subprocess allow-list: hard-coded arguments" "$EXPECTED_ARGUMENTS_BLOCK" "$(extract_block "    public var arguments: [String] {" "    }")"

EXPECTED_ENVIRONMENT_BLOCK="$(cat <<'EOF'
    public var environmentOverrides: [String: String] {
        switch self {
        case .ocxAccountList, .ocxUsage, .agyUsage:
            return [:]
        case .agyAccountUsage(let account):
            return ["HOME": account.homeDirectory, "AGY_CLI_FORCE_FILE_TOKEN_STORAGE": "1"]
        }
    }
EOF
)"
check_exact_text "subprocess allow-list: environment overrides" "$EXPECTED_ENVIRONMENT_BLOCK" "$(extract_block "    public var environmentOverrides: [String: String] {" "    }")"

RUNNER_SPAWN_CALLS="$(grep -cE -- "ProcessExecutor\.run\(" "$COMMAND_RUNNER_FILE" || true)"
RUNNER_ARGUMENT_SOURCE="$(grep -cE -- "^[[:space:]]+arguments: invocation\.arguments,$" "$COMMAND_RUNNER_FILE" || true)"
RUNNER_ENVIRONMENT_SOURCE="$(grep -cE -- "let env = Self\.buildEnvironment\(forExecutablePath: validatedPath, invocation: invocation\)$" "$COMMAND_RUNNER_FILE" || true)"
if [[ "$RUNNER_SPAWN_CALLS" -eq 1 && "$RUNNER_ARGUMENT_SOURCE" -eq 1 && "$RUNNER_ENVIRONMENT_SOURCE" -eq 1 ]]; then
    echo "PASS [CommandRunner spawns only allow-listed arguments and environment]"
else
    echo "FAIL [CommandRunner spawn verification failed: calls=$RUNNER_SPAWN_CALLS arguments=$RUNNER_ARGUMENT_SOURCE environment=$RUNNER_ENVIRONMENT_SOURCE]"
    FAILED=1
fi

TOKEN_STORAGE_OUTSIDE="$(grep -rnE -- "AGY_CLI_FORCE_FILE_TOKEN_STORAGE" "$SEARCH_DIR" | grep -v "^$COMMAND_RUNNER_FILE:" || true)"
if [[ -n "$TOKEN_STORAGE_OUTSIDE" ]]; then
    echo "FAIL [AGY_CLI_FORCE_FILE_TOKEN_STORAGE outside CommandRunner.swift]:"
    echo "$TOKEN_STORAGE_OUTSIDE"
    FAILED=1
else
    echo "PASS [AGY_CLI_FORCE_FILE_TOKEN_STORAGE restricted to CommandRunner.swift]"
fi

READER_FILE="$SEARCH_DIR/QuotaCore/Providers/CodexRolloutReader.swift"
if [[ -f "$READER_FILE" ]]; then
    SPAWN_COUNT="$(grep -cE -- "posix_spawn\(" "$READER_FILE" || true)"
    OTHER_EXEC="$(grep -nE -- "ProcessExecutor|NSTask|\bProcess\(" "$READER_FILE" || true)"
    HELPER_DEF_COUNT="$(grep -cE -- "^[[:space:]]*private static func spawnZstdDecompress\(" "$READER_FILE" || true)"
    HELPER_CALL_COUNT="$(grep -vE -- "func spawnZstdDecompress\(" "$READER_FILE" | grep -cE -- "\bspawnZstdDecompress\(" || true)"
    HELPER_BODY="$(awk '
        /^[[:space:]]*private static func spawnZstdDecompress\(/ { in_helper=1 }
        in_helper { print }
        in_helper && /^    \}$/ { in_helper=0 }
    ' "$READER_FILE")"
    ARG_IN_HELPER="$(printf '%s\n' "$HELPER_BODY" | grep -cE -- 'let argvStrings = \[zstdPath,[[:space:]]*"-dc"\]' || true)"
    SPAWN_IN_HELPER="$(printf '%s\n' "$HELPER_BODY" | grep -cE -- 'posix_spawn\([^)]*,[[:space:]]*zstdPath,[^)]*&cArgv,' || true)"
    STDIN_DUP2_IN_HELPER="$(printf '%s\n' "$HELPER_BODY" | grep -cE -- 'posix_spawn_file_actions_adddup2\(&fileActions,[[:space:]]*inputFD,[[:space:]]*STDIN_FILENO\)[[:space:]]*==[[:space:]]*0' || true)"
    CLOEXEC_IN_HELPER="$(printf '%s\n' "$HELPER_BODY" | grep -cE -- 'POSIX_SPAWN_CLOEXEC_DEFAULT' || true)"

    if [[ "$SPAWN_COUNT" -eq 1 \
       && -z "$OTHER_EXEC" \
       && "$HELPER_DEF_COUNT" -eq 1 \
       && "$HELPER_CALL_COUNT" -eq 1 \
       && "$ARG_IN_HELPER" -eq 1 \
       && "$SPAWN_IN_HELPER" -eq 1 \
       && "$STDIN_DUP2_IN_HELPER" -eq 1 \
       && "$CLOEXEC_IN_HELPER" -ge 1 ]]; then
        echo "PASS [CodexRolloutReader spawnZstdDecompress helper strictly verified (1 def, 1 call, [zstdPath, -dc], stdin dup2, CLOEXEC_DEFAULT)]"
    else
        echo "FAIL [CodexRolloutReader spawnZstdDecompress verification failed: spawn=$SPAWN_COUNT def=$HELPER_DEF_COUNT call=$HELPER_CALL_COUNT arg=$ARG_IN_HELPER spawnInHelper=$SPAWN_IN_HELPER stdinDup2=$STDIN_DUP2_IN_HELPER cloexec=$CLOEXEC_IN_HELPER]"
        [[ -n "$OTHER_EXEC" ]] && echo "$OTHER_EXEC"
        FAILED=1
    fi
else
    echo "FAIL [CodexRolloutReader.swift missing]"
    FAILED=1
fi

PLAN_READER_FILE="$SEARCH_DIR/QuotaCore/Providers/AgyPlanFile.swift"
if [[ -f "$PLAN_READER_FILE" ]]; then
    PLAN_PATHS_OUTSIDE="$(grep -rnE -- "\"plans\"|state/plans" "$SEARCH_DIR" | grep -v "^$PLAN_READER_FILE:" || true)"
    PLAN_WRITE_PRIMITIVES="$(grep -nE -- "O_WRONLY|O_RDWR|O_CREAT|O_TRUNC|O_APPEND|\bwrite\(|\.write\(|unlink|rename|fopen|FileManager|FileHandle" "$PLAN_READER_FILE" || true)"
    PLAN_OPENS_WITHOUT_RDONLY="$(grep -nE -- "Darwin\.open(at)?\(" "$PLAN_READER_FILE" | grep -v "O_RDONLY" || true)"
    PLAN_OPENATS_FOLLOWING_LINKS="$(grep -nE -- "Darwin\.openat\(" "$PLAN_READER_FILE" | grep -v "O_NOFOLLOW" || true)"
    PLAN_OPENAT_COUNT="$(grep -cE -- "Darwin\.openat\(" "$PLAN_READER_FILE" || true)"
    if [[ -z "$PLAN_PATHS_OUTSIDE" \
       && -z "$PLAN_WRITE_PRIMITIVES" \
       && -z "$PLAN_OPENS_WITHOUT_RDONLY" \
       && -z "$PLAN_OPENATS_FOLLOWING_LINKS" \
       && "$PLAN_OPENAT_COUNT" -ge 1 ]]; then
        echo "PASS [agy plan files read only in AgyPlanFile.swift, read-only with O_NOFOLLOW]"
    else
        echo "FAIL [agy plan file access]:"
        [[ -n "$PLAN_PATHS_OUTSIDE" ]] && echo "plan paths outside AgyPlanFile.swift:" && echo "$PLAN_PATHS_OUTSIDE"
        [[ -n "$PLAN_WRITE_PRIMITIVES" ]] && echo "write primitives in AgyPlanFile.swift:" && echo "$PLAN_WRITE_PRIMITIVES"
        [[ -n "$PLAN_OPENS_WITHOUT_RDONLY" ]] && echo "opens without O_RDONLY:" && echo "$PLAN_OPENS_WITHOUT_RDONLY"
        [[ -n "$PLAN_OPENATS_FOLLOWING_LINKS" ]] && echo "openat without O_NOFOLLOW:" && echo "$PLAN_OPENATS_FOLLOWING_LINKS"
        [[ "$PLAN_OPENAT_COUNT" -lt 1 ]] && echo "no openat calls found"
        FAILED=1
    fi
else
    echo "FAIL [AgyPlanFile.swift missing]"
    FAILED=1
fi


IMMUTABLE_OUTSIDE="$(grep -rn -- "immutable=1" "$SEARCH_DIR" | grep -v "^$SEARCH_DIR/QuotaCore/Providers/ReadOnlySQLite\.swift:" || true)"
if [[ -n "$IMMUTABLE_OUTSIDE" ]]; then
    echo "FAIL [immutable=1 outside ReadOnlySQLite.swift]:"
    echo "$IMMUTABLE_OUTSIDE"
    FAILED=1
else
    echo "PASS [immutable=1 restricted to ReadOnlySQLite.swift]"
fi

if grep -rnq "SQLITE_OPEN_READONLY" "$SEARCH_DIR" && grep -rnq "sqlite3_busy_timeout" "$SEARCH_DIR"; then
    echo "PASS [SQLITE_OPEN_READONLY + sqlite3_busy_timeout present]"
else
    echo "FAIL [Missing SQLITE_OPEN_READONLY or sqlite3_busy_timeout in Sources]"
    FAILED=1
fi

if [[ "$FAILED" -ne 0 ]]; then
    echo "Read-only static audit FAILED." >&2
    exit 1
fi

echo "Read-only static audit PASSED."
