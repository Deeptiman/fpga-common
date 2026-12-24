#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../deps/linux-on-litex-vexriscv"

dtc -I dtb -O dts -o /tmp/rv32.dts images/rv32.dtb
python3 - <<'PY'
with open("/tmp/rv32.dts", "r") as f:
    dts = f.read()

dts = dts.replace("reg = <0x40000000 0x4000000>;", "reg = <0x40000000 0x8000000>;")
dts = dts.replace("linux,initrd-end = <0x41000000>;", "linux,initrd-end = <0x41800000>;")

if "dram_sandbox@46e00000" not in dts:
    node = """
\t\tdram_sandbox@46e00000 {
\t\t\treg = <0x46e00000 0x01000000>;
\t\t\tno-map;
\t\t};
"""
    dts = dts.replace("ranges;\n", "ranges;\n" + node, 1)

with open("/tmp/rv32.dts", "w") as f:
    f.write(dts)
PY

dtc -I dts -O dtb -o images/rv32.dtb /tmp/rv32.dts
dtc -I dtb -O dts images/rv32.dtb | grep -A 3 -E "memory@40000000|dram_sandbox@46e00000|linux,initrd-end"