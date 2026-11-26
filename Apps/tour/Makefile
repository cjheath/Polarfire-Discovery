# Apps/tour/Makefile runs the board tour (README.md explains it).
#
#   make run                            check every device from the board, over ssh
#   make run SECTIONS="net sd"          only those sections
#   make run HOST=10.10.1.13            ping that computer, and measure throughput to it (start iperf3 -s there first)
#   make uart                           send data both ways over the USB cable; run it on the computer that the cable plugs into

BOARD    ?= root@buildroot.local
SSH_OPTS ?= -o IdentitiesOnly=yes
HOST     ?=
SECTIONS ?=
PYTHON   ?= python3

.PHONY: run uart
run:
	ssh $(SSH_OPTS) $(BOARD) 'HOST=$(HOST) sh -s -- $(SECTIONS)' <tour.sh

uart:
	$(PYTHON) host_uart.py $(BOARD)
