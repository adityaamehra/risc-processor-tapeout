# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

# ─────────────────────────────────────────────────────────────────────────────
#  Cocotb Testbench: tt_um_risc_uart  —  7 tests
#
#  Test 1: Reset output levels
#  Test 2: uio_oe direction
#  Test 3: Load mode gate (PC must not advance)
#  Test 4: Accumulator loop          1+2+3+4+5 = 15   → TX 0x0000000F
#  Test 5: Branch NOT taken          5<5 is false      → TX 0x00000000
#  Test 6: Fibonacci sequence        fib(6) = 8        → TX 0x00000008
#  Test 7: Reset mid-load            write ptr clears  → TX 0x0000000F
#
#  ALL instruction encodings are hand-verified in comments below.
#  cocotb v2 fixes applied throughout:
#    - int(dut.x.value) before all bit ops
#    - unit= not units= in Clock() and Timer()
#    - ui_in starts as 0xFD (bit0=1 UART idle, bit1=0 load mode — NOT 0xFF)
# ─────────────────────────────────────────────────────────────────────────────

import cocotb
from cocotb.clock    import Clock
from cocotb.triggers import ClockCycles, RisingEdge, Timer
from cocotb.utils    import get_sim_time

# ── Constants ─────────────────────────────────────────────────────────────────
CLK_FREQ_HZ   = 50_000_000
BAUD_RATE     = 115_200
BIT_PERIOD_NS = 1_000_000_000 // BAUD_RATE     # ≈ 8680 ns per UART bit

# uo_out[1] is TX serial line — idles HIGH in UART 8N1 → 0b00000010
RESET_UO_IDLE = 0b00000010

# ═════════════════════════════════════════════════════════════════════════════
#  Programs
#
#  ── Program A: 1-to-5 accumulator ───────────────────────────────────────────
#  C:  int sum=0,i=1,lim=5; while(i<=lim){sum+=i;i++;} TX(sum);
#
#  PC= 0  addi x1, x0, 0      0x00000093   sum = 0
#  PC= 4  addi x2, x0, 1      0x00100113   i   = 1
#  PC= 8  addi x3, x0, 5      0x00500193   lim = 5
#  PC=12  blt  x3, x2, +16    0x0021C863   if lim<i → exit (PC=28)
#  PC=16  add  x1, x1, x2     0x002080B3   sum += i
#  PC=20  addi x2, x2, 1      0x00110113   i++
#  PC=24  jal  x0, -12        0xFF5FF06F   → PC=12
#  PC=28  lui  x4, 0xFFFF0    0xFFFF0237   x4 = MMIO addr
#  PC=32  sw   x1, 0(x4)      0x00122023   TX(sum)
#  PC=36  jal  x0, 0          0x0000006F   halt
#
#  blt x3,x2,+16: rs1=x3(00011) rs2=x2(00010) funct3=100 imm=16
#    imm[4:1]=1000 → bits11:8=1000  → 0x0021C863
#  Expected TX: 0x0000000F (15)
# ─────────────────────────────────────────────────────────────────────────────
PROG_ACCUMULATOR = [
    0x00000093,
    0x00100113,
    0x00500193,
    0x0021C863,
    0x002080B3,
    0x00110113,
    0xFF5FF06F,
    0xFFFF0237,
    0x00122023,
    0x0000006F,
]
EXPECTED_ACCUMULATOR = 0x0000_000F

# ── Program B: branch NOT taken ───────────────────────────────────────────────
#  C:  int r = (5 < 5) ? 1 : 0; TX(r);   →  r = 0
#
#  PC= 0  addi x1, x0, 5      0x00500093   a = 5
#  PC= 4  addi x2, x0, 5      0x00500113   b = 5
#  PC= 8  blt  x1, x2, +12    0x0020C663   if a<b → PC=20 (NOT taken: 5<5 false)
#  PC=12  addi x3, x0, 0      0x00000193   false path → x3 = 0
#  PC=16  jal  x0, +8         0x0080006F   skip true path → PC=24
#  PC=20  addi x3, x0, 1      0x00100193   true path (never reached)
#  PC=24  lui  x4, 0xFFFF0    0xFFFF0237
#  PC=28  sw   x3, 0(x4)      0x00322023   TX(0)
#  PC=32  jal  x0, 0          0x0000006F   halt
#
#  blt x1,x2,+12: rs1=x1(00001) rs2=x2(00010) funct3=100 imm=12
#    imm[4:1]=0110 → bits11:8=0110  → 0x0020C663
#  Expected TX: 0x00000000
# ─────────────────────────────────────────────────────────────────────────────
PROG_BRANCH_NOT_TAKEN = [
    0x00500093,
    0x00500113,
    0x0020C663,
    0x00000193,
    0x0080006F,
    0x00100193,
    0xFFFF0237,
    0x00322023,
    0x0000006F,
]
EXPECTED_BRANCH_NOT_TAKEN = 0x0000_0000

# ── Program C: Fibonacci fib(6) = 8 ──────────────────────────────────────────
#  C:  a=0,b=1,n=5; while(n>0){t=a+b;a=b;b=t;n--;} TX(b);
#
#  PC= 0  addi x1, x0, 0      0x00000093   a = fib(0) = 0
#  PC= 4  addi x2, x0, 1      0x00100113   b = fib(1) = 1
#  PC= 8  addi x3, x0, 5      0x00500193   counter = 5
#  PC=12  beq  x3, x0, +24    0x00018C63   exit when counter==0 → PC=36
#  PC=16  add  x4, x1, x2     0x00208233   x4 = a+b
#  PC=20  addi x1, x2, 0      0x00010093   a = b
#  PC=24  addi x2, x4, 0      0x00020113   b = x4
#  PC=28  addi x3, x3, -1     0xFFF18193   counter--
#  PC=32  jal  x0, -20        0xFEDFF06F   → PC=12
#  PC=36  lui  x4, 0xFFFF0    0xFFFF0237
#  PC=40  sw   x2, 0(x4)      0x00222023   TX(b = fib(6))
#  PC=44  jal  x0, 0          0x0000006F   halt
#
#  beq x3,x0,+24: rs1=x3(00011) rs2=x0(00000) funct3=000 imm=24
#    imm[4:1]=1100 → bits11:8=1100  → 0x00018C63
#  add x4,x1,x2:  funct7=0 rs2=x2(00010) rs1=x1(00001) rd=x4(00100) → 0x00208233
#  addi x1,x2,0:  imm=0 rs1=x2(00010) rd=x1(00001)                   → 0x00010093
#  addi x2,x4,0:  imm=0 rs1=x4(00100) rd=x2(00010)                   → 0x00020113
#  addi x3,x3,-1: imm=0xFFF rs1=x3(00011) rd=x3(00011)               → 0xFFF18193
#  jal  x0,-20:   imm=-20 → 0xFEDFF06F (verified: 0x1FFFEC = -20 in 21-bit)
#
#  Trace: (a,b,ctr) → (0,1,5)→(1,1,4)→(1,2,3)→(2,3,2)→(3,5,1)→(5,8,0) exit
#  Expected TX: 0x00000008
# ─────────────────────────────────────────────────────────────────────────────
PROG_FIBONACCI = [
    0x00000093,
    0x00100113,
    0x00500193,
    0x00018C63,
    0x00208233,
    0x00010093,
    0x00020113,
    0xFFF18193,
    0xFEDFF06F,
    0xFFFF0237,
    0x00222023,
    0x0000006F,
]
EXPECTED_FIBONACCI = 0x0000_0008


# ═════════════════════════════════════════════════════════════════════════════
#  Shared helper functions
# ═════════════════════════════════════════════════════════════════════════════

def odd_parity(word: int) -> int:
    """Odd parity over 32 bits — identical to Verilog ~(^word)."""
    xor_all = 0
    for i in range(32):
        xor_all ^= (word >> i) & 1
    return 1 - xor_all


async def do_reset(dut, cycles: int = 20):
    """Assert rst_n LOW for `cycles` clocks then release."""
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, cycles)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def uart_send_word(dut, word: int):
    """
    Transmit one 32-bit word via UART: START + 32 data bits LSB-first
    + ODD PARITY + STOP.  Drives ui_in[0]; all other bits are preserved.
    """
    parity = odd_parity(word)

    # START bit (low)
    dut.ui_in.value = (int(dut.ui_in.value) & 0xFE) | 0
    await Timer(BIT_PERIOD_NS, unit="ns")

    # 32 data bits, LSB first
    for i in range(32):
        dut.ui_in.value = (int(dut.ui_in.value) & 0xFE) | ((word >> i) & 1)
        await Timer(BIT_PERIOD_NS, unit="ns")

    # Parity bit
    dut.ui_in.value = (int(dut.ui_in.value) & 0xFE) | parity
    await Timer(BIT_PERIOD_NS, unit="ns")

    # STOP bit (line returns to idle HIGH)
    dut.ui_in.value = (int(dut.ui_in.value) & 0xFE) | 1
    await Timer(BIT_PERIOD_NS, unit="ns")


async def load_program(dut, program: list):
    """Stream a list of 32-bit instructions via UART (load mode must be active)."""
    for idx, instr in enumerate(program):
        dut._log.info(f"    INST{idx:02d}: 0x{instr:08X}")
        await uart_send_word(dut, instr)


async def start_execution(dut):
    """Set processor_execution_bit (ui_in[1]) high; preserve all other bits."""
    dut.ui_in.value = (int(dut.ui_in.value) & 0xFD) | 0x02


async def wait_for_tx(dut, timeout_cycles: int = 200_000) -> int:
    """
    Poll uio_out[1] (TX_BUSY) until it goes high.
    Returns the number of cycles waited.
    Raises AssertionError on timeout.
    """
    for cycle in range(timeout_cycles):
        await RisingEdge(dut.clk)
        if (int(dut.uio_out.value) >> 1) & 1:
            return cycle
    assert False, \
        f"TIMEOUT: TX_BUSY never asserted within {timeout_cycles} cycles"


async def capture_tx_word(dut):
    """
    Centre-sample the 32-bit word on the TX serial line (uo_out[1]).
    Call this immediately after TX_BUSY is first detected.
    Returns (captured_word: int, captured_parity: int).
    """
    # Re-align to centre of START bit, then step over it to first DATA bit
    await Timer(BIT_PERIOD_NS // 2, unit="ns")
    await Timer(BIT_PERIOD_NS,       unit="ns")

    captured = 0
    for i in range(32):
        captured |= ((int(dut.uo_out.value) >> 1) & 1) << i
        await Timer(BIT_PERIOD_NS, unit="ns")

    captured_parity = (int(dut.uo_out.value) >> 1) & 1
    await Timer(BIT_PERIOD_NS * 2, unit="ns")   # allow STOP bit to clear
    return captured, captured_parity


def log_result(dut, captured: int, expected: int) -> bool:
    """Print a formatted result block. Returns True if captured == expected."""
    ok = captured == expected
    dut._log.info("  ┌──────────────────────────────────────────────────┐")
    dut._log.info(f"  │  Received : 0x{captured:08X}  ({captured:>10} decimal)  │")
    dut._log.info(f"  │  Expected : 0x{expected:08X}  ({expected:>10} decimal)  │")
    dut._log.info(f"  │  Result   : {'✓ PASS' if ok else '✗ FAIL'}                                 │")
    dut._log.info("  └──────────────────────────────────────────────────┘")
    return ok


def setup_clock(dut):
    """Start the system clock and return it."""
    clock = Clock(dut.clk, 1_000_000_000 // CLK_FREQ_HZ, unit="ns")
    cocotb.start_soon(clock.start())
    return clock


# ═════════════════════════════════════════════════════════════════════════════
#  Test 1 — Reset output levels
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_reset(dut):
    dut._log.info("══ Test 1: Reset Output Levels ══════════════════════")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD    # bit0=1 UART idle, bit1=0 load mode
    dut.uio_in.value = 0x00
    dut.rst_n.value  = 0

    await ClockCycles(dut.clk, 20)

    uo  = int(dut.uo_out.value)
    uio = int(dut.uio_out.value)

    # uo_out[1] is the TX serial line — idles HIGH in UART 8N1
    # so 0b00000010 during reset is CORRECT, not a bug
    assert uo == RESET_UO_IDLE, \
        f"FAIL: uo_out=0b{uo:08b}, expected 0b{RESET_UO_IDLE:08b} (TX line idles HIGH)"
    assert uio == 0x00, \
        f"FAIL: uio_out=0x{uio:02X}, expected 0x00 (tx_busy=0, rx_valid=0)"

    dut._log.info(f"  uo_out=0b{uo:08b}  (bit1=TX idle HIGH ✓)")
    dut._log.info(f"  uio_out=0x{uio:02X}  (no busy/valid during reset ✓)")
    dut._log.info("PASS ✓")

    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


# ═════════════════════════════════════════════════════════════════════════════
#  Test 2 — uio_oe: all IO pads must be outputs
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_uio_oe(dut):
    dut._log.info("══ Test 2: uio_oe Direction ══════════════════════════")

    setup_clock(dut)
    dut.ena.value   = 1
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)

    uio_oe = int(dut.uio_oe.value)
    assert uio_oe == 0xFF, \
        f"FAIL: uio_oe=0x{uio_oe:02X}, expected 0xFF — check top module assign"

    dut._log.info("  uio_oe == 0xFF ✓ (all pads are outputs)")
    dut._log.info("PASS ✓")


# ═════════════════════════════════════════════════════════════════════════════
#  Test 3 — Load mode gate: PC must not advance when execution_bit=0
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_load_mode_gate(dut):
    dut._log.info("══ Test 3: Load Mode Gate ════════════════════════════")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD    # bit1=0 → load mode (NOT 0xFF which sets bit1=1)
    dut.uio_in.value = 0x00
    await do_reset(dut)

    dut._log.info("  Monitoring TX_BUSY for 500 cycles in load mode...")
    for cycle in range(500):
        await RisingEdge(dut.clk)
        tx_busy = (int(dut.uio_out.value) >> 1) & 1
        assert tx_busy == 0, \
            f"FAIL: TX_BUSY went high at cycle {cycle} — processor ran in load mode"

    dut._log.info("  TX_BUSY stayed 0 for all 500 cycles ✓")
    dut._log.info("PASS ✓")


# ═════════════════════════════════════════════════════════════════════════════
#  Test 4 — Accumulator loop: 1+2+3+4+5 = 15
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_accumulator_loop(dut):
    dut._log.info("══ Test 4: Accumulator Loop (1+2+3+4+5=15) ══════════")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD
    dut.uio_in.value = 0x00
    await do_reset(dut)

    dut._log.info("  Loading program...")
    await load_program(dut, PROG_ACCUMULATOR)
    await ClockCycles(dut.clk, 200)

    await start_execution(dut)
    dut._log.info("  Executing — waiting for TX_BUSY...")

    cycles = await wait_for_tx(dut, timeout_cycles=200_000)
    dut._log.info(f"  TX_BUSY asserted after {cycles} cycles")

    captured, captured_parity = await capture_tx_word(dut)
    expected_parity = odd_parity(captured)

    log_result(dut, captured, EXPECTED_ACCUMULATOR)

    assert captured_parity == expected_parity, \
        "FAIL: parity mismatch — serial line corruption"
    assert captured == EXPECTED_ACCUMULATOR, \
        (f"FAIL: got 0x{captured:08X}, expected 0x{EXPECTED_ACCUMULATOR:08X}\n"
         f"  Check forwarding unit and blt encoding (0x0021C863)")
    dut._log.info("PASS ✓")


# ═════════════════════════════════════════════════════════════════════════════
#  Test 5 — Branch NOT taken: 5 < 5 is false → false path executes → TX = 0
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_branch_not_taken(dut):
    dut._log.info("══ Test 5: Branch NOT Taken (5<5=false) ══════════════")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD
    dut.uio_in.value = 0x00
    await do_reset(dut)

    dut._log.info("  Loading program...")
    await load_program(dut, PROG_BRANCH_NOT_TAKEN)
    await ClockCycles(dut.clk, 200)

    await start_execution(dut)
    dut._log.info("  Executing — waiting for TX_BUSY...")

    # Shorter timeout — this is a straight-line program (no loop)
    cycles = await wait_for_tx(dut, timeout_cycles=50_000)
    dut._log.info(f"  TX_BUSY asserted after {cycles} cycles")

    captured, captured_parity = await capture_tx_word(dut)
    expected_parity = odd_parity(captured)

    log_result(dut, captured, EXPECTED_BRANCH_NOT_TAKEN)

    assert captured_parity == expected_parity, \
        "FAIL: parity mismatch — serial line corruption"
    assert captured == EXPECTED_BRANCH_NOT_TAKEN, \
        (f"FAIL: got 0x{captured:08X}, expected 0x{EXPECTED_BRANCH_NOT_TAKEN:08X}\n"
         f"  If got 0x00000001: branch was TAKEN when it should not have been\n"
         f"  Check blt encoding (0x0020C663) and ALU Less flag for equal inputs")
    dut._log.info("PASS ✓")


# ═════════════════════════════════════════════════════════════════════════════
#  Test 6 — Fibonacci: fib(6) = 8
#  Exercises: add (R-type), multi-register forwarding, beq exit condition
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_fibonacci(dut):
    dut._log.info("══ Test 6: Fibonacci fib(6)=8 ════════════════════════")
    dut._log.info("  Trace: (a,b) → (0,1)→(1,1)→(1,2)→(2,3)→(3,5)→(5,8)")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD
    dut.uio_in.value = 0x00
    await do_reset(dut)

    dut._log.info("  Loading program...")
    await load_program(dut, PROG_FIBONACCI)
    await ClockCycles(dut.clk, 200)

    await start_execution(dut)
    dut._log.info("  Executing — waiting for TX_BUSY...")

    cycles = await wait_for_tx(dut, timeout_cycles=200_000)
    dut._log.info(f"  TX_BUSY asserted after {cycles} cycles")

    captured, captured_parity = await capture_tx_word(dut)
    expected_parity = odd_parity(captured)

    log_result(dut, captured, EXPECTED_FIBONACCI)

    assert captured_parity == expected_parity, \
        "FAIL: parity mismatch — serial line corruption"
    assert captured == EXPECTED_FIBONACCI, \
        (f"FAIL: got 0x{captured:08X}, expected 0x{EXPECTED_FIBONACCI:08X}\n"
         f"  Check: beq encoding (0x00018C63), jal -20 (0xFEDFF06F),\n"
         f"         addi x1,x2,0 (0x00010093), addi x2,x4,0 (0x00020113),\n"
         f"         add  x4,x1,x2 (0x00208233)")
    dut._log.info("PASS ✓")


# ═════════════════════════════════════════════════════════════════════════════
#  Test 7 — Reset mid-load: uart_write_addr must clear on reset
#
#  Sends 3 garbage words to contaminate instruction memory, then resets.
#  After reset the write pointer returns to 0, so the second load writes
#  the real program cleanly from address 0, overwriting the garbage.
#  Verifies that reset during load does not permanently corrupt execution.
# ═════════════════════════════════════════════════════════════════════════════
@cocotb.test()
async def test_reset_mid_load(dut):
    dut._log.info("══ Test 7: Reset Mid-Load (write ptr clears) ═════════")

    setup_clock(dut)

    dut.ena.value    = 1
    dut.ui_in.value  = 0xFD
    dut.uio_in.value = 0x00
    await do_reset(dut)

    # ── Phase 1: contaminate with garbage ────────────────────────────────────
    dut._log.info("  Sending 3 garbage instructions to contaminate memory...")
    for i in range(3):
        await uart_send_word(dut, 0xDEADBEEF)
        dut._log.info(f"    Garbage word {i+1} sent")

    # ── Phase 2: reset — must clear uart_write_addr to 0 ─────────────────────
    dut._log.info("  Asserting reset mid-load...")
    await do_reset(dut)
    dut._log.info("  Reset released — write pointer should be 0")

    # ── Phase 3: reload real program from address 0 ───────────────────────────
    dut._log.info("  Reloading accumulator program...")
    await load_program(dut, PROG_ACCUMULATOR)
    await ClockCycles(dut.clk, 200)

    # ── Phase 4: execute and verify ───────────────────────────────────────────
    await start_execution(dut)
    dut._log.info("  Executing — waiting for TX_BUSY...")

    cycles = await wait_for_tx(dut, timeout_cycles=200_000)
    dut._log.info(f"  TX_BUSY asserted after {cycles} cycles")

    captured, captured_parity = await capture_tx_word(dut)
    expected_parity = odd_parity(captured)

    log_result(dut, captured, EXPECTED_ACCUMULATOR)

    assert captured_parity == expected_parity, \
        "FAIL: parity mismatch — serial line corruption"
    assert captured == EXPECTED_ACCUMULATOR, \
        (f"FAIL: got 0x{captured:08X}, expected 0x{EXPECTED_ACCUMULATOR:08X}\n"
         f"  uart_write_addr likely did not clear on reset — garbage instructions\n"
         f"  from phase 1 are still at addresses 0-11 and corrupting execution")
    dut._log.info("PASS ✓ — reset correctly cleared the instruction write pointer")