# Baseline performance — st_emnist_cnn on MiniZed PS

Date: 2026-12-08
Status: PS-only deployment verified. Timing not yet measured.

## 1. Hardware / toolchain

| Item | Value |
|---|---|
| Board | Avnet MiniZed |
| Device | xc7z007sclg225-1 (Zynq-7000 SoC, single-core Cortex-A9) |
| Board part | em.avnet.com:minized:part0:1.2 |
| Tools | Vivado / Vitis Unified IDE 2025.2 |
| Platform component | minized_ps (standalone, ps7_cortexa9_0) |
| stdin/stdout | ps7_uart_1 (UART1, COM6 @ 115200) |
| Compiler | arm-none-eabi-g++ |

## 2. Build configuration

Flags taken from the course `Makefile.include`, not from the tutorial slides
(the slides only specify `-std=c++17`, the include paths and `-O2`).

```
-O2 -std=c++17
-fno-rtti -fno-exceptions -fno-threadsafe-statics
-fno-unwind-tables -ffunction-sections -fdata-sections -fmessage-length=0
-DTF_LITE_STATIC_MEMORY -DTF_LITE_DISABLE_X86_NEON -DTF_LITE_USE_CTIME
```

Sources: 154 TFLM `.cc` files + `run_nn.cc` = 155 translation units.
TFLM sources are globbed from nine directories at depth 1 (mirroring
`Makefile.include`), excluding `*_test.cc` and `*_test_common.cc`. This
excludes `signal/`, `tensorflow/lite/micro/tools/` and `python/` by
construction, which is what Getting Started slide 8 asks for.

Sources are referenced in place from the git repo; nothing is copied into
the Vitis workspace.

### ELF size

| Section | Bytes |
|---|---|
| text | 720,280 |
| data | 1,780 |
| bss | 58,368 |
| **total** | **780,428** |

### Linker script change

`_STACK_SIZE` was raised from `0x2000` (8 KB) to `0x8000` (32 KB), and
`_HEAP_SIZE` from `0x2000` to `0x4000`.

Reason: `run_nn.hh` allocates the 18 KB tensor arena as a stack VLA
(`uint8_t tensor_arena[tensor_arena_size]`), not as a global. The default
8 KB bare-metal stack is smaller than the arena. Output was correct at the
8 KB default — the stack was running into unused DDR without faulting —
but the margin was accidental, not designed.

This is a bare-metal portability gotcha: on a host the same source is safe
because Linux grants an 8 MB stack.

## 3. Functional verification

Input: `st_emnist_cnn/inputs/input_0.h`, true label **18**.

Board output is **identical to the host reference, every line**
(see `inference_input0.csv`):

| class | host (WSL) | board (MiniZed) |
|---|---|---|
| 1 | 0.925781 | 0.925781 |
| 18 | 0.070312 | 0.070312 |
| all others | 0.000000 | 0.000000 |

The model predicts class 1, but the true label is 18 — i.e. the model
misclassifies this input. This is a property of the quantized model and
reproduces exactly on the host, so it is not a porting defect.

Values are int8 softmax steps of 1/256: 237/256 = 0.92578, 18/256 = 0.07031.

## 4. Operator cost (static estimate)

Total: **1,076,384 MACs**. Full table in `op_macs.csv`.

| # | Operator | Output | MACs | % |
|---|---|---|---|---|
| 1 | CONV_2D 3x3 1->16 | 14x14x16 | 28,224 | 2.6 |
| 2 | DW_CONV 3x3 16ch | 14x14x16 | 28,224 | 2.6 |
| **3** | **CONV_2D 3x3 16->32** | **14x14x32** | **903,168** | **83.9** |
| 4 | DW_CONV 3x3 32ch | 7x7x32 | 14,112 | 1.3 |
| 5 | CONV_2D 1x1 32->64 | 7x7x64 | 100,352 | 9.3 |
| 7 | FULLY_CONNECTED 64->36 | 36 | 2,304 | 0.2 |

Operator 3 dominates at 83.9% of all MACs, so it is the accelerator target.

As a GEMM it is `A[196x144] x B[144x32]`.
Quantisation: input scale 0.20124613, zero point -128 (so `input_offset = +128`,
which maps int8 to uint8 exactly); weights `[32,3,3,16]`, per-channel symmetric,
zero point 0; output scale 0.59542358, zero point -128.

Note: TFLM's `integer_ops/conv.h` implements a six-deep loop nest, not
im2col + GEMM. The inner operation is
`acc += filter_val * (input_val + input_offset)`.

## 5. Not yet measured

- Wall-clock latency of `interpreter.Invoke()`
- Per-operator timing on the board
- Transfer time (no accelerator yet)

MACs are a static proxy. Measured time will differ where an operator is
memory-bound rather than compute-bound, and that gap is itself worth
reporting.

Planned: `XTime_GetTime()` (xtime_l.h, 64-bit global timer) for total
latency, and TFLM's `MicroProfiler` for the per-operator breakdown.
`MicroInterpreter` takes a `MicroProfilerInterface*` as its 6th constructor
argument. TFLM's default `micro_time.cc` returns 0 for both
`ticks_per_second()` and `GetCurrentTimeTicks()` on bare metal, so those
need a Zynq implementation before the profiler reports anything.
