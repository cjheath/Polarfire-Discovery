# Docker/Makefile builds the Docker image that holds the build environment for the Discovery Kit's Linux and its programs,
# and checks it. Run "make" here to list the targets. README.md explains the image and how the other folders use it.

include ../tools/versions.mk
include docker.mk

# The image's tag names the Buildroot and external-tree releases that built its compiler. DOCKER_PLATFORM is the processor type
# that the image is for: the default, linux/amd64, runs natively on a 64-bit Intel or AMD computer, and under emulation on an
# Apple Silicon Mac (Docker Desktop uses Rosetta).
TAG := $(BR_TAG)-$(BR_EXT_TAG)

.PHONY: help image check shell remove-image

help:
	@echo "The build environment image: $(DOCKER_IMAGE):$(TAG) ($(DOCKER_PLATFORM))"
	@echo "  make image           build it (about an hour; it builds the RISC-V compiler from source)"
	@echo "  make check           compile a C++ program for the board in a new container, and show the result"
	@echo "  make shell           open a shell in a new container from the image"
	@echo "  make remove-image    delete the image"

# The build needs the network (Buildroot's and Microchip's sources, and the kernel headers) and about 12 GB of disk while it runs.
image:
	@docker info >/dev/null 2>&1 || { echo "Cannot reach the Docker daemon: start Docker, or add yourself to the docker group"; exit 1; }
	docker build --platform $(DOCKER_PLATFORM) --build-arg BUILDROOT_TAG=$(BR_TAG) --build-arg EXTERNAL_TAG=$(BR_EXT_TAG) \
	    -t $(DOCKER_IMAGE):$(TAG) -t $(DOCKER_IMAGE):latest image

check:
	docker run --rm --platform $(DOCKER_PLATFORM) $(DOCKER_IMAGE):latest sh -c 'printf "#include <string>\n#include <cstdio>\nint main() { std::string s(\"ok\"); std::puts(s.c_str()); }\n" >/tmp/t.cpp && $${CROSS_COMPILE}g++ --version | head -1 && $${CROSS_COMPILE}g++ -std=c++17 -o /tmp/t /tmp/t.cpp && file /tmp/t'

shell:
	$(IN_CONTAINER) bash

remove-image:
	docker rmi $(DOCKER_IMAGE):$(TAG) $(DOCKER_IMAGE):latest
