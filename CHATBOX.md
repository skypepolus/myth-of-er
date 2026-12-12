# Chatbox with Moirai

Chatbox can use Moirai as a local OpenAI-compatible chat provider:

```text
Chatbox -> HTTP proxy -> Unix socket -> Moirai gateway -> Moirae
```

This guide covers chat and streaming. It does not establish Chatbox tool
execution or coding-agent actions.

## 1. Install and start Moirai

Build, install, and install a model as described in
[QUICKSTART.md](QUICKSTART.md). Then start the gateway with its OpenAI proxy:

```bash
~/.moirai/bin/ananke-admin start default \
  --model qwen3.8-27b-q4_k_m \
  --proxy-port 8888 \
  --json
```

If you use a non-default installation:

```bash
export MYTH_OF_ER_HOME=/absolute/path/to/the/suite-home
```

Use the same variable when starting Moirai and keep the proxy port unchanged
in Chatbox. The dashboard can also start the same gateway and proxy from its
Gateway settings.

Verify the local endpoint before configuring Chatbox:

```bash
curl -s http://127.0.0.1:8888/health
curl -s http://127.0.0.1:8888/v1/models
```

The first command should report `{"status":"ok"}`. Copy an exact model `id`
from the second command, for example `qwen3.8-27b-q4_k_m`.
Dashboard-started proxies use the `reasoning_content` field for Qwen reasoning,
so Chatbox receives the final answer without a literal `</think>` marker.

## 2. Add the provider in Chatbox

In Chatbox, add or edit an **OpenAI-compatible** or custom OpenAI provider.
The labels differ between Chatbox releases; the values are:

| Setting | Value |
| --- | --- |
| Provider | OpenAI / custom OpenAI API |
| API host or base URL | `http://127.0.0.1:8888/v1` |
| API key | `not-needed` for the default unauthenticated local proxy |
| Model | the exact ID returned by `/v1/models` |
| Streaming | on |

Do not use the gateway's Unix socket in Chatbox, and do not use
`/v1/chat/completions` as the base URL; Chatbox adds that route itself.

If proxy authentication was configured, use the real bearer token in the API
key field. Keep that token private.

## 3. Test the chat

Send:

```text
Reply with exactly: Moirai is ready.
```

The first reply may take longer while the engine maps and loads the model. A
working setup streams the reply through the proxy and keeps one managed
conversation for replayed Chatbox history.

For Qwen models, Chatbox displays the model's reasoning in the content stream
if it accepts the response as ordinary text. Myth of Er's native terminal
client provides separate reasoning display controls.

## 4. Limits and recommendations

- Keep Chatbox on the same Mac as Moirai for this default setup. The proxy
  binds to `127.0.0.1`.
- Only one model generation runs at a time. A second chat may wait, then receive
  HTTP 429 or 503 if the busy limit expires.
- Use an exact model ID from `/v1/models`; Chatbox model discovery cannot use
  the gateway's Unix socket directly.
- Disable automatic chat-title, tag, summary, or other background requests in
  Chatbox when possible. Moirai treats every replayed request as a chat request;
  extra background chats can replace the currently active conversation.
- A prompt larger than the compiled engine context returns
  `context_length_exceeded`. Start a new conversation or use a larger-context
  build.
- While post-turn compaction is being validated, Chatbox turns (like every
  OpenAI proxy turn) opt out of compaction for that turn (TODO.md item 1): long
  conversations do not auto-summarize through Chatbox, although native clients
  (`moirai-chat`, the dashboard) keep compaction. This is lifted when
  validation completes.
- Plain Chatbox chat/streaming is covered. Client-owned function calls,
  terminal actions, and coding-agent tool execution are not established by this
  integration guide.

## Troubleshooting

- **Connection refused:** run the health check and confirm the gateway's proxy
  is enabled on the same port.
- **404 from Chatbox:** confirm the base URL ends in `/v1`, not
  `/v1/chat/completions`.
- **Unknown model:** copy the model ID exactly from `/v1/models`.
- **401 or 403:** an authenticated proxy is in use. Put its bearer token in the
  API key field and, for a browser-hosted client, configure the allowed origin.
- **Slow first reply:** the model is loading. Check
  `~/.moirai/bin/ananke-admin log default` for engine output.
- **Busy or context errors:** wait for the active chat, shorten the prompt, or
  start a new conversation.

To stop the local services:

```bash
~/.moirai/bin/ananke-admin stop default
```

More details: [Moirai's OpenAI proxy](moirai/README.md#openai-proxy),
[Continue CLI](CONTINUE.md), and [the dashboard guide](ananke/docs/DASHBOARD.md).
