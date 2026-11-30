# Quickstart: Chatbox and Continue CLI

This gets a local model answering in [Chatbox](https://chatboxai.app) (a chat window) and in
[Continue CLI](https://docs.continue.dev) (`cn`, a coding agent for the terminal). Both talk to **moirai**, the
OpenAI-compatible gateway of this repository, which drives a **moirae** engine on your Mac's GPU.

You need an Apple silicon Mac with Xcode command line tools, Python 3, and at least one model installed under
`~/.moirae` (see the [moirae README](moirae/README.md) for engines and weights, or
[ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) to install one from the dashboard).

## 1. Build and start the gateway

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make -C moirai                     # the C gateway; no Python needed to run it
make -C moirai install             # copies it to ~/.moirai/bin (or $MOIRAI_PATH/bin)

~/.moirai/bin/moirai --discover > moirai.json   # a configuration for the models you have installed (default: the first one)
~/.moirai/bin/moirai --config moirai.json       # http://127.0.0.1:8080/v1
```

If `make` cannot find system headers, build with `make -C moirai CC="xcrun --sdk macosx clang"`.
The Python gateway is the same service: `python3 -m moirai --config moirai.json` from the `moirai` directory.

Check it from another terminal:

```bash
curl -s http://127.0.0.1:8080/health          # {"status":"ok"}
curl -s http://127.0.0.1:8080/v1/models       # the model IDs to use below, with what each supports
```

Model IDs look like `qwen3.8-27b-q4_k_m` or `granite-4.0-h-small-q4_k_m`. In `/v1/models`, a model with
`"client_tools": true` can be used by an agent such as Continue; the others are chat-only.

The engine starts on the first request, so that request takes several seconds (longer for a large model). One model
is loaded at a time; asking for another one replaces it.

## 2. Chatbox

1. Open **Settings → Model Providers**, add a provider and choose the **OpenAI API** (OpenAI-compatible) type. The
   labels vary a little between Chatbox versions.
2. **API host / address:** `http://127.0.0.1:8080/v1`
3. **API key:** anything (for example `unused`). The default gateway does no authentication; it listens on
   `127.0.0.1` only.
4. **Model:** add a model by hand with an ID from `/v1/models`, then select it in a chat.

Things that help:

- **Turn off automatic title generation** and other side requests, if your version has such a setting. Moirai keeps
  one live engine session per conversation and recognises a conversation by its history, so an extra request with
  different text starts a new session and the next message has to read the history again.
- Chatbox sends the whole conversation each time. When it matches what the engine already holds, Moirai sends only the
  new message, so replies stay quick however long the chat is. Editing or regenerating an earlier message re-reads the
  history once.
- Qwen3.8 thinks before it answers, and the reply contains the reasoning between `<think>` and `</think>`. Moirai
  reads `enable_thinking` and `reasoning_effort` from the request body to shorten or skip it; if your Chatbox version
  has no way to add such fields, you will see the reasoning in the message.

## 3. Continue CLI

Install it and point it at the gateway:

```bash
npm i -g @continuedev/cli
```

`~/.continue/config.yaml`:

```yaml
name: Local Moirai
version: 1.0.0
schema: v1
models:
  - name: Qwen3.8 27B (local)
    provider: openai
    apiBase: http://127.0.0.1:8080/v1
    apiKey: unused
    model: qwen3.8-27b-q4_k_m
    roles:
      - chat
    capabilities:
      - tool_use
    requestOptions:
      extraBodyProperties:
        reasoning_effort: low      # xhigh, medium or low; or enable_thinking: false to skip the reasoning
```

Run it, read-only first:

```bash
cn --config ~/.continue/config.yaml --readonly -p \
  "Read README.md and report its first heading. Do not modify files."
```

or interactively with `cn --config ~/.continue/config.yaml`. Continue starts with minimal permissions and asks before
it runs a tool.

How it works: Continue sends its tools with each request, Moirai returns the model's calls as OpenAI `tool_calls`,
Continue runs them (reading files, running commands) and sends the results back, and Moirai gives them to the model.
Moirai never runs Continue's tools itself. Tool calling is available for Qwen3.8, Qwen3.5, Granite-4.0-H-Small and
RWKV-7; with another model Moirai answers HTTP 400 ("client-owned tools are not supported").

Tips:

- Keep the model ID the same for a whole session. A request for a different model unloads the current one.
- `reasoning_effort: low` keeps the model's thinking short, which matters in an agent loop. `xhigh` is the model's default.
- Context is limited by the engine build: 64K tokens for the default Qwen build (a 262K build exists), 16K for
  RWKV-7. A prompt that does not fit is refused with HTTP 400 `context_length_exceeded`; Continue's context
  settings (`defaultCompletionOptions.contextLength`) should stay at or below it.
- While Continue works, no other client can use the model: one generation runs at a time, a few requests may wait in
  line, and further ones get HTTP 429 or 503 with `Retry-After`.

## 4. If something is wrong

| What you see | What to do |
| --- | --- |
| Connection refused | The gateway is not running, or uses another port (`--port`). |
| Chatbox lists no models | Add the model ID by hand; the gateway answers `/v1/models` with what is in `moirai.json`. |
| First reply takes very long | The engine is loading the weights; wait, and check the gateway's terminal for engine messages. |
| HTTP 400 `client-owned tools are not supported` | Use a model whose `/v1/models` entry has `client_tools: true` for Continue. |
| HTTP 400 `context_length_exceeded` | The prompt is larger than the engine build allows; start a new chat or use a larger build. |
| HTTP 429 / 503 | Another request is generating; retry in a moment. |
| `moirai: model ... contains a missing or non-executable command` | The configuration names an engine file that is not there. Run `~/.moirai/bin/moirai --list-models` to see which files of each model are missing, or generate the configuration again with `--discover`. |

More: [moirai/README.md](moirai/README.md) (every option, MCP tools, sessions), its
[Continue CLI](moirai/README.md#continue-cli-tool-compatibility) and [Qwen tool calls](moirai/README.md#qwen-tool-calls)
sections, and [ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for the dashboard that installs models and manages
sandboxes.
