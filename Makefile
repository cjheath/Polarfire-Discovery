# Makefile: the whole repository, one command for each directory's checks and cleanup.
#
#   make            list the targets (same as "make help")
#   make check      the fast checks of every directory (about a minute)
#   make test-all   every test there is, except the ones that need the board
#
# Each directory has a Makefile of its own with the detail: run "make" inside it to list
# its targets.
#
#   AN5165/     the AN5165 demo: the Python driver and the gateware rewrite
#   CoreIP/     synthesizable clones of Microchip's CoreUART, CoreFIR and CoreFFT
#   Lib/        portable interfaces and drivers
#   Board/      the Discovery Kit's pins, constraints and demo
#   PolarFire/  notes about the chip (no code to build)
#
# ---------------------------------------------------------------------------
# Python environment (for anyone new to Python)
# ---------------------------------------------------------------------------
# The project's Python packages live in a "virtual environment", a private
# folder called .venv, so they do not touch the rest of your machine. "make
# venv" below sets it up once. To do the same by hand:
#
#     python3 -m venv .venv
#     source .venv/bin/activate
#     python3 -m pip install -r requirements.txt
#
# In every new terminal, "activate" it again before running anything by hand
# (your prompt then starts with "(.venv)"):
#
#     source .venv/bin/activate
#
# The Makefiles use .venv/bin/python when the folder exists, so the targets
# work whether or not you have activated the environment.
#
# The simulation targets also need Verilator 5 (https://verilator.org) on your PATH.
#
# Build products
# ---------------------------------------------------------------------------
# Nothing is built in the source folders. The simulations build into the build/ folder
# beside each directory's tests, and Python writes __pycache__ and .pytest_cache. Git
# ignores all of those, and "make clean" removes them.
# ---------------------------------------------------------------------------

include tools/common.mk

SUBDIRS := AN5165 CoreIP Lib Board

.PHONY: help venv check test-all clean distclean $(SUBDIRS)

help:
	@echo "Set up"
	@echo "  make venv       create .venv and install the Python packages (once)"
	@echo ""
	@echo "Everything"
	@echo "  make check      run 'make check' in $(SUBDIRS) (fast: Python tests and lint)"
	@echo "  make test-all   run 'make test-all' in each (needs Verilator, takes a while)"
	@echo "  make clean      remove simulation builds, test output and Python caches"
	@echo "  make distclean  clean, and also remove .venv"
	@echo ""
	@echo "One directory:  make -C AN5165 help   (or cd AN5165 && make)"

venv:
	python3 -m venv .venv
	.venv/bin/python -m pip install -r requirements.txt

check test-all clean:
	@for dir in $(SUBDIRS); do $(MAKE) -C $$dir $@ || exit 1; done
	@if [ "$@" = clean ]; then rm -rf .pytest_cache .mypy_cache .ruff_cache .coverage htmlcov obj_dir; \
	    find . -name __pycache__ -not -path "./.venv/*" -prune -exec rm -rf {} + ; fi

distclean: clean
	rm -rf .venv
