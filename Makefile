# Makefile: the whole repository, one command for each directory's checks and cleanup.
#
#   make            list the targets (same as "make help")
#   make check      the fast checks of every directory (about a minute)
#   make test-all   every test there is, except the ones that need the board
#
# Each directory has a Makefile of its own with the detail: run "make" inside it to list
# its targets.
#
#   AN5165.py/  the AN5165 demo's Python host app: driver, GUI and tests
#   AN5165.hdl/ the AN5165 demo's gateware rewrite, the hardware spec, and Microchip's original design
#   Libero/     what the Libero builds share: licence server, USB, Flash-wear guard (see its README.md)
#   Linux/      Microchip's Linux image and job for the kit: fetch, write the microSD card, console
#   CoreIP/     synthesizable clones of Microchip's CoreUART, CoreFIR and CoreFFT
#   Lib/        portable interfaces and drivers
#   Board/      the Discovery Kit's pins, constraints and demo
#   PolarFire/  notes about the chip (no code to build)
#
# ---------------------------------------------------------------------------
# Python environment (for anyone new to Python)
# ---------------------------------------------------------------------------
# A Python "virtual environment" is a private folder, here called .venv, that holds
# the project's Python packages, so they do not touch the rest of your machine.
# You set it up once with "make venv" below, or by hand like this:
#
#     python3 -m venv .venv
#     source .venv/bin/activate
#     python3 -m pip install -r requirements.txt
#
# Activate the environment again in every new terminal before you run anything
# by hand, and your prompt then starts with "(.venv)":
#
#     source .venv/bin/activate
#
# The Makefiles use .venv/bin/python when the folder exists, so the targets work
# whether or not you have activated the environment.
#
# On Ubuntu 22.04 (the Libero build machine): use the system Python 3.10, but add
# its venv module, because "python3 -m venv" fails without it:
#
#     sudo apt install python3.10-venv
#
# ---------------------------------------------------------------------------
# The simulation targets also need Verilator 5 (https://verilator.org) on your PATH.
# ---------------------------------------------------------------------------
#
# Ubuntu 22.04's own Verilator is 4.038, which is too old. "make install-verilator" builds
# Verilator 5.048 (the version the macOS development machine uses) from source into /usr/local.
# It runs sudo for the packages and the install, so you run it yourself in your own terminal.
#
# ---------------------------------------------------------------------------
# The Libero builds have their own set-up: see Libero/README.md.
# ---------------------------------------------------------------------------
# Build products
# ---------------------------------------------------------------------------
# The simulations build into the build/ folder beside each directory's tests, and
# Python writes __pycache__ and .pytest_cache. Git ignores all of those, and
# "make clean" removes them.
# ---------------------------------------------------------------------------

include tools/common.mk

SUBDIRS := AN5165.py AN5165.hdl CoreIP Lib Board

VERILATOR_TAG := v5.048
VERILATOR_SRC ?= $(HOME)/src/verilator

.PHONY: help venv install-verilator check test-all clean distclean $(SUBDIRS)

help:
	@echo "Set up"
	@echo "  make venv       create .venv and install the Python packages (once)"
	@echo "  make install-verilator  build Verilator $(VERILATOR_TAG) from source into /usr/local (Ubuntu; uses sudo)"
	@echo ""
	@echo "Everything"
	@echo "  make check      run 'make check' in $(SUBDIRS) (fast: Python tests and lint)"
	@echo "  make test-all   run 'make test-all' in each (needs Verilator, takes a while)"
	@echo "  make clean      remove simulation builds, test output and Python caches"
	@echo "  make distclean  clean, and also remove .venv"
	@echo ""
	@echo "One directory:  make -C AN5165.hdl help   (or cd AN5165.hdl && make)"

venv:
	python3 -m venv .venv
	.venv/bin/python -m pip install -r requirements.txt

check test-all clean:
	@for dir in $(SUBDIRS); do $(MAKE) -C $$dir $@ || exit 1; done
	@if [ "$@" = clean ]; then rm -rf .pytest_cache .mypy_cache .ruff_cache .coverage htmlcov obj_dir; \
	    find . -name __pycache__ -not -path "./.venv/*" -prune -exec rm -rf {} + ; fi

# The apt packages are Verilator's build dependencies on Ubuntu 22.04.
install-verilator:
	sudo apt install git help2man perl python3 make autoconf g++ flex bison ccache \
	    libgoogle-perftools-dev numactl perl-doc libfl2 libfl-dev zlib1g zlib1g-dev
	test -d $(VERILATOR_SRC) || git clone https://github.com/verilator/verilator $(VERILATOR_SRC)
	cd $(VERILATOR_SRC) && git fetch -q --tags && git checkout -q $(VERILATOR_TAG) \
	    && autoconf && ./configure --prefix=/usr/local && $(MAKE) -j$$(nproc)
	cd $(VERILATOR_SRC) && sudo $(MAKE) install
	verilator --version

distclean: clean
	rm -rf .venv
