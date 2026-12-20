# ADR-0036 · Separate quota refreshes from history writes

## Status

Accepted for 1.7.3. Extends [0013](0013-history-scanning-caching-and-refresh-policy.md).

## Context

Polling an account changes very little data. Encoding years of local history every few seconds makes a poll expensive even when no one is using a model. Storing two independently updated files creates a different problem. A crash can pair a new reading with the wrong history.

## Decision

Keep snapshot.json as the commit point. It carries a schema version, a save time, account readings and a history generation UUID. A file named snapshot.json.history-UUID.json contains that same UUID and the remaining cache, with quota accounts empty. Both files use the existing local cache directory. Filter disabled sources before saving and sanitize errors in both files.

Serialize loading, publication and cleanup with a file lock. Compare history content and both file identities before reuse. Encode new history first, then atomically replace the manifest. Discard unused generations only after committing. A reader accepts only regular files with a matching generation and schema. A missing or damaged history causes a cache miss. Source files remain the source of truth.

Legacy single-file snapshots still use the previous migrations. The next save adopts this layout. A downgrade may require rebuilding the local cache.

## Consequences

Quota-only changes write a small manifest. Identical polls within storage precision require no write. A changed history temporarily needs space for two generations. Restart cleanup handles interruption between writes. A disabled source is removed from the persisted state on the next successful save, including at startup.

## Verification

SnapshotCacheGenerationTests checks 10,000 unchanged events across four polls after restart, independent writers, encoding failures, interrupted commits, wrong generations, legacy migration, source disable and redaction. The benchmark counts bytes written and file identities so it does not rely on a particular disk speed.
