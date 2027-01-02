# Quickstart: the Moirai client

This gets a local model answering in the **Moirai client** (`moirai-chat`), a
terminal chat that can also work on a project as a coding agent. It talks to
**moirai**, the coordinator, which drives a **moirae** engine on the Mac's GPU.

You need an Apple silicon Mac with full Xcode (the command-line tools alone are not enough) and
Xcode's downloadable `MetalToolchain` component. Python is not required by `make install`, `make upgrade`,
the native dashboard, or the native Qwen3.8/Granite-30B-Extended/MiniLM installers; it remains required for tests, reference tooling and legacy
model families. Intel Macs are not supported, and
only one machine (an M5 Max with 128 GB) has been tested: see "Supported machines" in the [README](README.md). The steps are: build the
programs (1), download a model with the **ananke dashboard** (2), start the gateway (3), then use the client (4).
For Qwen3.8-27B in Q4_K_M, plan on about 16 GiB of disk for the weights (68 GiB free while they are made) and about
21 GiB of memory to run them, plus 4 GiB of memory for every 64K tokens that a conversation grows to.

## 1. Build the programs

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make check      # optional: looks for Xcode/Metal and sqlite3
make            # Qwen (including 512K YaRN Q4), Granite 30B Extended Q4, quantizer, MiniLM and the C gateway
make install    # copies them to ~/.moirae/bin and ~/.moirai/bin (or $MOIRAE_PATH, $MOIRAI_PATH)
```

If `make check` reports that the Metal compiler is missing, or after an Xcode
update leaves the compiler shims without their payload, install the component
and verify both command and library:

```bash
xcodebuild -downloadComponent MetalToolchain
xcrun --sdk macosx metal --version
xcrun --sdk macosx --find metallib
make check
```

`make install` also puts the gateway's chat-template catalog in `~/.moirai/share`, where the installed gateway finds it
from any directory, and the chat client as the command `~/.moirai/bin/moirai-chat` (see section 5; add `~/.moirai/bin`
to your `PATH` to type just `moirai-chat`). It also installs `~/.moirai/bin/ananke-aot-install`, which installs
Qwen3.8 (ordinary or 512K YaRN), Granite 4.2 30B Extended Q4, Muse Glimmer 1.5, and MiniLM without a Python process. Other models have their own engine targets (`make ENGINES=granite_all`, or see
`moirae/README.md`). Both the default build and `granite_all` include two Granite
Extended profiles: `granite-4.2-30b-512k-q4_k_m` (278,528 active tokens, 68 GiB FP16 K/V) and
`granite-4.2-30b-512k-kivi8-g128-q4_k_m` (524,288 active tokens, 66.03 GiB K/V plus 10 GiB of prefill scratch).
Install the 30B Q4_K_M weights once and select the desired profile in the gateway.
Both compact managed conversations in the live session at 262,144 tokens. The separate
`qwen3.8-27b-512k-q4_k_m` profile uses the same assets with static YaRN factor 2,
a 32 GiB KV cache, and the same 262,144-token managed checkpoint boundary.

The default build includes three Muse runtimes. Install `muse-glimmer-1.5-30b` once.
Select `muse-glimmer-1.5-30b-q4_k` for ordinary FP16 K/V, the experimental
`muse-glimmer-1.5-30b-kivi8-g128-q4_k` for a 6.78 GiB K/V reservation instead of
13.08 GiB, or `muse-glimmer-1.5-30b-w4a8-q4_k` for INT8 activations on the INT4
weights, the arithmetic of Meta's engine: prompts about 1.6 times as fast, output
further from the reference. All have a 1M context; they share weights, not session state.
See the [Muse KIVI](moirae/PERFORMANCE.md#muse-glimmer-15-kivi-8-g128) and
[W4A8](moirae/PERFORMANCE.md#muse-glimmer-15-w4a8-int8-activations-on-the-int4-weights) measurements.

`make help` lists everything, including `make app` for the dashboard window. The installation
also includes `ananke-tui` and `ananke-approvals`. `ananke-tui` is the preferred
terminal dashboard for the installed supported flow; the Python dashboard is
retained for legacy model families and reference tooling; see
[`ananke/docs/DASHBOARD.md`](ananke/docs/DASHBOARD.md) for its exact limits.
On a first install, the root [AGENTS.md](AGENTS.md) is also copied to
`~/.ananke/settings/default.system.txt` (or
`$MYTH_OF_ER_HOME/.ananke/settings/default.system.txt`) as the default system
prompt. `ANANKE_HOME` selects another registry. A private initialization marker
makes that seed one-time: an existing or later user-cleared prompt is never
restored by another `make install`. `make upgrade` also leaves prompt state
untouched and records that an existing installation has already been initialized.

For a later in-place runtime/TUI update, use `make upgrade` with the same `MYTH_OF_ER_HOME`, `MOIRAE_PATH` or `MOIRAI_PATH` values.
It rebuilds and installs both Granite 30B Extended Q4 profiles as part of the
default engine set, along with the Python-free installer. To update an existing
Swift dashboard app too, stop the app and use `make upgrade-app`.
It requires an existing installation and refuses while a gateway is running, then rebuilds and replaces only installed
programs. Model weights, conversations, sessions, checkpoints, dashboard settings and archives stay in place. `make install`
still works as a permissive overlay and only warns if a gateway is running. `make upgrade` does not rebuild the Swift
application bundle. Close the window and use `make upgrade-app` for a complete runtime-and-app update, or run
`make install-app` after `make upgrade` if only the app needs refreshing. `make upgrade-app` refuses while the
dashboard app is still running.

## 2. Download a model with the dashboard

The dashboard manages model installation into `~/.moirae`. Qwen3.8's 52 GiB
checkpoint is read by range requests rather than stored in full; MiniLM's checkpoint is downloaded before conversion.
The Swift app is the default dashboard:

```bash
make install-app
open ~/Applications/AnankeDashboard.app
```

Use the native terminal dashboard instead when a window is inconvenient:

```bash
~/.moirai/bin/ananke-tui
```

**In the Swift app:** select **default** in the sidebar, open the **Models** tab and press **Install…** beside
**qwen3.8-27b**. For 512K, select **qwen3.8-27b-512k-q4_k_m**; it is a
separate static-YaRN profile and reuses the ordinary Qwen assets. The ordinary
sheet offers the precisions to make (**Q4_K_M** needs about 21 GiB of memory, so a 32 GiB Mac runs
it comfortably and a 24 GiB one only just; FP16 needs about 56 GiB), links to the model's license, which you accept with
the switch, and a **This Mac** box that checks your free disk space and memory before anything is downloaded. Install
is disabled when the disk cannot take it. A bar shows the progress, and Cancel requests that the installer stop. The
download takes as long as your connection does (about 36 minutes at 25 MB/s).

Tick **Also install** for `all-MiniLM-L6-v2` (87 MiB, Apache-2.0) if you want history search: with it, a managed
conversation (the dashboard, the terminal, the Moirai client) lets Qwen search its own earlier messages.

**In the terminal dashboard:** press `n` to list the supported models. Press uppercase `I`, enter
`qwen3.8-27b`, `qwen3.8-27b-512k-q4_k_m`,
`granite-4.2-30b-512k-q4_k_m`, `granite-4.2-30b-512k-kivi8-g128-q4_k_m`,
`muse-glimmer-1.5-30b`, `muse-glimmer-1.5-30b-kivi8-g128-q4_k`, `muse-glimmer-1.5-30b-w4a8-q4_k`,
or `all-MiniLM-L6-v2`, and enter a precision
(`q4_k_m` for Qwen/Granite, `q4_k` for Muse or `fp32` for MiniLM; blank uses the
installer default). The native TUI runs preflight, accepts the catalog's Apache-2.0 license on this explicit install
action, and displays a percentage bar with the current phase and label. Press `x` to cancel, or `q` to cancel and quit.

**From the native command line** (Qwen3.8, Granite 4.2 30B Extended, and MiniLM
download/conversion without Python):

```bash
~/.moirai/bin/ananke-aot-install qwen3.8-27b --prefix ~/.moirae \
  --precision q4_k_m --accept-license apache-2.0
~/.moirai/bin/ananke-aot-install qwen3.8-27b-512k-q4_k_m \
  --prefix ~/.moirae --precision q4_k_m --accept-license apache-2.0
~/.moirai/bin/ananke-aot-install granite-4.2-30b-512k-q4_k_m \
  --prefix ~/.moirae --precision q4_k_m --accept-license apache-2.0
~/.moirai/bin/ananke-aot-install all-MiniLM-L6-v2 --prefix ~/.moirae \
  --accept-license apache-2.0
```

**From the dashboard command line** (lists every supported model and still handles other Python reference installers):

```bash
python3 ananke/tools/ananke_dash.py models default           # what can be installed, and what you already have
python3 ananke/tools/ananke_dash.py preflight default qwen3.8-27b --precision q4_k_m
python3 ananke/tools/ananke_dash.py install default qwen3.8-27b --precision q4_k_m --accept-license apache-2.0
```

The dashboard selects `ananke-aot-install` for Qwen3.8 (including its 512K
profile), Granite 4.2 30B Extended Q4, and MiniLM when the executable is present, and `ananke-admin`
provides catalog/preflight discovery, progress, and cancellation natively for the
Swift window and native TUI. The full Python dashboard remains
the fallback for other models and for installations without the native admin.

`--accept-license` must name the model's own license (`apache-2.0` for Qwen). When the install finishes, the weights
are in `~/.moirae/bin/qwen3.8-27b/q4_k_m/`. To try things out without touching your main installation, clone it into a
sandbox first (**Clone default** in the window, or `~/.moirai/bin/ananke-admin clone NAME PATH`): programs are copied and the
weights are linked, not duplicated. See [ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for everything else the
dashboard does.

## 3. Start the gateway

**With the dashboard.** Select the installation (**default**) in the window, open the **Settings** tab and use the
**Gateway** box at the top: choose the default model and
press **Start**. It starts the gateway with the settings chosen below it (default system prompt, built-in MCP servers),
and optionally the OpenAI proxy beside it (needed by Continue). It shows
`Use Proteus for the gateway process tree` is also available there when
`make install` has installed the interposer. It applies to the next start and
is inherited by the engine workers; system malloc remains the default.
`Running on socket ...` and the gateway log. The gateway itself serves a local
socket. The gateway is detached: it keeps running when you close the dashboard, and the
dashboard finds it again when you reopen it. In the terminal dashboard, `u` starts a gateway and `h` stops it.

**From the command line** (the same thing):

```bash
~/.moirai/bin/ananke-admin allocator default proteus  # optional; system switches back
~/.moirai/bin/ananke-admin start default --model qwen3.8-27b-q4_k_m --json
~/.moirai/bin/ananke-admin log default      # the end of its log
~/.moirai/bin/ananke-admin stop default
```

**By hand.**

```bash
~/.moirai/bin/moirai --discover > moirai.json   # a configuration for the models you have installed (default: the first one)
~/.moirai/bin/moirai --config moirai.json            # the default socket is ~/.moirai/run/moirai.sock
~/.moirai/bin/moirai-proxy --port 8888 --reasoning field  # HTTP endpoint; reasoning is separate from content
```

(Starting by hand does not apply the dashboard's saved prompt, MCP, proxy and
quota settings; use the `ananke-admin start` form above for the normal path.
A gateway built but not installed finds its catalog only from `moirai/`; set `ANANKE_CHAT_TEMPLATES` to
`ananke/chat_templates.json` otherwise.)
The Python gateway is the same service: `python3 -m moirai --config moirai.json` from the `moirai` directory.

For Continue or another OpenAI client, check the optional proxy:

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
`data[].moirai.capabilities.client_tools: true` can be given tools by its client (the Moirai client's `--workspace`, or an agent such as
Continue); the others are chat-only.

The engine starts on the first request, so that request takes several seconds (longer for a large model). One model
is loaded at a time; asking for another one replaces it.

## 4. The Moirai client

The Moirai client sends only the new message and lets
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

The chat finds a gateway started from the dashboard by its socket (`~/.moirai/run/moirai.sock`, or
`$MOIRAI_PATH/run/moirai.sock`; `--home PATH` uses `PATH/.moirai/run/moirai.sock`, and `--socket PATH` names another).
The chat deliberately does not read `$MYTH_OF_ER_HOME`. There is no HTTP mode; remote clients use the proxy. Type a message and press
Return. Qwen3.5/3.8, Granite 4.2, DeepSeek R1 and Muse Glimmer show reasoning in gray on a color terminal.
`--hide-reasoning` hides it in live replies, `/history` and resumed conversations without changing what the model
generates or what the gateway saves. `--no-think` turns thinking off on Qwen3.5/3.8 and Granite 4.2;
`--effort low` requests shorter reasoning on Qwen3.8.
`/help` lists the commands: `/list`, `/new`, `/resume`, `/history`, `/model`, `/title`,
`/tools` and `/quit`. `/quit` (or Ctrl-D) releases the conversation in the gateway, and it stays
saved to resume later; `--keep` leaves it open.

A reply ends at 8,192 generated tokens, Qwen's reasoning included, and the chat does not yet say that it was cut: a
reply that stops in the middle of its reasoning and returns to the prompt has reached that ceiling. `--effort low`
avoids most of it, and `MOIRAE_QWEN_MAX_GEN_TOKENS` in the environment the dashboard is started with raises the ceiling
(see "A reply that stops in the middle" in [moirai/README.md](moirai/README.md#chat-client-for-a-running-gateway)).

**As a coding agent (Qwen and Granite 4.2 models; Granite-H and RWKV-7 take the tools too, with less reliable calls).** Give the model tools that run on *your* machine, in a project directory, and not
inside the gateway:

```bash
moirai-chat --model qwen3.8-27b-q4_k_m --workspace ~/my-project
```

The client remembers that directory for this conversation under `$MOIRAI_PATH/chat/workspaces`
(`$MOIRAI_PATH` is `~/.moirai` unless the installation says otherwise). A later `moirai-chat --last`, `--resume ID`,
or `/resume ID` restores it and changes the client's working directory to the project; in the Python reference,
`/file note.txt` is then relative to that project. `--workspace OTHER` overrides and replaces the remembered path;
`--no-workspace` clears it and resumes without tools. The read-only choice is remembered too. The saved file is
private to the client; an exact match of the tool schemas lets the same model session resume from its checkpoint
instead of replaying the conversation. If the directory was moved or deleted, the client says so and goes on without
tools rather than silently using a different directory. The directory change belongs to the running client process;
the shell that started it is unchanged after the client exits.

The model can then read files, search them, edit them and run commands, such as your tests, in that directory. It reads
by itself; **before an edit it shows you the change, and before a command it shows the command, and asks**: `y` (this
once), `n`, or `a` (always for that tool in this session). For a command there is also `s`, which approves it and has the
gateway stop the model while the command runs, to free its memory for a long build or test run; the next message starts
it again. The session-wide `a` choice applies in terminal approval mode. Files outside the project directory are out of reach (a command is a shell command with your rights, which is
why it is approved by you). Useful options:

- `--read-only`: no edits and no commands.
- `--approvals gateway` (or `both`): let the dashboard answer the questions too (Tools tab of the window, `v` in
  the native TUI, or `ananke-admin approvals --socket SOCKET --json`), also for a client with no terminal.
- `--yes`: approve terminal-mode tool requests without asking (only for a directory you can afford to lose changes in).
- `--suspend auto|ask|never`: what to do when the model itself asks to be stopped while a long command runs (the default,
  `auto`, only when the Mac's memory is short).

For example, try: `Run the tests, find why they fail and fix it.`

Tips:

- Keep the model the same for a conversation; `/model` switches it and the gateway replays the conversation into the
  new model.
- Context is limited by the engine build: ordinary Qwen is chosen from the Mac's
  memory and precision (16K to 256K tokens; a 128 GB Mac gets 256K). The
  `qwen3.8-27b-512k-q4_k_m` and
  `granite-4.2-30b-512k-kivi8-g128-q4_k_m` profiles are fixed at 512K and
  compact managed conversations at 262,144; `/compact` can checkpoint either
  profile earlier. RWKV-7 is 16K. See the Moirae README. A
  prompt that does not fit is refused with HTTP 400 `context_length_exceeded`.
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
`make install`, the dashboard (its **default** installation too), the installer, both gateways and the engines read it;
`MOIRAE_PATH`, `MOIRAI_PATH` and `ANANKE_HOME` still win over it when you set them. `moirai-chat` deliberately uses an
explicit `--home "$MYTH_OF_ER_HOME"` for a rehearsal instead of reading that variable itself.
Use the native TUI for the isolated rehearsal: it stays in the same shell environment and avoids adding a temporary app
bundle to Launch Services.

```bash
export MYTH_OF_ER_HOME=/tmp/er            # keep it short: a Unix socket path holds 103 bytes (make install checks)
make install                               # into /tmp/er/.moirae and /tmp/er/.moirai
/tmp/er/.moirai/bin/ananke-tui            # recommended: I installs MiniLM; w sets the proxy port (type 8090); u starts; q exits
/tmp/er/.moirai/bin/moirai-chat --home "$MYTH_OF_ER_HOME"  # uses /tmp/er/.moirai/run/moirai.sock
/tmp/er/.moirai/bin/ananke-admin stop default
rm -rf /tmp/er                             # and the rehearsal is gone; `unset MYTH_OF_ER_HOME` returns to your own tree
```

To rehearse the whole path with Qwen3.8 as well, install it the same way (the 16 GiB download again), or, to save the
download, link the weights you already have into the new tree: `ln -s ~/.moirae/bin/qwen3.8-27b/q4_k_m/qwen3_5_weights_aot.bin
$MYTH_OF_ER_HOME/.moirae/bin/qwen3.8-27b/q4_k_m/` (and the model's `tokenizer.json` under `models/qwen3.8-27b/`, and
`qwen_vocab_aot.bin` and `qwen3_5_vision_aot.bin` under `bin/qwen3.8-27b/`). If you specifically want to rehearse the
Swift app, `make install-app` goes to `$MYTH_OF_ER_HOME/Applications` and bakes the variable into the bundle; the TUI
remains the recommended default for a disposable rehearsal.

What it does not isolate: the programs outside the suite (Xcode, Python used for tests/legacy tools, Git, your shell's
`PATH`), the network, the ports (use another one than your own gateway has) and the machine's memory, and a `~/.moirae/...`
spelled in a configuration of your own is moved with it only for the suite's three trees. So it rehearses the layout and the
steps, not a Mac without the prerequisites (`make check` tells you which of those are missing).

## 5. If something is wrong

| What you see | What to do |
| --- | --- |
| Connection refused | The proxy is not running (start the gateway from the dashboard, or `moirai-proxy --port 8888`), or uses another port (`--proxy-port`). `moirai-chat` says "no gateway is listening" when there is no socket. |
| `moirai: invalid chat_template ...` | The gateway cannot find the chat-template catalog: run `make install`, start it from the dashboard, or set `ANANKE_CHAT_TEMPLATES` to `ananke/chat_templates.json`. |
| `port 8888 on 127.0.0.1 is in use` | Something else listens there (another proxy, perhaps); the gateway starts without the proxy and says so. Give another port with `--proxy-port` or `proxy NAME PORT`. |
| First reply takes very long | The engine is loading the weights; wait, and check the gateway's terminal for engine messages. |
| HTTP 400 `client-owned tools are not supported` | Use a model whose `/v1/models` entry has `data[].moirai.capabilities.client_tools: true` (a Qwen model for `--workspace`). |
| HTTP 400 `context_length_exceeded` | The prompt is larger than the engine build allows; start a new chat or use a larger build. |
| HTTP 429 / 503 | The proxy could not use the one-at-a-time gateway yet (another conversation is generating or the busy wait ended); retry in a moment. |
| `moirai: model ... contains a missing or non-executable command` | The configuration names an engine file that is not there. Run `~/.moirai/bin/moirai --list-models` to see which files of each model are missing, or generate the configuration again with `--discover`. |

More: [moirai/README.md](moirai/README.md) (every option, MCP tools, sessions), its
[chat client](moirai/README.md#chat-client-for-a-running-gateway) and [Qwen tool calls](moirai/README.md#qwen-tool-calls)
sections, [Continue CLI setup](CONTINUE.md) if you prefer that agent, and
[Chatbox setup](CHATBOX.md) for a desktop chat window. See
[ananke/docs/DASHBOARD.md](ananke/docs/DASHBOARD.md) for the dashboard that installs models and manages sandboxes.
