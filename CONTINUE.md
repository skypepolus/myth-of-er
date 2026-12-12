# Continue CLI with Moirai

Continue CLI (`cn`) connects to Moirai through the OpenAI-compatible proxy,
not directly to the gateway's Unix socket:

```text
cn -> HTTP proxy -> Unix socket -> Moirai gateway -> Moirae
```

## 1. Start the gateway and proxy

Build and install the suite and a model first; see [QUICKSTART.md](QUICKSTART.md).
In the dashboard, select **default**, open **Settings**, and start the gateway
with the OpenAI proxy enabled. The default proxy address is
`http://127.0.0.1:8888/v1`. Alternatively, from this checkout:

```bash
~/.moirai/bin/ananke-admin start default --proxy-port 8888 --json
```

Check the proxy and discover the exact installed model IDs:

```bash
curl -s http://127.0.0.1:8888/health
curl -s http://127.0.0.1:8888/v1/models
```

Choose a model with
`data[].moirai.capabilities.client_tools: true` for Continue's tools. If the
proxy uses another port, substitute it in both the commands and configuration
below. The dashboard also shows the proxy URL and gateway log.

## 2. Configure Continue

Install Continue CLI if needed, and confirm `cn --version` works. Version
1.5.47 was used in the repository's live tests. Create a separate file such as
`~/.continue/moirai.yaml` rather than overwriting your existing configuration:

```yaml
name: Moirai
version: 1.0.0
schema: v1
models:
  - name: Moirai local
    provider: openai
    model: qwen3.8-27b-q4_k_m
    apiBase: http://127.0.0.1:8888/v1
    apiKey: not-needed
    defaultCompletionOptions:
      # Qwen3.8 Q4_K_M installed on a 128-GiB Mac.
      contextLength: 262144
      maxTokens: 8192
    requestOptions:
      # A long first prefill or Continue auto-compaction may take more than the
      # OpenAI client's default timeout on a local model. In Continue 1.5.47
      # this value is also multiplied by 1,000 by the fetch agent, so keep it
      # below 2,147,484 to avoid Node's signed 32-bit timer overflow.
      timeout: 1800000
    capabilities:
      - tool_use
    roles:
      - chat
```

Replace `model` with an exact ID from `/v1/models`. The placeholder API key
is sufficient for the default unauthenticated local proxy; if you configured
proxy authentication, use its actual token instead and keep it private.
Keep `contextLength` and `maxTokens` aligned with the installed runtime.
Without them, Continue uses generic OpenAI defaults (currently 200,000 context
tokens and a 70,000-token output reservation), so it may start auto-compaction
against a different budget than Moirai and time out during the large summary
request.

## 3. Run in a workspace

From the project directory you want Continue to inspect:

```bash
cn --config ~/.continue/moirai.yaml --readonly
```

For a reproducible read-only check, in a directory containing `README.md`:

```bash
cn --config ~/.continue/moirai.yaml --readonly --allow Read -p \
  "Use the Read tool to read README.md and report its first heading. Do not modify files."
```

Continue executes its own tools locally and sends their results back through
the proxy; the gateway does not execute those client-owned tools. Start with
read-only mode and review Continue's permissions before permitting edits or
commands. The repository has live read-only `Read` round-trip evidence for Continue CLI
1.5.47 with Granite-H, RWKV-7 FP16, and Qwen3.8-27B Q4_K_M. The Qwen run on
2026-12-04 recovered an exact random file token through the client-owned tool
loop. In `--format json` mode that model wrapped its JSON in prose/Markdown, so
Continue preserved the response in its outer success object rather than accepting
the model text as directly parseable JSON. Continue write and terminal actions
are not established by those tests.

Dashboard-started proxies send Qwen reasoning in the `reasoning_content` field.
If you start `moirai-proxy` by hand, add `--reasoning field`; otherwise the
legacy-compatible default puts `</think>` directly in `content`, where some
OpenAI clients display it literally. The dashboard does not depend on that
proxy mode: its **Activity** tab receives bounded `reasoning` events directly
from the gateway's native socket while **Show live model activity** is on.

While post-turn compaction is being validated, proxy turns (like this one)
opt out of compaction for that turn (TODO.md item 1): long conversations do
not auto-summarize through the OpenAI interface, although native clients
(`moirai-chat`, the dashboard) keep compaction. This is lifted when
validation completes.

## Troubleshooting

- **Connection refused:** verify the proxy is enabled and the port matches;
  the gateway's Unix socket is not an HTTP endpoint.
- **Unknown model:** copy an ID from `/v1/models` into the YAML file.
- **Tools rejected:** select a model advertising
  `data[].moirai.capabilities.client_tools: true`.
- **Slow first reply:** the model is loaded on the first request.
- **Context limit, compaction timeout or busy errors:** verify
  `defaultCompletionOptions.contextLength` and `maxTokens` match the installed
  runtime, and allow a longer local `requestOptions.timeout` as above. A
  disconnected compaction request is still drained by Moirai; stop/restart the
  gateway if the old request is no longer useful. Continue 1.5.47 consumes
  this field in two units: the OpenAI adapter treats it as milliseconds, while
  the shared fetch agent treats it as seconds. `1800000` gives a 30-minute
  OpenAI request timeout without overflowing the agent's timer.

More details: [Moirai's Continue compatibility notes](moirai/README.md#continue-cli-tool-compatibility)
and [dashboard guide](ananke/docs/DASHBOARD.md).
