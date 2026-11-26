# Apps/Makefile builds the example programs in this folder for the Discovery Kit's Linux and runs them on the board.
# "make" lists the targets, and README.md explains the programs.

include apps.mk

PROGRAMS := lsram_test dma_test dma_dump

.PHONY: help all clean
help:
	@echo "Example programs for the board (they need the Buildroot toolchain from ../Linux: make build-linux)"
	@echo "  make all                  compile $(PROGRAMS)"
	@echo "  make run APP=lsram_test   copy a program to the board and run it (BOARD=$(BOARD))"
	@echo "  make clean                remove the compiled programs"

all: $(PROGRAMS)

clean:
	rm -f $(PROGRAMS)
