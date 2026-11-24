# Shared by the Makefile of every directory. Include it first:
#
#     include ../tools/common.mk
#
# It sets ROOT (the repository's top folder) and PYTHON (the .venv interpreter when the
# folder exists, otherwise python3). The top-level Makefile exports PYTHON, so a run from
# there and a run inside a directory use the same interpreter. It also sets SHA256, the
# command that prints a file's SHA-256 checksum (Linux has sha256sum, macOS has shasum).

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
PYTHON ?= $(if $(wildcard $(ROOT)/.venv/bin/python),$(ROOT)/.venv/bin/python,python3)
export PYTHON
SHA256 := $(if $(shell command -v sha256sum 2>/dev/null),sha256sum,shasum -a 256)

.DEFAULT_GOAL := help
