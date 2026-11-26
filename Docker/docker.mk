# docker.mk lets a Makefile run a command in a new container of the build environment image (see README.md in this folder).
# Include it, then put $(IN_CONTAINER) in front of the command:
#
#     include ../Docker/docker.mk
#     hello: hello.cpp
#             $(IN_CONTAINER) riscv64-buildroot-linux-gnu-g++ -o hello hello.cpp
#
# The container runs as you, with the current folder mounted at /work and as its working folder, and Docker removes it when the
# command ends. EXTRA_MOUNTS adds more folders, each as host-path:container-path or host-path:container-path:ro, separated by spaces:
#
#     make hello EXTRA_MOUNTS="$HOME/work/strpp:/strpp:ro"

DOCKER_IMAGE    ?= polarfire-discovery-build
DOCKER_PLATFORM ?= linux/amd64
EXTRA_MOUNTS    ?=

IN_CONTAINER = docker run --rm --platform $(DOCKER_PLATFORM) -u $$(id -u):$$(id -g) -v "$(CURDIR)":/work -w /work $(foreach m,$(EXTRA_MOUNTS),-v "$(m)") $(DOCKER_IMAGE):latest
