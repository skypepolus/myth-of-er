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

Moirai and Moirae share Ananke's contract; neither links to the other's
implementation. Moirai starts configured Moirae programs and communicates
through their process interfaces, rather than calling model code directly.
MCP client and future tool orchestration belong in Moirai; Moirae remains
focused on inference.

## Request and inference flow

```text
Chat client -- HTTP --> Python or C Moirai gateway --+
                                                     +--> Moirai coordinator
Python terminal UI ---------------------------------+         |
                                                              | framed prompt
                                                              v
Moirae output frontend <-- session IPC <-- backend <-- input frontend
        |                     ^                           |
        |                     +-- native session history -+
        +-- framed reply events --> Moirai --> client

Ananke supplies the shared wire contract, templates and AOT tools.
Moirai's optional MCP CLI --> configured local stdio MCP server
```

The Python gateway adapts supported client messages to the configured model's
template and serializes generation through its coordinator. The terminal runs
its own coordinator without the gateway. Moirai creates or resumes a Moirae
session, starts its output frontend and backend, submits a framed prompt to
the input frontend, and translates reply events for the client. On clean
shutdown it runs the configured shutdown command, if any, and reaps its child
processes.

Ananke's [wire protocol](https://github.com/skypepolus/ananke/blob/main/docs/PROTOCOL.md)
defines frontend framing, acknowledgements, reply events, and the transport
boundary. Moirae owns its internal per-session sockets, native metadata and
history, model execution, and KV cache. Consult the engine document for
model-specific formats, locking and Metal details.

## Conversation and engine sessions

The Python gateway's opt-in managed sessions and the terminal store private
canonical conversation records under `~/.moirai/session/<conversation-id>/`
by default. These include the title, completed messages, pending turn, status,
and links to model-specific Moirae sessions. Moirae stores native token
history and metadata separately under `~/.moirae/session/<engine-id>/` by
default; its backend rebuilds its own KV cache when restarted. Roots are
configurable.

A matching, clean engine link can be resumed. Otherwise an eligible canonical
conversation can be rendered for a supported target model and replayed into a
new engine session; token IDs and KV state are not copied between models.
Replay has template, control-token and context-size limitations documented by
Moirai. A conversation ID may therefore refer to multiple engine session IDs.

Cooperating Python Moirai owners use conversation and engine locks through
shutdown. An unclean or pending conversation is not automatically resumed.
Python maintenance commands inspect it, can explicitly stop a linked engine,
and can fork completed replayable messages into a new conversation while
preserving the source and pending turn. Garbage collection lists unreferenced
engine sessions in specified ownership roots and requires explicit, guarded
deletion. Other roots, direct Moirae users, older Moirai versions and the C
gateway do not necessarily honor those locks; operator-confirmed quiescence is
not proof that they are stopped. See the Moirai README for the procedures and
their limits.

## Interfaces and current limitations

- The Python gateway provides the OpenAI-compatible text chat API and an opt-in
  incremental session handoff API. The Python terminal offers standalone chat,
  model switching, and explicit file attachments.
- The C99 gateway implements the baseline chat gateway but does not have
  Python's managed conversation, recovery, or MCP features. It is not a
  feature-parity implementation.
- The optional Python MCP CLI launches a configured local stdio server,
  discovers tools, and invokes an allowlisted tool only on explicit request
  and confirmation. It is separate from the gateway and model. The server
  runs with the user's permissions; an allowlist is not a sandbox.
- An experimental, opt-in Python Granite path supports model-requested
  semantic search of the current managed conversation through the local
  history MCP server. General model-driven MCP calls, IDE tool-call
  compatibility, and remote transports are not implemented. Python features
  are developed before high-performance C versions.
- The gateway is intended for local use and has no authentication. Python
  ownership coordination does not impose a global limit on concurrent models.

## Documentation and validation

- Component architecture: [Moirai](https://github.com/skypepolus/moirai/blob/main/ARCHITECTURE.md)
  and [Moirae](https://github.com/skypepolus/moirae/blob/main/ARCHITECTURE.md).
  In an umbrella checkout, see the local
  [Moirai](./moirai/ARCHITECTURE.md) and [Moirae](./moirae/ARCHITECTURE.md)
  documents.
- Wire format: [Ananke protocol](https://github.com/skypepolus/ananke/blob/main/docs/PROTOCOL.md).
- Usage, current limitations, and tests: the components' README files.
  Moirai also maintains a phase plan and roadmap.

Fake-engine tests cover gateway and session behavior; fake MCP server tests
cover the standalone MCP CLI. Live Qwen handoff and cross-model replay have
been exercised, but maintenance recovery and MCP interoperability have not
been established through live crash or real-server tests.
