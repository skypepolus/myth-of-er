# myth-of-er

**Status: internal MVP / end-user alpha.**

Umbrella repository for a local LLM stack on Apple silicon. It pins a commit of each component; a root `Makefile` builds, tests and installs them together.

In Plato's *Myth of Er*, the three Moirai spin, measure and cut the thread of each life on the spindle of Ananke. The stack is named after them.

| Repository | Role | Depends on |
| --- | --- | --- |
| [ananke](https://github.com/skypepolus/ananke) | Shared library: wire protocol, `moirae_wire.h`, session layout, AOT vocabulary and weight tools | none |
| [moirae](https://github.com/skypepolus/moirae) | Inference engines: C and Metal backends, input and output frontends for each model | ananke |
| [moirai](https://github.com/skypepolus/moirai) | Coordinator, interface and UI | ananke |
| [proteus](https://github.com/skypepolus/proteus) | Optional allocator interposer for the dashboard-started gateway process tree | none |
| [proteus-bench](https://github.com/skypepolus/proteus-bench) | Allocator benchmark suite | none |

Note the spellings: **moirae** is the engine, **moirai** is the coordinator.

The Granite 4.2 30B, Muse Glimmer 1.5 and Qwen3.8 YaRN 512K implementations,
memory layouts and measurements of the optional tuning-free 8-bit K/V profiles are documented in
[KIVI-8BIT.md](KIVI-8BIT.md).

Conversation fork eligibility, engine checkpoint cloning, and SQLite recall
index preservation are documented in [COW-FORK.md](COW-FORK.md).

## How the parts fit

```
            moirai (coordinator, UI) <- optional Proteus preload
                  |  wire protocol: pipes and sockets
                  v
   moirae input/output frontends  <->  Metal backend
                  |
                  v
        ananke (protocol, session layout, AOT tools)
```

- Dependencies point one way: moirae and moirai depend on ananke; they never depend on each other.
- Proteus is optional and is selected per installation in the Ananke dashboard. The preload reaches the gateway and
  its engine workers, but not the separately started OpenAI proxy.
- moirai drives moirae only through the wire protocol (frontend standard input and output, per-session sockets), never through source.
- Generated, model-specific token files stay in moirae. The tools that produce them live in ananke.

## Layout

```
myth-of-er/
  ananke/      submodule
  moirae/      submodule
  moirai/      submodule
  proteus/     optional allocator submodule
  proteus-bench/ allocator benchmarks
```

## Supported machines

- **Tested:** one Apple M5 Max with 128 GB of unified memory, macOS 27.0.1, and full Xcode with the Metal toolchain. Everything in this
  repository, including the live runs recorded in `TODO.md` and the benchmarks, comes from that machine.
- **Not tested:** other Apple silicon (M1 to M4 and the Pro, Max and Ultra variants). The GPU code is built with Metal 4
  (`-std=metal4.0`, with its tensor operations), so these Macs may work, but whether they support everything the kernels
  use, and how fast they run, has not been checked. Memory is the other limit: a 27B model in Q4_K_M needs about 21 GiB to
  run (`QUICKSTART.md`). The build chooses the Qwen3.8 context limit from the Mac's memory (16K to 256K tokens, per
  precision; the moirae README). The opt-in Qwen3.8 YaRN profile instead fixes
  its Q4_K_M build at 512K and needs about 48 GiB worst-case mapped memory. This
  rule has only been run on the machine above, so a Mac with much less than 128 GB
  may need a smaller limit (`QWEN35_27B_CONTEXT=N`) or a smaller model.
- **Not supported:** Intel Macs. The engines bind shared file mappings straight into GPU buffers
  (`newBufferWithBytesNoCopy`), which relies on the unified memory of Apple silicon, and the Metal 4 kernels need an
  Apple silicon GPU. The root `make` refuses to run on one (`hw.optional.arm64`). The gateways, the chat client and the
  dashboard are plain C and Python and build there, but without an engine they have no model to serve. (A shell started
  under Rosetta reports `uname -m` as `x86_64` on an Apple silicon Mac; the check does not use it.)

## Getting started

Want to chat or code with a local model right away? See [QUICKSTART.md](QUICKSTART.md) for the native Moirai client
and optional OpenAI-compatible clients. For a desktop UI, see [CHATBOX.md](CHATBOX.md); for a coding agent, see
[CONTINUE.md](CONTINUE.md).

```bash
git clone --recurse-submodules https://github.com/skypepolus/myth-of-er.git
cd myth-of-er
make                 # build Qwen3.8/Qwen3.5, both Granite 30B Extended Q4 profiles, the C gateway, and Proteus
make install         # copy them to ~/.moirae and ~/.moirai (MYTH_OF_ER_HOME moves the whole suite; MOIRAE_PATH / MOIRAI_PATH one tree)
make test            # ananke and moirai tests (no model weights needed; varies with the available machine)
make help            # every target: all, install, upgrade, uninstall, test, accept-qwen3-8, check, venv, app, install-app, upgrade-app, clean
```

`make install` also places `libproteus-cr3.dylib` under `.moirai/lib`. The
Ananke Settings tab can select it for the next gateway start; system malloc
remains the default. `make install` seeds the dashboard's default system prompt from the root
`AGENTS.md` once. Later installs and upgrades preserve the user's prompt state,
including an intentionally cleared prompt.

The components still build on their own (`make -C moirae <engine>`, `make -C moirai`, `make -C ananke test`); the root
`ENGINES` variable picks other moirae targets (`make ENGINES=granite_all`).

Already cloned without submodules:

```bash
git submodule update --init --recursive
```

Requirements: Apple silicon Mac (see "Supported machines" above), macOS with full
Xcode (the command-line tools alone are not sufficient), and Xcode's separate
Metal toolchain component. Recent Xcode installs can have a `metal` shim without
the component itself. Install or refresh the component, then verify it:

```bash
xcodebuild -downloadComponent MetalToolchain
xcrun --sdk macosx metal --version
xcrun --sdk macosx --find metallib
make check
```

If `make check` says "the Metal compiler is missing", the first command is the
fix; rerun it after an Xcode update if the shims remain but cannot launch.
No Python runtime is needed for a clean `make install`, `make upgrade`, the
native dashboard, or Qwen3.8/Granite-30B-Extended/MiniLM native installation. Python is required for
tests, reference tooling, and legacy model families. Model weights and AOT files
are generated into `~/.moirae`; see the moirae README for engine-specific tests,
dependencies and model setup. The root `make test` does not run the engine tests,
which need weights.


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

Each commit pins a combination of the component repositories. To move a component forward:

```bash
git -C moirae pull origin main
make -C ananke test
make -C moirai test
# Run the relevant moirae tests described in moirae/README.md.
git add moirae
git commit -m "Update moirae"
```

The client-facing native protocol carries an explicit version (currently 1; see `moirai/NATIVE_PROTOCOL.md`): a gateway that does not speak it answers `unsupported_version`, and unknown keys and event types are ignored so a version can grow. A change that breaks clients bumps the version, and the affected components are updated together in one umbrella commit.

## Documentation

- [Stack architecture](./ARCHITECTURE.md)
- Protocol specification: `ananke/docs/PROTOCOL.md`
- Engine architecture, benchmarks and supported models: `moirae/`
- Coordinator architecture, configuration and UI: `moirai/`
- Proteus allocator results and methodology: `proteus/BENCHMARK.md`

## License

See the license of each component repository.

