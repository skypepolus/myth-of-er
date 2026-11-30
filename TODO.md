# TODO

Open work, newest decisions first. Nothing here is half-finished: what is not listed is committed, tested and pushed.
Priority now is general usability for end users (see "Deferred").

## Not yet verified

1. **Idle suspend on the real model.** `pressure_suspend.client_tool_idle_seconds` (a conversation that waits for the
   client's tool results has its engine stopped under memory pressure) has run only against the fake engine. The
   model-decided suspend (`memory_status` and `run_command` with `suspend`) ran live on Qwen3.8-27B, but with a short
   conversation. See [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway).
2. **Resume time on a long conversation.** A suspended conversation resumes through Moirae's safe shutdown: the engine
   restarts and prefills the saved token history again. The cost for a long coding session has not been measured.
3. **Long managed coding sessions.** Compaction and the context limit are untested with `tool_calls` and `tool` messages
   in a managed conversation, and the history search index now covers tool messages too.

## Gaps for end users

4. **Dashboard.** There is no button to launch the engine itself (only the gateway), and no approval hooks for the
   client's tools. Neither has been requested.
5. **Granite-H and RWKV-7 client tools are the thin ones.** A system message (also the dashboard's default prompt) is
   not part of their tools prompt, they make one call per reply, a replay writes call IDs as `call_1`, `call_2`, ... and
   non-ASCII text in a call or result is escaped in the Python gateway's replay and written as is in the C gateway's.
   Granite-H-Small Q4_K_M fixed a bug through `moirai-chat --workspace` live, after several failed edits that it
   corrected. A stateless request that has to start a new engine session still sends only its last message in the Python
   gateway and the whole history in the C gateway.
6. **A managed conversation takes tool results whatever its last message was.** Both gateways accept `tool` messages
   even when the record does not end with a call (a client's mistake then writes a result no call asked for).

## Later

- **A C99 chat client**, once the Python client (`moirai-chat`, installed by `make install`) is mature: the command's name
  and options would stay.
- **A Moirai client GUI**, once the client CLI is mature: a window for the same conversations, history, tools and
  approvals (the dashboard's SwiftUI app is the starting point for a native one).
- **No Python dependency in any runtime.** Port what still needs `python3` when it runs (the chat client, the dashboard
  and the model installer and converters, and anything else found) to C99 or native code, and keep the Python code as the
  reference implementation that the native one is tested against, as the Python gateway already is for the C gateway.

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

- Q8_0 weights for Qwen3.8 and Qwen3.5 (none exist).
- A live replay test of a Qwen3.5 conversation.
- A full-size streamed install of the 54 GB Qwen3.8 checkpoint through the dashboard.
- The optional flash-attention rewrite of the Qwen3.8 engine.
- A possible inconsistency in how a `</think>` marker is validated when a conversation is replayed.
