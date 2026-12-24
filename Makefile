# Eval system (docs/SPEC.md, tools/eval/README.md). No target here builds or
# installs the app.

ifeq ($(OS),Windows_NT)
PY := tools/corpus/.venv/Scripts/python.exe
else
PY := tools/corpus/.venv/bin/python
endif

VERSION ?= $(shell sed -n 's/^version: *\([0-9.+]*\).*/\1/p' pubspec.yaml)
BASE ?= main
TRACKS ?=

.PHONY: eval eval-compare eval-config reference venv device-test

## Score every corpus track against SPEC.md -> eval/score.json, eval/report.html
## ARGS="--traces <dir> --bml <dir>" replays recorded traces instead of audio
eval:
	$(PY) tools/eval/eval.py $(if $(TRACKS),--tracks $(TRACKS)) $(ARGS)

## Same eval on BASE and BRANCH, diffed; fails on a regression
eval-compare:
	@test -n "$(BRANCH)" || (echo "usage: make eval-compare BRANCH=<branch> [BASE=main]"; exit 2)
	$(PY) tools/eval/compare.py --branch $(BRANCH) --base $(BASE) $(if $(TRACKS),--tracks $(TRACKS))

## Snapshot the live config (dsp_version_config + dsp_config v2) for VERSION
eval-config:
	$(PY) tools/eval/pull_config.py $(VERSION)

## (Re)build reference.json/.png for every track, or TRACKS=a,b
reference:
	$(PY) tools/corpus/make_reference.py $(if $(TRACKS),$(addprefix corpus/,$(subst $(comma), ,$(TRACKS))),$(wildcard corpus/*/))

## The corpus through a real phone (adb + laptop speaker), same metrics.
## BUILD=1 builds and installs the APK first — only with the owner's OK.
device-test:
	bash tools/device/device_test.sh

## Python environment for the corpus tools (CPU-only torch)
venv:
	uv venv tools/corpus/.venv --python 3.12
	uv pip install --python $(PY) -r tools/corpus/requirements.txt

comma := ,
