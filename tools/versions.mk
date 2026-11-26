# versions.mk holds the release tags of the Linux build, so that Linux/Makefile and Docker/Makefile use the same ones.
# BR_TAG is Buildroot's release, and BR_EXT_TAG is Microchip's external tree, which pins the kernel, U-Boot and the board configuration.

BR_TAG     := 2025.02.16
BR_EXT_TAG := linux4microchip-2026.10
