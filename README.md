# fpga-common

Shared LiteX/Migen RTL modules, board build scripts, and logic analyzer probing configs for FPGA development.

## Repository Structure

```text
fpga-common/
├── deps/
│   ├── linux-on-litex-vexriscv/   # Upstream: litex-hub/linux-on-litex-vexriscv
│   └── litex-boards/              # Upstream: litex-hub/litex-boards
├── rtl/
│   └── dram_sandbox.py            # Shared DramSandboxTester CSR/FSM module (0x00..0x30)
├── scripts/
│   └── patch_dtb.sh               # Patches rv32.dtb with dram_sandbox@46e00000
├── Makefile
└── .gitignore
```

## Dependencies & Upstream Links

* **SoC & Linux Builder:** [litex-hub/linux-on-litex-vexriscv](https://github.com/litex-hub/linux-on-litex-vexriscv)
* **Board Definitions:** [litex-hub/litex-boards](https://github.com/litex-hub/litex-boards)
* **LiteX Framework:** [enjoy-digital/litex](https://github.com/enjoy-digital/litex)
* **Prebuilt Linux & OpenSBI Images:** [linux-on-litex-vexriscv Issue #164](https://github.com/litex-hub/linux-on-litex-vexriscv/issues/164)

## Prerequisites

* **Vivado** (configured via `VIVADO_SETTINGS`, default: `/mnt/vivado/Xilinx/2026.2/Vivado/settings64.sh`)
* Python 3.12+, `git`, `dtc` (device-tree compiler), and `unzip`

## Supported Dev Boards
- [Digilent Nexys A7-100T](https://digilent.com/reference/programmable-logic/nexys-a7/reference-manual)
- [Digilent Arty S7-25](https://digilent.com/reference/programmable-logic/arty-s7/reference-manual)

## Quick Start

### 1. Clone & Set Up Environment
```bash
git clone --recursive <your-repo-url or testing forgehammer> fpga-common
cd fpga-common
make setup
```
This creates a local `.venv` with Python, Meson, Ninja, and LiteX, and links `rtl/dram_sandbox.py` into `deps/linux-on-litex-vexriscv/`.

### 2. Fetch Prebuilt Linux Images
Download the latest `linux_*.zip` from [Issue #164](https://github.com/litex-hub/linux-on-litex-vexriscv/issues/164), then extract **only** the kernel, rootfs, and OpenSBI binaries (so your patched `rv32.dtb` and `boot.json` stay intact):

```bash
unzip -j linux_*.zip Image rootfs.cpio.gz opensbi.bin -d deps/linux-on-litex-vexriscv/images/
```

### 3. Build Gateware, Patch DTB & Load
```bash
make all        # setup + dtb + patch-dtb + build
make load       # load bitstream onto the FPGA
make dtb        # generate `rv32.dtb`
make patch-dtb  # patch `rv32.dtb` via `scripts/patch_dtb.sh`
make build      # build gateware and software with Vivado
make boot       # boot into the board
```
Override the serial port or baud rate if needed:
```bash
make boot UART_PORT=/dev/ttyUSB0 UART_SPEED=115200
```
