# The Prototype RTL Engine

`rtl/verilog/bradvector_core.v` is a **quarantined prototype** of an earlier,
narrower BradVector encoding. It is not an implementation of the published ISA
in [`BRADVECTOR_ISA.md`](../isa/BRADVECTOR_ISA.md): the prototype uses 32-bit
instructions, 6-bit opcodes and 5-bit register fields, so V32–V63 and S32–S255
are unaddressable. The published register file (256 scalar + 64 × 512-bit
vector, 16 lanes, 32 warps/cluster) has **no RTL implementation** in this repo.

Production Torox designs are full-width and ship with Brad Silicon.

## What it implements

| Property | Value |
|---|---|
| Module | `bradvector_core` |
| Style | wide-vector ALU (not per-thread SIMT) |
| Warps | 4 (`NUM_WARPS`) |
| Threads/warp | not modeled — registers are per warp |
| Registers/warp | 32 (`REGS_PER_WARP`) |
| Vector datapath | 256-bit (`VEC_WIDTH`), 8 × 32-bit integer lanes |
| Scalar register file | 4 × 32 × 32-bit |
| Vector register file | 4 × 32 × 256-bit |
| Scoreboard | depth 16, per-warp per-register |
| Fetch queue | 4-deep, 128-bit packets (4 × 32-bit instructions) |
| Pipeline | Fetch → Decode → Issue → VectorRF → Execute → Writeback |

There is no floating-point hardware. Opcodes named for FP in earlier revisions
are integer operations in the current prototype.

## Top-level interface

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

| Port group | Purpose |
|---|---|
| `launch` / `launch_pc` / `warp_id` | activate the selected warp at `launch_pc` |
| `ifetch_*` | 32-bit fetch address, 128-bit instruction packets (4 instructions) |
| `mem_*` | 32-bit address, 256-bit read/write data, read/write strobes |
| `enable` | master run enable |
| `busy` | engine is executing |
| `perf_cnt` | low byte of the retired-instruction count |

Without a `launch` pulse, every warp is inactive on reset and the fetch FSM
never leaves `F_IDLE`.

## Pipeline stages

```
 F ─────► D ─────► Issue ─────► VectorRF ─────► Execute ─────► WB
 fetch    decode   dispatch    register read   ALU / MEM / BR  writeback
 (PC,     (opcode  (warp       (scalar +       (integer ops)   (regfile
  128b     groups)  select,    vector read)                    write)
  packet)           scoreboard)
```

### Fetch (F)

- Round-robin warp selection across the 4 warps
- Fetch FSM: `F_IDLE` → `F_WAIT` → `F_READY`
- 128-bit packet latched (`4 × 32-bit` instructions), one slot consumed at a time
- PC advances by **4** per slot, matching the 4-byte word; only launched
  (active) warps are fetched

### Decode (D)

Each slot is one self-contained 32-bit word; no field crosses a slot boundary:

```
[31:26] opcode (6)   [25:21] dst (5)    [20:16] src1 (5)
[15:11] src2 (5)     [10:6]  src3 (5)   [5:1]   predicate reg (5)
[0]     predicate enable
```

There is no immediate field: memory and branch offsets use `src2` as a
register, and `LOGIC` / `SHIFT` use `src3[1:0]` as the function selector.
No thread field: the prototype addresses registers per warp.

### Issue

- Warp selected for issue; scoreboard checked
- **Scoreboard**: `sb_scalar_rdy` / `sb_vec_rdy`, depth 16, per warp, per
  register. An instruction waiting on a not-ready register is held until the
  producing instruction clears it

### VectorRF

- Vector register read stage (256-bit, per warp)
- Scalar operand read and lane broadcast

### Execute

Execute paths, selected by opcode group:

| Group | Value | Operation |
|---|---|---|
| `OP_VEC_ALU` | `6'h00` | vector integer ALU |
| `OP_VEC_MAC` | `6'h01` | integer multiply-accumulate |
| `OP_VEC_ADD` | `6'h02` | integer add |
| `OP_VEC_MUL` | `6'h03` | integer multiply |
| `OP_VEC_MIN` | `6'h04` | integer min |
| `OP_VEC_MAX` | `6'h05` | integer max |
| `OP_VEC_CMP` | `6'h06` | integer compare |
| `OP_VEC_ABS` | `6'h07` | integer absolute |
| `OP_VEC_NEG` | `6'h08` | integer negate |
| `OP_INT_ADD` | `6'h10` | integer add |
| `OP_INT_SUB` | `6'h11` | integer subtract |
| `OP_INT_MUL` | `6'h12` | integer multiply |
| `OP_INT64_OP` | `6'h13` | 64-bit integer op |
| `OP_LOGIC` | `6'h14` | bitwise logic |
| `OP_SHIFT` | `6'h15` | shifts |
| `OP_GATHER` | `6'h30` | gather load |
| `OP_SCATTER` | `6'h31` | scatter store |
| `OP_LOAD` | `6'h32` | load |
| `OP_STORE` | `6'h33` | store |
| `OP_BRANCH` | `6'h20` | branch |
| `OP_SYNC` | `6'h21` | barrier / sync |

### Writeback (WB)

- Result written to the scalar or vector register file
- Scoreboard bits cleared so dependent instructions can issue

## Warp state

| Register | Purpose |
|---|---|
| `warp_pc[0:3]` | program counter per warp |
| `warp_active[0:3]` | launched/active flag per warp |
| `warp_divergent[0:3]` | warp currently split by control flow (placeholder) |
| `warp_lane_mask[0:3]` | 8-bit participating-lane mask |
| `warp_issue_cnt[0:3]` | outstanding issue count |

## Register files

Two arrays, each `NUM_WARPS × REGS_PER_WARP` entries:

- `scalar_rf` — 32-bit per entry
- `vec_rf` — 256-bit per entry

Every register is addressed as `{warp_id, reg}`. There is no per-thread
register slice in this prototype.

## Simulation and lint

The core is plain Verilog-2001 and requires no vendor primitives.

```bash
# Elaborate
iverilog -g2012 -t null rtl/verilog/bradvector_core.v

# Bundled smoke test (expect "PASS: bradvector_core smoke test")
iverilog -g2012 -o /tmp/bv.out \
  rtl/verilog/tb_bradvector_core.v rtl/verilog/bradvector_core.v
vvp /tmp/bv.out
```

The bundled test checks reset, launch, fetch plumbing and independent
decoding of slot 0 and slot 3 — it is **not** an ISA conformance test.
BVRT remains the software golden reference for BradVector behavior.

## Honest scope

- This is a **prototype of an earlier encoding**, not the production Torox
  shader core and not an implementation of the published BradVector ISA.
- No thread IDs, no floating-point hardware, no published-ISA register file.
- Resource utilisation and F_max are not quoted here; production numbers are a
  Brad Silicon matter.

See also: [Execution model](06-execution-model.md), [ISA reference](../isa/BRADVECTOR_ISA.md), [Platform](09-platform.md).
