# apps.mk: include this from the Makefile of a program that runs on the Discovery Kit's Linux.
#
#     include ../apps.mk            # from Apps/myapp/Makefile, or the right path to this file
#     all: myapp
#
# It cross-compiles C and C++ for the board (RISC-V 64, glibc) with the toolchain that "make build-linux" in ../Linux
# leaves in build/buildroot/output/host. Set CROSS to the prefix of another toolchain, and BOARD to where you ssh.
#
#   make myapp          compile myapp.c or myapp.cpp into ./myapp
#   make push APP=myapp copy ./myapp to /tmp on the board
#   make run APP=myapp ARGS="..."   copy it and run it as root on the board, with the arguments

APPS_DIR  := $(dir $(lastword $(MAKEFILE_LIST)))
BR_HOST   ?= $(abspath $(APPS_DIR)../Linux/build/buildroot/output/host)
CROSS     ?= $(BR_HOST)/bin/riscv64-buildroot-linux-gnu-
CC        := $(CROSS)gcc
CXX       := $(CROSS)g++
CFLAGS    ?= -O2 -Wall
CXXFLAGS  ?= -O2 -Wall -std=c++20

BOARD     ?= root@buildroot.local
SSH_OPTS  ?= -o IdentitiesOnly=yes

%: %.c
	@test -x $(CC) || { echo "No cross compiler at $(CC): run make build-linux in ../Linux, or set CROSS"; exit 1; }
	$(CC) $(CFLAGS) -o $@ $<

%: %.cpp
	@test -x $(CXX) || { echo "No cross compiler at $(CXX): run make build-linux in ../Linux, or set CROSS"; exit 1; }
	$(CXX) $(CXXFLAGS) -o $@ $<

.PHONY: push run
push: $(APP)
	@test -n "$(APP)" || { echo "Name the program: make push APP=myapp"; exit 1; }
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/$(APP) && chmod +x /tmp/$(APP)' <$(APP)

run: push
	ssh $(SSH_OPTS) $(BOARD) /tmp/$(APP) $(ARGS)
