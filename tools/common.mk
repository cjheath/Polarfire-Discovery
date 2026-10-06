# Shared by the Makefile of every directory. Include it first:
#
#     include ../tools/common.mk
#
# It sets ROOT (the repository's top folder) and PYTHON (the .venv interpreter when the
# folder exists, otherwise python3). The top-level Makefile exports PYTHON, so a run from
# there and a run inside a directory use the same interpreter.

ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/..)
PYTHON ?= $(if $(wildcard $(ROOT)/.venv/bin/python),$(ROOT)/.venv/bin/python,python3)
export PYTHON

.DEFAULT_GOAL := help
