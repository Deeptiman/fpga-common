SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

# Configuration
BOARD          ?= nexys_a7_100t
SANDBOX_BASE   ?= 0x46e00000
SANDBOX_SIZE   ?= 0x01000000
VIVADO_SETTINGS ?= /mnt/vivado/Xilinx/2026.2/Vivado/settings64.sh

VENV           ?= .venv
PYTHON         := $(VENV)/bin/python3
PIP            := $(VENV)/bin/pip

UART_PORT  ?= /dev/ttyUSB1
UART_SPEED ?= 115200
BOOT_JSON  ?= images/boot.json

LITEX_LINUX    := deps/linux-on-litex-vexriscv
LITEX_BOARDS   := deps/litex-boards
RTL_SRC        := $(CURDIR)/rtl/dram_sandbox.py
DTB_PATH       := $(LITEX_LINUX)/images/rv32.dtb

FORGEHAMMER_BIN ?= ../forgehammer/target/rv32ima-unknown-linux-musl/release/forgehammer
ROOTFS_IMG      ?= $(LITEX_LINUX)/images/rootfs.cpio
ROOTFS_TMP      ?= /tmp/litex_rootfs

PROBE_MODE ?= dd # Probe mode: "dd" (Digital Discovery), "scope" (Oscilloscope: 3.3V-safe scope, 10x probe), or "none"

ifeq ($(BOARD),nexys_a7_100t)
  TARGET_BOARD := nexys4ddr
else ifeq ($(BOARD),nexys4ddr)
  TARGET_BOARD := nexys4ddr
else ifeq ($(BOARD),arty_s7_25)
  TARGET_BOARD := arty_s7
else
  $(error Unknown BOARD '$(BOARD)'. Use 'nexys_a7_100t' or 'arty_s7_25')
endif

# Targets
.PHONY: help all setup venv litex link-rtl dtb patch-dtb build load boot pack-forgehammer clean

help:
	@echo "fpga-common Makefile targets:"
	@echo "  make all          		One-shot: setup + build + patch-dtb + load"
	@echo "  make setup        		Create .venv, install LiteX + meson + forked submodules, link RTL"
	@echo "  make dtb          		Generate images/rv32.dtb (no gateware compile)"
	@echo "  make patch-dtb    		Patch dram_sandbox@$(patsubst 0x%,%,$(SANDBOX_BASE)) into rv32.dtb"
	@echo "  make build        		Build bitstream for BOARD=$(BOARD) ($(TARGET_BOARD))"
	@echo "  make load         		Build and load bitstream onto BOARD=$(BOARD)"
	@echo "  make boot         		Launch litex_term to boot the board"
	@echo "  make pack-forgehammer  Pack forgehammer binary into rootfs.cpio"
	@echo "  make clean        		Remove .venv and litex_setup.py"
	@echo ""
	@echo "Examples:"
	@echo "  make all"
	@echo "  make all BOARD=arty_s7_25"

venv:
	@if [ ! -d "$(VENV)" ]; then \
		python3 -m venv "$(VENV)"; \
		$(PIP) install --upgrade pip wheel setuptools; \
	fi
	@$(PIP) install --quiet meson ninja
	@echo "[OK] venv ready at $(VENV) (with meson/ninja)"

litex: venv
	@if [ ! -f "litex_setup.py" ]; then \
		wget -q https://raw.githubusercontent.com/enjoy-digital/litex/master/litex_setup.py; \
		chmod +x litex_setup.py; \
	fi
	$(PYTHON) litex_setup.py --init --install --config=standard
	$(PIP) install -e "$(LITEX_BOARDS)" --no-deps --quiet
	@echo "[OK] LiteX + forked litex-boards installed in $(VENV)"

link-rtl:
	@if [ -f "$(RTL_SRC)" ]; then \
		ln -sf "$(RTL_SRC)" "$(LITEX_LINUX)/dram_sandbox.py"; \
		echo "[OK] Linked $(RTL_SRC) -> $(LITEX_LINUX)/dram_sandbox.py"; \
	else \
		echo "[WARN] $(RTL_SRC) not found; skipping symlink."; \
	fi

setup: venv litex link-rtl
	@echo "[OK] Setup complete. Activate with: source $(VENV)/bin/activate"

dtb: venv link-rtl
	cd "$(LITEX_LINUX)" && $(CURDIR)/$(PYTHON) make.py --board="$(TARGET_BOARD)"

patch-dtb:
	./scripts/patch_dtb.sh "$(DTB_PATH)" "$(SANDBOX_BASE)" "$(SANDBOX_SIZE)"

build: venv link-rtl
	source "$(VIVADO_SETTINGS)" && \
	export XILINXD_LICENSE_FILE=/mnt/vivado/Xilinx/2026.2/Vivado/Xilinx.lic && \
	export LM_LICENSE_FILE="$$XILINXD_LICENSE_FILE" && \
	export PROBE_MODE="$(PROBE_MODE)" && \
	cd "$(LITEX_LINUX)" && $(CURDIR)/$(PYTHON) make.py --board="$(TARGET_BOARD)" --build

load: venv link-rtl
	cd "$(LITEX_LINUX)" && $(CURDIR)/$(PYTHON) make.py --board="$(TARGET_BOARD)" --build --load

boot: venv
	cd "$(LITEX_LINUX)" && $(CURDIR)/$(VENV)/bin/litex_term --images="$(BOOT_JSON)" --speed="$(UART_SPEED)" "$(UART_PORT)"

all: setup build load patch-dtb
	@echo "[OK] Full pipeline complete for $(TARGET_BOARD)!"

pack-forgehammer:
	@if [ ! -f "$(FORGEHAMMER_BIN)" ]; then \
		echo "[ERR] forgehammer binary not found at: $(FORGEHAMMER_BIN)"; \
		echo "      Override with: make pack-forgehammer FORGEHAMMER_BIN=/path/to/forgehammer"; \
		exit 1; \
	fi
	@if [ ! -f "$(ROOTFS_IMG)" ]; then \
		echo "[ERR] rootfs not found at: $(ROOTFS_IMG)"; \
		exit 1; \
	fi
	@echo "[INFO] Packing $(FORGEHAMMER_BIN) into $(ROOTFS_IMG)..."
	sudo rm -rf "$(ROOTFS_TMP)" && mkdir -p "$(ROOTFS_TMP)"
	(cd "$(ROOTFS_TMP)" && sudo cpio -idm --quiet < "$(CURDIR)/$(ROOTFS_IMG)")
	sudo install -m 0755 "$(FORGEHAMMER_BIN)" "$(ROOTFS_TMP)/usr/bin/forgehammer"
	(cd "$(ROOTFS_TMP)" && sudo find . -mindepth 1 -print0 | sudo cpio --null -o -H newc -R 0:0 --quiet) > "$(ROOTFS_IMG)"
	sudo rm -rf "$(ROOTFS_TMP)"
	@echo "[OK] Packed /usr/bin/forgehammer into $(ROOTFS_IMG)"

clean:
	rm -rf "$(VENV)" litex_setup.py
	@echo "[OK] Cleaned $(VENV) and litex_setup.py"