from migen import *
from litex.soc.interconnect.csr import AutoCSR, CSRStorage, CSRStatus, CSR
from litex.gen import LiteXModule


class DramSandboxTester(LiteXModule, AutoCSR):
    def __init__(self, dram_port):
        dw = len(dram_port.wdata.data)
        aw = len(dram_port.cmd.addr)

        CSR_BIT_WIDTH = 32
        FLAG_BIT_WIDTH = 1

        # Sweep & status CSRs (0x00 .. 0x20)
        self.base_word = CSRStorage(aw, description="Start word address")
        self.len_words = CSRStorage(CSR_BIT_WIDTH, description="Word count to test")
        self.pattern = CSRStorage(CSR_BIT_WIDTH, description="32-bit test pattern")
        self.start = CSR()
        self.done = CSRStatus(FLAG_BIT_WIDTH, description="1 when idle/done")
        self.error_count = CSRStatus(CSR_BIT_WIDTH, description="Mismatch count")
        self.first_bitflip_mismatch_word = CSRStatus(CSR_BIT_WIDTH, description="Word offset of first mismatch (sweep)")
        self.first_bitflip_mismatch_data = CSRStatus(CSR_BIT_WIDTH, description="Low 32-bit read on first mismatch (sweep)")
        self.cycle_count = CSRStatus(CSR_BIT_WIDTH, description="Elapsed clock cycles")

        # Hammer mode CSRs (0x24 .. 0x30)
        self.mode = CSRStorage(FLAG_BIT_WIDTH, description="0=sweep, 1=hammer")
        self.aggressor_a = CSRStorage(aw, description="Aggressor A word addr")
        self.aggressor_b = CSRStorage(aw, description="Aggressor B word addr")
        self.hammer_count = CSRStorage(CSR_BIT_WIDTH, description="Alternating (A,B) pair count")

        # Internal registers
        idx = Signal(CSR_BIT_WIDTH)
        bitflip_errors = Signal(CSR_BIT_WIDTH)
        first_bitflip_mismatch_word = Signal(CSR_BIT_WIDTH)
        first_bitflip_mismatch_data = Signal(CSR_BIT_WIDTH)
        cycles = Signal(CSR_BIT_WIDTH)
        hammer_idx = Signal(CSR_BIT_WIDTH)
        toggle_b = Signal(FLAG_BIT_WIDTH)
        cmd_addr = Signal(aw)
        pattern_write = Signal(dw)

        self.toggle_b = toggle_b

        # Replicate 32-bit pattern to fill the full LiteDRAM native port width
        self.comb += pattern_write.eq(Replicate(self.pattern.storage, max(1, dw // CSR_BIT_WIDTH)))

        # Default data/ready wiring
        self.comb += [
            dram_port.cmd.addr.eq(cmd_addr),
            dram_port.wdata.data.eq(pattern_write),
            dram_port.wdata.we.eq(Replicate(1, dw // 8)),
            dram_port.rdata.ready.eq(1),
        ]

        # FSM
        self.fsm = fsm = FSM(reset_state="IDLE")
        fsm.act(
            "IDLE",
            self.done.status.eq(1),
            If(
                self.start.re,
                NextValue(idx, 0),
                NextValue(bitflip_errors, 0),
                NextValue(first_bitflip_mismatch_word, 0),
                NextValue(first_bitflip_mismatch_data, 0),
                NextValue(cycles, 0),
                NextValue(hammer_idx, 0),
                NextValue(toggle_b, 0),
                If(
                    self.mode.storage,
                    NextState("HAMMER_CMD"),
                ).Else(
                    NextState("WRITE_CMD"),
                ),
            ),
        )

        # Mode 0: Sequential Write/Read Sweep (write pattern, read back, count mismatches)
        fsm.act(
            "WRITE_CMD",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            cmd_addr.eq(self.base_word.storage + idx),
            dram_port.cmd.valid.eq(1),
            dram_port.cmd.we.eq(1),
            If(
                dram_port.cmd.ready,
                NextState("WRITE_DATA"),
            ),
        )
        fsm.act(
            "WRITE_DATA",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            dram_port.wdata.valid.eq(1),
            If(
                dram_port.wdata.ready,
                If(
                    idx + 1 >= self.len_words.storage,
                    NextValue(idx, 0),
                    NextState("READ_CMD"),
                ).Else(
                    NextValue(idx, idx + 1),
                    NextState("WRITE_CMD"),
                ),
            ),
        )
        fsm.act(
            "READ_CMD",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            cmd_addr.eq(self.base_word.storage + idx),
            dram_port.cmd.valid.eq(1),
            dram_port.cmd.we.eq(0),
            If(
                dram_port.cmd.ready,
                NextState("READ_DATA"),
            ),
        )
        fsm.act(
            "READ_DATA",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            If(
                dram_port.rdata.valid,
                If(
                    dram_port.rdata.data != pattern_write,
                    If(
                        bitflip_errors == 0,
                        NextValue(
                            first_bitflip_mismatch_word, self.base_word.storage + idx
                        ),
                        NextValue(
                            first_bitflip_mismatch_data, dram_port.rdata.data[:CSR_BIT_WIDTH]
                        ),
                    ),
                    NextValue(bitflip_errors, bitflip_errors + 1),
                ),
                If(
                    idx + 1 >= self.len_words.storage,
                    NextState("IDLE"),
                ).Else(
                    NextValue(idx, idx + 1),
                    NextState("READ_CMD"),
                ),
            ),
        )

        # Mode 1: Dual-Aggressor Hammer
        fsm.act(
            "HAMMER_CMD",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            If(
                toggle_b,
                cmd_addr.eq(self.aggressor_b.storage),
            ).Else(
                cmd_addr.eq(self.aggressor_a.storage),
            ),
            dram_port.cmd.valid.eq(1),
            dram_port.cmd.we.eq(0),
            If(
                dram_port.cmd.ready,
                NextState("HAMMER_WAIT"),
            ),
        )
        fsm.act(
            "HAMMER_WAIT",
            self.done.status.eq(0),
            NextValue(cycles, cycles + 1),
            If(
                dram_port.rdata.valid,
                If(
                    toggle_b,
                    NextValue(toggle_b, 0),
                    If(
                        hammer_idx + 1 >= self.hammer_count.storage,
                        NextState("IDLE"),
                    ).Else(
                        NextValue(hammer_idx, hammer_idx + 1),
                        NextState("HAMMER_CMD"),
                    ),
                ).Else(
                    NextValue(toggle_b, 1),
                    NextState("HAMMER_CMD"),
                ),
            ),
        )

        self.comb += [
            self.error_count.status.eq(bitflip_errors),
            self.first_bitflip_mismatch_word.status.eq(first_bitflip_mismatch_word),
            self.first_bitflip_mismatch_data.status.eq(first_bitflip_mismatch_data),
            self.cycle_count.status.eq(cycles),
        ]
