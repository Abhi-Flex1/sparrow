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

- **~5.75–5.85 GB peak RAM** at 16K context → **27.5 tok/s** average decode (**29.5 tok/s** peak), **306–309 tok/s** prefill.
- **~5.92–6.02 GB peak RAM** at 32K context → **21.6 tok/s** average decode, **261 tok/s** prefill.
- **Only ~8.8 GB SSD read per 256-token reply** (~90% MoE expert cache hit rate).

Because Sparrow stays under ~6 GB peak footprint (and explicitly protects macOS headroom even under `warning` memory pressure and active swap), **it is genuinely practical for daily Mac use**: you can keep your browser tabs, editor/IDE, terminals, and messaging apps open while running a 35B MoE model locally at interactive speeds.

---

## Benchmarks: Sparrow vs. Official Splash (16GB MacBook Air M3, Fanless, 10-core GPU)

All benchmarks below were measured on the same **16GB Apple M3 MacBook Air** (macOS 27.0.1, fanless, real desktop background load) running **`Qwen4-35B-A3B` + DFlash2 draft** at **96K context** (`--max-concurrent-requests 1 --language-only`):

| Engine & Configuration | Model | Budget | Context | Resident Experts | Prefill (tok/s) | Decode Mean (tok/s) | Decode Peak (tok/s) | Expert Hit Rate | Peak Engine RAM |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Official Splash 1.8.0 / 1.8.2 (stock)** | MLX 3-bit | `8G` | 16K | ~1,698 (16%) | 273–311 | **10.7–11.2** | 11.5 | ~32–63% | 6.28–6.42 GB |
| **Official Splash 1.8.2 (stock)** *(fails ~63% starts w/ apps open)* | MLX 3-bit | `9G` | 16K | 2,478 (24%) | 299–313 | **13.1–13.8** | 15.1 | ~74% | 7.40 GB |
| **Official Splash 1.8.0 / 1.8.2 (stock)** | MLX 3-bit | `8G` / `9G` | 32K | 16% / 24% | 268–275 | **11.1 / 13.9** | — | — | 6.48 GB (`8G`) |
| Sparrow `1.9.0` + `cb4` *(before Stage B2/B3)* | `IQ2_XS` | `7424M` | 16K / 32K | 1,253 (12%) | 334–348 / 295–317 | **20.2 / 17.6** | 20.7 / 17.8 | 73.3% | 5.87 GB |
| Sparrow `1.9.0` + B2+B3 (`cap=6`) | `IQ2_XS` | `7424M` | 16K | 2,638 (25.0%) | 275.6 | 21.73 | 23.17 | 90.23% | 5.85–5.93 GB |
| Sparrow `1.9.2` (`swap=0`, B3 off) | `IQ2_XS` | `7424M` | 16K | 2,154 (21.0%) | 295.4 | 25.38 | 26.11 | 86.08% | 5.76–5.90 GB |
| **Sparrow `1.9.2` (default, B2+B3, `δ=0.3`, `cap=1`)** | **`IQ2_XS`** | **`7424M`** | **16K** | **2,644 (25.8%)** | **305.7–308.6** | **27.49–27.56** | **29.53** | **89.6–90.3%** | **5.75–5.85 GB** |
| **Sparrow `1.9.2` (default, B2+B3, `δ=0.3`, `cap=1`)** | **`IQ2_XS`** | **`7424M`** | **32K** | **2,644 (25.8%)** | **261.4** | **21.64** | **22.35** | **90.48%** | **5.92–6.02 GB** |

> **Takeaway**: Compared to stock Splash `1.8.x` on the same 16GB M3 MacBook Air (**10.7–11.2 tok/s** at `8G`, or **13.1–13.8 tok/s** at an unstable `9G`), Sparrow `1.9.2` (`7424M`) delivers **~2.0×–2.5× faster decode** (**27.5 tok/s** mean, **29.5 tok/s** peak at 16K; **21.6 tok/s** at 32K) while consuming **0.5–1.6 GB less peak RAM** (**5.75–6.02 GB**) and cutting SSD reads per 256-token reply down to **8.8 GB** (vs. ~88–114 GB total disk I/O on stock Splash `8G`).
> *(Note: Stock Splash rows above used `MLX 3-bit` weights measured earlier on the same Mac, while Sparrow rows use `IQ2_XS` GGUF + Splash 1.9.2 + Sparrow's Stage B2/B3/`cb4` optimizations; the `Sparrow 1.9.0` → `1.9.2 (swap=0)` → `1.9.2 (default)` rows show same-model `IQ2_XS` ablations.)*

- **Bit-exactness verified**: With `SPLASH_CACHE_DELTA=0`, `temperature=0`, and `--verify-rows all`, `SPLASH_PREFILL_SWAP=1` vs `0` produces **100% character-identical** outputs across consecutive multi-turn prompts.
- **Long-context needle retrieval**: 14/14 runs passed needle-in-a-haystack verification (`needle_ok=true`, zero memory audit anomalies).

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
| **Baseline Reference Model** | `Qwen4-35B-A3B` MLX 3-bit (text-only) | [`mlx-community/Qwen4-35B-A3B-3bit-text`](https://huggingface.co/mlx-community/Qwen4-35B-A3B-3bit-text) | ~15 GiB | Used for the official Splash 1.8.x baseline rows above; also supported by Sparrow. |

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
- **Model & Quantization Ecosystem** — **Qwen Team** ([`Qwen/Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)), **AtomicChat** ([`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF)), **Inco / RadixArk / z-lab** ([`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2)), **Unsloth**, and **mlx-community**.
