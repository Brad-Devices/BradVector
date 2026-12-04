# BradVector RTL — Prototype Guide

This directory contains a **quarantined prototype** of an earlier, narrower
BradVector encoding. It does **not** implement the published ISA in
`isa/BRADVECTOR_ISA.md`: the prototype uses 32-bit instructions with 6-bit
opcodes and 5-bit register fields, so V32–V63 and S32–S255 are unaddressable.
The published register file (256 scalars, 64 × 512-bit vectors, 16 lanes) has
no RTL implementation yet.

## Files

```
verilog/
  bradvector_core.v       quarantined prototype (earlier encoding)
  tb_bradvector_core.v    smoke test: launch/fetch + slot encoding
```

## Overview

`bradvector_core` is a 4-warp wide-vector ALU prototype. It is not a 32-thread
SIMT core: registers are per warp, and the lane mask covers the 8-lane datapath.

| Property | Value |
|---|---|
| Warps | 4 (`NUM_WARPS`) |
| Threads per warp | not modeled (per-warp registers) |
| Registers per warp | 32 (`REGS_PER_WARP`) |
| Vector datapath | 256-bit (`VEC_WIDTH`), 8 × 32-bit integer lanes |
| Scalar register file | 4 × 32 × 32-bit |
| Vector register file | 4 × 32 × 256-bit |
| Scoreboard | depth 16, per warp, per register |
| Fetch | 128-bit packets (4 × 32-bit instructions) |
| Pipeline | Fetch → Decode → Issue → VectorRF → Execute → Writeback |

There is no floating-point hardware. The `OP_VEC_*` opcodes are integer
operations (add, mul, MAC, min, max, compare, abs, neg).

## Instruction encoding (settled)

Each 128-bit fetch packet holds four independent 32-bit words. Every field
lives inside its own word, so slot N can never read bits from slot N+1:

```
[31:26] opcode (6)   [25:21] dst (5)    [20:16] src1 (5)
[15:11] src2 (5)     [10:6]  src3 (5)   [5:1]   predicate reg (5)
[0]     predicate enable
```

There is no immediate field. Memory and branch offsets come from `src2` as a
32-bit register value; `LOGIC` and `SHIFT` use `src3[1:0]` as the function
selector. PC advances by 4 per slot, matching the 4-byte instruction width.

## Interface

```verilog
module bradvector_core (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         enable,
    input  wire [4:0]   warp_id,
    input  wire         launch,
    input  wire [31:0]  launch_pc,
    output wire [31:0]  ifetch_addr,
    input  wire [127:0] ifetch_data,
    input  wire         ifetch_valid,
    output wire         ifetch_ready,
    output wire [31:0]  mem_addr,
    output wire [255:0] mem_wdata,
    input  wire [255:0] mem_rdata,
    output wire         mem_write,
    output wire         mem_read,
    input  wire         mem_ready,
    output wire         busy,
    output wire [7:0]   perf_cnt
);
```

- `launch` / `launch_pc` / `warp_id` — pulse `launch` to activate the selected
  warp at `launch_pc`; without it every warp is inactive on reset and fetch
  never starts.
- `ifetch_*` — instruction fetch: 32-bit address, 128-bit packet.
- `mem_*` — data memory: 32-bit address, 256-bit read/write data.
- `enable` — master run enable.
- `busy` — engine executing.
- `perf_cnt` — low byte of the retired-instruction count.

## Pipeline and hazards

- **Fetch:** round-robin across active warps; a 128-bit packet yields four
  instructions; PC advances by 4 per instruction slot.
- **Issue:** scoreboard-gated; a warp waits only on the registers its
  instruction consumes.
- **Execute:** integer vector ALU, scalar ALU, memory and branch paths.
- **Writeback:** clears scoreboard bits so dependent instructions release.

## Simulate

No vendor primitives are required.

```bash
# Lint/elaborate
iverilog -g2012 -t null rtl/verilog/bradvector_core.v

# Smoke test (expect "PASS: bradvector_core smoke test")
iverilog -g2012 -o /tmp/bv.out \
  rtl/verilog/tb_bradvector_core.v rtl/verilog/bradvector_core.v
vvp /tmp/bv.out
```

The smoke test exercises reset, launch, fetch plumbing and independent
decoding of slot 0 and slot 3. It is not an ISA conformance test — BVRT
remains the software golden reference for BradVector behavior.

## Scope and honesty

- This is a **prototype of an earlier encoding**, not the published BradVector
  ISA and not the production Torox shader core.
- No thread IDs, no floating point, no published-ISA register file.
- Resource utilisation and F_max are not quoted; nothing here is a SHIPPED
  hardware receipt.

See [`../docs/07-rtl.md`](../docs/07-rtl.md) for the full guide.
