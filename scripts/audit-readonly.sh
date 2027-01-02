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
check_forbidden "raw editor records" "SELECT[[:space:]]+(value|key|\\*)[[:space:]]+FROM[[:space:]]+cursorDiskKV" "-rniE"
check_forbidden "sensitive client tables" "(FROM|JOIN)[[:space:]]+(credentials?|accounts?|settings|providers|session_log_sync|part)([[:space:]]|$)" "-rniE"
check_forbidden "raw usage database records" "SELECT[[:space:]]+(data|\\*)[[:space:]]+FROM[[:space:]]+(message|proxy_request_logs)([[:space:]]|$)" "-rniE"
check_forbidden "non-URLSession network APIs" "NWConnection|NWListener|NWBrowser|NWEndpoint|NWPathMonitor|CFSocket|CFNetwork|CFReadStreamCreateForHTTPRequest|CFHTTPMessage|NSURLConnection|NSURLSession|URLSession\.shared|HTTPCookieStorage\.shared|URLCache\.shared"
check_forbidden "reset-credits" "reset-credits"
check_forbidden "account use" "account[[:space:]]+use|\"use\""
check_forbidden "account remove" "account[[:space:]]+remove|\"remove\""
check_forbidden "SQLITE_OPEN_READWRITE" "SQLITE_OPEN_READWRITE"
check_forbidden "SQLITE_OPEN_CREATE" "SQLITE_OPEN_CREATE"
check_forbidden "database copy primitives" "copyfile|clonefile|sqlite3_backup|NSFileCoordinator|\\bditto\\b"
check_forbidden "SQL write statements" "INSERT[[:space:]]+INTO|CREATE[[:space:]]+TABLE|UPDATE[[:space:]]+[A-Za-z0-9_]+[[:space:]]+SET|DELETE[[:space:]]+FROM" "-rniE"
check_forbidden "macOS 27 effectIsInteractive" "effectIsInteractive"
check_forbidden "zsh fallback for zstd" "command[[:space:]]+-v[[:space:]]+zstd"

UPDATER_FEED_FILE="$SEARCH_DIR/QuotaCore/Updater/UpdateFeed.swift"
UPDATER_NET_FILE="$SEARCH_DIR/QuotaCore/Updater/UpdateNetworkClient.swift"
UPDATER_INSTALLER_FILE="$SEARCH_DIR/QuotaCore/Updater/UpdateInstaller.swift"
UPDATER_CONTROLLER_FILE="$SEARCH_DIR/Quota/App/AppUpdateController.swift"
PRICE_CATALOG_FILE="$SEARCH_DIR/QuotaCore/Pricing/ModelPriceCatalog+Entries.swift"
FX_NET_FILE="$SEARCH_DIR/QuotaCore/Pricing/ExchangeRateClient.swift"

URLSESSION_OUTSIDE="$(grep -rnE -- "URLSession|URLSessionConfiguration|URLSessionTask|URLRequest|HTTPURLResponse" "$SEARCH_DIR" | grep -vF -e "$UPDATER_NET_FILE:" -e "$FX_NET_FILE:" || true)"
if [[ -n "$URLSESSION_OUTSIDE" ]]; then
    echo "FAIL [URLSession outside the updater and reference rate client]:"
    echo "$URLSESSION_OUTSIDE"
    FAILED=1
else
    echo "PASS [URLSession restricted to the updater and reference rate client]"
fi

CLOUDKIT_FILE="$SEARCH_DIR/Quota/Sync/CompanionCloudSync.swift"
CLOUDKIT_OUTSIDE="$(grep -rnE --exclude='*.png' -- "import[[:space:]]+([a-z]+[[:space:]]+)?CloudKit|\bCK[A-Z][A-Za-z]*\b|CKCurrentUserDefaultName" "$SEARCH_DIR" | grep -v "^$CLOUDKIT_FILE:" || true)"
if [[ -n "$CLOUDKIT_OUTSIDE" ]]; then
    echo "FAIL [CloudKit outside CompanionCloudSync.swift]:"
    echo "$CLOUDKIT_OUTSIDE"
    FAILED=1
else
    echo "PASS [CloudKit restricted to CompanionCloudSync.swift]"
fi

if [[ -f "$CLOUDKIT_FILE" ]]; then
    CK_IMPORTS="$(grep -cE -- "^import CloudKit$" "$CLOUDKIT_FILE" || true)"
    CK_CONTAINERS="$(grep -cF -- "CKContainer(identifier: CompanionCloudSchema.containerIdentifier)" "$CLOUDKIT_FILE" || true)"
    CK_ELIGIBILITY_GUARD="$(grep -cF -- "guard eligibility.isEligible else { return nil }" "$CLOUDKIT_FILE" || true)"
    CK_PRIVATE_DB="$(grep -cF -- "database = container.privateCloudDatabase" "$CLOUDKIT_FILE" || true)"
    CK_ENCRYPTED_PAYLOAD="$(grep -cF -- "record.encryptedValues[CompanionCloudSchema.payloadKey] = upload.payload" "$CLOUDKIT_FILE" || true)"
    CK_FORBIDDEN="$(grep -nE -- "publicCloudDatabase|sharedCloudDatabase|CKAsset|CKShare|record\[CompanionCloudSchema\.payloadKey\]|CoordinatorSnapshot|DumpSnapshotPayload|JSONEncoder|URLSession" "$CLOUDKIT_FILE" || true)"
    if [[ "$CK_IMPORTS" -eq 1 \
       && "$CK_CONTAINERS" -eq 1 \
       && "$CK_ELIGIBILITY_GUARD" -eq 1 \
       && "$CK_PRIVATE_DB" -eq 1 \
       && "$CK_ENCRYPTED_PAYLOAD" -eq 1 \
       && -z "$CK_FORBIDDEN" ]]; then
        echo "PASS [CompanionCloudSync writes only the encrypted companion payload to the private database after the entitlement check]"
    else
        echo "FAIL [CompanionCloudSync policy check failed: imports=$CK_IMPORTS containers=$CK_CONTAINERS eligibility=$CK_ELIGIBILITY_GUARD private=$CK_PRIVATE_DB encrypted=$CK_ENCRYPTED_PAYLOAD]"
        [[ -n "$CK_FORBIDDEN" ]] && echo "$CK_FORBIDDEN"
        FAILED=1
    fi
else
    echo "FAIL [CompanionCloudSync.swift missing]"
    FAILED=1
fi

if [[ -f "$UPDATER_NET_FILE" ]]; then
    NET_MISSING=0
    grep -qF "URLSessionConfiguration.ephemeral" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "config.httpCookieStorage = nil" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "config.httpShouldSetCookies = false" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "config.httpCookieAcceptPolicy = .never" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "config.urlCache = nil" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "httpShouldHandleCookies = false" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF 'httpMethod = "GET"' "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "willPerformHTTPRedirection" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "UpdateURLPolicy.isAllowedRedirectURL" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "UpdateURLPolicy.latestReleaseURL" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF "UpdateURLPolicy.isValidAssetURL" "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF '"application/vnd.github+json"' "$UPDATER_NET_FILE" || NET_MISSING=1
    grep -qF '"Quota/' "$UPDATER_NET_FILE" || NET_MISSING=1
    NET_FORBIDDEN_METHODS="$(grep -nE -- '"(POST|PUT|PATCH|DELETE|HEAD)"' "$UPDATER_NET_FILE" || true)"
    if [[ "$NET_MISSING" -eq 0 && -z "$NET_FORBIDDEN_METHODS" ]]; then
        echo "PASS [UpdateNetworkClient enforces ephemeral HTTPS GET without cookies/cache]"
    else
        echo "FAIL [UpdateNetworkClient network policy check failed: missing=$NET_MISSING]"
        [[ -n "$NET_FORBIDDEN_METHODS" ]] && echo "$NET_FORBIDDEN_METHODS"
        FAILED=1
    fi
else
    echo "FAIL [UpdateNetworkClient.swift missing]"
    FAILED=1
fi

OTHER_URLS="$(grep -rnE -- "https?://" "$SEARCH_DIR" \
    | grep -v "^$PRICE_CATALOG_FILE:" \
    | grep -vF "$FX_NET_FILE:" \
    | grep -v "^$UPDATER_FEED_FILE:" || true)"
if [[ -n "$OTHER_URLS" ]]; then
    echo "FAIL [unexpected URLs outside pricing references, ECB and the updater]:"
    echo "$OTHER_URLS"
    FAILED=1
else
    echo "PASS [no unexpected URLs in Sources]"
fi

extract_block_in_file() {
    local file="$1"
    local header="$2"
    local closing="$3"
    awk -v header="$header" -v closing="$closing" '
        $0 == header { in_block=1 }
        in_block { print }
        in_block && $0 == closing { exit }
    ' "$file"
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

if [[ -f "$FX_NET_FILE" ]]; then
    FX_URL='    static let endpoint = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!'
    check_exact_text "ECB daily feed is the only rate endpoint" "$FX_URL" "$(grep -E 'https?://|URL\(string:' "$FX_NET_FILE" || true)"
    FX_MISSING=0
    for required in \
        'static func fetch() async throws -> Data' 'URLSessionConfiguration.ephemeral' \
        'config.httpCookieStorage = nil' 'config.httpShouldSetCookies = false' \
        'config.httpCookieAcceptPolicy = .never' 'config.urlCredentialStorage = nil' 'config.urlCache = nil' \
        'delegate: NoRedirects()' 'willPerformHTTPRedirection' 'completionHandler(nil)' \
        'URLRequest(url: endpoint,' 'request.httpShouldHandleCookies = false' 'request.httpMethod = "GET"' \
        'session.bytes(for: request)' 'http.statusCode == 200, http.url == endpoint' 'guard data.count < byteLimit'; do
        grep -qF -- "$required" "$FX_NET_FILE" || FX_MISSING=1
    done
    if [[ "$FX_MISSING" != 0 ]] || grep -qE 'httpBody|[sS]etValue|addValue|[hH]eader|[uU]pload|[pP]roxyDictionary|request\.url|httpMethod = "[^G]|"POST"|"PUT"|"PATCH"|"DELETE"|URLComponents|UserDefaults|FileManager|ProcessInfo|CommandLine' "$FX_NET_FILE"; then
        echo "FAIL [anonymous fixed ECB GET, bounded response, no credentials or redirects]"
        FAILED=1
    else
        echo "PASS [anonymous fixed ECB GET, bounded response, no credentials or redirects]"
    fi
else
    echo "FAIL [missing ExchangeRateClient.swift]"
    FAILED=1
fi

if [[ -f "$UPDATER_FEED_FILE" ]]; then
    FEED_URLS="$(grep -nE -- "https?://" "$UPDATER_FEED_FILE" | cut -d: -f2- || true)"
    EXPECTED_FEED_URLS="$(cat <<'EOF'
    public static let latestReleaseURLString = "https://api.github.com/repos/yuhanwang14/Quota/releases/latest"
    public static let assetDownloadURLPrefix = "https://github.com/yuhanwang14/Quota/releases/download/"
EOF
)"
    check_exact_text "updater pinned URLs in UpdateFeed.swift" "$EXPECTED_FEED_URLS" "$FEED_URLS"

    EXPECTED_REDIRECT_HOSTS="$(cat <<'EOF'
    public static let allowedRedirectHosts: Set<String> = [
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]
EOF
)"
    ACTUAL_REDIRECT_HOSTS="$(extract_block_in_file "$UPDATER_FEED_FILE" "    public static let allowedRedirectHosts: Set<String> = [" "    ]")"
    check_exact_text "updater pinned redirect hosts" "$EXPECTED_REDIRECT_HOSTS" "$ACTUAL_REDIRECT_HOSTS"

    ASSET_PATH_PIN="$(grep -cF 'let requiredPathPrefix = "/yuhanwang14/Quota/releases/download/"' "$UPDATER_FEED_FILE" || true)"
    SIGN_REQ_PIN="$(grep -cF 'public static let requirementString = #"anchor apple generic and identifier "com.yuhanwang.quota" and certificate leaf[subject.OU] = "H757XFW8A9""#' "$UPDATER_FEED_FILE" || true)"
    FLAG_STRICT="$(grep -cF 'kSecCSStrictValidate' "$UPDATER_FEED_FILE" || true)"
    FLAG_ARCH="$(grep -cF 'kSecCSCheckAllArchitectures' "$UPDATER_FEED_FILE" || true)"
    FLAG_NESTED="$(grep -cF 'kSecCSCheckNestedCode' "$UPDATER_FEED_FILE" || true)"
    if [[ "$ASSET_PATH_PIN" -eq 1 && "$SIGN_REQ_PIN" -eq 1 && "$FLAG_STRICT" -eq 1 && "$FLAG_ARCH" -eq 1 && "$FLAG_NESTED" -eq 1 ]]; then
        echo "PASS [UpdateFeed pins asset path prefix and code signing requirement]"
    else
        echo "FAIL [UpdateFeed asset path or code signing policy mismatch]"
        FAILED=1
    fi
else
    echo "FAIL [UpdateFeed.swift missing]"
    FAILED=1
fi

COPYITEM_OUTSIDE="$(grep -rnE -- "\bcopyItem\b" "$SEARCH_DIR" | grep -v "^$UPDATER_INSTALLER_FILE:" || true)"
if [[ -n "$COPYITEM_OUTSIDE" ]]; then
    echo "FAIL [copyItem outside UpdateInstaller.swift]:"
    echo "$COPYITEM_OUTSIDE"
    FAILED=1
else
    echo "PASS [copyItem restricted to UpdateInstaller.swift]"
fi

if [[ -f "$UPDATER_INSTALLER_FILE" ]]; then
    INSTALLER_COPY_COUNT="$(grep -cE -- "\bcopyItem\(" "$UPDATER_INSTALLER_FILE" || true)"
    INSTALLER_DB_REFS="$(grep -nE -- "sqlite|SQLite|\.db|\.vscdb|state_|conversations|Providers" "$UPDATER_INSTALLER_FILE" || true)"
    if [[ "$INSTALLER_COPY_COUNT" -eq 1 && -z "$INSTALLER_DB_REFS" ]]; then
        echo "PASS [UpdateInstaller copies only staged app bundle with no database references]"
    else
        echo "FAIL [UpdateInstaller copy/db check failed: copyCount=$INSTALLER_COPY_COUNT]"
        [[ -n "$INSTALLER_DB_REFS" ]] && echo "$INSTALLER_DB_REFS"
        FAILED=1
    fi
else
    echo "FAIL [UpdateInstaller.swift missing]"
    FAILED=1
fi

REPLACE_OUTSIDE="$(grep -rnE -- "replaceItemAt" "$SEARCH_DIR" | grep -v "^$UPDATER_INSTALLER_FILE:" || true)"
RELAUNCH_OUTSIDE="$(grep -rnE -- "openApplication|createsNewApplicationInstance" "$SEARCH_DIR" | grep -v "^$UPDATER_CONTROLLER_FILE:" || true)"
if [[ -z "$REPLACE_OUTSIDE" && -z "$RELAUNCH_OUTSIDE" ]]; then
    echo "PASS [replaceItemAt and openApplication restricted to updater files]"
else
    echo "FAIL [replaceItemAt or openApplication outside updater files]:"
    [[ -n "$REPLACE_OUTSIDE" ]] && echo "$REPLACE_OUTSIDE"
    [[ -n "$RELAUNCH_OUTSIDE" ]] && echo "$RELAUNCH_OUTSIDE"
    FAILED=1
fi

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

HDIUTIL_OUTSIDE="$(grep -rnE -- "hdiutil" "$SEARCH_DIR" | grep -vE "^$SEARCH_DIR/QuotaCore/Process/CommandRunner\.swift:|^$UPDATER_INSTALLER_FILE:" || true)"
if [[ -n "$HDIUTIL_OUTSIDE" ]]; then
    echo "FAIL [hdiutil referenced outside CommandRunner.swift and UpdateInstaller.swift]:"
    echo "$HDIUTIL_OUTSIDE"
    FAILED=1
else
    echo "PASS [hdiutil restricted to CommandRunner.swift and UpdateInstaller.swift]"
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
    extract_block_in_file "$COMMAND_RUNNER_FILE" "$1" "$2"
}

EXPECTED_INVOCATION_CASES="$(cat <<'EOF'
    case ocxAccountList(refresh: Bool)
    case ocxUsage(range: UsageRange, surface: UsageSurface)
    case ocxCalendarUsage(OcxCalendarWindow)
    case agyUsage
    case agyAccountUsage(AgyExtraAccount)
    case hdiutilAttach(mountPoint: String, dmgPath: String)
    case hdiutilDetach(mountPoint: String, force: Bool)
EOF
)"
ACTUAL_INVOCATION_CASES="$(extract_block "public enum WhitelistedInvocation: Sendable {" "}" | grep -E '^    case ' || true)"
check_exact_text "subprocess allow-list: invocation cases" "$EXPECTED_INVOCATION_CASES" "$ACTUAL_INVOCATION_CASES"

EXPECTED_FIXED_EXECUTABLE_BLOCK="$(cat <<'EOF'
    public var fixedExecutablePath: String? {
        switch self {
        case .hdiutilAttach, .hdiutilDetach:
            return "/usr/bin/hdiutil"
        case .ocxAccountList, .ocxUsage, .ocxCalendarUsage, .agyUsage, .agyAccountUsage:
            return nil
        }
    }
EOF
)"
check_exact_text "subprocess allow-list: fixed executable path" "$EXPECTED_FIXED_EXECUTABLE_BLOCK" "$(extract_block "    public var fixedExecutablePath: String? {" "    }")"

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
        case .ocxCalendarUsage(let window):
            return [
                "usage", "--range", window.range.rawValue, "--surface", window.surface.rawValue,
                "--since", String(window.since), "--until", String(window.until), "--json"
            ]
        case .agyUsage, .agyAccountUsage:
            return ["usage", "--json"]
        case .hdiutilAttach(let mountPoint, let dmgPath):
            return ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint, dmgPath]
        case .hdiutilDetach(let mountPoint, let force):
            var args = ["detach", mountPoint]
            if force {
                args.append("-force")
            }
            return args
        }
    }
EOF
)"
check_exact_text "subprocess allow-list: hard-coded arguments" "$EXPECTED_ARGUMENTS_BLOCK" "$(extract_block "    public var arguments: [String] {" "    }")"

EXPECTED_ENVIRONMENT_BLOCK="$(cat <<'EOF'
    public var environmentOverrides: [String: String] {
        switch self {
        case .ocxAccountList, .ocxUsage, .ocxCalendarUsage, .agyUsage, .hdiutilAttach, .hdiutilDetach:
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
RUNNER_HDIUTIL_CHECK="$(grep -cF 'fixedPath == "/usr/bin/hdiutil"' "$COMMAND_RUNNER_FILE" || true)"
if [[ "$RUNNER_SPAWN_CALLS" -eq 1 && "$RUNNER_ARGUMENT_SOURCE" -eq 1 && "$RUNNER_ENVIRONMENT_SOURCE" -eq 1 && "$RUNNER_HDIUTIL_CHECK" -eq 1 ]]; then
    echo "PASS [CommandRunner spawns only allow-listed arguments and environment]"
else
    echo "FAIL [CommandRunner spawn verification failed: calls=$RUNNER_SPAWN_CALLS arguments=$RUNNER_ARGUMENT_SOURCE environment=$RUNNER_ENVIRONMENT_SOURCE hdiutil=$RUNNER_HDIUTIL_CHECK]"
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

check_readonly_nofollow_guard() {
    local label="$1"
    local target_file="$2"
    local require_directory_only="${3:-0}"
    if [[ ! -f "$target_file" ]]; then
        echo "FAIL [$label missing]"
        FAILED=1
        return
    fi
    local open_pattern="(^|[^[:alnum:]_.])(Darwin\.)?open(at)?\("
    local write_primitives opens_without_rdonly opens_without_nofollow opens_without_dir open_count
    write_primitives="$(grep -nE -- "O_WRONLY|O_RDWR|O_CREAT|O_TRUNC|O_APPEND|\bwrite\(|\.write\(|unlink|rename|fopen|FileManager|FileHandle" "$target_file" || true)"
    opens_without_rdonly="$(grep -nE -- "$open_pattern" "$target_file" | grep -v "O_RDONLY" || true)"
    opens_without_nofollow="$(grep -nE -- "$open_pattern" "$target_file" | grep -v "O_NOFOLLOW" || true)"
    opens_without_dir=""
    if [[ "$require_directory_only" -eq 1 ]]; then
        opens_without_dir="$(grep -nE -- "$open_pattern" "$target_file" | grep -v "O_DIRECTORY" || true)"
    fi
    open_count="$(grep -cE -- "$open_pattern" "$target_file" || true)"
    if [[ -z "$write_primitives" \
       && -z "$opens_without_rdonly" \
       && -z "$opens_without_nofollow" \
       && -z "$opens_without_dir" \
       && "$open_count" -ge 1 ]]; then
        echo "PASS [$label opens read-only with O_NOFOLLOW]"
    else
        echo "FAIL [$label read-only / O_NOFOLLOW check]:"
        [[ -n "$write_primitives" ]] && echo "write primitives:" && echo "$write_primitives"
        [[ -n "$opens_without_rdonly" ]] && echo "opens without O_RDONLY:" && echo "$opens_without_rdonly"
        [[ -n "$opens_without_nofollow" ]] && echo "opens without O_NOFOLLOW:" && echo "$opens_without_nofollow"
        [[ -n "$opens_without_dir" ]] && echo "opens without O_DIRECTORY:" && echo "$opens_without_dir"
        [[ "$open_count" -lt 1 ]] && echo "no open/openat calls found"
        FAILED=1
    fi
}

check_readonly_nofollow_guard "LocalFileGuard.swift" "$SEARCH_DIR/QuotaCore/Providers/LocalFileGuard.swift" 0
check_readonly_nofollow_guard "ReadOnlySQLite.swift" "$SEARCH_DIR/QuotaCore/Providers/ReadOnlySQLite.swift" 1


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
