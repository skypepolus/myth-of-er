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

4. **Idle suspend cannot be switched on from the dashboard.** Model discovery and the dashboard never write
   `pressure_suspend`, so it has to be added to `moirai.json` by hand.
5. **Managed client tools are Qwen only.** Granite-H and RWKV-7 keep to the stateless way (the client sends the history).
6. **Dashboard.** There is no button to launch the engine itself (only the gateway), and no approval hooks for the
   client's tools. Neither has been requested.

## Later

- **A C99 chat client**, once the Python client (`moirai-chat`, installed by `make install`) is mature: the command's name
  and options would stay.
- **A Moirai client GUI**, once the client CLI is mature: a window for the same conversations, history, tools and
  approvals (the dashboard's SwiftUI app is the starting point for a native one).
- **No Python dependency in any runtime.** Port what still needs `python3` when it runs (the chat client, the dashboard
  and the model installer and converters, and anything else found) to C99 or native code, and keep the Python code as the
  reference implementation that the native one is tested against, as the Python gateway already is for the C gateway.

## Deferred by decision

- **GitHub Actions workflows** (`ci.yml`, `live.yml`): do not run or fix them until another developer joins the project.
- **Comparison with llama.cpp and other engines:** until the project is generally usable for end users.

## Older, lower priority

These come from earlier notes and may be stale; check before starting any.

- Q8_0 weights for Qwen3.8 and Qwen3.5 (none exist).
- A live replay test of a Qwen3.5 conversation.
- A full-size streamed install of the 54 GB Qwen3.8 checkpoint through the dashboard.
- The optional flash-attention rewrite of the Qwen3.8 engine.
- A possible inconsistency in how a `</think>` marker is validated when a conversation is replayed.
