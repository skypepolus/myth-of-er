# TODO

Current release status: **internal MVP / end-user alpha**. The supported native
runtime/dashboard path works end to end in an isolated rehearsal without
Python; clean-machine and broad model-family release validation remain.

Open work, newest decisions first. Nothing here is half-finished: what is not listed is committed, tested and pushed.
Priority now is general usability for end users (see "Deferred").

## Defects

1. **The Qwen3.5/3.8 tool prompt hardening diverges from the official templates, and the oracle suite is red.**
   The official chat templates of qwen3.5-27b and qwen3.8-27b carry four reminder bullets after the tool list, but
   `QWEN3_5_TOOLS_TAIL` (moirai/chat_templates.py, mirrored in moirai/src/coord.c and ananke/include/moirae_chat_templates.h
   per its comment) carries six: the typed-parameter work (commit 369424a) added "Use only parameters listed in the
   function schema" and "Follow each parameter's declared type; write non-string values as JSON without surrounding
   quotes". `moirai/tests/test_chat_template_oracle.py` renders the official templates and so fails 6 of 31 tests on
   exactly this deviation, while `moirai/tests/test_qwen_tools.py` asserts the hardened bullets are present — the two
   suites now disagree. Decide one or the other: match the official four bullets in all three renderers, or keep the
   hardening and encode the deliberate deviation in the oracle tests. Either way `make test` must be green again; until
   then it stops on the oracle suite, which hides the suites after it.
2. **A reply that reaches the engine's generation ceiling ends without a word, and cannot be continued.** An engine
   stops a reply at 8,192 generated tokens (`MOIRAE_DEFAULT_GENERATION_LIMIT`; `MOIRAE_QWEN_MAX_GEN_TOKENS` in the
   backend's environment raises it), a Qwen3.8 reply's reasoning included, and the gateway reports `finish: length`.
   Neither chat client shows it (`send_turn` in `moirai/src/chat.c` and `_stream` in `moirai/moirai/chat.py` ignore the
   finish reason): the text stops and the prompt returns. Seen live in `moirai-chat --workspace` on Qwen3.8-27B at the
   default `xhigh` effort: three replies of a coding session were 8,192 tokens of reasoning from beginning to end, with
   no answer and no tool call, and each "please resume" opened a new reply that reasoned again from a recapitulation,
   because a turn cannot continue the reply that was cut. To do: (a) the clients say that a reply was cut and how to
   go on; (b) a way to continue a cut reply in place (the engine generating on with no new prompt); (c) a setting for
   the ceiling where a user finds it (the gateway's model entry or the dashboard; today only the environment the
   gateway is started in), and the same per request (the native `turn` has no limit and the proxy drops an OpenAI
   `max_tokens`); (d) decide the effort `moirai-chat --workspace` starts with: the proxy already uses `low` for a
   client that sends tools without choosing one. See
   [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway).

## Not yet verified

1. **Idle suspend under real memory pressure.** `pressure_suspend.client_tool_idle_seconds` (a conversation that waits for
   the client's tool results has its engine stopped under memory pressure) has run live on Qwen3.8-27B: 20 suspends and
   resumes in one 164-round coding session, which finished its task (resume times in item 6). But the pressure was forced
   (`MOIRAI_LIFECYCLE_FORCE_PRESSURE`, with a 6 s idle time): a 128 GB Mac was never under real memory pressure while it
   ran, so the gateway's reading of memory pressure (`under_pressure` in `moirai/moirai/pressure.py`) has not been seen to
   trigger a suspend on a Mac that is short of memory. The model-decided suspend (`memory_status` and `run_command` with `suspend`)
   also ran live. See [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway).
2. **Idle suspend on Granite-H and RWKV-7.** The dashboard can switch it on for Qwen models only (it is off by default), and I know of no live run of
   it with another model: it has run against the fake engine alone (their replay after a suspend works, and Granite-H
   did resume with replay live, but not through an idle suspend).
3. **Long managed coding sessions.** `moirai/tests/live_coding_session.py` runs one by hand (a project of 100 small
   modules, each with a bug, fixed through the client's tools in one conversation). Without compaction, which is how the
   dashboard configured a Qwen model until it got one by default (below), the 64K build refused the next prompt at round 195 (about 48 modules fixed)
   with the raw engine message "Prompt exceeds available session history or context capacity" (an error event in the
   stream, not a `context_length_exceeded` the client could act on), and every later request fails the same way, so the
   conversation cannot go on. With compaction configured (`context_tokens` 56,000, `reserve_tokens` 6,000, the C gateway),
   the same session fixed all 100 modules (every test passed) in 302 rounds and 44 minutes, through **two compactions
   with `tool_calls` and `tool` messages in the record**. But each compaction **stalled the conversation for about 8.5
   minutes** (513 s and 502 s) with nothing on screen: the gateway summarizes the older prefix in a dozen sequential
   requests of about 4,800 tokens each (an 11 s prefill plus the generated summary) in temporary sessions, then seeds a
   new session with the summary and the recent messages (3,444 tokens). A longer history would make it longer than the
   client's 900 s read timeout. **Done:** discovery gives a Qwen model compaction for managed conversations (no
   `context_tokens`: the engine's limit is read from its session metadata, so it follows the build; `managed_only`), and
   `summary_chunk_chars` (36,000 by default for Qwen, capped to the context) makes a compaction a few requests instead of
   a dozen: the same 50K-token prefix should take about 4 requests, roughly 4 minutes instead of 8.5, because the prefill
   (about 150 s at 350 tok/s) is the floor. **And a live session now summarizes itself** (`summary_in_session`, on in
   the Qwen default): the compaction is the summary's reply plus a small prefill. A live run (70 modules, 136 rounds,
   every test passed, budget set so that it compacted at about 18K and 36K estimated tokens) took 35 s and 37 s per
   compaction, with no fall back to the runs; the chunked path took 513 s for a 50K-token prefix. Open: the quality of
   the 250-word summary for a long coding session has only this one run behind it (a larger limit is a setting away,
   at about 55 s per 1000 tokens); a compaction after an idle suspend or a restart may read the prefix in runs (a resumed session is cheap now, see item 6 (f));
   progress during a compaction (done: phases and pieces, live: 34 s to the new session with it on, as without it) (item 7); a friendlier refusal at the limit, for a conversation whose compaction is impossible; and the client should
   not time out. The history search index now covers tool messages
   too. Also found: temporary KV files of killed engines stay in `/tmp` for ever (eight are there now; they were eleven, 17 GiB on
   disk, before some were cleaned by hand); the gateway could remove the ones whose engine is not running when it starts.
   Also seen once in a live run: the model named a tool that does not exist in its first call, the gateway answered "invalid
   client tool request: unsupported tool name" and the client's turn ended with an error (the next run was fine). The
   model could be told which names are valid and asked to try again, as a failed call already is.

## Gaps for end users

4. **Dashboard.** There is no button to launch the engine itself (only the gateway). Approvals appear in the window
   only while the tool-call display is on, and the window's approvals box has not been used on a screen yet (it builds).
5. **Granite-H and RWKV-7 client tools are the thin ones.** They make one call per reply, a replay writes call IDs as
   `call_1`, `call_2`, ... and non-ASCII text in a call or result is escaped in the Python gateway's replay and written
   as is in the C gateway's. Granite-H-Small Q4_K_M fixed a bug through `moirai-chat --workspace` live, after several
   failed edits that it corrected. A stateless request that has to start a new engine session still sends only its last
   message in the Python gateway and the whole history in the C gateway.

6. **Qwen3.8 checkpoints: what is left.** Done: a Qwen3.5/3.8 backend keeps its KV cache in `<session>/attention.kv` and its
   recurrent state in `<session>/mamba.state` (every 8,192 tokens and when it stops), and a restarted backend resumes
   from them; the least recently used caches go first when they take more than 32 GiB (`MOIRAE_KV_CACHE_LIMIT_BYTES`),
   never the session. Before: the first token after a suspend took 9 s for a 2K-token conversation, 47 s for 12K and 184 s
   for 34K (20 suspends in a 164-round session; prefill ran at about 437 tok/s at 5K tokens and 280 tok/s at 50K, and a
   resume took about twice the engine's prefill time, which was never explained). After: 3 to 7 s for the first token after
   each of 15 suspends in a 123-round session, flat from 2.5K to 16K estimated tokens, and 2.2 s against 65 s for a
   22,068-token conversation measured on the engine; the history after killed and restarted backends equals that of one
   backend (`make test_qwen3_5_checkpoint`). Left: (a) conversations with pictures or videos are not checkpointed (the
   rotary-position cursor needs the pictures); (b) the KV file survives only as far as the disk does: the check ran
   with the pages in the page cache, and nothing here dropped the cache (`purge` needs root) to prove that the rows read
   back from the disk are the ones written; (c) the Granite-H engine keeps `attention.kv` too and is not under the disk
   limit (`moirae_trim_kv_caches` is generic: call it there), and its checkpoint code is a copy of Qwen's: unify; (d) the
   dashboard has a disk quota (`[disk] quota_gib`, `ananke_dash.py disk`: KV caches first, then whole conversations
   archived to `~/.ananke/archive`, never deleted) that is applied when it starts a gateway or on `--collect`: nothing
   enforces it while a gateway runs on its own, and it was not run against a live gateway with a full disk; (e) the checkpoint is written after
   a reply and holds the next prompt for its 0.05 to 0.2 s (more for a bigger gap since the last one), while the gateway's
   send retries for 10 s: fine here, but a slow disk could exceed it; (f) after the first checkpoint a resume is cheap, so
   a compaction after an idle suspend (item 3) may now use the live-session summary: check that the coordinator takes that
   path for a resumed session.

7. **No progress is shown while a long prompt is prefilled.** A resume or a big first prompt can take minutes with nothing
   on screen. `context.meta` (the shared session metadata) has no progress field: the engine keeps `processed_history_end`
   in a local variable and advances it in chunks of `Q35_MAX_TOKENS` (2,048 tokens), synchronizing after each. Add an
   atomic "tokens processed" counter to the metadata struct (as `history_epoch` was added: `struct_size` says what a reader
   may use) and store it after each chunk; the start and end offsets already give the total. The gateway reads it about
   twice a second while a request waits for its first output (it already reads `context.meta` at fixed offsets) and
   publishes a `prefill` gateway event on `events.subscribe` (the proxy may expose it as an SSE comment); `moirai-chat` and the
   dashboard show "12,288 of 31,000 tokens, about 40 s left". A compaction already reports its progress (phases, the run
   being summarized, the pieces of the summary written; `compaction_progress` events and SSE comments); what is left is
   the prefill of the new session, which it reports as "the new session reads the summary" without a count. The overhead is nothing measurable: one relaxed atomic store
   per chunk (no syscall, no `msync`) and a small read twice a second. Limits: the bar moves once per chunk (every 4 to 11
   s at the measured speeds; finer steps would mean smaller chunks and less throughput, so smooth with an estimate); it
   does not cover the model load and weight page-in before the prefill (add a phase); the time per token rises with
   context, so a constant-rate estimate runs fast; each engine has its own prefill loop, so Qwen3.8 first. Still useful
   once the persistent cache above exists, for a first big prompt or a replay.

8. **The memory-based context limit: what is left.** Done: moirae's Makefile compiles a limit chosen per precision from the
   Mac's memory (16K to 256K, `moirae/tools/qwen_context.py`) into the backend and into that precision's own session tools
   and frontends, and both gateways find them there (an older install's shared tools still work). Checked live: a 256K
   build answered a 91,335-token prompt (451 s, 203 tok/s); the 128 GB Mac gets 256K for both precisions. Left:
   (a) compaction follows the engine's limit, as decided, so on a 256K build a conversation grows to about 250K tokens
   before it is compacted, and until item 6 exists a resume at that size costs a full prefill (about 35 minutes at 200K);
   (b) `make` does not rebuild the tools or the backend when only the limit changes (no dependency on the number);
   (c) the installer's memory warning (`QWEN35_RUN_RESERVE`, 5 GiB at 64K) does not know the limit of the build and
   understates what a 256K build reserves (16.75 GiB of KV cache and buffers), and a build moved to a smaller Mac refuses
   to start at the engine's memory check; (d) the volume that holds `$MOIRAE_TMP` needs up to 16 GiB free for the sparse
   KV file; (e) the limit assumes 75% of the memory for the model, a guess that has not been tried on any other Mac (see
   "Supported machines" in the README). This Mac's `~/.moirae/bin` still holds the 64K build (a backend started by hand binds a 4 GiB KV cache);
   moirae's `make install` has not copied the per-precision 256K builds, so live runs here use 64K.

9. **`temperature` (and the other sampling options) are silently ignored.** Neither gateway passes a sampling option to an
   engine, whatever a request sends. Each engine samples with settings compiled into it
   (`MOIRAE_TEMPERATURE`, `MOIRAE_TOP_K`, `MOIRAE_TOP_P` at build time; a fresh seed at every backend start,
   `moirae/shared/moirae_sampler.c`; no run-time option): Granite-4.0-H-Small decodes greedily (temperature 0, which is why five runs of the same
   prompt gave five identical answers in `moirai/tests/live_reflection_probe.py`), but Qwen3.5/3.8 runs at temperature 1.0,
   top-k 20, top-p 0.95 (its `generation_config.json`), Qwen2.5 at 0.7, DeepSeek-R1-distill at 0.6, so the same prompt gives
   different answers there (seen live through both gateway and proxy). Either pass the options through (the engines have a sampler) or refuse
   or document what is ignored, so that a client's `temperature: 0.7` is not taken for granted.

10. **Release and branch state.** The root and Ananke `main` branches are tagged
    `internal-mvp-alpha`. The active root `develop` and current component heads
    contain later usability, fixture-hygiene and documentation work not named by
    that tag; Moirai and Moirae still develop on feature branches. Before the
    next release, merge those heads and update the root's submodule pointers,
    tests and tag intentionally.
11. **`QUICKSTART.md` has not been followed on a clean machine** (a Mac with no Xcode tools, Python or models). `MYTH_OF_ER_HOME`
    (one directory for the whole suite, see the "Rehearsing" section of QUICKSTART.md) now lets the steps be followed on this
    Mac and account without touching the real trees: `make install`, a real MiniLM download through the dashboard, a
    dashboard-started gateway and `moirai-chat` ran that way. A subsequent isolated installation downloaded Qwen3.8
    and passed `make accept-qwen3-8`. The optional GUI/client paths are now
    documented separately in [CHATBOX.md](CHATBOX.md) and
    [CONTINUE.md](CONTINUE.md). Still not rehearsed on a clean machine: those
    external-client steps and a Mac without the prerequisites
    (a variable cannot stand in for those; `make check` reports them).

12. **What only the Python gateway has** (the list `moirai/ROADMAP.md`, Phase 17, keeps; decide for each whether the C gateway
    gets it, or it stays a Python tool or is dropped): `transfer` for
    Mamba and RWKV-7 conversations, and the replay-style and tool-event checks when a managed conversation switches model
    (the C gateway switches without them); the TinyRoBERTa evidence verifier (C reads its `evidence_*` keys and never runs
    it); `moirai.maintenance` (inspect, stop, fork, `gc list/delete`; C has only `--gc-sessions`); the history command line
    (FTS5) and `history_mcp`; `mcp_cli`; `moirai.terminal`; process diagnostics. A small display gap: the C gateway's `--list-models` shows three of Qwen3.8's six features
    (`compaction`, `reasoning_control` and `vision` are missing from the table; the proxy's `/v1/models` reports all six from the native model descriptions). **Decided:** the Python gateway stays in the repository,
    as the reference and the test oracle and for what has no C version yet; an install copies the C gateway (never the Python
    one), and a Python tool only where no C version exists (for example `maintenance`). The proxy and `moirai-chat` now
    have installed C implementations. Each remaining item above is
    then ported when it is wanted, not as a condition of anything (see "Every feature is written twice"). Also reconcile the
    remaining native parity differences: C can send a managed `started` only after generation (Python sends it first);
    C says `ready:false, status:"generating"` while Python says it is ready; Python counts the whole tool-result JSON toward
    the 256 KiB limit and C counts only content; and `session.current` and metrics expose different unmanaged-turn detail.

13. **A Qwen3.8 engine session's cache file once took its whole 16 GiB (or half of it) on disk; not explained, now bounded.**
    Seen in one live run that switched between two chats (and killed gateways): sessions of both gateways held 8 to 16 GiB
    (`st_blocks`) of `attention.kv` for a 22,000-token chat, which is 1.3 GiB when sparse. The disk limit (32 GiB) counts
    blocks, so such a file pushed a neighbour's cache out and its next return replayed (about 50 s). It did **not** recur in
    later runs on the same engine, with both gateways: repeated resumes, `kill -9` of a live engine, a limit that evicts
    every switch, ten minutes idle, a live engine's mapped memory (dirty 0 K) all left the cache at 1.3 to 1.5 GiB. The
    engine now gives back the blocks beyond the checkpoint's positions at each checkpoint and at resume (`moirae_kv_release_tail`,
    `F_PUNCHHOLE`), logs when it does, and the unit test and a live run (a cache inflated to 15.8 GiB came back to 1.3 GiB on
    resume, which took 2.1 s and answered correctly) show that it works. The cause may be APFS allocating ahead of
    writes under conditions not seen again; if a `Gave back` line appears in a log, note when. The Granite-H engine's own
    copy of the cache code does not do this. Seen again on 2026-12-18, in sessions of the oracle test and in the
    temporary caches of killed backends: item 17.

## Hygiene

14. **The working tree carries untracked and duplicated files.** At the root: `README.md` and `CONTINUE.md` are
    modified but uncommitted (the `CONTINUE.md` change is the client-timeout and `contextLength` guidance — commit
    it or revert it), and `.chat_out.txt` is untracked. In `moirai`: the duplicate copies `moirai/coordinator.py 2.py`
    and `tests/test_chat_template_oracle.py 2.py`; the legacy `moirai/reflection_mcp.py` and `reflection_mcp.py.new`
    (the runtime uses the C `moirai-reflection` binary, and `tests/test_reflection_mcp.py` tests the C source); the
    orphaned `moirai/lifecycle_helper.py` (no references found); `scratch_dbg.py` and `scratch_probe.py` (keep only
    if they still have a named use); the crash dumps `fuzz-crash-fuzz_json.bin` and `fuzz-crash-fuzz_reflection.bin`
    (commit them under `tests/` as regression inputs if they still reproduce, otherwise delete them); `.doc-audit.txt`
    and `tests/_region.py`; and the untracked `.github/workflows/` drafts (`ci.yml`, `live.yml`) that go with the CI
    decision below. In `moirae`: the dead legacy BPE copy `shared/moirae_bpe.c` (the build uses
    `ananke/src/ananke_bpe.c`, and `include/moirae_bpe.h` is an alias for it). `ananke/build/` is untracked and not
    ignored (`ananke/.gitignore` only covers the dashboard bundle's `build/`; `moirae/.gitignore` already has one) —
    add it. The working copy also lives under OneDrive sync with `build/` trees and virtualenvs inside it; if object
    files or binaries start misbehaving (conflict markers, dehydrated files), move the dev checkout out of the sync
    folder.
15. **Component `make test` depends on the root venv being first in `PATH`.** With the system `python3`, the
    `moirai` suite aborts in `tests/fake_mcp.py` because the `mcp` package only exists in the root `.venv`; the root
    Makefile already handles this (it prepends `$(CURDIR)/.venv/bin` when the venv exists), the component Makefiles
    do not — have them prefer `../.venv/bin/python3` the same way. Related flake seen on this Mac: an x86_64
    `timeout` wrapper loads the universal `tokenizers` wheel as the wrong slice and the suite aborts; pin the
    interpreter in the test targets rather than relying on `PATH` order alone.
16. **The Qwen3.8 decode figures are bursts, measured from an agent session.** Every decode row of
    `moirae/BENCHMARK.md` for the 512K build but the last generates 32 to 96 tokens on a rested machine. As the Mac
    heats, a long reply is 15% slower after two minutes and more than a third slower after half an hour of generation
    (thermal pressure level 2 within five minutes), and the
    rows were measured while VS Code animated an agent session, which takes a fifth of the GPU's accounted time and
    about 7% of the speed; a terminal that shows the reply takes under 1%
    (`moirae/PERFORMANCE.md`, "Qwen3.8 decode over a long reply"). Not yet measured: the same rows with a quiet screen,
    High Power energy mode, and whether pacing a long reply (short pauses) or more cooling keeps it at its first
    speed; a rest of a minute does bring a new reply back to it.
    `tests/benchmark_log.py` could take a generation length and record what else used the GPU
    (`ioreg -r -c IOGPUDeviceUserClient -w0`) and the thermal level.
17. **Two moirae tests leave gigabytes behind.** `make test_qwen3_5_checkpoint` kills a backend that runs without a
    checkpoint, and its temporary cache (`/tmp/moirae-kv-<session>-*`, 10 to 16 GiB on disk with the 262K build) then
    stays: one for each run (the test could point `MOIRAE_TMP` into its own temporary home, which it removes).
    `make test_qwen3_5_oracle` runs in the real `~/.moirae/session`, where each run leaves seven sessions, one of them
    with a checkpoint and an `attention.kv` that was allocated in full (16, 16 and 8 GiB in three runs, for 363 tokens:
    item 13), until the 32 GiB limit evicts it.

## Later

- **The OpenAI compatibility layer as a separate proxy, with a native protocol in the gateway** (done except the transcript
  filter). The gateway keeps only its native protocol (a turn in a named conversation, a stream of typed events:
  text, reasoning, tool call, progress, end, error, plus session, event, approval and metric operations),
  and the proxy owns `/v1/chat/completions`, `/v1/models`, the OpenAI message, `tool_calls`, finish and error shapes,
  and the mapping of a client's stateless requests to managed conversations (a fingerprint of the message prefix says
  which conversation a request continues; the gateway gets only the new part). The remaining transcript filter would
  trim what a client replays, in this order of preference: send only the new tail (lossless); drop old turns by a stable rule (once
  dropped, always dropped, so the text the model sees only grows at the end and the KV cache stays valid); clip stale
  bulk (old tool results to a stub, old pictures, echoed reasoning); and leave long-range summaries to the gateway's
  compaction, which sits beside the KV cache. A tool call and its result are kept or dropped together, and the proxy logs
  what it removed. Order of work: write the native protocol document (done: `moirai/NATIVE_PROTOCOL.md`, with its open questions in section 13); add the native endpoint beside the OpenAI one in
  both gateways with parity tests (done for both gateways: `moirai/native.py`, `src/native.c`, the always-served Unix socket, shared recorded exchanges `tests/native/`); the Python proxy (done for its first step: `moirai/proxy.py`, every request one unmanaged turn, held to the OpenAI tests;
  done: the stateless-to-managed mapping, `--stateless managed`, the default after a run against real Qwen3.8 (ROADMAP Phase 17);
  the launcher is `moirai-proxy`, installed by `make install`, and the dashboard (window, terminal `w`, `start --proxy-port`) starts and stops it beside the gateway; left: the transcript filter); move
  done: `moirai-chat` and the dashboard (terminal, command line, window) on the native socket; done: the OpenAI endpoints are removed from both gateways (they serve the socket only), the dashboard starts the proxy by default on port 8888, and `moirai-chat` has no HTTP mode;
  done: the installed proxy is C, including managed transcript mapping. The native protocol runs over an
  `AF_UNIX`, `SOCK_STREAM` socket between the gateway and its clients (the proxy, `moirai-chat`, the dashboard), not
  TCP and HTTP(S): framed messages in place of HTTP requests and server-sent events, a socket path with file permissions
  in place of a port, a bearer token, CORS and origin checks, and the proxy is the only place that listens on the
  network, with TLS if it is wanted. The document settles the framing (length-prefixed JSON), one exchange per connection (a close detaches; cancel is reserved until the engine can interrupt) and the event and approval streams. Costs: every OpenAI client depends on
  the proxy, a second hop for every token with streaming and cancellation to carry across it, and a different parity
  surface. Do not add OpenAI-specific behaviour to the gateways: they speak only the native protocol (the C one still builds an OpenAI-shaped request inside `src/native.c`; a native-shaped core is a later refactor).

### Remove Python from the serving runtime

Keep the Python gateway and Python tools as development references during the
port. “Runtime” means processes serving a user after models are installed; model
installation and conversion remain tooling until the final, separately tracked
milestone. Land each milestone behind an independently usable binary and retain
the Python parity tests until that surface is removed.
Native C launch paths use `posix_spawn`, not direct `fork`/`exec`, in the
gateway's shared process helper, terminal chat, dashboard admin, and native
Qwen installer. The Swift window and native TUI manage Qwen3.8 and MiniLM jobs
through `ananke-admin` with native progress forwarding and cancellation.
Python remains for other model families, legacy
operations, and reference/test tooling.
The dashboard selects `ananke-aot-install` for Qwen3.8 and MiniLM when it is
present and executable; otherwise it falls back to the Python installer.

1. **C OpenAI proxy MVP (done).** `build/moirai-proxy` is a C99 binary with the native Unix
   socket client, bounded HTTP request parsing, config selection, auth/CORS and
   the explicit managed-request path: `/health`, `/ready`, `/v1/models` and
   `/v1/chat/completions`, non-streaming and SSE. This accepts an explicit
   `moirai_session_id`; it need not yet fingerprint arbitrary Chatbox replayed
   transcripts. Reuse `src/json.c`, `src/buf.c` and the native protocol tests.
   **Acceptance completed:** `make accept-qwen3-8` passes with the installed C
   proxy and C gateway. Continue CLI 1.5.47 completed its read-tool path;
   no-tool controls exercise the same transport, but answer quality remains
   model-dependent (RWKV answered a simple arithmetic control incorrectly).
   `tests/test_proxy_c.py` covers the MVP and
   `install-proxy-python` retains the Python reference implementation. OpenAPI
   clients can therefore run with no Python process present.
2. **C proxy parity (done).** The C proxy has the `--stateless managed` fingerprint/mapping
   (`proxy-mapping.json`, atomically written with mode 0600), unmanaged fallback,
   busy wait/retry, OpenAI error mapping, tool calls, vision content and all
   configuration precedence. Keep Python's proxy as the test oracle and make
   `tests/test_proxy.py` run unchanged against both binaries.
   **Acceptance completed:** `make test`, real Qwen3.8 streaming,
   restart/resume, `make accept-qwen3-8` and the validated Continue read-tool
   round trip pass without Python in the OpenAI serving process. Python-created
   `proxy-mapping.json` state is
   also continued by the C proxy.
3. **Native C terminal client (MVP done).** The installed `moirai-chat` preserves
   its command name and basic option interface for `--list`, models,
   new/resume/last/history/release, titles and streamed turns with reasoning.
   The workspace phase was separate
   because path confinement, edit diffs, process control and signal handling
   need dedicated security tests. The Python client remains installable with
   `make install-client-python`. **Acceptance completed for the MVP:** basic
   local chat and resume run as a C executable with no Python process.
   Client tools are now implemented in C as a separately validated phase:
   bounded, symlink-confined `read_file`, `search` and `memory_status`; approval-gated
   descriptor-relative atomic `edit_file`; process-group `run_command` with
   timeout/output bounds; terminal or gateway approval; and suspend-before-long-
   command support. The client round-trips tool results through native
   `tool_results` frames. Approval rendering is control-character-safe and
   edits include a bounded unified-style diff. `--approvals both` waits on the
   native approval stream and terminal input together; whichever reaches
   `approval.decide` first wins.
4. **Native Swift/dashboard management path (done for the supported installed
   flow).** `ananke-admin` handles status/process inventory, settings, gateway
   and proxy lifecycle, logs, conversations, sandbox operations, native model
   jobs, and clone/export/import/archive flows. The installed Swift app and
   native TUI use those paths without starting Python. Python remains only for
   unsupported model families and legacy/reference operations. **Acceptance
   completed:** the native CLI/TUI and packaged Swift app were rehearsed in an
   isolated `MYTH_OF_ER_HOME` with Python unavailable.
5. **Python-free Qwen3.8 installation tooling (done).**
   `ananke-aot-install` is a C99 installer with pinned-revision Hub manifest
   resolution, HTTPS range streaming, resumable metadata downloads, SHA-256
   checks where hashes are available, native Safetensors text/vision conversion, native tokenizer/vocabulary
   generation, atomic outputs, and native `moirae_quantize` orchestration. The
   dashboard selects it for Qwen3.8 when available; Python remains the installer for
   Qwen3.5 and other model families. The C text and vision converters match
   their Python oracles byte-for-byte. The native pinned vocabulary matches the
   Python 3.9 converter (Unicode 13), but its tokenizer tables differ from the
   Python 3.12 converter (Unicode 15); assess and update the static tables for
   newer Unicode characters. **Acceptance completed:** a full 52 GiB download
   into an empty prefix completed with the C installer and native quantizer, no
   Python process. FP16, vision and Q4_K_M match the existing installation.
   A Q4-only install removes its
   temporary FP16 file and publishes a valid manifest.
   The Hub-reported hashes of streamed shards are recorded separately; range
   reads do not verify each whole shard's SHA-256.

6. **Native installer hardening.**
   `ananke-aot-install all-MiniLM-L6-v2` downloads the pinned checkpoint and
   converts it to FP32 AOT in C. A fresh download produced output matching the
   Python converter byte-for-byte. Both native installers lock per model and
   publish their manifests last; MiniLM validates tensor shapes, output and
   runtime metadata hashes, and Qwen validates AOT structure and recorded
   sizes and SHA-256 hashes. MiniLM no-op, metadata recovery, manifest failure
   and cancellation have been exercised. A legacy Qwen manifest without hashes
   is upgraded by baselining existing structurally valid files, not by verifying
   them against an independent source. A fresh full streamed FP16 and Q4_K_M
   install completed; all four recorded output hashes were independently
   checked. The vocabulary Unicode-version difference is noted in item 5.

7. **Shared native dashboard core and Python-free TUI (done for supported
   flows).** The curses TUI and installed Swift window use `ananke-admin` for
   supported operations. Approval listing and decisions
   now share a C core through `ananke-admin` in both frontends, with a Python
   fallback for unsupported legacy model families. The native TUI
   lists the default installation and registered sandboxes, and supports
   status, stop, prompt edits, approvals and gateway start by name without
   Python. Native start enforces the saved quota:
   it removes eligible caches, archives eligible closed conversations and
   passes the remaining KV-cache budget to the gateway. The legacy TUI remains for unsupported/reference flows. The installed window and launchers
   prefer native admin/TUI operations and can run without Python. The native TUI now performs attach/detach/forget and basic
   settings mutations through `ananke-admin`, and Swift routes those operations
   natively as well. Conversation listing and system-prompt edits now also use
   native record locking and atomic JSON replacement in `ananke-admin`, the
   native TUI, and Swift. Native catalog and preflight cover the Qwen3.8 and
   MiniLM families, including installed precisions and disk/memory checks.
   Default prompt reads and writes are also implemented in the native core;
   sandbox prompts containing NUL in the legacy dashboard remain Python-backed. Native registry
   scanning and file/process inventory now cover named sandboxes for
   `ananke-admin` and the native TUI. The Swift window also uses native
   status/process listings and no longer requires a Python script for its
   supported installed flow.
   Remaining work is limited to unsupported model families and stronger
   cross-device transfer coverage; supported operations already report
   explicit errors instead of silently falling back.

Before the Python reference is retired, align the remaining
Python/C native differences that a C proxy would otherwise expose: C may send a
managed `started` late, `ready` differs while generating, tool-result byte
limits differ, and unmanaged `session.current`/metrics detail differs. Fix those
in the native contract first, rather than teaching the C proxy Python-specific
workarounds.

- **A Moirai client GUI**, once the client CLI is mature: a window for the same
  conversations, history, tools and approvals (the dashboard's SwiftUI app is
  the starting point for a native one).

## Paths to revisit

Places where speed or correctness rests on a decision made quickly; none is known to be wrong.

- **Per-token output.** The output frontends (`print_token` in the generated `*_tokens.c`, `output_*.c`) end every token with
  `fflush(stdout)`: a system call per generated token, which streaming needs. Its cost against the 55 ms a token takes on
  the 27B model has not been measured; flushing once per chunk would trade a little streaming latency for fewer calls.
  Done: the control-token lookup (`print_token` scanned the whole table for every token, 2,022 entries for Falcon3) now
  checks the range of ids and searches by halves, and `control_tokenize` rejects a length no control token has; the
  files are generated by `ananke/tools/qwen_export/convert_vocab_aot.py`, with a test in `ananke/tests`.
- **MCP processes.** The gateway starts a fresh stdio process for every MCP tool operation, and asks the servers for their
  tool lists once per engine session (not per turn). Cheap for a few calls; with many calls the start-up of each process
  would show.
- **Token counting.** The two gateways count tokens with different tokenizers (the Python gateway with Hugging Face
  `tokenizers`, the C gateway with the AOT vocabulary) and agree exactly only for text that spells no special token. The C
  count failed on any message over 32 KB until the piece size was fixed (a piece of exactly 32,768 bytes is a few bytes
  over what the tokenizer takes). Counts feed the compaction trigger, so a drift would move it; compare them on real
  conversations, not only on the synthetic vocabulary of the tests.
- **Every feature is written twice.** The C gateway is the runtime and the Python gateway the reference, kept equal by parity
  tests. That doubles the work of each feature and is where most of this session's time went. If it keeps growing, decide
  what the Python gateway is for (a reference for new designs and tests only) before the native-protocol and proxy split
  above multiplies it.
- **Default system prompt.** `make install` seeds the root `AGENTS.md` (the Greek harmony index) into
  `~/.ananke/settings/default.system.txt` for every new conversation. The reflection probe measured it on Granite:
  it reaches the model and changes the answers (7 of 12 tasks differ from the no-prompt control) without changing
  what passes, at a cost of about 3 s of prefill per conversation
  (`moirai/benchmarks/results/reflection-probe-granite.md`); on the 27B model that cost is paid on every new
  Chatbox, Continue and dashboard conversation. Decide whether the experiment has earned its cost on every session.
  And whatever the answer, the component `AGENTS.md` files carry no operational content (build commands,
  conventions, the venv trap of item 15), which is the thing tooling that reads those files expects to find.
- **Fail loud on allocation failure.** `moirai/src/buf.c` and `moirai/src/json.c` call `abort()` when an allocation
  fails, so under memory pressure a bad client frame crashes the whole gateway instead of failing one request; a
  per-request failure path is the safer shape for the network edge (the proxy). `json_put_canonical` also has a
  dead `if/else` with identical arms — delete it when the function is touched.

## Deferred by decision

- **GitHub Actions workflows:** `ci.yml` and `live.yml` were removed. Bring them back when another developer joins the
  project (they are in `moirai` commit `f5a5398`), run them once and fix what the hosted environment shows. The `make
  ci-fast`, `make ci-sanitize`, `make live` and `make fuzz` targets they ran remain.
- **Comparison with llama.cpp and other engines:** until the project is generally usable for end users. When it is done,
  llama.cpp alone is not enough. Nothing below has been run or checked yet; first check which tools support each model
  (Qwen3.8's DeltaNet layers are hybrid, and RWKV-7 and Mamba are recurrent).
  - *Engine speed and memory* (the same model, quantisation, context and greedy decoding for each; prefill and decode
    tokens per second, time to first token, load time, resident memory):
    - **llama.cpp** with its Metal backend, the usual reference, on the same Q4_K_M source weights.
    - **MLX / mlx-lm**, Apple's own framework and the closest peer on Apple silicon. Its quantisation differs, so compare
      at a similar bits-per-weight and say so.
    - **Other engines that run the odd architectures**, per model, as found by the check above.
  - *Correctness:* **Hugging Face Transformers** as the ground truth (logits, or the first N greedy tokens), reusing the
    method of the existing oracle tests. Speed means little if the outputs drift.
  - *What the engines above do not cover:*
    - **Long agent loops:** 30 or more tool rounds, total time and time per round, against llama-server with prompt
      caching and against a client that sends the whole transcript each time (such as Continue).
    - **Suspend and resume:** resume time against a cold reload of the same conversation.
    - **Setup effort for end users:** time from a fresh Mac to a first reply with Moirai, Ollama and LM Studio (which
      wrap the engines above). This is a usability comparison, not a speed one.
  - *Method, every time:* warm-up runs, several repeats with the median and the spread, single-user load, the exact
    versions, models, quantisations and context sizes written down, and power and thermals noted (Macs throttle).

## Older, lower priority

These come from earlier notes and may be stale; check before starting any.

- Q8_0 weights for Qwen3.8 and Qwen3.5 (the catalog lists them; no weights have been built, `--list-models` says `missing qwen3_5_weights_aot.bin`).
- A live replay test of a Qwen3.5 conversation.
- Repeat the full-size streamed Qwen3.8 install through the dashboard after installer changes; it was previously
  completed on the development machine.
- A flash-attention rewrite of the Qwen3.8 engine: the prefill attention is already a flash-style kernel on the matrix units
  (`q35_attention_flash_<HD>`, moirae commit `f4bf2eb`); whether the decode attention needs the same has not been checked.
- A possible inconsistency in how a `</think>` marker is validated when a conversation is replayed.
