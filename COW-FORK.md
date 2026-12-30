# Copy-on-write conversation forks

Moirai's `/fork` command creates an independent conversation at a completed
turn boundary. On a supporting APFS volume, it uses `clonefile()` to avoid
copying the durable engine cache and SQLite recall indexes byte for byte.
The parent and child start with shared physical extents, but their later writes
are independent.

This is a file-level copy-on-write operation, not an operating-system process
fork and not a separate model-memory sharing mechanism.

## Terms

Two private roots participate:

| Root | Files | Example |
| --- | --- | --- |
| Ownership root | Canonical conversation and derived metadata | `~/.moirai/session/<conversation-id>/` |
| Engine root | Durable engine/session state | `~/.moirae/session/<engine-id>/` |

A state-assisted fork normally gives the child engine session the same
16-hex ID as the child conversation. A replay fork has no new engine link until
the first turn starts a fresh session.

## User-visible result

The terminal reports either:

- `copy-on-write state`: the child can resume the exact completed engine
  checkpoint;
- `replay fallback`: the child has the canonical transcript and starts a new
  engine session on its next turn.

The native `conversation.fork` response also reports:

```json
{
  "mode": "state",
  "state_kind": "muse",
  "history_indexes": [
    "history.sqlite3",
    "history-vectors.sqlite3"
  ],
  "message_count": 1943
}
```

If one index cannot be safely carried, `history_index_fallback` explains the
reason. Index fallback does not change `mode`.

## Eligibility

Before a state-assisted fork, both gateways require:

- a complete, replayable conversation with no pending turn;
- a clean conversation and engine ownership record;
- no active backend lock, process or socket;
- an exact engine link for the current message count and canonical digest;
- the same model configuration and engine root;
- a supported, validated durable checkpoint.

Supported checkpoint families are:

| Model family | Durable state |
| --- | --- |
| Qwen 3.5 / Qwen 3.8 | `history.tokens`, `context.meta`, `mamba.state`, `attention.kv` |
| Muse Glimmer 1.5 | `history.tokens`, `context.meta`, `mamba.state`, `attention.kv` |
| RWKV-7 | `history.tokens`, `context.meta`, `rwkv.state` |
| Granite 4.2 512K | `history.tokens`, `context.meta`, completed-turn `attention.kv` |

Qwen and Muse image patches are cloned with the engine state. Volatile
sockets, lock contents, PID links and backend ownership fields are recreated,
not copied.

Profiles remain isolated by model configuration. For example, a Muse FP16
checkpoint is not interchangeable with a Muse KIVI checkpoint, even though
both profiles share weight assets.

## Fork sequence

1. Acquire the conversation maintenance lock and relevant ownership locks.
2. Verify that the conversation, engine link, digest and checkpoint agree.
3. Reserve private staging directories and a new 16-hex child ID.
4. Use `fclonefileat()` for eligible engine-state files.
5. Rewrite the session ID and clear volatile owner fields in the cloned
   `context.meta`.
6. Build the child's canonical `conversation.json` and ownership records.
7. Copy the rolling `compaction.json`; for a state fork, re-key its engine ID.
8. Clone and re-key valid SQLite recall indexes.
9. `fsync` files and directories, then atomically rename the staged child
   ownership and engine directories into place.
10. Resume the child normally on its next turn.

The Python and C gateways implement the same sequence in
[`moirai/maintenance.py`](moirai/moirai/maintenance.py) and
[`conversation_fork.c`](moirai/src/conversation_fork.c).

## SQLite indexes

Two derived indexes can be preserved:

| Index | Contents |
| --- | --- |
| `history.sqlite3` | Full-text FTS5 rows for completed canonical messages |
| `history-vectors.sqlite3` | Semantic chunks, vectors, embedding identity and indexed-message progress |

The main SQLite file is cloned only when it is a private, regular file with
no `-journal`, `-wal` or `-shm` sidecar. The clone is then opened through
SQLite:

1. Select delete-journal mode.
2. Validate the schema, index version, source conversation ID and canonical
   digest.
3. For a vector index, validate the embedding-model identity and require its
   progress count to equal the copied message count.
4. Transactionally update `metadata.conversation_id` to the child ID.
5. Commit and close SQLite.
6. Confirm no sidecar remains, then `fsync` the database and its directory.

SQLite metadata is never rewritten by scanning or patching raw database
bytes.

Because the child receives the same canonical messages and digest, its FTS
rows and semantic chunks remain valid. Only the conversation ID changes.
The metadata update makes a few SQLite pages diverge through copy-on-write;
the large FTS and vector payload initially shares its APFS extents.

The embedding identity is retained. A child cannot silently reuse vectors
made for a different embedding model, provider or relevant runtime.

## Optional-index fallback

Missing SQLite files are harmless. Each present index is cloned independently
and can report one of these conditions:

- stale or incompatible metadata;
- missing required table;
- invalid vector progress;
- active source journal, WAL or shared-memory sidecar;
- retained clone sidecar;
- `clonefile()` unavailable on the volume;
- SQLite or file-system I/O failure.

The clone for that index is deleted. The fork still succeeds in `state` or
`replay` mode, and a later search uses the normal rebuild path.

This is intentionally different from engine-state failure:

| Failure | Result |
| --- | --- |
| No usable durable engine checkpoint | `replay` mode |
| APFS cannot clone engine state | `replay` mode |
| Replay-only transcript has model-specific controls | Fork is refused |
| SQLite recall index cannot be cloned | Engine fork mode is unchanged; index is rebuilt later |
| Canonical conversation or ownership metadata is invalid | Fork is refused |

## `/compact`

Compaction does not rewrite canonical messages, so its conversation digest
does not change. The recall indexes therefore stay valid at the same location:

- `conversation.json` remains the complete canonical history;
- `compaction.json` carries the rolling model-context summary;
- `history.sqlite3` and `history-vectors.sqlite3` remain indexes of canonical
  messages, not of the replacement summary.

If later turns append or edit canonical messages, ordinary index rules apply.
The semantic history updater can incrementally add messages, rebuild after an
edit, and retain embedding identity. The explicit FTS index requires its
normal rebuild operation.

## Isolation and durability

Copy-on-write describes physical storage, not shared logical state:

- writes to the parent and child affect only the writing branch;
- rewriting the child's `context.meta` or SQLite metadata does not alter the
  parent;
- the first clean shutdown in each branch publishes only that branch's next
  checkpoint;
- the parent and child have separate ownership locks, sockets, checkpoints,
  compaction state and recall-index files;
- a failed staged fork is removed before publication;
- the completed source remains resumable.

APFS `clonefile()` is not guaranteed on every volume or file system. The
gateway treats `ENOTSUP`, `EOPNOTSUPP`, `EXDEV` and `ENOSPC` as supported
fallback conditions.

## Protocol

`conversation.fork` returns:

- `source_id`
- `conversation_id`
- `mode`
- `engine_id`
- `state_kind` or `state_fallback`
- `history_indexes`
- optional `history_index_fallback`
- `pending_preserved_in_source`
- `message_count`

The fork is published but not opened. The first turn on the returned child
conversation selects it and either restores its durable engine state or starts
the replay fallback.

## Validation

The focused coverage is in:

- [`moirai/tests/test_maintenance.py`](moirai/tests/test_maintenance.py)
- [`moirai/tests/test_native.py`](moirai/tests/test_native.py)
- [`moirai/tests/test_chat_c.py`](moirai/tests/test_chat_c.py)
- [`moirai/tests/test_history.py`](moirai/tests/test_history.py)
- [`moirai/tests/test_history_vectors.py`](moirai/tests/test_history_vectors.py)

It checks state formats, parent/child byte isolation, source preservation,
SQLite conversation-ID re-keying, canonical digest retention, stale-index
omission, sidecar rejection and C/Python gateway parity.
