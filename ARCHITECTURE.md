# Myth of Er architecture

This document defines the stack's cross-project boundaries and data flow.
Component-specific implementation details remain in the Moirai and Moirae
architecture documents. The umbrella repository pins the component revisions
that are intended to work together.

## Components and boundaries

| Component | Responsibility |
| --- | --- |
| [Ananke](https://github.com/skypepolus/ananke) | Shared wire protocol, chat-template catalog, headers, and AOT conversion tools. |
| [Moirae](https://github.com/skypepolus/moirae) | Model inference, tokenization and detokenization, native session history, and model-specific backends. |
| [Moirai](https://github.com/skypepolus/moirai) | Client interfaces, conversation adaptation, session coordination, and MCP client policy and execution. |
| [Proteus](https://github.com/skypepolus/proteus) | Optional malloc interposer for dashboard-started Moirai gateway and engine processes. |

Moirai and Moirae share Ananke's contract; neither links to the other's
implementation. Moirai starts configured Moirae programs and communicates
through their process interfaces, rather than calling model code directly.
MCP client and future tool orchestration belong in Moirai; Moirae remains
focused on inference.
Ananke's native dashboard and installer currently compile Moirai's `src/json.c`
and `src/buf.c` as build-time helpers. They do not launch a Moirai process and
have no runtime dependency on the gateway.

Proteus is an optional process-level preload chosen per installation by the
Ananke dashboard. It changes allocation inside the gateway and inherited engine
workers without adding a source dependency to Moirae or Moirai. The separately
started OpenAI proxy remains on the system allocator.

## Request and inference flow

```text
OpenAI clients -- HTTP --> Moirai proxy --+
                                          | native frames / AF_UNIX
moirai-chat -----------------------------+--> Python or C Moirai gateway
Ananke dashboard ------------------------+          |
                                                     v framed prompt
                                     Moirae input frontend --> backend
                                                     ^
Moirae output frontend <------- framed reply events --+--> native session history
        |
        +--> Moirai native events --> proxy / terminal / dashboard

Ananke supplies the shared engine wire contract, templates and AOT tools.
Moirai's optional MCP client --> configured local stdio MCP server
```

The gateways have no HTTP server: both implementations speak the versioned
native protocol in [Moirai's protocol
document](./moirai/NATIVE_PROTOCOL.md) over a Unix socket. The installed C
`moirai-proxy` is the OpenAI-compatible HTTP listener and translates
chat-completion requests and response shapes to native `turn` exchanges.
`moirai/proxy.py` remains the reference implementation for development and
parity tests. `moirai-chat` and the Ananke dashboard use the native socket
directly. The Python terminal UI runs its own coordinator without a gateway.

The Python and C gateways adapt a native request through the same coordinator
responsibilities: conversation selection, engine lifecycle, prompt rendering,
serializing generation, and typed reply events. Moirai creates or resumes a
Moirae session, starts its output frontend and backend, submits a framed
prompt to the input frontend, and translates reply events for the client. On
clean shutdown it runs the configured shutdown command, if any, and reaps its
child processes.

Ananke's [wire protocol](https://github.com/skypepolus/ananke/blob/main/docs/PROTOCOL.md)
defines frontend framing, acknowledgements, reply events, and the transport
boundary. Moirae owns its internal per-session sockets, native metadata and
history, model execution, and KV cache. Consult the engine document for
model-specific formats, locking and Metal details.

## Conversation and engine sessions

Managed gateway conversations and the terminal store private canonical
conversation records under `~/.moirai/session/<conversation-id>/`
by default. These include the title, completed messages, pending turn, status,
and links to model-specific Moirae sessions. Moirae stores native token
history and metadata separately under `~/.moirae/session/<engine-id>/` by
default. Qwen3.5/3.8 can restore their attention cache and recurrent state from
validated per-session checkpoints and prefill only the tail that followed;
other engines replay the required history into a new state. Roots are
configurable.

A matching, clean engine link can be resumed. Otherwise an eligible canonical
conversation can be rendered for a supported target model and replayed into a
new engine session; token IDs and KV state are not copied between models.
Replay has template, control-token and context-size limitations documented by
Moirai. A conversation ID may therefore refer to multiple engine session IDs.
Qwen3.8's ordinary 256K profile and its separate 512K static-YaRN profile have
distinct model identities even though they reuse the same Q4 weights,
tokenizer and vision assets, so checkpoints cannot be resumed across different
rotary-position semantics.

Cooperating Moirai owners use conversation and engine locks through
shutdown. An unclean or pending conversation is not automatically resumed.
Python maintenance commands inspect it, can explicitly stop a linked engine,
and can fork completed replayable messages into a new conversation while
preserving the source and pending turn. Garbage collection lists unreferenced
engine sessions in specified ownership roots and requires explicit, guarded
deletion. Other roots, direct Moirae users and older Moirai versions do not necessarily
honor those locks; operator-confirmed quiescence is not proof that they are
stopped. See the Moirai README for the procedures and their limits.

## Interfaces and current limitations

- The Python and C99 gateways provide the same versioned native operations for
  turns, conversations, models, readiness, metrics, events and approvals.
  Feature-parity details and remaining implementation differences are listed
  in [Moirai's roadmap](./moirai/ROADMAP.md).
- The installed C99 OpenAI proxy exposes `/v1/chat/completions`, `/v1/models`,
  `/health`, `/ready` and the OpenAI request/response adaptation. It is the
  only HTTP listener and owns authentication and CORS policy. The Python proxy
  remains a reference for stateless transcript-mapping parity.
- `moirai-chat` is a same-machine native client. The Python terminal offers
  standalone chat, model switching, and explicit file attachments.
- The optional Python MCP CLI launches a configured local stdio server,
  discovers tools, and invokes an allowlisted tool only on explicit request
  and confirmation. It is separate from the gateway and model. The server
  runs with the user's permissions; an allowlist is not a sandbox.
- The gateways can run managed model tool calls and history search according
  to each model's capabilities. Python-only maintenance and MCP/history tools
  remain tools rather than gateway requirements. Python features are developed
  before high-performance C versions.
- The native gateway socket is local-user access, not a network service. The
  proxy defaults to loopback; non-loopback binding requires its token and origin
  configuration. Ownership coordination does not impose a global limit on
  concurrent models.

## Documentation and validation

- Component architecture: [Moirai](https://github.com/skypepolus/moirai/blob/main/ARCHITECTURE.md)
  and [Moirae](https://github.com/skypepolus/moirae/blob/main/ARCHITECTURE.md).
  In an umbrella checkout, see the local
  [Moirai](./moirai/ARCHITECTURE.md) and [Moirae](./moirae/ARCHITECTURE.md)
  documents.
- Wire format: [Ananke protocol](https://github.com/skypepolus/ananke/blob/main/docs/PROTOCOL.md).
- Usage, current limitations, and tests: the components' README files.
  Moirai also maintains a phase plan and roadmap.

Fake-engine tests cover both native gateways, their shared recorded exchanges,
the proxy and session behavior; fake MCP server tests cover the MCP tools.
Live Qwen checkpoint, suspend/resume, proxy mapping and managed coding-session
runs are recorded in the component documentation and TODOs.
