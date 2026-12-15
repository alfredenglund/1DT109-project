# Baseline — st_emnist_cnn on MiniZed PS

Date: 2026-12-08

## Hardware / toolchain

| Item | Value |
|---|---|
| Board | Avnet MiniZed |
| Device | xc7z007sclg225-1 |
| Board part | em.avnet.com:minized:part0:1.2 |
| Tools | Vivado / Vitis Unified IDE 2025.2 |
| Platform | minized_ps (standalone, ps7_cortexa9_0) |
| stdout | ps7_uart_1, 115200 |
| Compiler | arm-none-eabi-g++ |

## Build

```
-O2 -std=c++17
-fno-rtti -fno-exceptions -fno-threadsafe-statics
-fno-unwind-tables -ffunction-sections -fdata-sections -fmessage-length=0
-DTF_LITE_STATIC_MEMORY -DTF_LITE_DISABLE_X86_NEON -DTF_LITE_USE_CTIME
```

Translation units: 155 (154 TFLM + run_nn.cc)
`_STACK_SIZE` 0x8000, `_HEAP_SIZE` 0x4000

| Section | Bytes |
|---|---|
| text | 720,280 |
| data | 1,780 |
| bss | 58,368 |
| total | 780,428 |

## Functional result

Input `inputs/input_0.h`, true label 18.

| class | host (WSL) | board |
|---|---|---|
| 1 | 0.925781 | 0.925781 |
| 18 | 0.070312 | 0.070312 |
| others | 0.000000 | 0.000000 |

Board matches host on all 36 outputs. Full data: `inference_input0.csv`

## Operator cost

Total 1,076,384 MACs. Full table: `op_macs.csv`

| # | Operator | Output | MACs | % |
|---|---|---|---|---|
| 1 | CONV_2D 3x3 1->16 | 14x14x16 | 28,224 | 2.6 |
| 2 | DW_CONV 3x3 16ch | 14x14x16 | 28,224 | 2.6 |
| 3 | CONV_2D 3x3 16->32 | 14x14x32 | 903,168 | 83.9 |
| 4 | DW_CONV 3x3 32ch | 7x7x32 | 14,112 | 1.3 |
| 5 | CONV_2D 1x1 32->64 | 7x7x64 | 100,352 | 9.3 |
| 7 | FULLY_CONNECTED 64->36 | 36 | 2,304 | 0.2 |

Operator 3: GEMM `A[196x144] x B[144x32]`
input scale 0.20124613 zp -128; weights [32,3,3,16] per-channel symmetric zp 0; output scale 0.59542358 zp -128

## Timing

Not measured.
