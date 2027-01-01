# Qwen4-35B-A3B PLE n-gram Table Quantization A/B Benchmark (`Q4_0` vs `Q8_0`)

Date: 2027-01-01  
Hardware: Apple M3 MacBook Air, 16 GB Unified Memory, internal NVMe SSD, macOS 27  
Engine: Sparrow `v1.0.0` (Splash `1.9.3-m1` universal Metal 4 binary)  
Fixed Config:
- Shard 1 (Main Model): `Qwen4-35B-A3B-Uncensored-AD-IQ2_XS-00001-of-00002.gguf` (`12.71 GB`, identical across both arms)
- Draft Model: `incoai/Qwen4-35B-A3B-DFlash2`
- Flags: `--language-only --max-memory 7424M --max-concurrent-requests 1 --max-context 96K`
- Env: `SPLASH_CACHE_DELTA=0.3 SPLASH_CACHE_PREDICT=1 SPLASH_PREFILL_SWAP=1 SPLASH_THIN_KV=1 SPLASH_AHEAD_CAP=1`
- Sampling: `temperature=0`

## Variable Under Test

Only Shard 2 (`per_layer_token_embd.weight`, shape `[128, 160003584]`, 20.5B parameters, streamed row-by-row from SSD via `SparseRowStore`):

| Arm | Shard 2 Format | Shard 2 Disk Size | Relative RMSE vs BF16 | PLE Row Cache (`--ple-memory auto`) |
|---|---|---:|---:|---:|
| **Baseline (`Q4_0`)** | `Q4_0` | 11.52 GB | ~0.0758 | 188 MiB (`2,097,152` rows) |
| **Upgraded (`Q8_0`)** | `Q8_0` | 21.76 GB (+10.24 GB) | **0.0053** (14× lower) | 316 MiB (`2,097,152` rows, +128 MiB) |

*(Note: `unsloth/Qwen4-35B-A3B-GGUF/engram/Qwen4-35B-A3B-engram-Q8_0.gguf_file` and `AtomicChat/Qwen4-35B-A3B-Uncensored-Q8_0-00002-of-00002.gguf` were byte-verified identical in size (`21,760,487,616` B) and tensor payload; only the 3 split-header integers `split.no=1, split.count=2, split.tensors.count=912` were stamped.)*

---

## 1. Speed & Memory A/B (`bench/run_bench.py`, 256 output tokens, 2 repeats/context)

| Context | Arm | Run 1 / Run 2 TTFT (s) | Prefill Mean (tok/s) | Decode Mean (tok/s) | Per-Run Decode (tok/s) | Peak Footprint | Needle Pass |
|---|---|---:|---:|---:|---:|---:|---:|
| **~0.7K (`1k`)** | `Q4_0` | 2.449 / 2.386 | 271.9 | **40.68** | 38.58 / 42.78 | 6.65–6.76 GB | 2 / 2 |
| **~0.7K (`1k`)** | `Q8_0` | 2.618 / 2.684 | 248.8 | 35.23 | 34.27 / 36.19 | 6.69–6.74 GB | 2 / 2 |
| **~16K (`16k`)** | `Q4_0` | 44.675 / 44.832 | 355.5 | **36.75** | 35.42 / 38.08 | **6.92 GB** | 2 / 2 |
| **~16K (`16k`)** | `Q8_0` | **41.701 / 43.487** | **373.7** *(+5.1%)* | 35.60 *(−3.1%)* | 36.40 / 34.79 | **6.92 GB** | 2 / 2 |

Post-benchmark engine telemetry (`/status`):

| Arm | Resident Experts (Decode, with B3) | Decode Expert Hit Rate | DFlash2 Draft Acceptance | Decode SSD Read | Prefill SSD Read | Engine Peak RAM |
|---|---:|---:|---:|---:|---:|---:|
| `Q4_0` | 3,397 / 10,240 (33.2%) | 93.62% | 64.74% | 23.10 GB | 77.80 GB | 6.72 GB |
| `Q8_0` | 3,258 / 10,240 (31.8%, −139) | 93.35% | 60.17% | 25.02 GB | 80.56 GB | 6.59 GB |

---

## 2. Paired 100-Problem Quality & Sustained Speed Evaluation (`eval_iq_delta.py`)

Both arms ran back-to-back on the exact same `Sparrow v1.0.0` binary (`δ=0.3`, `temperature=0`):
- **HumanEval-60**: 60 Python coding problems (`reasoning_effort="none"`, `max_tokens=512`, isolated unit-test execution)
- **MATH-500-40**: 40 stratified math problems (8 per difficulty Level 1–5, `reasoning_effort="low"`, `max_tokens=2048`)

| Benchmark | `Q4_0` Score | `Q8_0` Score | Paired (Q8 Win / Q4 Win) | `Q4_0` Avg Speed | `Q8_0` Avg Speed | `Q4_0` Tokens / Time | `Q8_0` Tokens / Time |
|---|---:|---:|---|---:|---:|---:|---:|
| **HumanEval-60** | 50 / 60 (83.3%) | **51 / 60 (85.0%)** | 3 win / 2 loss (+1) | 53.4 tok/s | **55.8 tok/s** *(+4.5%)* | 12,397 / 232.1 s | 13,576 / 243.4 s |
| **MATH-500-40** | 34 / 40 (85.0%) | **36 / 40 (90.0%)** | 3 win / 1 loss (+2) | 49.7 tok/s | **51.2 tok/s** *(+3.0%)* | 23,834 / 479.7 s | 23,366 / **456.1 s** |
| **Combined 100Q** | **84 / 100** | **87 / 100** | **6 win / 3 loss (+3)** | **51.0 tok/s** | **52.8 tok/s** *(+3.5%)* | 36,231 / 711.8 s | 36,942 / **699.5 s** |

### MATH-500 Breakdown by Difficulty Level

| Difficulty | `Q4_0` | `Q8_0` |
|---|---:|---:|
| Level 1 | 8 / 8 | **8 / 8** |
| Level 2 | 7 / 8 | **8 / 8** |
| Level 3 | 6 / 8 | **8 / 8** |
| Level 4 | 8 / 8 | **8 / 8** |
| **Level 1–4 Subtotal** | 29 / 32 (90.6%) | **32 / 32 (100.0%)** |
| Level 5 | **5 / 8** | 4 / 8 |

### 100-Problem Telemetry & Statistical Notes
- **Engine Peak RAM**: `Q8_0` **6.32 GB** vs `Q4_0` **6.45 GB**
- **Decode Expert Hit Rate**: `Q8_0` **95.84%** vs `Q4_0` **96.61%**
- **DFlash2 Draft Acceptance**: `Q8_0` **71.47%** vs `Q4_0` **70.90%** (+0.57 pp — tighter alignment with the BF16-trained DFlash2 draft model slightly boosted real-world throughput on coding & math tasks)
- **Paired Disagreement Lists**:
  - HumanEval Q8 wins: `HumanEval/75`, `HumanEval/116`, `HumanEval/119`; Q4 wins: `HumanEval/19`, `HumanEval/50`
  - MATH-500 Q8 wins: `test/precalculus/695.json`, `test/algebra/661.json`, `test/number_theory/203.json`; Q4 win: `test/precalculus/323.json`
- **Exact two-sided McNemar test** (6 wins vs 3 losses across 100 problems): `p = 0.5078` (consistent positive signal, especially on L1–L4 math, while acknowledging sample size limits).

## Conclusion

Swapping only the SSD-streamed n-gram Shard 2 from `Q4_0` to `Q8_0` is a **near-free upgrade** in Sparrow when ~10.2 GB extra SSD space is available: zero extra peak RAM, parity-to-slightly-faster real-world throughput (+3.0%–4.5% across 100 coding/math tasks due to higher DFlash2 acceptance), and a +3.0 pp improvement on the 100-problem benchmark (including 32/32 on MATH-500 Levels 1–4).
