# Sparrow

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Upstream Splash](https://img.shields.io/badge/upstream-Splash%201.9.2-1aa874.svg)](https://github.com/incoai/splash/releases/tag/1.9.2)
[![Platform](https://img.shields.io/badge/platform-Apple%20Silicon%20(16GB%20Mac)-black.svg)](#运行要求)

[English](README.md) · **简体中文**

**Sparrow** 是一款专门针对 **16GB 统一内存 Apple Silicon Mac** 深度优化的本地推理引擎与 Web 控制台，面向 **`Qwen4-35B-A3B`** 模型的长上下文日常本地推理——**无需清空后台软件，也能流畅高速运行**。

> **上游致谢与说明**
> - **底层推理引擎**：源自 **[Splash](https://github.com/incoai/splash)**（Apache 2.0 协议），当前已同步至 **`Splash 1.9.2`**；后续上游 Splash 发布新版本时，Sparrow 也会持续同步更新。
> - **前端 Web UI**：零外部依赖的轻量控制与聊天面板（`panel/`，默认英文，支持右上角一键切换简体中文），界面布局参考 **Strata** 设计风格。

---

## 为什么做 Sparrow？只用不到 6 GB 内存，跑出日常可用的高速 35B 推理

大多数在 16GB Mac 上运行 30B+ 本地大模型的方案，都默认你把电脑“清空”——必须先关掉 Chrome、IDE、微信等所有常用软件，否则立刻 OOM 或严重卡顿。

**Sparrow 完全不需要把 16GB 内存全部占满。** 在 `--max-memory 7424M` 预算与 **96K 上下文** 配置下，Sparrow 的实测峰值内存占用仅 **5.75–6.02 GB**（不到整机 16GB 内存的 40%）：

- **短/中等上下文（日常问答、代码、数学推理）· 峰值仅 5.80 GB 内存** → Decode 均速高达 **37.2–38.2 tok/s**（专家命中率 **93.4%**）。
- **16K 长上下文 · 峰值仅 5.75–5.84 GB 内存** → Decode 均速 **26.0–27.5 tok/s**（峰值达 **29.5 tok/s**，同预算下是官方原版 Splash 1.9.2 的 **2.1 倍**）。
- **32K 长上下文 · 峰值仅 5.92–6.01 GB 内存** → Decode 均速 **22.7 tok/s**（峰值 **24.8 tok/s**，是官方原版 Splash 1.9.2 的 **2.5 倍**）。
- **16K–32K 每次 256-token 回复仅读盘约 8.8–9.2 GB**（专家命中率约 **90%**，比原版 Splash 1.9.2 的 38–40 GB/次 **减少 76%–78% SSD 读取**）。

这在实际日常使用中**非常实用**：平时使用 Mac 时，浏览器标签页、编辑器/IDE、终端、聊天软件等往往已经占用大量内存（甚至系统已经进入 `warning` 内存压力和 swap 状态）。Sparrow 专门为这种真实桌面负载设计——为 macOS 与日常软件留出约 **10 GB** 空间的同时，依然能以 **22–29 tok/s** 的可观速度流畅运行 35B MoE 模型与 96K 长上下文。

---

## 公平实测对比：Sparrow 1.9.2 vs. 官方原版 Splash 1.9.2（同模型、同预算）

以下数据均在同一台 **16GB Apple M3 MacBook Air**（macOS 27.0.1，无风扇，后台保持日常应用与 ~10 GB 系统 swap）上连续正面实测，**完全相同的 `Qwen4-35B-A3B`（`AD-IQ2_XS` GGUF）+ DFlash2 草稿模型**，**完全相同的参数**：`--max-memory 7424M --max-context 96K --max-concurrent-requests 1 --language-only`（固定输出 256 token，`temperature=0`，全部通过大海捞针检索；短上下文 ~0.7K 每组 3 轮，16K/32K 每组 2 轮）：

| 引擎与配置 | 上下文 | Decode 常驻专家槽位 | Prefill 均速 (tok/s) | Decode 均速 (tok/s) | 各轮 Decode (tok/s) | 专家命中率 | 单次 256-tok 读盘 | 引擎峰值内存 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **官方原版 Splash 1.9.2（未改动）** | ~0.7K | 1,306 (12.8%) | 199.0 | **13.66** | 13.42 / 13.33 / 14.27 | 53.12% | 34.06 GB | 5.27 GB |
| **Sparrow 1.9.2（`δ=0` 精确路由）** | ~0.7K | **2,644 (25.8%)** | **231.6** *（+16%）* | **19.40** *（+42.0%）* | 18.95 / 19.42 / 19.85 | 77.18% | 18.94 GB *（−44%）* | 5.67–5.68 GB |
| **Sparrow 1.9.2（`δ=0.3` 默认）** | **~0.7K** | **2,644 (25.8%)** | **220.4** *（+11%）* | **28.44** *（2.08×）* | **26.73 / 29.57 / 29.20** | **90.68%** | **8.68 GB** *（−75%）* | **5.67–5.68 GB** |
| **官方原版 Splash 1.9.2（未改动）** | 16K | 1,306 (12.8%) | 324.0 | **12.26** | 12.31 / 12.22 | 51.57% | 38.41 GB | 5.35–5.49 GB |
| **Sparrow 1.9.2（`δ=0` 精确路由）** | 16K | **2,644 (25.8%)** | 294.3 | **15.02** *（+22.5%）* | 17.94 / 12.92 | 73.45% | 22.04 GB *（−43%）* | 5.75–5.84 GB |
| **Sparrow 1.9.2（`δ=0.3` 默认）** | **16K** | **2,644 (25.8%)** | 293.5 | **26.02** *（2.12×）* | **27.22 / 24.92** | **89.47%** | **9.23 GB** *（−76%）* | **5.75–5.84 GB** |
| **官方原版 Splash 1.9.2（未改动）** | 32K | 1,306 (12.8%) | 279.4 | **9.15** | 7.97 / 10.73 | 53.34% | 40.28 GB | 5.53–5.62 GB |
| **Sparrow 1.9.2（`δ=0.3` 默认）** | **32K** | **2,644 (25.8%)** | 254.4 | **22.74** *（2.49×）* | **24.78 / 21.01** | **90.52%** | **8.75 GB** *（−78%）* | **5.92–6.01 GB** |

> **同模型同预算（`7424M / 96K / IQ2_XS`）核心结论**：
> - **常驻专家槽位翻倍（2.02×）**：同为 `7424M` 预算，Sparrow 将 decode 常驻专家槽从原版 `1,306 (12.8%)` 提升至 **`2,644 (25.8%)`**，实际峰值内存仍控制在 **5.67–6.01 GB**（远低于 16GB 整机内存）。
> - **精确路由模式（`δ=0`，与原版输出逐字一致）**：短上下文（~0.7K）下 Decode 提速 **+42.0%**（`13.66 → 19.40 tok/s`，Prefill 反而也快 **+16%**），16K 提速 **+22.5%**（首轮 `17.94`），同时 **减少 43%–44% SSD 读取**。
> - **默认缓存优先模式（`δ=0.3`）**：**短上下文提速 2.08×**（`13.66 → 28.44 tok/s`，连续热缓存代码/数学对话实测达 **37.2–38.2 tok/s**，见下节）、**16K 提速 2.12×**（`12.26 → 26.02 tok/s`）、**32K 提速 2.49×**（`9.15 → 22.74 tok/s`），同时单次 SSD 读盘量暴降 **75%–78%**（从 34–40 GB 降至仅 **8.7–9.2 GB**，大幅减轻 SSD 损耗）。
> - **权衡说明**：在 16K/32K 长文 Prefill 下，由于 Sparrow 缩小了 prefill 分块暂存区（`kPrefillGroupChunks=2`），Prefill 略慢 5%–9%；而在短上下文（~0.7K）下，更大的常驻专家底池反而让 Prefill 提速 **+11%～+16%**。

- **逐字符精确性验证通过**：在 `SPLASH_CACHE_DELTA=0`、`temperature=0`、`--verify-rows all` 条件下连续两轮测试，开启与关闭 `SPLASH_PREFILL_SWAP` 的输出 **100% 逐字符一致**。
- **长文检索稳定性**：全部 14/14 轮测试通过大海捞针检索验证（`needle_ok=true`，零内存审计异常）。

---

## 智商质量验收与短上下文速度：`δ=0` vs. `δ=0.3`（100 题基准实测）

为验证缓存优先路由（`δ=0.3`）是否会影响模型能力，我们在同台 16GB M3 MacBook Air（`Sparrow 1.9.2`，`7424M / 96K / AD-IQ2_XS`，峰值内存同为 `5.80 GB`，`temperature=0`）上连续对跑了 **100 道标准公开基准题**：
- **HumanEval-60**：均匀抽取 60 道 Python 编程题（`reasoning_effort="none"`，独立子进程运行官方单元测试判分）。
- **MATH-500-40**：按难度 Level 1–5 各分层抽取 8 道共 40 题（`reasoning_effort="low"`，`max_tokens=2048`），并对所有自动判错样本逐题人工核验数学等价性。

| 评测集 | 路由配置 | 自动判分 | 人工复核真实得分 | 平均 Decode 速度 | 总耗时 |
|---|---|---:|---:|---:|---:|
| **HumanEval-60**（短上下文代码单测） | `δ=0`（精确） | 51 / 60 (85.0%) | **51 / 60 (85.0%)** | 24.4 tok/s | 525.2 s |
| **HumanEval-60**（短上下文代码单测） | **`δ=0.3`（默认）** | **53 / 60 (88.3%)** | **53 / 60 (88.3%)** | **37.2 tok/s (+52%)** | **340.5 s** |
| **MATH-500-40**（L1–L5，`low` thinking） | `δ=0`（精确） | 37 / 40 (92.5%) | **39 / 40 (97.5%)** | 27.2 tok/s | 810.3 s |
| **MATH-500-40**（L1–L5，`low` thinking） | **`δ=0.3`（默认）** | 35 / 40 (87.5%) | **37 / 40 (92.5%)** | **38.2 tok/s (+40%)** | **615.5 s** |
| **100 题综合总分** | **`δ=0` vs `δ=0.3`** | **88 vs 88 (88.0%)** | **90 vs 90 (90.0%)** | **37–38 tok/s** | **22.3m → 15.9m** |

> **实测结论**：
> - **短/中等上下文速度更快**：没有长上下文 KV 注意力负担时，Sparrow 在 `δ=0.3` 下实测平均解码速度高达 **37.2–38.2 tok/s**（专家命中率 **93.4%**，峰值内存仅 **5.80 GB**）。
> - **`δ=0.3` 对模型能力几乎没有影响**：100 题综合得分完全打平（人工复核 **90/100 vs 90/100**，自动判分 **88/100 vs 88/100**）；代码单测上 `δ=0.3` 甚至略高（`88.3%` vs `85.0%`），仅在极难 L5 长推理数学题上 `δ=0` 保有微小优势（`39/40` vs `37/40`）。
> - **大幅降低 SSD 读盘损耗**：100 题累计 SSD 读取量从 **1,972.5 GB 降至 537.9 GB（−72.7%，少读 1.43 TB）**，SSD 阻塞总时间 `work_ms` 下降 **75%**（`649.3 s → 162.3 s`）。

---

## 针对 16GB 低内存的核心优化机制

Sparrow 在 Splash 1.9.2 原生 Metal 4 算子、DFlash2 推测解码与 SSD 流式 MoE 架构之上，加入了以下面向 16GB Mac 的核心优化（完整原理见 [docs/sparrow-optimizations.md](docs/sparrow-optimizations.md)）：

1. **Prefill↔Decode 1:1 内存复用（`SPLASH_PREFILL_SWAP=1`，阶段 B3）**
   Decode 阶段里约 `463 MiB` 的 prefill 专用暂存区原本处于闲置状态。Sparrow 将极小的 RoPE 表移入 `DecodeArena`，在进入 decode 时释放 prefill 专用缓冲区并 1:1 借给 `ExpertStore` 扩容 decode 专家槽位，使常驻专家从 **2,154 (21.0%) 提升至 2,644 (25.8%)**，**零额外峰值内存**；在 1.9.2 之上继续带来 **+8.5% decode 提速** 与 **−24% 读盘下降**（并修复了高压下的 `ReplyDraft` 竞态保护）。
2. **闲置 Spill 预留回收至 100% 常驻下限（阶段 B2）**
   当 `--max-context` 完全可以常驻 KV Cache 时，跳过不会触发的 KV spill 预留，将全部规划槽位锁定到 100% 常驻 floor，避免 16GB 机器在 macOS `warning` 内存压力下无法弹性扩容。
3. **缓存优先 MoE 路由（`SPLASH_CACHE_DELTA=0.3`，`SPLASH_CACHE_PREDICT=1`）**
   在 Metal MoE 路由核中，仅对已常驻内存的专家在 Top-8 排序时加上微小的 logit 偏置 `δ`，选中后的最终权重仍严格按原始分数计算（完全无偏，且不影响 Prefill）。`δ=0.3` 时命中率约 **90%**，兼顾速度与回答质量；设为 `0` 即完全等价于原版精确路由。
4. **SSD 流式并发与预读上限调优（`cr16-ar8-g2` + `SPLASH_AHEAD_CAP=1`）**
   优化流式并发参数（`kCycleRows=16`、`kAheadReaders=8`、`kPrefillGroupChunks=2`），并将 decode 预读上限设为可配置（默认 `1`，在 16GB Mac 上速度最快且读盘量减少 35%）。
5. **16GB 校准自适应内存预算器与 Strata 风格 Web 面板（`panel/`）**
   - 与引擎采用一致的 macOS `reclaimable` 内存算法，启动前自动计算安全预算，遇到系统内存拒绝时自动按 `256 MiB` 阶梯下调重试；
   - 实时监控引擎内存占用、常驻专家数、命中率、SSD 吞吐、系统内存压力、温度状态与上下文前缀复用；
   - 内置流式对话页面，支持思考过程折叠、实时调参、深/浅色自动切换以及 **英文 / 简体中文** 一键切换。

---

## 运行要求

- **硬件**：Apple Silicon **M3 及以上芯片**（继承自 Splash 的 Metal 4 / MPP 算子），专为 **16GB 统一内存** 优化（同样适用于 24GB+ Mac）。
- **系统**：**macOS 26.4 及以上**。
- **Python**：Python **3.12 / 3.13 / 3.14**。
- **Xcode（仅源码编译需要）**：直接下载 GitHub Releases 预编译包**无需安装 Xcode**。

---

## 快速开始

### 方式一：下载预编译 Release（推荐，无需 Xcode）

1. 前往 [GitHub Releases](https://github.com/YanTianlong-01/sparrow/releases) 下载 `sparrow-v1.9.2-sparrow.1-macos-arm64.tar.gz`。
2. 解压并移除 macOS 隔离标记（社区自签名构建）：
   ```bash
   tar -xzf sparrow-v1.9.2-sparrow.1-macos-arm64.tar.gz
   cd sparrow-v1.9.2-sparrow.1
   xattr -dr com.apple.quarantine .
   ```
3. 启动 Web 控制与聊天面板：
   ```bash
   ./sparrow panel
   ```
   浏览器会自动打开 `http://127.0.0.1:8787`（右上角可随时切换中文界面）。在 **设置与关于** 中填写模型名称或本地 `.gguf` 路径后，点击右上角 **加载** 即可使用。
   *（预编译包首次加载时，`./sparrow` 会自动创建一次本地 `python/` 虚拟环境并安装所需 Python 依赖，无需 Xcode。）*

### 方式二：从源码编译

```bash
git clone https://github.com/YanTianlong-01/sparrow.git
cd sparrow
make -j4 all
./sparrow panel
```

*（若 `xcrun` 找不到 Xcode 的 Metal 工具链，可执行：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer make XCRUN="xcrun --no-cache" -j4 all`。）*

### 方式三：命令行直接启动 OpenAI / Anthropic 兼容 API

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

如需离线加载本地 GGUF 与 DFlash2 草稿模型：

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

---

## 可调环境变量

| 环境变量 | 默认值 | 说明 |
|---|---:|---|
| `SPLASH_CACHE_DELTA` | `0`（CLI）/ `0.3`（面板） | Decode 缓存优先路由偏置 `δ`（`0` = 原版精确，推荐 `0.3`，大于 `0.5` 长回答可能出现重复）。 |
| `SPLASH_CACHE_PREDICT` | `0`（CLI）/ `1`（面板） | 配合 `SPLASH_CACHE_DELTA > 0` 设为 `1`，使预读预测与缓存优先路由保持一致。 |
| `SPLASH_PREFILL_SWAP` | `1` | 阶段 B3：Prefill↔Decode 1:1 内存复用（设为 `0` 可关闭）。 |
| `SPLASH_AHEAD_CAP` | `1` | Decode 预读层数上限（`1` 在 16GB Mac 上速度最快、读盘最少）。 |
| `SPLASH_LAYER_STATS` | `0` | 设为 `1` 可在退出时打印逐层 decode 专家命中统计。 |

---

## 实测与推荐模型（Hugging Face 下载地址）

以上 Sparrow `1.9.2` 全部实测数据均使用下表中的精确模型组合：

| 用途 | 模型与量化版本 | Hugging Face 仓库地址 | 磁盘体积 | 说明 |
|---|---|---|---:|---|
| **主模型（实测推荐）** | `Qwen4-35B-A3B` **`AD-IQ2_XS`** GGUF（需下载同一行的 2 个分片：`00001-of-00002.gguf` 与 `00002-of-00002.gguf`） | [`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF) | 约 22.6 GiB | 16GB Mac 上速度最优（16K Decode **27.5 tok/s**）。如需看图可额外下载同仓库的 `mmproj-Qwen4-35B-A3B-BF16.gguf`（约 861 MiB）；日常纯文本建议加 `--language-only` 以多留专家缓存。 |
| **推测解码草稿模型（提速必备）** | `Qwen4-35B-A3B-DFlash2` | [`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) | 约 754 MiB | 使用 `--model` 启动时引擎会自动拉取；也可下载到本地目录后通过 `--draft-model` 指定离线运行。 |
| **备选标准 GGUF** | `Qwen4-35B-A3B` GGUF（如 `IQ2_XS`、`UD-Q4_K_M` 等） | [`unsloth/Qwen4-35B-A3B-GGUF`](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF) | 视量化而定 | 标准版量化权重，可直接用 `--model unsloth/Qwen4-35B-A3B-GGUF:<VARIANT>` 加载。 |

- **16GB 使用建议**：保持 `--expert-file-cache` **关闭**——在 16GB Mac 存在系统 swap 时，关闭系统页缓存走直接读盘（`F_NOCACHE`）明显更快（实测 `27.56` vs `22.99 tok/s`）。

---

## 上游 Splash 同步机制

Sparrow 完整保留 `incoai/splash` 的 Git 历史，并将所有引擎改动维护为清晰可审阅的补丁（[patches/sparrow-1.9.2.patch](patches/sparrow-1.9.2.patch)）。每当官方 Splash 发布新版本时，仓库的自动化检查工作流会提醒同步，我们将把最新上游改动合入 Sparrow、完成精确性与 16GB 速度回归测试并发布对应新版本。

---

## 开源协议与致谢

本项目基于 **[Apache License 2.0](LICENSE)** 开源，详见 [NOTICE](NOTICE) 与 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)。Sparrow 的各项低内存优化离不开开源社区众多优秀项目与研究者的启发与积累，特此郑重致谢：

- **[incoai/splash](https://github.com/incoai/splash)** *（Apache 2.0）* — 底层核心推理引擎、Metal 4 / MPP 算子、ARC 专家缓存淘汰、SSD 流式专家加载以及 [DFlash2](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2) 推测解码框架。
- **[IPADS-SAI/Mobiinfer-Android](https://github.com/IPADS-SAI/Mobiinfer-Android)** — 启发了 **阶段 B3（`SPLASH_PREFILL_SWAP`）Prefill↔Decode 内存复用**（decode 阶段收回 prefill 专用缓冲扩容专家槽，参考 [PR #92](https://github.com/IPADS-SAI/Mobiinfer-Android/pull/92)），以及跨层预读带宽控制（`SPLASH_AHEAD_CAP`）与逐层未命中统计（`SPLASH_LAYER_STATS`）。
- **[Layr-Labs/mlxfast-qwen4-35b-a3b-engine](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine)** *（Yukon Qwen4-35B-A3B 社区优化赛，如 [#1100](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1100)、[#1123](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1123)、[#1148](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1148)、[#1162](https://github.com/Layr-Labs/mlxfast-qwen4-35b-a3b-engine/pull/1162) 等）* — 启发了大工作区内存复用、KV 预留审计（催生了 **阶段 B2** 闲置 spill 预留回收）以及严格的 `temperature=0` 逐位/逐字符一致性验收纪律。
- **sushi（`--expert-cache-bias`）** — 启发了 **缓存优先 MoE 路由（`SPLASH_CACHE_DELTA` / `SPLASH_CACHE_PREDICT`）**，在 decode 选 Top-8 专家时略微偏向已常驻内存的专家，同时保持选中专家权重完全无偏。
- **[erfanzar/inferrax](https://github.com/erfanzar/inferrax)** — 为专家缓存硬顶、SLRU 与 ARC 淘汰对比、DFlash2 自适应验证深度以及延迟回滚机制的源码核对提供了重要参考。
- **Strata** — 为 Sparrow 独立双语 Web 控制与监控面板（`panel/`）提供了界面视觉布局灵感。
- **模型与量化社区** — 感谢 **Qwen 团队**（[`Qwen/Qwen4-35B-A3B`](https://huggingface.co/Qwen/Qwen4-35B-A3B)）、**AtomicChat**（[`AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF`](https://huggingface.co/AtomicChat/Qwen4-35B-A3B-Uncensored-GGUF)）、**Inco / RadixArk / z-lab**（[`incoai/Qwen4-35B-A3B-DFlash2`](https://huggingface.co/incoai/Qwen4-35B-A3B-DFlash2)）与 **Unsloth**。
