# myth-of-er

Umbrella repository for a local LLM stack on Apple silicon. It contains no code of its own: it pins a known-good commit of each component and runs the tests that cross repository boundaries.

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
  Makefile     builds all three, runs cross-repository tests
  .github/     CI
```

## Getting started

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make            # build ananke, moirae and moirai
make test       # unit tests of each repository, then the cross-repository tests
```

Already cloned without submodules:

```bash
git submodule update --init --recursive
```

Requirements: Apple silicon Mac, macOS with Xcode command line tools, Python 3. Model weights and AOT files are generated into `~/.moirae`; see the moirae README.

## Versions

Each commit of this repository is a tested combination of the three components. To move a component forward:

```bash
git -C moirae pull origin main
make test
git add moirae
git commit -m "Update moirae"
```

The wire protocol carries an explicit version in ananke. A change that breaks clients (for example a new reply end byte) bumps it, and moirae and moirai are updated together in one umbrella commit.

## Documentation

- Protocol specification: `ananke/PROTOCOL.md`
- Engine architecture, benchmarks and supported models: `moirae/`
- Coordinator and UI: `moirai/`

## License

See the license of each component repository.

