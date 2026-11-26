# apps.mk: include this from the Makefile of a program that runs on the Discovery Kit's Linux.
#
#     include ../apps.mk            # from Apps/myapp/Makefile, or the right path to this file
#     .DEFAULT_GOAL := all          # without this, "make" starts with the first target in this file
#     all: myapp
#
# It cross-compiles C and C++ for the board (RISC-V 64, glibc). TOOLCHAIN chooses the compiler:
#
#   TOOLCHAIN=docker (the default)  a new container of the build environment image, which "make image" in ../Docker builds
#   TOOLCHAIN=local                 the toolchain that "make build-linux" in ../Linux leaves in build/buildroot/output/host,
#                                   or another one named by CROSS (its prefix, for example /opt/riscv/bin/riscv64-linux-gnu-)
#
# EXTRA_MOUNTS adds folders to the container (see ../Docker/docker.mk), and BOARD is where you ssh.
#
#   make myapp                      compile myapp.c or myapp.cpp into ./myapp
#   make push APP=myapp             copy ./myapp to /tmp on the board
#   make run APP=myapp ARGS="..."   copy it and run it as root on the board, with the arguments

APPS_DIR  := $(dir $(lastword $(MAKEFILE_LIST)))
TOOLCHAIN ?= docker
CFLAGS    ?= -O2 -Wall
CXXFLAGS  ?= -O2 -Wall -std=c++20

ifeq ($(TOOLCHAIN),docker)
include $(APPS_DIR)../Docker/docker.mk
CC           = $(IN_CONTAINER) riscv64-buildroot-linux-gnu-gcc
CXX          = $(IN_CONTAINER) riscv64-buildroot-linux-gnu-g++
CHECK_TOOLS := docker image inspect $(DOCKER_IMAGE):latest >/dev/null 2>&1 || { echo "No image $(DOCKER_IMAGE): run make image in ../Docker, or use TOOLCHAIN=local"; exit 1; }
else
BR_HOST      ?= $(abspath $(APPS_DIR)../Linux/build/buildroot/output/host)
CROSS        ?= $(BR_HOST)/bin/riscv64-buildroot-linux-gnu-
CC            = $(CROSS)gcc
CXX           = $(CROSS)g++
CHECK_TOOLS  := test -x $(CROSS)gcc || { echo "No cross compiler at $(CROSS)gcc: run make build-linux in ../Linux, or set CROSS"; exit 1; }
endif

BOARD     ?= root@buildroot.local
SSH_OPTS  ?= -o IdentitiesOnly=yes

%: %.c
	@$(CHECK_TOOLS)
	$(CC) $(CFLAGS) -o $@ $<

%: %.cpp
	@$(CHECK_TOOLS)
	$(CXX) $(CXXFLAGS) -o $@ $<

.PHONY: push run
push: $(APP)
	@test -n "$(APP)" || { echo "Name the program: make push APP=myapp"; exit 1; }
	ssh $(SSH_OPTS) $(BOARD) 'cat >/tmp/$(APP) && chmod +x /tmp/$(APP)' <$(APP)

run: push
	ssh $(SSH_OPTS) $(BOARD) /tmp/$(APP) $(ARGS)
