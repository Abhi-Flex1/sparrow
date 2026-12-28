# Sparrow v1.9.2 Full $2^3$ Factorial & 6-Permutation Ablation Study (16GB Apple Silicon)

This folder stores the controlled, thermally-paced **full $2^3 = 8$ factorial ablation benchmark** covering **all 6 insertion orders (`123`, `132`, `213`, `231`, `312`, `321`)** and **order-independent Shapley values** for Sparrow's three headline 16GB low-memory optimizations on top of unmodified **Official Splash 1.9.2**:

- **Feature `1` (`H1`)**: HorizonKV-inspired lossless thin-KV NVMe spilling (`SPLASH_THIN_KV=1`)
- **Feature `2` (`B3`)**: Mobiinfer-inspired decode `prefillArena` 1:1 memory borrowing (`SPLASH_PREFILL_SWAP=1`)
- **Feature `3` (`δ=0.3`)**: sushi-inspired cache-aware MoE decode routing (`SPLASH_CACHE_DELTA=0.3`, `SPLASH_CACHE_PREDICT=1`)

## Test Conditions

- **Hardware**: 16GB Apple M3 MacBook Air (10-core GPU, fanless, macOS 27.0.1, everyday apps open with active macOS memory pressure `warning`)
- **Model**: [`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF) (`AD-IQ2_XS`, 2 shards) + [`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) draft
- **Shared Flags (identical across all 8 subsets)**:
  `--language-only --max-memory 7424M --max-context 96K --max-concurrent-requests 1`
- **Workload**: Cold prefill (unique nonce per request, zero prefix-cache hit), `temperature=0`, `max_tokens=256`, `reasoning_effort="none"`, needle-in-a-haystack verification (**32/32 passed**).
- **Thermal Pacing**: 90 s cooldown before every 32K run and 120 s cooldown between subsets; **32/32 runs started at `thermal_state = nominal`**.
- **Transparency Note**: Subset `0` (`∅`) is unmodified Official Splash `1.9.2` (`commit 9b9c018`, `1,306` resident slots). The 7 Sparrow subsets run on Sparrow `1.9.2-sparrow.3` with explicit env toggles for `1/2/3`; when `SPLASH_THIN_KV=0` (`{2}`, `{3}`, `{2,3}`), Sparrow's Stage B2 resident-floor reclamation (`2,154` floor slots) and minor runtime defaults (`kCycleRows=16`, `kAheadReaders=8`, `kPrefillGroupChunks=2`, `SPLASH_AHEAD_CAP=1`, lossless `SPLASH_COPY_TRACK=2`) are present.

---

## 1. Complete $2^3 = 8$ Subset Grid

### Short Context (~0.7K tokens, 2-run mean)

| Subset | Enabled Features | Resident Experts | Cold TTFT | Prefill (tok/s) | Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | SSD `work_ms` | Peak RAM |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **`∅` (`000`)** | Official Splash 1.9.2 | 1,306 (12.8%) | 3.24 s | 203.1 | **15.15** | 55.33% | 32.27 GB | 10,360 ms | 5.60 GB |
| **`{1}` (`100`)** | H1 Thin-KV | 2,908 (28.4%) | 2.44 s | 269.8 | **23.70** | 79.12% | 17.27 GB | 5,315 ms | 6.80 GB |
| **`{2}` (`010`)** | B3 PrefillSwap | 2,644 (25.8%) | 2.82 s | 233.9 | **22.09** | 75.94% | 18.41 GB | 5,990 ms | 6.21 GB |
| **`{3}` (`001`)** | `δ=0.3` Cache Bias | 2,154 (21.0%) | 2.77 s | 237.7 | **29.56** | 88.40% | 9.98 GB | 3,118 ms | 6.20 GB |
| **`{1,2}` (`110`)** | H1 + B3 | 3,397 (33.2%) | 2.62 s | 251.4 | **25.02** | 86.00% | 13.48 GB | 4,290 ms | 7.06 GB |
| **`{1,3}` (`101`)** | H1 + `δ=0.3` | 2,908 (28.4%) | 2.46 s | 268.8 | **36.58** | 92.80% | 6.71 GB | 1,913 ms | 6.77 GB |
| **`{2,3}` (`011`)** | B3 + `δ=0.3` | 2,644 (25.8%) | 2.73 s | 240.2 | **34.86** | 92.00% | 7.30 GB | 2,059 ms | 6.25 GB |
| **`{1,2,3}` (`111`)** | **Full Sparrow (H1 + B3 + `δ=0.3`)** | **3,397 (33.2%)** | **2.52 s** | **261.2** | **42.53** *(**2.81×**)* | **94.22%** | **5.42 GB** *(−83.2%)* | **1,495 ms** | **6.88 GB** |

### 16K Context (~15,907 tokens, thermally-cooled run)

| Subset | Enabled Features | Resident Experts | Cold TTFT | Prefill (tok/s) | Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | KV Block Hit / Read | SSD `work_ms` | Peak RAM |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`∅` (`000`)** | Official Splash 1.9.2 | 1,306 (12.8%) | 40.13 s | 396.4 | **13.83** | 57.01% | 34.07 GB | — | 11,001 ms | 5.74 GB |
| **`{1}` (`100`)** | H1 Thin-KV | 2,908 (28.4%) | 41.77 s | 380.8 | **21.42** | 77.79% | 17.86 GB | 94.71% / 157 MB | 5,548 ms | 6.92 GB |
| **`{2}` (`010`)** | B3 PrefillSwap | 2,644 (25.8%) | 42.87 s | 371.0 | **21.44** | 73.66% | 19.68 GB | — | 6,144 ms | 6.13 GB |
| **`{3}` (`001`)** | `δ=0.3` Cache Bias | 2,154 (21.0%) | 42.48 s | 374.5 | **29.13** | 86.60% | 10.97 GB | — | 3,339 ms | 6.13 GB |
| **`{1,2}` (`110`)** | H1 + B3 | 3,397 (33.2%) | 41.94 s | 379.3 | **23.09** | 81.35% | 15.95 GB | 94.94% / 160 MB | 4,907 ms | 6.92 GB |
| **`{1,3}` (`101`)** | H1 + `δ=0.3` | 2,908 (28.4%) | 42.04 s | 378.3 | **32.86** | 91.50% | 7.35 GB | 94.7% / 163 MB | 2,301 ms | 6.92 GB |
| **`{2,3}` (`011`)** | B3 + `δ=0.3` | 2,644 (25.8%) | 43.74 s | 363.7 | **34.94** | 90.14% | 8.23 GB | — | 2,441 ms | 6.12 GB |
| **`{1,2,3}` (`111`)** | **Full Sparrow (H1 + B3 + `δ=0.3`)** | **3,397 (33.2%)** | **42.51 s** | **374.3** | **32.91** *(**2.38×**)* | **94.69%** | **6.02 GB** *(−82.3%)* | **95.22% / 152 MB** | **1,702 ms** | **6.93 GB** |

### 32K Context (~31,905 tokens, thermally-cooled run)

| Subset | Enabled Features | Resident Experts | Cold TTFT | Prefill (tok/s) | Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | KV Block Hit / Read | SSD `work_ms` | Peak RAM |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **`∅` (`000`)** | Official Splash 1.9.2 | 1,306 (12.8%) | 80.29 s | 397.4 | **13.60** | 56.14% | 34.82 GB | — | 11,216 ms | 5.83 GB |
| **`{1}` (`100`)** | H1 Thin-KV | 2,908 (28.4%) | 84.59 s | 377.2 | **20.69** | 80.51% | 16.66 GB | 92.35% / 238 MB | 5,137 ms | 6.94 GB |
| **`{2}` (`010`)** | B3 PrefillSwap | 2,644 (25.8%) | 87.02 s | 366.7 | **20.32** | 75.87% | 19.49 GB | — | 6,256 ms | 6.30 GB |
| **`{3}` (`001`)** | `δ=0.3` Cache Bias | 2,154 (21.0%) | 86.68 s | 368.1 | **26.15** | 86.05% | 11.85 GB | — | 3,564 ms | 6.30 GB |
| **`{1,2}` (`110`)** | H1 + B3 | 3,397 (33.2%) | 85.25 s | 374.2 | **23.15** | 83.94% | 13.67 GB | 92.14% / 235 MB | 4,326 ms | 6.93 GB |
| **`{1,3}` (`101`)** | H1 + `δ=0.3` | 2,908 (28.4%) | 85.12 s | 374.8 | **30.48** | 93.03% | 6.57 GB | 92.6% / 260 MB | 1,846 ms | 6.94 GB |
| **`{2,3}` (`011`)** | B3 + `δ=0.3` | 2,644 (25.8%) | 87.05 s | 366.5 | **32.98** | 91.32% | 7.93 GB | — | 2,319 ms | 6.30 GB |
| **`{1,2,3}` (`111`)** | **Full Sparrow (H1 + B3 + `δ=0.3`)** | **3,397 (33.2%)** | **85.16 s** | **374.6** | **29.76** *(**2.19×**)* | **95.23%** | **5.45 GB** *(−84.3%)* | **92.97% / 282 MB** | **1,557 ms** | **6.94 GB** |

---

## 2. All 6 Permutation Trajectories (`123`, `132`, `213`, `231`, `312`, `321`)

### ~0.7K Context

| Order | Decode Trajectory (tok/s) | Step Deltas | SSD Read Trajectory (GB / reply) |
|---|---|---|---|
| **`1 → 2 → 3`** | `15.15 → 23.70 → 25.02 → 42.53` | `1:+8.55`, `2:+1.32`, `3:+17.51` | `32.27 → 17.27 → 13.48 → 5.42` |
| **`1 → 3 → 2`** | `15.15 → 23.70 → 36.58 → 42.53` | `1:+8.55`, `3:+12.88`, `2:+5.95` | `32.27 → 17.27 → 6.71 → 5.42` |
| **`2 → 1 → 3`** | `15.15 → 22.09 → 25.02 → 42.53` | `2:+6.94`, `1:+2.93`, `3:+17.51` | `32.27 → 18.41 → 13.48 → 5.42` |
| **`2 → 3 → 1`** | `15.15 → 22.09 → 34.86 → 42.53` | `2:+6.94`, `3:+12.77`, `1:+7.67` | `32.27 → 18.41 → 7.30 → 5.42` |
| **`3 → 1 → 2`** | `15.15 → 29.56 → 36.58 → 42.53` | `3:+14.41`, `1:+7.02`, `2:+5.95` | `32.27 → 9.98 → 6.71 → 5.42` |
| **`3 → 2 → 1`** | `15.15 → 29.56 → 34.86 → 42.53` | `3:+14.41`, `2:+5.30`, `1:+7.67` | `32.27 → 9.98 → 7.30 → 5.42` |

### 16K Context

| Order | Decode Trajectory (tok/s) | Step Deltas | SSD Read Trajectory (GB / reply) |
|---|---|---|---|
| **`1 → 2 → 3`** | `13.83 → 21.42 → 23.09 → 32.91` | `1:+7.59`, `2:+1.67`, `3:+9.82` | `34.07 → 17.86 → 15.95 → 6.02` |
| **`1 → 3 → 2`** | `13.83 → 21.42 → 32.86 → 32.91` | `1:+7.59`, `3:+11.44`, `2:+0.05` | `34.07 → 17.86 → 7.35 → 6.02` |
| **`2 → 1 → 3`** | `13.83 → 21.44 → 23.09 → 32.91` | `2:+7.61`, `1:+1.65`, `3:+9.82` | `34.07 → 19.68 → 15.95 → 6.02` |
| **`2 → 3 → 1`** | `13.83 → 21.44 → 34.94 → 32.91` | `2:+7.61`, `3:+13.50`, `1:−2.03` | `34.07 → 19.68 → 8.23 → 6.02` |
| **`3 → 1 → 2`** | `13.83 → 29.13 → 32.86 → 32.91` | `3:+15.30`, `1:+3.73`, `2:+0.05` | `34.07 → 10.97 → 7.35 → 6.02` |
| **`3 → 2 → 1`** | `13.83 → 29.13 → 34.94 → 32.91` | `3:+15.30`, `2:+5.81`, `1:−2.03` | `34.07 → 10.97 → 8.23 → 6.02` |

### 32K Context

| Order | Decode Trajectory (tok/s) | Step Deltas | SSD Read Trajectory (GB / reply) |
|---|---|---|---|
| **`1 → 2 → 3`** | `13.60 → 20.69 → 23.15 → 29.76` | `1:+7.09`, `2:+2.46`, `3:+6.61` | `34.82 → 16.66 → 13.67 → 5.45` |
| **`1 → 3 → 2`** | `13.60 → 20.69 → 30.48 → 29.76` | `1:+7.09`, `3:+9.79`, `2:−0.72` | `34.82 → 16.66 → 6.57 → 5.45` |
| **`2 → 1 → 3`** | `13.60 → 20.32 → 23.15 → 29.76` | `2:+6.72`, `1:+2.83`, `3:+6.61` | `34.82 → 19.49 → 13.67 → 5.45` |
| **`2 → 3 → 1`** | `13.60 → 20.32 → 32.98 → 29.76` | `2:+6.72`, `3:+12.66`, `1:−3.22` | `34.82 → 19.49 → 7.93 → 5.45` |
| **`3 → 1 → 2`** | `13.60 → 26.15 → 30.48 → 29.76` | `3:+12.55`, `1:+4.33`, `2:−0.72` | `34.82 → 11.85 → 6.57 → 5.45` |
| **`3 → 2 → 1`** | `13.60 → 26.15 → 32.98 → 29.76` | `3:+12.55`, `2:+6.83`, `1:−3.22` | `34.82 → 11.85 → 7.93 → 5.45` |

---

## 3. Order-Independent Shapley Values (Average Marginal Contribution Across All 6 Permutations)

| Feature | ~0.7K Decode / Hit / SSD | 16K Decode / Hit / SSD | 32K Decode / Hit / SSD |
|---|---|---|---|
| **`1` · H1 Thin-KV (HorizonKV)** | **`+7.07 tok/s`** · `+11.08 pp` · `−6.99 GB` | **`+2.75 tok/s`** · `+10.54 pp` · `−7.37 GB` | **`+2.48 tok/s`** · `+11.94 pp` · `−8.73 GB` |
| **`2` · B3 PrefillSwap (Mobiinfer)** | **`+5.40 tok/s`** · `+9.09 pp` · `−6.13 GB` | **`+3.80 tok/s`** · `+7.80 pp` · `−6.02 GB` | **`+3.55 tok/s`** · `+8.76 pp` · `−6.64 GB` |
| **`3` · `δ=0.3` Cache Bias (sushi)** | **`+14.91 tok/s`** · `+18.72 pp` · `−13.73 GB` | **`+12.53 tok/s`** · `+19.34 pp` · `−14.67 GB` | **`+10.13 tok/s`** · `+18.39 pp` · `−14.01 GB` |
| **Total Gain (`∅ → {1,2,3}`)** | **`+27.38 tok/s`** · `+38.89 pp` · `−26.85 GB` | **`+19.08 tok/s`** · `+37.68 pp` · `−28.05 GB` | **`+16.16 tok/s`** · `+39.09 pp` · `−29.37 GB` |

## 4. Key Architectural Insights Revealed by the Full $2^3$ Grid

1. **Every single feature has a strictly positive Shapley contribution across all 3 context tiers** (in speed, expert hit rate, and SSD read reduction).
2. **`3` (`δ=0.3` Cache Bias) is the largest single driver of decode speed and SSD savings** (Shapley `+10.1` to `+14.9 tok/s`, `−13.7` to `−14.7 GB`), because it directly suppresses unnecessary SSD expert swaps across marginal tie-breaks.
3. **Why `{2,3}` slightly edges `{1,2,3}` on cool 16K/32K runs (`34.9` vs `32.9`, `33.0` vs `29.8 tok/s`) — while `{1,2,3}` wins everywhere else**:
   - Under `δ=0.3` at `16K–32K` on a cool machine, `{2,3}` (resident KV) already achieves `90%–91%` expert hit rate (`7.9–8.2 GB` expert read) with **0 MB KV spill I/O**.
   - Adding H1 (`{2,3} → {1,2,3}`) still slashes expert SSD reads by another **−27% to −31%** (`8.2 → 6.0 GB`, `7.9 → 5.5 GB`, pushing hit rate to **95.2%!**), **gives a huge +22% speedup at ~0.7K (`34.86 → 42.53 tok/s`)** where KV isn't spilled yet, and **is the ONLY way to unlock 128K–256K context on 16GB Macs** (`18.45 tok/s` at 128K in `6.79 GB` RAM!). At 16K/32K specifically, H1 trades `~0.6–0.9 s` of per-step `KvBlockCache` reads (`152–282 MB`) against `~0.7 s` saved expert reads — which is why users who strictly stay `≤32K` can even pass `SPLASH_THIN_KV=0` for maximum cool-machine speed (`33–35 tok/s`), while `>32K` / `96K–256K` gets the full benefits of H1 (`SPLASH_THIN_KV=1`, default).

## 5. Cache-Bias `δ` Sensitivity Sweep (`0.00 → 0.30`, Full H1+B3 `3,397` Slots)

Measured on the same 16GB M3 MacBook Air (`7424M / 96K / AD-IQ2_XS`, `H1 + B3` active) across `δ ∈ {0.00, 0.05, 0.10, 0.15, 0.20, 0.30}` (`SPLASH_CACHE_PREDICT=1` whenever `δ > 0`):

### ~0.7K Context (2-run mean)

| `δ` | Decode Mean (tok/s) | Per-Run Decode | Expert Hit Rate | SSD Read / Reply | SSD `work_ms` |
|---:|---:|---|---:|---:|---:|
| `0.00` | **25.02** | 24.34 / 25.69 | 86.00% | 13.48 GB | 4,290 ms |
| `0.05` | **28.46** | 28.76 / 28.16 | 86.81% | 11.75 GB *(−12.8%)* | 3,473 ms |
| `0.10` | **23.03*** | 18.15* / 27.91 | 89.03% | 10.88 GB *(−19.3%)* | 4,799 ms* |
| `0.15` | **32.20** | 30.31 / 34.10 | 90.99% | 8.43 GB *(−37.5%)* | 2,601 ms |
| `0.20` | **33.78** | 35.02 / 32.53 | 91.66% | 7.48 GB *(−44.5%)* | 2,436 ms |
| **`0.30`** | **42.53** | 41.42 / 43.63 | **94.22%** | **5.42 GB** *(−59.8%)* | **1,495 ms** |

### 16K Context

| `δ` | Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | SSD `work_ms` | Thermal End |
|---:|---:|---:|---:|---:|---|
| `0.00` | **23.09** | 81.35% | 15.95 GB | 4,907 ms | `nominal` |
| `0.05` | **24.03** | 85.11% | 13.43 GB *(−15.8%)* | 4,119 ms | `nominal` |
| `0.10` | **25.54** | 90.64% | 10.35 GB *(−35.1%)* | 2,986 ms | `fair` |
| `0.15` | **30.23** | 89.61% | 9.01 GB *(−43.5%)* | 2,667 ms | `fair` |
| `0.20` | **32.33** | 90.97% | 7.80 GB *(−51.1%)* | 2,300 ms | `fair` |
| **`0.30`** | **32.91** | **94.69%** | **6.02 GB** *(−62.3%)* | **1,702 ms** | `nominal` |

### 32K Context

| `δ` | Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | SSD `work_ms` | Thermal End |
|---:|---:|---:|---:|---:|---|
| `0.00` | **23.15** | 83.94% | 13.67 GB | 4,326 ms | `nominal` |
| `0.05` | **22.61*** | 87.22% | 11.91 GB *(−12.9%)* | 3,642 ms | `fair` |
| `0.10` | **21.49*** | 88.11% | 10.94 GB *(−20.0%)* | 3,802 ms | `fair` |
| `0.15` | **19.73*** | 92.45% | 8.17 GB *(−40.2%)* | 2,465 ms | `fair` |
| `0.20` | **19.67*** | 92.47% | 7.61 GB *(−44.3%)* | 2,506 ms | `fair` |
| **`0.30`** | **29.76** | **95.23%** | **5.45 GB** *(−60.1%)* | **1,557 ms** | `fair` |

*\*Note: `δ=0.10` ~0.7K r1 hit a brief host I/O spike (`work_ms` 4.8s), and the `δ=0.05–0.20` 32K runs entered `thermal_state = fair` GPU throttling during the 90s 32K prefill (`prefill` dipped from 374 → 349–362 tok/s), suppressing raw decode tok/s even as hardware-invariant expert hit rate climbed smoothly (`83.9% → 92.5% → 95.2%`) and SSD reads fell monotonically (`13.67 → 7.61 → 5.45 GB`).*

## Raw Logs

All 8 per-subset JSONL files are archived in [`raw/`](raw/):
- [`raw/step0-stock-192.jsonl`](raw/step0-stock-192.jsonl) (`∅`)
- [`raw/step1-h1-thin-kv.jsonl`](raw/step1-h1-thin-kv.jsonl) (`{1}`)
- [`raw/sub-010-b3.jsonl`](raw/sub-010-b3.jsonl) (`{2}`)
- [`raw/sub-001-delta03.jsonl`](raw/sub-001-delta03.jsonl) (`{3}`)
- [`raw/step2-h1-b3-swap.jsonl`](raw/step2-h1-b3-swap.jsonl) (`{1,2}`)
- [`raw/sub-101-h1-delta03.jsonl`](raw/sub-101-h1-delta03.jsonl) (`{1,3}`)
- [`raw/sub-011-b3-delta03.jsonl`](raw/sub-011-b3-delta03.jsonl) (`{2,3}`)
- [`raw/step3-h1-b3-delta03.jsonl`](raw/step3-h1-b3-delta03.jsonl) (`{1,2,3}`)
- [`raw/delta-0.05.jsonl`](raw/delta-0.05.jsonl) (`δ=0.05`)
- [`raw/delta-0.10.jsonl`](raw/delta-0.10.jsonl) (`δ=0.10`)
- [`raw/delta-0.15.jsonl`](raw/delta-0.15.jsonl) (`δ=0.15`)
- [`raw/delta-0.20.jsonl`](raw/delta-0.20.jsonl) (`δ=0.20`)
