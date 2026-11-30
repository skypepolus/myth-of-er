# myth-of-er

Umbrella repository for a local LLM stack on Apple silicon. It pins a commit of each component; a root `Makefile` builds, tests and installs them together.

In Plato's *Myth of Er*, the three Moirai spin, measure and cut the thread of each life on the spindle of Ananke. The stack is named after them.

| Repository | Role | Depends on |
| --- | --- | --- |
| [ananke](https://github.com/skypepolus/ananke) | Shared library: wire protocol, `moirae_wire.h`, session layout, AOT vocabulary and weight tools | none |
| [moirae](https://github.com/skypepolus/moirae) | Inference engines: C and Metal backends, input and output frontends for each model | ananke |
| [moirai](https://github.com/skypepolus/moirai) | Coordinator, interface and UI | ananke |

Note the spellings: **moirae** is the engine, **moirai** is the coordinator.

## How the parts fit

```
            moirai (coordinator, UI)
                  |  wire protocol: pipes and sockets
                  v
   moirae input/output frontends  <->  Metal backend
                  |
                  v
        ananke (protocol, session layout, AOT tools)
```

- Dependencies point one way: moirae and moirai depend on ananke; they never depend on each other.
- moirai drives moirae only through the wire protocol (frontend standard input and output, per-session sockets), never through source.
- Generated, model-specific token files stay in moirae. The tools that produce them live in ananke.

## Layout

```
myth-of-er/
  ananke/      submodule
  moirae/      submodule
  moirai/      submodule
```

## Getting started

Want to chat or code with a local model right away? See [QUICKSTART.md](QUICKSTART.md) for Chatbox and the Moirai client.

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make                 # build the Qwen3.8 / Qwen3.5 engines and the C gateway
make install         # copy them to ~/.moirae and ~/.moirai (MOIRAE_PATH / MOIRAI_PATH choose another place)
make test            # ananke and moirai tests (no model weights needed; about ten minutes)
make help            # every target: check, venv, app (the dashboard window), uninstall, clean
```

The components still build on their own (`make -C moirae <engine>`, `make -C moirai`, `make -C ananke test`); the root
`ENGINES` variable picks other moirae targets (`make ENGINES=granite_all`).

Already cloned without submodules:

```bash
git submodule update --init --recursive
```

Requirements: Apple silicon Mac, macOS with Xcode command line tools, Python 3. Model weights and AOT files are generated into `~/.moirae`; see the moirae README for engine-specific tests, dependencies and model setup. The root `make test` does not run the engine tests, which need weights.

Use one repository-root Python 3.12 environment for all three components:

```bash
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
```

The `.venv`, `.venv-*`, and `.venv_*` patterns are ignored in every component.

If the default `cc` cannot find macOS system headers but Xcode's macOS SDK is
available, select its compiler for Moirai's build and tests:

```bash
make -C moirai CC='xcrun --sdk macosx clang'
make -C moirai test CC='xcrun --sdk macosx clang'
```

## Versions

Each commit pins a combination of the three components. To move a component forward:

```bash
git -C moirae pull origin main
make -C ananke test
make -C moirai test
# Run the relevant moirae tests described in moirae/README.md.
git add moirae
git commit -m "Update moirae"
```

The wire protocol carries an explicit version in ananke. A change that breaks clients (for example a new reply end byte) bumps it, and moirae and moirai are updated together in one umbrella commit.

## Documentation

- [Stack architecture](./ARCHITECTURE.md)
- Protocol specification: `ananke/docs/PROTOCOL.md`
- Engine architecture, benchmarks and supported models: `moirae/`
- Coordinator architecture, configuration and UI: `moirai/`

## License

See the license of each component repository.

