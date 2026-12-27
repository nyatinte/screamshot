
BLOOD ?= $(shell if command -v blood >/dev/null 2>&1; then command -v blood; elif [ -x "$$HOME/.local/blood/blood" ]; then echo "$$HOME/.local/blood/blood"; else echo blood; fi)
BIN ?= /tmp/sanguine-bin
F ?=
K ?=
NAME ?= $(shell date +%F)
RETINA_1X ?= 0
INSTALL_DIR ?= /Applications
MUTATOR_DIR ?= .blood/mutator
MUTATOR_EXEC ?= $(MUTATOR_DIR)/target/release/mutator-exec
MUTATOR_TARGETS ?= core/viewport.blood,core/scroll.blood

.PHONY: help check rules icon test test-one test-failed build app install smoke ui-smoke bench bench-one bench-save verify verify-fast doctor mutation-setup mutation mutation-list

help:
	@echo "Sanguine dev targets (fast loop first):"
	@echo "  make check [F=file]        blood check (whole package ~0.1s; F= for one file)"
	@echo "  make rules                 comment policy (public API docs only) + icon/packaging rules (~0.05s)"
	@echo "  make test                  blood test (cached; ~1.6–3s)"
	@echo "  make test-one K=pattern    blood test -k pattern (e.g. K=annotate)"
	@echo "  make test-failed           blood test --failed (rerun last failures)"
	@echo "  make build                 release binary -> $(BIN) (~1s warm)"
	@echo "  make smoke                 fast headless CLI smoke (annotate/config/help; ~1–2s)"
	@echo "  make ui-smoke              GUI capture+save+copy+clipboard+zoom+tools+settings-capture+OCR+pin smoke via logs (TCC+Accessibility; ~12–15s)"
	@echo "  make ui-smoke RETINA_1X=1  same, expecting half-size saved PNG (save.retina_1x)"
	@echo "  make icon                  regenerate assets/icon-1024.png + AppIcon.icns (Blood droplet + S)"
	@echo "  make app                   rebuild dist/Sanguine.app (Info.plist + icon)"
	@echo "  make install               build + copy Sanguine.app to INSTALL_DIR (default /Applications)"
	@echo "  make bench                 full blood bench --samples 5"
	@echo "  make bench-one K=pattern   targeted bench (e.g. K=annotate, K=scroll; ~2.5s)"
	@echo "  make bench-save NAME=2026-12-27  full bench + save bench/results/<name>.json"
	@echo "  make verify-fast           check + rules + test + smoke (no bench; pre-commit light)"
	@echo "  make verify                verify-fast + full bench"
	@echo "  make mutation              mutate core/viewport + core/scroll with mizchi/mutator (targets: MUTATOR_TARGETS=...; ~4–5 min)"
	@echo "  make mutation-list         list Blood mutants without running them"
	@echo "  make mutation-setup        clone/build mizchi/mutator mutator-exec into .blood/mutator (Rust)"
	@echo "  make doctor                blood version, cache size, binary state"
	@echo ""
	@echo "During edits use: make check F=<changed.blood> and make test-one K=<pattern>."
	@echo "Run make app only when testing the app bundle/icon/Info.plist; for GUI iteration use make build + make ui-smoke."

check:
	$(BLOOD) check $(F)

rules:
	python3 scripts/check_rules.py

test:
	$(BLOOD) test

test-one:
	@test -n "$(K)" || { echo "usage: make test-one K=pattern"; exit 2; }
	$(BLOOD) test -k "$(K)"

test-failed:
	$(BLOOD) test --failed

build:
	$(BLOOD) build --release -o "$(BIN)"

icon:
	scripts/make-icon.sh

app:
	scripts/build-app.sh

install: app
	@test -n "$(INSTALL_DIR)" || { echo "INSTALL_DIR is empty"; exit 2; }
	@mkdir -p "$(INSTALL_DIR)"
	@rm -rf "$(INSTALL_DIR)/Sanguine.app"
	@ditto "dist/Sanguine.app" "$(INSTALL_DIR)/Sanguine.app"
	@echo "installed: $(INSTALL_DIR)/Sanguine.app"
	@echo "First launch: grant Screen Recording in System Settings > Privacy & Security > Screen Recording, then restart Sanguine."

smoke: build
	scripts/smoke.sh "$(BIN)"

ui-smoke: build
	UI_SMOKE_RETINA_1X=$(RETINA_1X) scripts/ui-smoke.sh "$(BIN)"

mutation-setup:
	scripts/mutator-setup.sh "$(MUTATOR_DIR)"

mutation:
	@if [ ! -x "$(MUTATOR_EXEC)" ]; then scripts/mutator-setup.sh "$(MUTATOR_DIR)"; fi
	BLOOD="$(BLOOD)" BLOOD_MUTATOR_TARGETS="$(MUTATOR_TARGETS)" "$(MUTATOR_EXEC)" --all --json -- python3 scripts/mutator_blood.py

mutation-list:
	@if [ ! -x "$(MUTATOR_EXEC)" ]; then scripts/mutator-setup.sh "$(MUTATOR_DIR)"; fi
	BLOOD="$(BLOOD)" BLOOD_MUTATOR_TARGETS="$(MUTATOR_TARGETS)" "$(MUTATOR_EXEC)" --all --list --json -- python3 scripts/mutator_blood.py

bench:
	$(BLOOD) bench --samples 5

bench-one:
	@test -n "$(K)" || { echo "usage: make bench-one K=pattern"; exit 2; }
	$(BLOOD) bench -k "$(K)" --samples 5

bench-save:
	./bench/run.sh "$(NAME)"

verify-fast: check rules test smoke

verify: check rules test smoke bench

doctor:
	@echo "blood: $$($(BLOOD) --version 2>/dev/null || echo missing)"
	@echo "cache: $$(du -sh .blood 2>/dev/null | awk '{print $$1}' || echo none)"
	@echo "binary: $$(ls -lh "$(BIN)" 2>/dev/null | awk '{print $$5, $$9}' || echo 'not built')"
	@echo "app: $$(test -d dist/Sanguine.app && echo dist/Sanguine.app || echo 'not built')"
	@echo "swiftc: $$(command -v swiftc || echo missing)"
