# Umbrella build, test and install for ananke, moirae, moirai and the optional Proteus allocator
# (Apple silicon, macOS with Xcode).
#
#   make              build the engines (Qwen3.8 and Qwen3.5), gateway and optional allocator
#   make install      copy them to ~/.moirae and ~/.moirai (see MYTH_OF_ER_HOME, MOIRAE_PATH, MOIRAI_PATH below)
#   make test         ananke and moirai tests (no model weights needed)
#   make help         every target
#
# Other engines are built in moirae: `make ENGINES=granite_all` here, or `make -C moirae <target>` (README of moirae).
# The two sub-projects remain usable on their own; this file only calls them.

.DEFAULT_GOAL := all

PYTHON ?= python3

# Where `make install` puts things: $MOIRAE_PATH / $MOIRAI_PATH when set (absolute; empty means the default), else
# .moirae and .moirai under $MYTH_OF_ER_HOME, which stands in for $HOME for the whole suite (the dashboard, the gateway and
# the engines read it too), else under $HOME. A whole installation in one directory, for a rehearsal or a test, with no
# second account: make install MYTH_OF_ER_HOME=/tmp/er (keep it short: a Unix socket path holds 103 bytes). A sandbox
# of one tree: make install MOIRAE_PATH=/some/where/moirae MOIRAI_PATH=/some/where/moirai
SUITE_HOME := $(if $(MYTH_OF_ER_HOME),$(MYTH_OF_ER_HOME),$(HOME))
MOIRAE_PREFIX ?= $(if $(MOIRAE_PATH),$(MOIRAE_PATH),$(SUITE_HOME)/.moirae)
MOIRAI_PREFIX ?= $(if $(MOIRAI_PATH),$(MOIRAI_PATH),$(SUITE_HOME)/.moirai)
ANANKE_PREFIX ?= $(if $(ANANKE_HOME),$(ANANKE_HOME),$(SUITE_HOME)/.ananke)
SEED_DEFAULT_PROMPT ?= 1

# moirae's targets to build. The Qwen engines build every precision; both Granite 30B Extended profiles use Q4_K_M;
# moirae_quantize makes Q4_K_M weights from FP16, and minilm is the embedder of history search. muse_all builds
# the ordinary Muse Glimmer runtime. Its optional KIVI and W4A8 runtimes share the same installed Q4_K assets.
ENGINES ?= qwen3_5_all qwen3_5_512k_q4_k_m qwen3_5_512k_kivi8_g128_q4_k_m qwen3_5_v35_all granite_30b_512k_q4_k_m \
	granite_30b_512k_kivi8_g128_q4_k_m moirae_quantize minilm muse_all muse_kivi8_g128_q4_k muse_w4a8_q4_k

# Bare `cc` may lack the macOS SDK headers; the Xcode compiler through xcrun always has them.
ifeq ($(origin CC),default)
CC := xcrun --sdk macosx clang
endif

# The checkout's virtual environment (make venv), when there is one, comes first for the tests' `python3`.
ifneq ($(wildcard $(CURDIR)/.venv/bin/python3),)
export PATH := $(CURDIR)/.venv/bin:$(PATH)
endif

CATALOG = ananke/chat_templates.json
APPDIR ?= $(CURDIR)/build

.PHONY: all engines gateway proteus ananke-admin check install install-default-prompt upgrade check-app-closed upgrade-app uninstall test test-ananke test-moirai accept-qwen3-8 venv app install-app clean help

all: engines gateway proteus ananke-admin

help:
	@echo "make               build the engines ($(ENGINES)) and the gateway"
	@echo "make proteus       build the allocator available from the dashboard"
	@echo "make install       install under $(MOIRAE_PREFIX) and $(MOIRAI_PREFIX); seed AGENTS.md once as the prompt"
	@echo "make upgrade       safely replace runtime programs in an existing installation (data stays)"
	@echo "make uninstall     remove what install wrote (weights and conversations stay)"
	@echo "make test          ananke and moirai tests"
	@echo "make accept-qwen3-8  installed-tree Qwen3.8 Q4_K_M real-model smoke (MYTH_OF_ER_HOME)"
	@echo "make check         look for the tools the build needs"
	@echo "make venv          create .venv with the Python packages the tests and MCP servers use"
	@echo "make app           build the dashboard window, AnankeDashboard.app, into $(APPDIR)"
	@echo "make install-app   the same, into ~/Applications (or $$MYTH_OF_ER_HOME/Applications)"
	@echo "make upgrade-app   upgrade runtime programs and rebuild the installed dashboard app (quit it first)"
	@echo "make clean         remove build products (installed files stay)"
	@echo "variables: MYTH_OF_ER_HOME MOIRAE_PATH MOIRAI_PATH ENGINES CC PYTHON APPDIR"

check:
	@sysctl -n hw.optional.arm64 2>/dev/null | grep -qv '^0$$' || { echo "this needs an Apple silicon Mac"; exit 1; }
	@xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 || { echo "Xcode command line tools are missing: xcode-select --install"; exit 1; }
	@xcrun --sdk macosx metal --version >/dev/null 2>&1 || { echo "the Metal compiler is missing: install Xcode (the command line tools alone lack it) and run xcodebuild -downloadComponent MetalToolchain"; exit 1; }
	@test -s moirai/third_party/sqlite/sqlite3.h -a -s moirai/third_party/sqlite/sqlite3.c || { echo "Moirai's vendored SQLite amalgamation is incomplete"; exit 1; }
	@echo "tools found: $$(xcrun --sdk macosx clang --version | head -1)"

engines: check
	$(MAKE) -C moirae $(ENGINES)

gateway: check
	$(MAKE) -C moirai all CC="$(CC)"
	$(MAKE) -C ananke all CC="$(CC)"

proteus:
	$(MAKE) -C proteus/posix-mt benchcr CC="$(CC)"

ananke-admin:
	$(MAKE) -C ananke build/ananke-admin CC="$(CC)"

# Builds, then copies. The engines are installed with everything else built in moirae/build (moirae's own install), so
# an engine built earlier by hand is installed too.
# A warning, not a stop: installing replaces the programs that a running gateway starts its engines from, so one
# conversation could mix old and new files. Stop the gateway first (the dashboard's `stop`), then start it again.
.PHONY: warn-running-gateway
warn-running-gateway:
	@pids=`pgrep -f '[m]oirai .*--config|-m [m]oirai ' 2>/dev/null | tr '\n' ' '`; \
	if test -n "$$pids"; then \
		echo "warning: a gateway is running (pid $$pids). Installing replaces the programs it starts engines from;"; \
		echo "         stop it first (ANANKE_HOME=\"$(SUITE_HOME)/.ananke\" ananke/build/ananke-admin stop NAME) and start it again afterwards."; \
	fi

install: all
	@$(MAKE) --no-print-directory warn-running-gateway
	@case "$(SUITE_HOME)" in /*) ;; *) echo "MYTH_OF_ER_HOME $(SUITE_HOME) is not an absolute path"; exit 1;; esac
	@case "$(MOIRAE_PREFIX)" in /*) ;; *) echo "MOIRAE_PATH $(MOIRAE_PREFIX) is not an absolute path"; exit 1;; esac
	@test `printf %s "$(MOIRAE_PREFIX)/session/0123456789ABCDEF/backend.sock" | wc -c` -le 103 || { echo "$(MOIRAE_PREFIX) is too long: an engine's socket path may hold 103 bytes; use a shorter MYTH_OF_ER_HOME or MOIRAE_PATH"; exit 1; }
	@case "$(MOIRAI_PREFIX)" in /*) ;; *) echo "MOIRAI_PATH $(MOIRAI_PREFIX) is not an absolute path"; exit 1;; esac
	$(MAKE) -C moirae install PREFIX="$(MOIRAE_PREFIX)"
	$(MAKE) -C moirai install PREFIX="$(MOIRAI_PREFIX)"
	$(MAKE) -C ananke install PREFIX="$(MOIRAI_PREFIX)" CC="$(CC)"
	@mkdir -p "$(MOIRAI_PREFIX)/lib"
	install -m 644 proteus/posix-mt/libproteus-cr3.dylib "$(MOIRAI_PREFIX)/lib/libproteus-cr3.dylib"
	@# The dashboard's installer looks for the quantizer here, and the gateway for its chat templates.
	@if test -x moirae/build/moirae_quantize; then install -m 755 moirae/build/moirae_quantize "$(MOIRAE_PREFIX)/bin/moirae_quantize" && echo "installed $(MOIRAE_PREFIX)/bin/moirae_quantize"; fi
	@mkdir -p "$(MOIRAI_PREFIX)/share"
	install -m 644 $(CATALOG) "$(MOIRAI_PREFIX)/share/chat_templates.json"
	$(MAKE) --no-print-directory install-default-prompt
	@echo
	@echo "Installed. Native weights are installed from $(MOIRAI_PREFIX)/bin/ananke-tui (Models n, install I)."
	@echo "Granite 30B Q4 assets are shared by both installed Extended runtimes; install them with either:"
	@echo "  $(MOIRAI_PREFIX)/bin/ananke-aot-install granite-4.2-30b-512k-kivi8-g128-q4_k_m --prefix $(MOIRAE_PREFIX) --precision q4_k_m --accept-license apache-2.0"
	@echo "Start a gateway with: $(MOIRAI_PREFIX)/bin/moirai --discover > moirai.json && $(MOIRAI_PREFIX)/bin/moirai --config moirai.json"
	@echo "Chat with it: $(MOIRAI_PREFIX)/bin/moirai-chat (native socket; add $(MOIRAI_PREFIX)/bin to your PATH to type just moirai-chat)"
	@echo "For an OpenAI-compatible client, start the proxy: $(MOIRAI_PREFIX)/bin/moirai-proxy --port 8888"

install-default-prompt:
	@case "$(ANANKE_PREFIX)" in /*) ;; *) echo "ANANKE_HOME $(ANANKE_PREFIX) is not an absolute path"; exit 1;; esac; \
	  umask 077; mkdir -p "$(ANANKE_PREFIX)/settings"; \
	  target="$(ANANKE_PREFIX)/settings/default.system.txt"; \
	  initialized="$(ANANKE_PREFIX)/settings/.default-system-prompt-initialized"; \
	  if test -e "$$initialized" || test -L "$$initialized"; then \
	    echo "kept default system prompt state at $$target"; \
	  elif test "$(SEED_DEFAULT_PROMPT)" != 1; then \
	    touch "$$initialized" && chmod 600 "$$initialized" || exit 1; \
	    echo "recorded existing default system prompt state during upgrade"; \
	  else \
	    if test -e "$$target" || test -L "$$target"; then \
	      echo "kept existing default system prompt $$target"; \
	    else \
	      bytes=$$(wc -c < AGENTS.md | tr -d ' ') || exit 1; \
	      test "$$bytes" -le 65536 || { echo "AGENTS.md is too large for a system prompt ($$bytes bytes)"; exit 1; }; \
	      temporary=$$(mktemp "$(ANANKE_PREFIX)/settings/.default.system.XXXXXX") || exit 1; \
	      trap 'rm -f "$$temporary"' 0 1 2 3 15; \
	      install -m 600 AGENTS.md "$$temporary" || exit 1; \
	      if mv "$$temporary" "$$target" 2>/dev/null; then \
	        echo "installed default system prompt $$target from AGENTS.md"; \
	      else \
	        echo "kept existing default system prompt $$target"; \
	      fi; \
	      rm -f "$$temporary"; \
	    fi; \
	    touch "$$initialized" && chmod 600 "$$initialized" || exit 1; \
	    trap - 0 1 2 3 15; \
	  fi

upgrade:
	@test -x "$(MOIRAI_PREFIX)/bin/moirai" -a -d "$(MOIRAE_PREFIX)/bin" || { \
		echo "nothing to upgrade under $(SUITE_HOME): run make install first"; \
		exit 1; \
	}
	@pids=`pgrep -f '[m]oirai .*--config|-m [m]oirai ' 2>/dev/null | tr '\n' ' '`; \
	if test -n "$$pids"; then \
		echo "upgrade refused: a gateway is running (pid $$pids)"; \
		echo "stop it first ($(MOIRAI_PREFIX)/bin/ananke-admin stop NAME), then run make upgrade again"; \
		exit 1; \
	fi
	@$(MAKE) --no-print-directory install SEED_DEFAULT_PROMPT=0

check-app-closed:
	@pids=`pgrep -x 'AnankeDashboard' 2>/dev/null | tr '\n' ' '`; \
	  if test -n "$$pids"; then \
	    echo "upgrade-app refused: AnankeDashboard is running (pid $$pids)"; \
	    echo "quit the dashboard app, then run make upgrade-app again"; \
	    exit 1; \
	  fi

upgrade-app:
	@$(MAKE) --no-print-directory check-app-closed
	@$(MAKE) --no-print-directory upgrade
	@$(MAKE) --no-print-directory install-app

uninstall:
	$(MAKE) -C moirae uninstall PREFIX="$(MOIRAE_PREFIX)"
	rm -f "$(MOIRAE_PREFIX)/bin/moirae_quantize"
	$(MAKE) -C moirai uninstall PREFIX="$(MOIRAI_PREFIX)"
	$(MAKE) -C ananke uninstall PREFIX="$(MOIRAI_PREFIX)"
	rm -f "$(MOIRAI_PREFIX)/lib/libproteus-cr3.dylib"
	rm -f "$(MOIRAI_PREFIX)/share/chat_templates.json"
	-rmdir "$(MOIRAI_PREFIX)/share" 2>/dev/null

test: test-ananke test-moirai

test-ananke:
	$(MAKE) -C ananke test CC="$(CC)" PYTHON="$(PYTHON)"

test-moirai:
	$(MAKE) -C moirai test CC="$(CC)" PYTHON="$(PYTHON)"

accept-qwen3-8:
	$(PYTHON) moirai/tests/e2e_qwen3_8_installed.py --home "$(SUITE_HOME)"

venv:
	$(PYTHON) -m venv .venv
	.venv/bin/pip install --upgrade pip
	.venv/bin/pip install -r requirements.txt

# The dashboard window (needs Swift from Xcode). It is a bundle you open like any application.
app:
	ananke/app/AnankeDashboard/bundle.sh "$(APPDIR)"

install-app:
	mkdir -p "$(SUITE_HOME)/Applications"
	$(MAKE) app APPDIR="$(SUITE_HOME)/Applications"

clean:
	$(MAKE) -C moirae clean
	$(MAKE) -C moirai clean
	$(MAKE) -C proteus/posix-mt clean
	rm -rf build
