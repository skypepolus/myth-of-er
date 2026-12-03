# Quickstart: Chatbox and the Moirai client

This gets a local model answering in [Chatbox](https://chatboxai.app) (a chat window) and in the **Moirai client**
(`moirai-chat`, a terminal chat that can also work on a project of yours as a coding agent). Both talk to
**moirai**, the coordinator of this repository, whose separate OpenAI proxy talks to clients and drives a **moirae**
engine on your Mac's GPU.

You need an Apple silicon Mac with Xcode command line tools. Python is not required by `make install`, `make upgrade`,
the native dashboard, or the native Qwen3.8/MiniLM installers; it remains required for tests, reference tooling and legacy
model families. Intel Macs are not supported, and
only one machine (an M5 Max with 128 GB) has been tested: see "Supported machines" in the [README](README.md). The steps are: build the
programs (1), download a model with the **ananke dashboard** (2), start the gateway (3), then connect a client (4, 5).
For Qwen3.8-27B in Q4_K_M, plan on about 16 GiB of disk for the weights (68 GiB free while they are made) and about
21 GiB of memory to run them, plus 4 GiB of memory for every 64K tokens that a conversation grows to.

## 1. Build the programs

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make check      # optional: looks for Xcode, the Metal compiler and sqlite3
make            # the Qwen3.8 and Qwen3.5 engines, the quantizer, the MiniLM embedder and the C gateway
make install    # copies them to ~/.moirae/bin and ~/.moirai/bin (or $MOIRAE_PATH, $MOIRAI_PATH)
```

`make install` also puts the gateway's chat-template catalog in `~/.moirai/share`, where the installed gateway finds it
from any directory, and the chat client as the command `~/.moirai/bin/moirai-chat` (see section 5; add `~/.moirai/bin`
to your `PATH` to type just `moirai-chat`). It also installs `~/.moirai/bin/ananke-aot-install`, which installs
Qwen3.8 and MiniLM without a Python process. Other models have their own engine targets (`make ENGINES=granite_all`, or see
`moirae/README.md`); `make help` lists everything, including `make app` for the dashboard window. The installation
also includes experimental `ananke-tui` and `ananke-approvals` views. `ananke-tui` lists registered sandboxes and
supports its native serving operations by name, but is not a replacement for the full Python dashboard; see
[`ananke/docs/DASHBOARD.md`](ananke/docs/DASHBOARD.md) for its exact limits.

For a later in-place update, use `make upgrade` with the same `MYTH_OF_ER_HOME`, `MOIRAE_PATH` or `MOIRAI_PATH` values.
It requires an existing installation and refuses while a gateway is running, then rebuilds and replaces only installed
programs. Model weights, conversations, sessions, checkpoints, dashboard settings and archives stay in place. `make install`
still works as a permissive overlay and only warns if a gateway is running.

## 2. Download a model with the dashboard

The dashboard (`ananke/tools/ananke_dash.py`) manages model installation into `~/.moirae`. Qwen3.8's 52 GiB
checkpoint is read by range requests rather than stored in full; MiniLM's checkpoint is downloaded before conversion.
Open the dashboard in the terminal, or as a window:

```bash
~/.moirai/bin/ananke-tui                                     # native terminal dashboard
make install-app                                             # or build the window into ~/Applications and open it
```

**In the window:** select **default** in the sidebar, open the **Models** tab and press **Install…** beside
**qwen3.8-27b**. The sheet offers the precisions to make (**Q4_K_M** needs about 21 GiB of memory, so a 32 GiB Mac runs
it comfortably and a 24 GiB one only just; FP16 needs about 56 GiB), links to the model's license, which you accept with
the switch, and a **This Mac** box that checks your free disk space and memory before anything is downloaded. Install
is disabled when the disk cannot take it. A bar shows the progress, and Cancel requests that the installer stop. The
download takes as long as your connection does (about 36 minutes at 25 MB/s).

Tick **Also install** for `all-MiniLM-L6-v2` (87 MiB, Apache-2.0) if you want history search: with it, a managed
conversation (the dashboard, the terminal, the Moirai client) lets Qwen search its own earlier messages. The proxy also
maps an OpenAI client's replayed transcript onto managed conversations by default, so Chatbox chats can use the same
conversation record, compaction and memory.

**In the terminal dashboard:** press `n` for the models, select one and press `i`; it shows the license and asks (and
offers MiniLM).

**From the native command line** (Qwen3.8 and MiniLM download/conversion without Python):

```bash
~/.moirai/bin/ananke-aot-install qwen3.8-27b --prefix ~/.moirae \
  --precision q4_k_m --accept-license apache-2.0
~/.moirai/bin/ananke-aot-install all-MiniLM-L6-v2 --prefix ~/.moirae \
  --accept-license apache-2.0
```

**From the dashboard command line** (lists every supported model and still handles other Python reference installers):

```bash
python3 ananke/tools/ananke_dash.py models default           # what can be installed, and what you already have
python3 ananke/tools/ananke_dash.py preflight default qwen3.8-27b --precision q4_k_m
python3 ananke/tools/ananke_dash.py install default qwen3.8-27b --precision q4_k_m --accept-license apache-2.0
```

The dashboard selects `ananke-aot-install` for Qwen3.8 and MiniLM when the executable is present, and `ananke-admin`
provides catalog/preflight discovery, progress, and cancellation natively for the
Swift window and native TUI. The full Python dashboard remains
the fallback for other models and for installations without the native admin.

`--accept-license` must name the model's own license (`apache-2.0` for Qwen). When the install finishes, the weights
are in `~/.moirae/bin/qwen3.8-27b/q4_k_m/`. To try things out without touching your main installation, clone it into a
sandbox first (**Clone default** in the window, or `ananke_dash.py clone NAME PATH`): programs are copied and the
weights are linked, not duplicated. See [ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for everything else the
dashboard does.

## 3. Start the gateway

**With the dashboard.** Select the installation (**default**) in the window, open the **Settings** tab and use the
**Gateway** box at the top: choose the default model and
press **Start**. It starts the gateway with the settings chosen below it (default system prompt, built-in MCP servers),
and by default the OpenAI proxy beside it on port 8888 (the **Start the OpenAI proxy** switch and port below it change that),
shows `Running on socket ...` and `OpenAI proxy at http://127.0.0.1:8888/v1` with **Copy URL**, **Stop** and the gateway's
log. The gateway itself has no HTTP: it serves a local socket, and the proxy is what Chatbox talks to. The gateway is detached: it keeps running when you close the dashboard, and the
dashboard finds it again when you reopen it. In the terminal dashboard, `u` starts a gateway and `h` stops it.

**From the command line** (the same thing):

```bash
python3 ananke/tools/ananke_dash.py start default [--model qwen3.8-27b-q4_k_m] [--proxy-port 8888 | --no-proxy]
python3 ananke/tools/ananke_dash.py log default      # the end of its log
python3 ananke/tools/ananke_dash.py stop default
```

**By hand.**

```bash
~/.moirai/bin/moirai --discover > moirai.json   # a configuration for the models you have installed (default: the first one)
~/.moirai/bin/moirai --config moirai.json --socket    # the native socket ~/.moirai/run/moirai.sock
~/.moirai/bin/moirai-proxy --port 8888                # the OpenAI endpoint, http://127.0.0.1:8888/v1
```

(`ananke_dash.py run default -- ~/.moirai/bin/moirai --config moirai.json` does the same with the dashboard's settings.
A gateway built but not installed finds its catalog only from `moirai/`; set `ANANKE_CHAT_TEMPLATES` to
`ananke/chat_templates.json` otherwise.)
The Python gateway is the same service: `python3 -m moirai --config moirai.json` from the `moirai` directory.

Check it from another terminal (the proxy answers; the gateway itself has no HTTP):

```bash
curl -s http://127.0.0.1:8888/health          # {"status":"ok"}
curl -s http://127.0.0.1:8888/v1/models       # the model IDs to use below, with what each supports
```

After an installed Qwen3.8 Q4_K_M tree exists, the repository can rehearse the real acceptance path in one command:

```bash
MYTH_OF_ER_HOME="$HOME/myth-of-er" make accept-qwen3-8
```

It uses the installed dashboard, C gateway, proxy, real Metal model and terminal client to verify health, model listing,
non-streaming and streaming chat, managed transcript continuation, gateway restart, conversation resume, a client-owned
workspace read, and clean shutdown. It is deliberately not part of `make test`; it needs real weights and loads the model.

Model IDs look like `qwen3.8-27b-q4_k_m` or `granite-4.0-h-small-q4_k_m`. In `/v1/models`, a model with
`"client_tools": true` can be given tools by its client (the Moirai client's `--workspace`, or an agent such as
Continue); the others are chat-only.

The engine starts on the first request, so that request takes several seconds (longer for a large model). One model
is loaded at a time; asking for another one replaces it.

## 4. Chatbox

1. Open **Settings → Model Providers**, add a provider and choose the **OpenAI API** (OpenAI-compatible) type. The
   labels vary a little between Chatbox versions.
2. **API host / address:** `http://127.0.0.1:8888/v1`
3. **API key:** anything (for example `unused`). The proxy does no authentication by default; it listens on
   `127.0.0.1` only.
4. **Model:** add a model by hand with an ID from `/v1/models`, then select it in a chat.

**The proxy.** The dashboard starts `moirai-proxy` beside the gateway, on port 8888 by default (`ananke_dash.py proxy default
off` or the window's switch turns that off, `proxy default 8081` or `w` in the terminal chooses another port, and **Stop**
stops both). By hand, `moirai-proxy --port 8888` does the same in front of a gateway's socket. The proxy keeps each chat in a
conversation of the gateway, so that a long chat is compacted and not refused, going back to a chat is quick, and the chats
show up in `moirai-chat --list` and the dashboard (see `moirai/README.md`, "OpenAI proxy").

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

## 5. The Moirai client

Chatbox sends the whole transcript with every message. The Moirai client does not: it sends only the new message and lets
the gateway keep the conversation, so you get history search, wake-ups from timers, and conversations you can list and
resume. It is the command `moirai-chat`, which `make install` puts in `~/.moirai/bin`. The installed basic client is a C99
binary with no Python runtime dependency and speaks to a gateway on the same machine through its Unix socket
(`make install-client PREFIX=DIR` in `moirai/` writes only `DIR/bin/moirai-chat`; the full Python reference is
installed separately with `make install-client-python`).

```bash
export PATH="$HOME/.moirai/bin:$PATH"     # once, or put this line in ~/.zshrc
moirai-chat --model qwen3.8-27b-q4_k_m                                  # a new conversation
moirai-chat --list                                                      # the newest conversations
moirai-chat --last                                                      # go on with the newest
```

(From a checkout without installing, `python3 -m moirai.chat ...` in the `moirai` directory runs the Python reference
client. The installed native client also supports workspace tools and terminal or gateway approvals; the reference
client has additional interactive commands and event handling.)

The chat finds a gateway started from the dashboard by its socket (`~/.moirai/run/moirai.sock`, or under
`$MYTH_OF_ER_HOME`; `--socket PATH` names another, which a sandbox installation has). There is no HTTP mode: a chat from another machine is an
OpenAI client of the proxy. Type a message and press
Return; the reply streams, with Qwen's reasoning dimmed (`--hide-reasoning` leaves it out, `--no-think` skips it, and
`--effort low` keeps it short). `/help` lists the commands: `/list`, `/new`, `/resume`, `/history`, `/model`, `/title`,
`/tools` and `/quit`. `/quit` (or Ctrl-D) releases the conversation in the gateway, and it stays
saved to resume later; `--keep` leaves it open.

**As a coding agent (Qwen models; Granite-H and RWKV-7 take the tools too, with less reliable calls).** Give the model tools that run on *your* machine, in a project directory, and not
inside the gateway:

```bash
moirai-chat --model qwen3.8-27b-q4_k_m --workspace ~/my-project
```

The model can then read files, search them, edit them and run commands, such as your tests, in that directory. It reads
by itself; **before an edit it shows you the change, and before a command it shows the command, and asks**: `y` (this
once), `n`, or `a` (always for that tool in this session). For a command there is also `s`, which approves it and has the
gateway stop the model while the command runs, to free its memory for a long build or test run; the next message starts
it again. The session-wide `a` choice applies in terminal approval mode. Files outside the project directory are out of reach (a command is a shell command with your rights, which is
why it is approved by you). Useful options:

- `--read-only`: no edits and no commands.
- `--approvals gateway` (or `both`): let the dashboard answer the questions too (Tools tab of the window, or
  `ananke/tools/ananke_dash.py approvals default`), also for a client with no terminal.
- `--yes`: approve terminal-mode tool requests without asking (only for a directory you can afford to lose changes in).
- `--suspend auto|ask|never`: what to do when the model itself asks to be stopped while a long command runs (the default,
  `auto`, only when the Mac's memory is short).

For example, try: `Run the tests, find why they fail and fix it.`

Tips:

- Keep the model the same for a conversation; `/model` switches it and the gateway replays the conversation into the
  new model.
- Context is limited by the engine build: for Qwen it is chosen when the engine is built, from the Mac's memory and the
  precision (16K to 256K tokens; a 128 GB Mac gets 256K, see the moirae README), 16K for RWKV-7. A prompt that does not fit is refused with HTTP 400 `context_length_exceeded`.
- While the client works, no other client can use the model: one conversation is open in the gateway at a time. A second
  conversation gets the native `conversation_busy` error (HTTP 409 through the proxy), and the proxy waits/retries according
  to its busy policy before answering HTTP 429 or 503.

More: [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway) (every option, the tools, suspend and
resume).

## Rehearsing this guide in one directory

To follow the steps above without touching your own `~/.moirae`, `~/.moirai` and `~/.ananke` (and without a second account
or machine), set **`MYTH_OF_ER_HOME`** to a new, short, absolute directory. It stands in for your home directory for the
suite's three trees: programs, models and engine sessions go to `$MYTH_OF_ER_HOME/.moirae`, conversations to
`.moirai`, and the dashboard's own files (settings, logs, the gateway's configuration, archives) to `.ananke`. The build,
`make install`, the dashboard (its **default** installation too), the installer, both gateways, the engines and
`moirai-chat` all read it; `MOIRAE_PATH`, `MOIRAI_PATH` and `ANANKE_HOME` still win over it when you set them.

```bash
export MYTH_OF_ER_HOME=/tmp/er            # keep it short: a Unix socket path holds 103 bytes (make install checks)
make install                               # into /tmp/er/.moirae and /tmp/er/.moirai
python3 ananke/tools/ananke_dash.py install default all-MiniLM-L6-v2 --accept-license apache-2.0   # a small real download
python3 ananke/tools/ananke_dash.py start default --proxy-port 8090                               # a proxy port your own one does not use
/tmp/er/.moirai/bin/moirai-chat                                                                  # by the gateway's socket
python3 ananke/tools/ananke_dash.py stop default
rm -rf /tmp/er                             # and the rehearsal is gone; `unset MYTH_OF_ER_HOME` returns to your own tree
```

To rehearse the whole path with Qwen3.8 as well, install it the same way (the 16 GiB download again), or, to save the
download, link the weights you already have into the new tree: `ln -s ~/.moirae/bin/qwen3.8-27b/q4_k_m/qwen3_5_weights_aot.bin
$MYTH_OF_ER_HOME/.moirae/bin/qwen3.8-27b/q4_k_m/` (and the model's `tokenizer.json` under `models/qwen3.8-27b/`, and
`qwen_vocab_aot.bin` and `qwen3_5_vision_aot.bin` under `bin/qwen3.8-27b/`). `make app` builds the window with the variable baked
in if it is set while bundling (`make install-app` then goes to `$MYTH_OF_ER_HOME/Applications`).

What it does not isolate: the programs outside the suite (Xcode, Python and its user packages, Git, your shell's
`PATH`), the network, the ports (use another one than your own gateway has) and the machine's memory, and a `~/.moirae/...`
spelled in a configuration of your own is moved with it only for the suite's three trees. So it rehearses the layout and the
steps, not a Mac without the prerequisites (`make check` tells you which of those are missing).

## 6. If something is wrong

| What you see | What to do |
| --- | --- |
| Connection refused | The proxy is not running (start the gateway from the dashboard, or `moirai-proxy --port 8888`), or uses another port (`--proxy-port`). `moirai-chat` says "no gateway is listening" when there is no socket. |
| `moirai: invalid chat_template ...` | The gateway cannot find the chat-template catalog: run `make install`, start it from the dashboard, or set `ANANKE_CHAT_TEMPLATES` to `ananke/chat_templates.json`. |
| `port 8888 on 127.0.0.1 is in use` | Something else listens there (another proxy, perhaps); the gateway starts without the proxy and says so. Give another port with `--proxy-port` or `proxy NAME PORT`. |
| Chatbox lists no models | Add the model ID by hand; the proxy answers `/v1/models` with what is in `moirai.json`. |
| First reply takes very long | The engine is loading the weights; wait, and check the gateway's terminal for engine messages. |
| HTTP 400 `client-owned tools are not supported` | Use a model whose `/v1/models` entry has `client_tools: true` (a Qwen model for `--workspace`). |
| HTTP 400 `context_length_exceeded` | The prompt is larger than the engine build allows; start a new chat or use a larger build. |
| HTTP 429 / 503 | The proxy could not use the one-at-a-time gateway yet (another conversation is generating or the busy wait ended); retry in a moment. |
| `moirai: model ... contains a missing or non-executable command` | The configuration names an engine file that is not there. Run `~/.moirai/bin/moirai --list-models` to see which files of each model are missing, or generate the configuration again with `--discover`. |

More: [moirai/README.md](moirai/README.md) (every option, MCP tools, sessions), its
[chat client](moirai/README.md#chat-client-for-a-running-gateway) and [Qwen tool calls](moirai/README.md#qwen-tool-calls)
sections, [Continue CLI setup](CONTINUE.md) if you prefer that agent, and
[ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for the dashboard that installs models and manages sandboxes.
