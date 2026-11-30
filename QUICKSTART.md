# Quickstart: Chatbox and Continue CLI

This gets a local model answering in [Chatbox](https://chatboxai.app) (a chat window) and in
[Continue CLI](https://docs.continue.dev) (`cn`, a coding agent for the terminal). Both talk to **moirai**, the
OpenAI-compatible gateway of this repository, which drives a **moirae** engine on your Mac's GPU.

You need an Apple silicon Mac with Xcode command line tools and Python 3 (3.9 or later). The steps are: build the
programs (1), download a model with the **ananke dashboard** (2), start the gateway (3), then connect a client (4, 5).
For Qwen3.8-27B in Q4_K_M, plan on about 16 GiB of disk for the weights (68 GiB free while they are made) and about
21 GiB of memory to run them.

## 1. Build the programs

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make check      # optional: looks for Xcode, the Metal compiler, Python 3.9+ and sqlite3
make            # the Qwen3.8 and Qwen3.5 engines, the quantizer, the MiniLM embedder and the C gateway
make install    # copies them to ~/.moirae/bin and ~/.moirai/bin (or $MOIRAE_PATH, $MOIRAI_PATH)
```

`make install` also puts the gateway's chat-template catalog in `~/.moirai/share`, where the installed gateway finds it
from any directory. Other models have their own engine targets (`make ENGINES=granite_all`, or see
`moirae/README.md`); `make help` lists everything, including `make app` for the dashboard window.

## 2. Download a model with the dashboard

The dashboard (`ananke/tools/ananke_dash.py`) streams a model's weights from Hugging Face into `~/.moirae`, converting
them as they arrive, so the 52 GiB checkpoint is never stored. Open it in the terminal, or as a window:

```bash
python3 ananke/tools/ananke_dash.py tui                      # in the terminal
make install-app                                             # or build the window into ~/Applications and open it
```

**In the window:** select **default** in the sidebar, open the **Models** tab and press **Install…** beside
**qwen3.8-27b**. The sheet offers the precisions to make (**Q4_K_M** needs about 21 GiB of memory, so a 32 GiB Mac runs
it comfortably and a 24 GiB one only just; FP16 needs about 56 GiB), links to the model's license, which you accept with
the switch, and a **This Mac** box that checks your free disk space and memory before anything is downloaded. Install
is disabled when the disk cannot take it. A bar shows the progress, and Cancel removes the partly written files. The
download takes as long as your connection does (about 36 minutes at 25 MB/s).

Tick **Also install** for `all-MiniLM-L6-v2` (87 MiB, Apache-2.0) if you want history search: with it, a managed
conversation (the dashboard, the terminal, `moirai_session_id`) lets Qwen search its own earlier messages. Chatbox and
Continue keep their own history and don't use it.

**In the terminal dashboard:** press `n` for the models, select one and press `i`; it shows the license and asks (and
offers MiniLM).

**From the command line** (the same thing, with no screen):

```bash
python3 ananke/tools/ananke_dash.py models default           # what can be installed, and what you already have
python3 ananke/tools/ananke_dash.py preflight default qwen3.8-27b --precision q4_k_m
python3 ananke/tools/ananke_dash.py install default qwen3.8-27b --precision q4_k_m --accept-license apache-2.0
```

`--accept-license` must name the model's own license (`apache-2.0` for Qwen). When the install finishes, the weights
are in `~/.moirae/bin/qwen3.8-27b/q4_k_m/`. To try things out without touching your main installation, clone it into a
sandbox first (**Clone default** in the window, or `ananke_dash.py clone NAME PATH`): programs are copied and the
weights are linked, not duplicated. See [ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for everything else the
dashboard does.

## 3. Start the gateway

**With the dashboard.** Select the installation (**default**) in the window, open the **Settings** tab and use the
**Gateway** box at the top: choose the default model, check the port (it proposes the first free one from 8080) and
press **Start**. It starts the gateway with the settings chosen below it (default system prompt, built-in MCP servers),
shows `Running at http://127.0.0.1:8080/v1`, and offers **Copy URL**, **Stop** and the gateway's log. The sidebar
shows the port of a running gateway. The gateway is detached: it keeps running when you close the dashboard, and the
dashboard finds it again when you reopen it. In the terminal dashboard, `u` starts a gateway and `h` stops it.

**From the command line** (the same thing):

```bash
python3 ananke/tools/ananke_dash.py start default [--port 8080] [--model qwen3.8-27b-q4_k_m]
python3 ananke/tools/ananke_dash.py log default      # the end of its log
python3 ananke/tools/ananke_dash.py stop default
```

**By hand.**

```bash
~/.moirai/bin/moirai --discover > moirai.json   # a configuration for the models you have installed (default: the first one)
~/.moirai/bin/moirai --config moirai.json       # http://127.0.0.1:8080/v1
```

(`ananke_dash.py run default -- ~/.moirai/bin/moirai --config moirai.json` does the same with the dashboard's settings.
A gateway built but not installed finds its catalog only from `moirai/`; set `ANANKE_CHAT_TEMPLATES` to
`ananke/chat_templates.json` otherwise.)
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

**A client that keeps the conversation.** Chatbox and Continue send the whole transcript every time. To let the gateway
keep it (and so history search, wake-ups from timers, and conversations you can list and resume), use its own client,
from the `moirai` directory:

```bash
python3 -m moirai.chat --url http://127.0.0.1:8080 --model qwen3.8-27b-q4_k_m      # a new conversation
python3 -m moirai.chat --last                                                      # go on with the newest
```

To let a Qwen model work on a project, give it tools that run on your machine (reading is automatic; edits and commands
ask you first):

```bash
python3 -m moirai.chat --url http://127.0.0.1:8080 --model qwen3.8-27b-q4_k_m --workspace ~/my-project
```

More in [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway).

## 4. Chatbox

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
- Qwen3.8 thinks before it answers, and the reply starts with the reasoning, then `</think>` (the opening `<think>` is part of the prompt), then the answer. Moirai
  reads `enable_thinking` and `reasoning_effort` from the request body to shorten or skip it; if your Chatbox version
  has no way to add such fields, you will see the reasoning in the message.

## 5. Continue CLI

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

## 6. If something is wrong

| What you see | What to do |
| --- | --- |
| Connection refused | The gateway is not running, or uses another port (`--port`). |
| `moirai: invalid chat_template ...` | The gateway cannot find the chat-template catalog: run `make install`, start it from the dashboard, or set `ANANKE_CHAT_TEMPLATES` to `ananke/chat_templates.json`. |
| `port 8080 on 127.0.0.1 is in use` | Something else listens there; use another port (the dashboard proposes a free one). |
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
