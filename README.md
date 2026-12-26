# Sparrow

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Upstream Splash](https://img.shields.io/badge/upstream-Splash%201.9.2-1aa874.svg)](https://github.com/incoai/splash/releases/tag/1.9.2)
[![Platform](https://img.shields.io/badge/platform-Apple%20Silicon%20(16GB%20Mac)-black.svg)](#requirements)

**English** · [简体中文](README_CN.md)

**Sparrow** is a low-memory local inference engine and Web UI specifically engineered for running **`Qwen4-35B-A3B`** smoothly on **16GB unified-memory Apple Silicon Macs** — without closing your everyday apps.

> **Upstream & Attribution**
> - **Inference Engine**: Derived from **[Splash](https://github.com/incoai/splash)** (Apache 2.0), currently synced to **`Splash 1.9.2`**. Sparrow will continue tracking upstream Splash releases.
> - **Web Control & Chat UI**: Lightweight zero-dependency panel (`panel/`, English default with one-click Chinese toggle) whose visual design is inspired by **Strata**.

---

## Why Sparrow? Real-World Speed Using Under 6 GB of RAM

Most local 30B+ LLM setups expect a nearly empty 16GB Mac — forcing you to quit Chrome, your IDE, and chat apps just to load a model without OOM or swap thrashing.

**Sparrow does not need all 16GB of your memory.** With a `7424M` memory budget and **96K context** enabled, Sparrow's actual measured peak RAM usage is only **5.75–6.02 GB**:

- **~5.80 GB peak RAM** on short/medium prompts (coding & math reasoning) → **37.2–38.2 tok/s** average decode (**93.4%** expert hit rate).
- **~5.75–5.84 GB peak RAM** at 16K context → **26.0–27.5 tok/s** average decode (up to **29.5 tok/s** peak; **2.1× faster** than stock Splash 1.9.2 under the exact same budget).
- **~5.92–6.01 GB peak RAM** at 32K context → **22.7 tok/s** average decode (**24.8 tok/s** peak; **2.5× faster** than stock Splash 1.9.2).
- **Only ~8.8–9.2 GB SSD read per 256-token long-context reply** (~90% MoE expert cache hit rate, **−76% to −78% less SSD wear** than stock Splash 1.9.2's 38–40 GB/reply).

Because Sparrow stays under ~6 GB peak footprint (and explicitly protects macOS headroom even under `warning` memory pressure and active swap), **it is genuinely practical for daily Mac use**: you can keep your browser tabs, editor/IDE, terminals, and messaging apps open while running a 35B MoE model locally at interactive speeds.

---

## Benchmarks: Sparrow 1.9.2 vs. Official Splash 1.9.2 (Same Model, Same Budget)

All runs below were measured back-to-back on the exact same **16GB Apple M3 MacBook Air** (macOS 27.0.1, fanless, ~10 GB active system swap with everyday apps open), running the exact same **`Qwen4-35B-A3B` (`AD-IQ2_XS` GGUF) + DFlash2 draft** under identical flags: `--max-memory 7424M --max-context 96K --max-concurrent-requests 1 --language-only` (256 output tokens, `temperature=0`, 100% needle-in-a-haystack pass; 3 runs for Short ~0.7K, 2 runs each for 16K/32K):

| Engine & Configuration | Context | Resident Experts (Decode) | Prefill Mean (tok/s) | Decode Mean (tok/s) | Per-Run Decode (tok/s) | Expert Hit Rate | SSD Read / Reply | Peak RAM |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Official Splash 1.9.2 (unmodified)** | ~0.7K | 1,306 (12.8%) | 199.0 | **13.66** | 13.42 / 13.33 / 14.27 | 53.12% | 34.06 GB | 5.27 GB |
| **Sparrow 1.9.2 (`δ=0`, bit-exact routing)** | ~0.7K | **2,644 (25.8%)** | **231.6** *(+16%)* | **19.40** *(+42.0%)* | 18.95 / 19.42 / 19.85 | 77.18% | 18.94 GB *(−44%)* | 5.67–5.68 GB |
| **Sparrow 1.9.2 (`δ=0.3`, default)** | **~0.7K** | **2,644 (25.8%)** | **220.4** *(+11%)* | **28.44** *(2.08×)* | **26.73 / 29.57 / 29.20** | **90.68%** | **8.68 GB** *(−75%)* | **5.67–5.68 GB** |
| **Official Splash 1.9.2 (unmodified)** | 16K | 1,306 (12.8%) | 324.0 | **12.26** | 12.31 / 12.22 | 51.57% | 38.41 GB | 5.35–5.49 GB |
| **Sparrow 1.9.2 (`δ=0`, bit-exact routing)** | 16K | **2,644 (25.8%)** | 294.3 | **15.02** *(+22.5%)* | 17.94 / 12.92 | 73.45% | 22.04 GB *(−43%)* | 5.75–5.84 GB |
| **Sparrow 1.9.2 (`δ=0.3`, default)** | **16K** | **2,644 (25.8%)** | 293.5 | **26.02** *(2.12×)* | **27.22 / 24.92** | **89.47%** | **9.23 GB** *(−76%)* | **5.75–5.84 GB** |
| **Official Splash 1.9.2 (unmodified)** | 32K | 1,306 (12.8%) | 279.4 | **9.15** | 7.97 / 10.73 | 53.34% | 40.28 GB | 5.53–5.62 GB |
| **Sparrow 1.9.2 (`δ=0.3`, default)** | **32K** | **2,644 (25.8%)** | 254.4 | **22.74** *(2.49×)* | **24.78 / 21.01** | **90.52%** | **8.75 GB** *(−78%)* | **5.92–6.01 GB** |

> **Summary of Fair Same-Model / Same-Budget Gains (`7424M / 96K / IQ2_XS`)**:
> - **2.02× more resident decode experts** (`1,306 → 2,644` slots, `12.8% → 25.8%`) within the exact same `7424M` budget (peak RAM stays **5.67–6.01 GB**).
> - **Bit-exact mode (`δ=0`)**: **+42.0% faster decode at short context** (`13.66 → 19.40 tok/s`, +16% faster prefill too) and **+22.5% at 16K** (`12.26 → 15.02 tok/s`, first run `17.94`), cutting SSD reads by **−43% to −44%** with **zero output difference**.
> - **Default mode (`δ=0.3`)**: **2.08× faster at ~0.7K** (`13.66 → 28.44 tok/s`, reaching **37.2–38.2 tok/s** when warmed across continuous coding/math sessions below), **2.12× faster at 16K** (`12.26 → 26.02 tok/s`), and **2.49× faster at 32K** (`9.15 → 22.74 tok/s`), while cutting decode SSD reads by **−75% to −78%** (**~4.0×–4.6× less SSD wear**).
> - **Trade-off**: On 16K/32K long prefill, Sparrow is ~5–9% slower than unmodified Splash 1.9.2 due to smaller prefill chunk grouping (`kPrefillGroupChunks=2`); on short prompts (~0.7K), Sparrow's larger floor cache actually makes prefill **+11% to +16% faster**.

- **Bit-exactness verified**: With `SPLASH_CACHE_DELTA=0`, `temperature=0`, and `--verify-rows all`, `SPLASH_PREFILL_SWAP=1` vs `0` produces **100% character-identical** outputs across consecutive multi-turn prompts.
- **Long-context needle retrieval**: 14/14 runs passed needle-in-a-haystack verification (`needle_ok=true`, zero memory audit anomalies).

---

## Quality & Short-Context Speed: `δ=0` vs. `δ=0.3` (100-Problem Benchmark)

To verify that cache-aware routing (`δ=0.3`) preserves model intelligence while accelerating real workloads, we evaluated **100 standard benchmark problems** back-to-back on the exact same `Sparrow 1.9.2` (`7424M / 96K / AD-IQ2_XS`, peak RAM `5.80 GB`, `temperature=0`):
- **HumanEval-60**: 60 evenly sampled Python coding problems (`reasoning_effort="none"`, graded by isolated unit-test execution).
- **MATH-500-40**: 40 stratified math problems across Levels 1–5 (8 per level, `reasoning_effort="low"`, `max_tokens=2048`), with every mismatch manually audited for mathematical equivalence.

| Benchmark | Routing (`δ`) | Auto-Graded | Manually Audited | Avg Decode Speed | Total Time |
|---|---|---:|---:|---:|---:|
| **HumanEval-60** *(coding, short context)* | `δ=0` (exact) | 51 / 60 (85.0%) | **51 / 60 (85.0%)** | 24.4 tok/s | 525.2 s |
| **HumanEval-60** *(coding, short context)* | **`δ=0.3` (default)** | **53 / 60 (88.3%)** | **53 / 60 (88.3%)** | **37.2 tok/s (+52%)** | **340.5 s** |
| **MATH-500-40** *(L1–L5, `low` thinking)* | `δ=0` (exact) | 37 / 40 (92.5%) | **39 / 40 (97.5%)** | 27.2 tok/s | 810.3 s |
| **MATH-500-40** *(L1–L5, `low` thinking)* | **`δ=0.3` (default)** | 35 / 40 (87.5%) | **37 / 40 (92.5%)** | **38.2 tok/s (+40%)** | **615.5 s** |
| **Combined 100-Problem Total** | **`δ=0` vs `δ=0.3`** | **88 vs 88 (88.0%)** | **90 vs 90 (90.0%)** | **37–38 tok/s** | **22.3m → 15.9m** |

> **Key Takeaways**:
> - **Faster on short/medium prompts**: Without long-context KV/attention overhead, Sparrow reaches **37.2–38.2 tok/s** average decode at `δ=0.3` (**93.4%** expert hit rate, still only **5.80 GB** peak RAM).
> - **Virtually zero intelligence impact at `δ=0.3`**: Overall accuracy across all 100 problems is **tied (`90/100` vs `90/100` audited; `88/100` vs `88/100` auto-graded)** — `δ=0.3` scored slightly higher on HumanEval coding (`88.3%` vs `85.0%`) while `δ=0` kept a small edge on Level-5 long-chain math (`39/40` vs `37/40`).
> - **Massive SSD savings**: Across those 100 requests, `δ=0.3` cut total SSD reads from **1,972.5 GB → 537.9 GB (−72.7%, saving 1.43 TB)** and reduced SSD stall time (`work_ms`) by **−75%** (`649.3 s → 162.3 s`).

---

## Low-Memory Optimizations Over Upstream Splash

Sparrow builds directly on Splash 1.9.2's Metal 4 kernels, DFlash2 speculative decoding, and SSD-streamed MoE architecture, adding targeted optimizations for 16GB Macs (see [docs/sparrow-optimizations.md](docs/sparrow-optimizations.md) for full details):

1. **Prefill↔Decode 1:1 Memory Borrowing (`SPLASH_PREFILL_SWAP=1`, Stage B3)**
   During decode, large prefill-only scratch buffers (`~463 MiB`) sit idle. Sparrow releases prefill-only buffers (keeping tiny RoPE tables in `DecodeArena`) and lends that exact budget 1:1 to `ExpertStore` as decode-only elastic expert slots — lifting resident decode experts from **2,154 (21.0%) → 2,644 (25.8%)** with **zero extra peak RAM**, cutting decode SSD reads by **−24%** and boosting decode speed by **+8.5%** on top of 1.9.2 (while guarding `ReplyDraft` under macOS memory pressure).
2. **Spill-Reserve Reclamation to Resident Floor (Stage B2)**
   When `--max-context` fits entirely in resident KV cache, Sparrow skips unused KV spill reservations and locks **100% of planned expert slots into the resident floor** so macOS `warning` memory pressure on 16GB Macs never starves the expert cache.
3. **Cache-Aware MoE Decode Routing (`SPLASH_CACHE_DELTA=0.3`, `SPLASH_CACHE_PREDICT=1`)**
   In the Metal MoE routing kernel, experts already resident in unified memory receive a small logit tie-break bonus `δ` during top-8 selection while keeping final softmax/gating weights **100% unbiased** (prefill is untouched). At `δ=0.3`, decode expert hit rate reaches **~90%**, slashing SSD reads without degrading quality. Set `δ=0` anytime for bit-exact upstream routing.
4. **SSD-Streaming & Read-Ahead Tuning (`cr16-ar8-g2` + `SPLASH_AHEAD_CAP=1`)**
   Tuned cycle rows (`16`), read-ahead threads (`8`), prefill chunk grouping (`2`), and decode read-ahead cap (`1`, matching 1.9.2's behavior while remaining configurable via `SPLASH_AHEAD_CAP`).
5. **16GB-Calibrated Auto Memory Budgeter & Strata-Inspired Web UI (`panel/`)**
   - Estimates macOS `reclaimable` memory identically to Splash's `MemoryGovernor`, automatically picks a safe `--max-memory` budget, and steps down in `256 MiB` increments if macOS refuses startup headroom.
   - Real-time monitoring of engine RAM vs budget, resident expert slots, decode hit rate, SSD read rate, macOS memory pressure, thermal state, context fill, and prefix cache reuse.
   - Built-in local Chat UI with streaming reasoning trace, adjustable `δ` / reasoning effort, Dark/Light theme, and **English / 简体中文** toggle (English default).

---

## Requirements

- **Hardware**: Apple Silicon **M3 or newer** (Metal 4 / MPP kernels inherited from Splash), designed for **16GB unified memory** (also works on 24GB+ Macs).
- **OS**: **macOS 26.4 or later**.
- **Python**: Python **3.12, 3.13, or 3.14** (for the launcher and Web UI).
- **Xcode (Source Build Only)**: Required only if compiling C++/Metal kernels from source. **Not required** if using a prebuilt GitHub Release tarball.

---

## Quick Start

### Option A: Prebuilt Release (Recommended — No Xcode Needed)

1. Download `sparrow-v1.9.2-sparrow.1-macos-arm64.tar.gz` from [GitHub Releases](https://github.com/YanTianlong-01/sparrow/releases).
2. Extract and remove macOS quarantine attribute (unsigned community build):
   ```bash
   tar -xzf sparrow-v1.9.2-sparrow.1-macos-arm64.tar.gz
   cd sparrow-v1.9.2-sparrow.1
   xattr -dr com.apple.quarantine .
   ```
3. Launch the Web Control & Chat Panel:
   ```bash
   ./sparrow panel
   ```
   Your browser will open `http://127.0.0.1:8787`. Open **Settings** to confirm your model (Hugging Face ID or local `.gguf` path), then click **Load**.
   *(On first run of a prebuilt release, `./sparrow` automatically creates a local `python/` virtualenv and installs `install/requirements.txt` once.)*

### Option B: Build from Source

```bash
git clone https://github.com/YanTianlong-01/sparrow.git
cd sparrow
make -j4 all
./sparrow panel
```

*(If `xcrun` fails to locate the Metal toolchain inside Xcode, run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer make XCRUN="xcrun --no-cache" -j4 all`.)*

### Option C: CLI Direct Serve (OpenAI & Anthropic Compatible API)

Using Hugging Face auto-download (automatically fetches the matching DFlash2 draft):

```bash
SPLASH_CACHE_DELTA=0.3 SPLASH_CACHE_PREDICT=1 \
./sparrow serve \
  --model unsloth/Qwen4-35B-A3B-GGUF:IQ2_XS \
  --language-only \
  --max-memory 7424M \
  --max-concurrent-requests 1 \
  --max-context 96K \
  --port 8000
```

Or serving local GGUF + local DFlash2 draft offline:

```bash
SPLASH_CACHE_DELTA=0.3 SPLASH_CACHE_PREDICT=1 \
./sparrow serve \
  --model-dir /path/to/Qwen4-35B-A3B-IQ2_XS-00001-of-00002.gguf \
  --model Qwen4-35B-A3B \
  --draft-model /path/to/dflash2-draft \
  --language-only \
  --max-memory 7424M \
  --max-concurrent-requests 1 \
  --max-context 96K \
  --port 8000
```

Connect any OpenAI- or Anthropic-compatible client (Claude Code, OpenCode, Codex, Cursor, etc.) to:
- OpenAI Base URL: `http://127.0.0.1:8000/v1`
- Anthropic Base URL: `http://127.0.0.1:8000`

---

## Tunable Environment Variables

| Variable | Default | Description |
|---|---:|---|
| `SPLASH_CACHE_DELTA` | `0` (CLI) / `0.3` (Panel) | Logit bonus for resident experts during decode routing (`0` = exact upstream, `0.3` recommended, `>0.5` may increase repetition on long outputs). |
| `SPLASH_CACHE_PREDICT` | `0` (CLI) / `1` (Panel) | Set to `1` alongside `SPLASH_CACHE_DELTA > 0` so read-ahead prediction matches cache-aware routing. |
| `SPLASH_PREFILL_SWAP` | `1` | Stage B3 prefill-scratch ↔ decode expert-cache 1:1 memory borrowing (`0` to disable). |
| `SPLASH_AHEAD_CAP` | `1` | Max decode read-ahead layers (`1` is fastest and lowest SSD wear on 16GB Macs). |
| `SPLASH_LAYER_STATS` | `0` | Set to `1` to log per-layer decode expert miss/hit statistics on shutdown. |

---

## Tested & Recommended Models (Hugging Face)

All Sparrow `1.9.2` benchmarks above were measured with the exact models below:

| Role | Model / Variant | Hugging Face Repo | Disk Size | Notes |
|---|---|---|---:|---|
| **Target Model (Tested & Recommended)** | `Qwen4-35B-A3B` **`AD-IQ2_XS`** GGUF (2 shards: `...-00001-of-00002.gguf` & `...-00002-of-00002.gguf`) | [`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF) | ~22.6 GiB | Fastest decode on 16GB Macs (`27.5 tok/s` @ 16K). Optional `mmproj-Qwen4-35B-A3B-BF16.gguf` (~861 MiB) for vision; use `--language-only` for text-only to maximize resident experts. |
| **Speculative Draft Model (Required for top speed)** | `Qwen4-35B-A3B-DFlash2` | [`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) | ~754 MiB | Auto-selected when using `--model`, or download locally and pass via `--draft-model`. |
| **Alternative GGUF (Official/Unsloth)** | `Qwen4-35B-A3B` GGUF (`IQ2_XS` / `UD-Q4_K_M`, etc.) | [`unsloth/Qwen4-35B-A3B-GGUF`](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | varies | Standard non-abliterated GGUF quantizations; works directly with `--model unsloth/Qwen4-35B-A3B-GGUF:<VARIANT>`. |

- **Tip**: Leave `--expert-file-cache` **off** on 16GB Macs — under active macOS swap, direct uncached reads (`F_NOCACHE`) outperformed OS page cache (`27.56` vs `22.99 tok/s`).

---

## Upstream Splash Sync Policy

Sparrow preserves upstream `incoai/splash` Git history and maintains its engine changes as a clean, auditable diff ([patches/sparrow-1.9.2.patch](patches/sparrow-1.9.2.patch)). When Splash releases a new version:

1. Automated weekly workflow checks `incoai/splash` releases and opens a tracking issue.
2. Sparrow rebases/merges the latest Splash tag, re-verifies `temperature=0` bit-exactness (`--verify-rows all`), re-runs 16K/32K 16GB benchmarks, and tags `v<splash-version>-sparrow.1`.

---

## License & Acknowledgments

Sparrow is licensed under the **[Apache License 2.0](LICENSE)** (see [NOTICE](NOTICE) and [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)). We deeply appreciate the open-source projects and researchers whose code, benchmarks, and architectural insights made Sparrow possible:

- **[incoai/splash](https://github.com/incoai/splash)** *(Apache 2.0)* — The core inference engine, Metal 4 / MPP kernels, ARC `SlotRecycler`, SSD-streamed `ExpertStore`, and [DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) speculative decoding integration.
- **[IPADS-SAI/Mobiinfer-Android](https://github.com/IPADS-SAI/Mobiinfer-Android)** — Inspired **Stage B3 (`SPLASH_PREFILL_SWAP`)** prefill↔decode memory borrowing (reclaiming prefill-only buffers for decode expert slots, inspired by [PR #92](https://github.com/IPADS-SAI/Mobiinfer-Android/pull/92)), as well as our cross-layer decode prefetch capping (`SPLASH_AHEAD_CAP`) and per-layer miss diagnostics (`SPLASH_LAYER_STATS`).
- **[Layr-Labs/mlxfast-qwen4-35b-a3b-engine](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine)** *(Yukon Qwen4-35B-A3B benchmark community, e.g. [#1100](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1100), [#1123](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1123), [#1148](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1148), [#1162](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1162))* — Inspired workspace/scratch memory reuse, KV reservation auditing (leading to **Stage B2** spill-reserve reclamation), and strict `temperature=0` bit-exactness verification discipline.
- **sushi (`--expert-cache-bias`)** — Inspired our **cache-aware MoE decode routing (`SPLASH_CACHE_DELTA` / `SPLASH_CACHE_PREDICT`)**, adding a small selection-time logit bonus for experts already resident in unified memory while keeping selected weights unbiased.
- **[erfanzar/inferrax](https://github.com/erfanzar/inferrax)** — Informed our comparative auditing of hard expert-cache ceilings, SLRU vs. ARC cache eviction, DFlash2 adaptive verification width, and deferred speculative rollback.
- **Strata** — Visual design inspiration for Sparrow's standalone bilingual Web Control & Chat Panel (`panel/`).
- **Model & Quantization Ecosystem** — **Qwen Team** ([`Qwen/Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)), **AtomicChat** ([`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF)), **Inco / RadixArk / z-lab** ([`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2)), and **Unsloth**.
