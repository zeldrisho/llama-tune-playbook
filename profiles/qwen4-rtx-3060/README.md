# Windows CUDA example: Qwen4 on an RTX 3060

**2026-12-28 · Provisional 128K result.** CPU share 0.98 reached **30.31 tok/s median** over three 520-token runs, versus **11.65** and **10.59 tok/s** in the unchanged controls. All three recall checks passed, but available RAM fell to **2,504 MiB**, the controls drifted, and this result predates the fixed coding quality gate. This is one machine's result, not a portable preset.

## Environment

Windows with CUDA; RTX 3060 (12 GiB dedicated VRAM), Core i5-12400F, 32 GB RAM, NVMe SSD. llama.cpp **b13721** (`9835ebd03`) and Windows PowerShell 7.6.11. Model: `unsloth/Qwen4-35B-A3B-GGUF`, **`UD-Q4_K_M`**, revision `3260a77d6f04ad2a5b227b1915b6a1d148140fad`. Both shards were already cached (35.18 GB total). The workload was Pi coding with cached follow-up turns, initially targeting 16,384 tokens per slot and later 131,072.

Normal launch: a Windows Start menu shortcut starts `<llama-dir>\bin\llama-server.exe --models-preset "<llama-dir>\models.user.ini"`; Pi connects on loopback port 9931. For benchmarks, PowerShell launched an offline, one-model router on port 19931 from a preset copy. The benchmark process supplied `LLAMA_MOE_CACHE_DIRECT_IO=1` where noted; it cannot be set in this build's preset. The live preset and shortcut are not part of this profile.

## Research notes

Sources checked on 2026-12-28; external figures are not local results.

- **Engine:** GitHub's [tag ref](https://api.github.com/repos/ggml-org/llama.cpp/git/ref/tags/b13721) matched the executable. Inspected the pinned [server docs](https://github.com/ggml-org/llama.cpp/blob/b13721/tools/server/README.md), [MoE cache docs](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/moe-cache.md), [cache source](https://github.com/ggml-org/llama.cpp/blob/b13721/src/llama-moe-cache.cpp), and [fitter](https://github.com/ggml-org/llama.cpp/blob/b13721/common/common.cpp) via the Contents API. `mmap` can serve pageable experts through direct I/O; the worker's in-graph message is a separate check. [Q8 sparse CUDA flash attention](https://github.com/ggml-org/llama.cpp/pull/33682) is already in this build. Its 128K-context benchmark reported 68 → 122 tok/s on an RTX 5090 Laptop with `IQ4_XS` and full GPU offload, not this setup.
- **Newer build:** [b13747](https://github.com/ggml-org/llama.cpp/releases/tag/b13747) was 26 commits ahead in the [tag comparison](https://github.com/ggml-org/llama.cpp/compare/b13721...b13747). It includes [a fix for early MoE-fit failure](https://github.com/ggml-org/llama.cpp/pull/35961), reproduced on two small Vulkan devices, and [a prompt-cache fix for switching similar conversations](https://github.com/ggml-org/llama.cpp/pull/35898), tested upstream on another model. Both are hypotheses to test on this workload; b13747 was not benchmarked here.
- **Model:** The [model API](https://huggingface.co/api/models/unsloth/Qwen4-35B-A3B-GGUF), [file tree](https://huggingface.co/api/models/unsloth/Qwen4-35B-A3B-GGUF/tree/main?recursive=true), and [discussion API](https://huggingface.co/api/models/unsloth/Qwen4-35B-A3B-GGUF/discussions) expose revision, quant variants (1-bit IQ through BF16), file sizes, and reports. The [Engram guide](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/blob/3260a77d6f04ad2a5b227b1915b6a1d148140fad/engram/README.md) requires a build with [Qwen4 support](https://github.com/ggml-org/llama.cpp/pull/33626) for its `--ple` recipe; b13721 contains that support. No exact minimum release for this full setup was established. `UD-Q4_K_M` shards are **23,664,328,800** and **11,520,258,240** bytes; the second is the n-gram/Engram table. `UD-IQ4_XS` is **20,516,282,464** bytes plus a table of the same size. The [MTP notes](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/blob/3260a77d6f04ad2a5b227b1915b6a1d148140fad/MTP/README.md) say MTP is embedded, with optional standalone MTP and DFlash files listed in the tree. BF16, F16, and F32 `mmproj` files are optional for vision; none was used. [Discussion #84](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/discussions/84) reports poor code with a changed MTP setup, but no root cause was confirmed. Pin revisions and test output when changing drafts or quants.
- **Community reports:** [HF #101](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/discussions/101) (Dec 25, 2026) claimed 22 → 31 tok/s with MoE fitting on a T4 limited to 12 GB, 26 GB free RAM, b13604, `UD-Q4_K_M`, 16K context, thinking off. [HF #64](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/discussions/64) (Dec 9 follow-up) claimed 80–85 tok/s on an RTX 3060 12 GB and 32 GB DDR4 at a configured 128K, but used `GSQ-RCO-IQ3_S` with a different Engram table; prompt depth and build were not given in that follow-up. A [Dec 5 MTP write-up](https://taller.dantehef.dev/11-la-cabeza-mtp-que-llama-cpp-tira.html) reported 79.1 → 107.1 tok/s on 2× RTX 5060 Ti with `UD-IQ3_XXS`, 128K allocated, an 8K prompt and draft depth two, at roughly 1,939 MiB extra VRAM. These suggest experiments, not expected speeds.
- **Storage issue:** [llama.cpp #33945](https://github.com/ggml-org/llama.cpp/issues/33945) (Dec 7) attributed slow `UD-Q3_K_XL` decode to the Engram shard on a spinning disk after a same-config SSD retest: 12–16 → 61 tok/s around 180K prompt depth on a three-GPU CUDA host. This profile already uses NVMe; the issue does not diagnose this machine's slowdown.

## Baselines and startup checks

Use `pwsh.exe` (PowerShell 7) to launch Windows tests, including from WSL. This example's isolated router test used PowerShell 7.6.11.

The historical router preset used the settings below. This is a record, not a recommended config. For the startup checks, a separate single-model server loaded the same cached weights and used the same inference settings, with no vision projector. The existing router config was copied and left untouched.

```ini
parallel = 1
mmproj-auto = false
flash-attn = on
load-mode = mmap
fit-ctx = 16384
moe-cache-fit = true
cache-ram = 512
```

| Configuration | Observed slot context | Startup result |
| --- | ---: | --- |
| llama.cpp defaults | 4,096 | Loaded with four slots; below the target, so not a like-for-like 16K throughput baseline. |
| Saved settings | 16,384 | Loaded with one slot. The MoE fitter said the model did not fit on the device even without experts and left the settings unchanged. Normal fitting then used the 16K floor. |
| Saved settings + `ctx-size = 16384` | 16,384 | The fitter selected all experts for CPU placement. The loaded worker logged a CUDA MoE cache of about 5,095 MiB for 19,216 MiB of host experts. Explicit `mmap` remained in effect. |
| Pinned context, omit `load-mode` | 16,384 | The fitter left it at `auto` because available RAM was insufficient for the host weights plus its safety margin. The loader still reported `mmap` with CPU tensor overrides. Omitting the option did not exercise the in-graph lookup on this run. |

Verbose startup confirmed that both pinned variants populated 2,712 of 3,811 CUDA cache slots during warmup. Available RAM at readiness was about 10.6 GiB with explicit `mmap` and 4.5–4.6 GiB with it omitted across the startup checks. These sequential snapshots were not controlled workload measurements and do not establish a difference in peak RAM or pagefile writes.

The worker log and loaded single-model API metadata agreed on the context. The historical router could show the model's declared maximum before loading and displayed `unsloth/Qwen4-35B-A3B-GGUF:Q4_K_M` in Pi even though it opened the `UD-Q4_K_M` weights. Check the worker log and loaded model metadata, not the label alone.

## Long-context probes

An isolated router on port 19931 loaded the candidate from a preset copy with `--offline --models-max 1 --no-models-autoload` and `LLAMA_MOE_CACHE_DIRECT_IO=1`. Tests stopped if Windows available RAM fell below 1,536 MiB or worker shared GPU memory exceeded its loaded baseline by more than 256 MiB. Each cold prompt was a freshly generated coding fixture (inventory sync fix and generated parser adapters) sized to the target, with marker IDs at the start and end. A cached follow-up asked for both markers to check long-context recall. These were probe runs, not the repeated paired-control benchmark the procedure requires.

| Configuration | Prompt tokens | Cold prefill | Generation | Follow-up prompt+generation | Minimum available RAM | Outcome |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 32K, F16 KV, baseline (3 runs) | about 30,000 | 838 tok/s median | 15.3 tok/s median | 5.55 s | 14.6 GiB | Coding fixture passed 5 tests. |
| 64K, F16 KV | 59,020 | 800 tok/s | 10.8 tok/s | 4.92 s | 14.7 GiB | Recall passed; at most 9.9 system page writes/s. |
| 64K, Q8 KV | 59,021 | 814 tok/s | 12.5 tok/s | 4.67 s | 14.6 GiB | Recall passed; MoE cache about 3,550 MiB. |
| 96K, Q8 KV | 88,446 | 833 tok/s | 11.36 tok/s | 4.91 s | 16.9 GiB | Recall passed; peak dedicated GPU memory 9,318 MiB. |
| 128K, Q8 KV, automatic batch | 117,873 | 555 tok/s | 11.73 tok/s | 4.78 s | 17.6 GiB | Recall passed; fitter reduced to `-b 4096 -ub 4096`. |
| 128K, Q8 KV, batch 8192 | 117,872 | 801 tok/s | 10.40 tok/s | 5.19 s | 17.2 GiB | Recall passed; server-reported prompt+generation time was 28% shorter than the automatic-batch run. |

The tested 128K candidate used one slot, `ctx-size = 131072`, `fit-target = 2048`, Q8 K and V cache, `batch-size = 8192`, and `ubatch-size = 8192`, keeping the historical `mmap`, MoE cache and 512 MiB prompt-cache settings. Its first-shard weights still load `UD-Q4_K_M`. A 32K probe with the default MTP depth of 3 aborted: shared GPU memory reached 948–950 MiB against a 692 MiB baseline and tripped the guard. Depth 1 and 2 were not tested.

## Generation-speed screening

128K remains the deployment target. These 32K screening runs used the same weights, Q8 KV, batch and microbatch 8192, a 2048 MiB fit margin, and fresh ~29K-token prompts. Completed cold runs generated 520 tokens each.

| Load mode | Expert direct I/O | Logged MoE cache | In-graph lookup | Generation | Minimum available RAM |
| --- | --- | ---: | --- | --- | ---: |
| `mmap` (before control) | Forced on | 4,104 MiB | No | 17.19 tok/s median (15.69–17.90, 3 runs) | 16,841 MiB |
| `mmap` | Unset; log showed off | 4,104 MiB | No | Stopped during prefill | 1,438 MiB |
| `mmap` | Forced off | 4,104 MiB | No | Stopped during prefill | 998 MiB |
| `none` | Unset; pinned experts do not use the mmap direct-I/O path | 4,104 MiB | Yes, logged for 8 layers with up to 8 tokens per ubatch | 39.58 and 40.65 tok/s; third run stopped | 1,521 MiB |
| `mmap` (after control) | Forced on | 4,104 MiB | No | 17.47 tok/s median (17.11–18.27, 3 runs) | 16,685 MiB |

The worker logs confirm that forced direct I/O reads unpinned expert uploads from the SSD. Disabling it with `mmap` made available RAM fall below the 1,536 MiB guard before generation, so there is no decode-speed result for that candidate. `none` loaded a 19,549 MiB CUDA host model buffer and enabled in-graph lookup. Its two fast runs started with 23,405 MiB available, but the third fell below the RAM guard and other attempts stopped before completing a run. The pinned result indicates a faster path, not a stable winner. No live settings were changed during these comparisons.

## 128K generation check

At 131,072 tokens per slot, the control used Q8 KV, batch and microbatch 8192, and a 2048 MiB fit margin. Fresh cold prompts were about 112K tokens. The only candidate change was `load-mode = none`; the direct-I/O environment override stayed set but applies only to unpinned `mmap` experts.

- **Control before, `mmap`:** 11.53 and 11.51 tok/s over 520 generated tokens each. A Windows performance-counter sample failed during the third prompt, so there is no three-run median. Available RAM stayed above 17,361 MiB. The worker logged a 2,028.50 MiB MoE cache, SSD-backed expert reads, and no in-graph lookup.
- **Candidate, `none`:** the worker logged a 19,549 MiB CUDA host model buffer, a 2,028.70 MiB MoE cache, and in-graph lookup for eight layers. Available RAM fell from 22,189 MiB at the first sample to 1,231 MiB during load, below the 1,536 MiB guard. No decode speed was measured.
- **Control after, `mmap`:** 11.65 tok/s median (10.98–11.72, three runs of 520 tokens), 837 tok/s median prefill, and 179 s median cold request time. Cached follow-up took 9.70–20.41 s and generated 73–175 tokens. Available RAM stayed above 15,755 MiB; dedicated GPU memory peaked at 9,309 MiB and no system page writes were sampled. The worker logged the same 2,028.50 MiB MoE cache and SSD-backed reads, without in-graph lookup.

The pinned candidate did not clear the memory guard at 128K. The logs show why a layer-offload count alone is misleading: the experts still occupy 19,216 MiB on the host. With `mmap`, misses are handled outside the graph, and unpinned expert reads use the SSD with direct I/O forced on. The logged cache is smaller at 128K than at 32K; the comparison does not isolate how much of the decode slowdown comes from cache capacity versus longer context.

## MoE cache calibration at 128K

A private PowerShell harness collected traces, and WSL Python used the [upstream b13721 tuner's](https://github.com/ggml-org/llama.cpp/blob/b13721/scripts/moe-cache-tune.py) fit and replay functions. To reproduce the calibration protocol, use the [candidate preset](candidate.ini) with automatic MoE fitting replaced by all experts on the CPU (`cpu-moe = true`) and explicit cache size/share as in the table. Run a fresh offline single-model worker per row, with six generation and six batch threads, `LLAMA_MOE_CACHE_DIRECT_IO=1`, and `LLAMA_MOE_CACHE_TRACE` pointed at a distinct private file. Verify the logged 131,072 context and RAM/shared-memory guards (1,536 MiB available and 256 MiB growth). Trace mode disables in-graph lookup. Unload the worker cleanly to flush its cache counters and trace.

Use two `/completion` requests per row with the upstream tuner's short `PROMPT`, prompt caching off, EOS ignored, temperature 0.8 and top-p 0.95. Use seed pairs 1–2, 3–4, …, 11–12 in table order. Generate 2,048 tokens per request for the first row and 512 for the rest. Sum generated tokens and decode milliseconds per row. Use `cache_stats`, `concat_traces`, `fit`, and `replay` from the pinned tuner to fit observed costs, discard a nonphysical fit or residual over 10%, and replay the warm half of the combined trace at sizes within the tested budget. This was a bounded calibration (larger cache capped at 3,072 MiB), not a run of the unmodified tuner CLI. The temporary harness and traces are not published.

| Requested cache | CPU share | Tokens generated | Generation | Minimum available RAM |
| ---: | ---: | ---: | ---: | ---: |
| 1,920 MiB | 0 | 4,096 | 23.34 tok/s | 16,156 MiB |
| 1,920 MiB | 0.50 | 1,024 | 19.11 tok/s | 7,876 MiB |
| 1,920 MiB | 0.95 | 1,024 | 33.43 tok/s | 7,487 MiB |
| 3,072 MiB | 0 | 1,024 | 23.71 tok/s | 16,799 MiB |
| 3,072 MiB | 0.50 | 1,024 | 25.69 tok/s | 8,351 MiB |
| 3,072 MiB | 0.95 | 1,024 | 35.72 tok/s | 7,770 MiB |

The worker logged 1,915.91 and 3,069.99 MiB of allocated cache for the two sizes. At the fixed 3,072 MiB cache request, the comparison over 1,024 generated tokens sent 40,220 misses to the CPU at share 0.95; the SSD reader logged fewer bytes than at share 0. The fitted model was within 2.6% of calibration timings and suggested share 0.98, predicting 40.57 tok/s at 3,072 MiB. That prediction is for a warm cache, not a measured 128K-workload result.

## Provisional CPU-share candidate

Run the [exact candidate preset](candidate.ini) with both pinned shards in the local cache. The control is the same INI with only `moe-cache-cpu-share` removed (default 0). The fitter chose all experts on the CPU, six generation threads and six batch threads, and a 2,030 MiB cache request from 11,253 MiB free VRAM; the allocated cache was 2,028.50 MiB. Keep those settings observable in the logs rather than pinning fitter outputs that were not in the measured preset.

Use three fresh prompts per pass, each about 112K tokens after chat formatting. The synthetic fixture asks for an inventory-sync bug fix from a long code excerpt padded with generated parser adapters, with unique markers near the start and end and enough requested output to reach 520 tokens. The historical follow-up asked for both markers and a regression test in under 80 tokens. The runner used greedy sampling, thinking off, a 520-token maximum, a 420-second request timeout, and the default RAM and shared-GPU-memory guards. Calibration tracing was unset for validation.

For a new comparison with the fixed quality gate and timed short turns:

```powershell
.\scripts\Measure-LlamaRouter.ps1 -BinaryDirectory '<llama-dir>\bin' `
  -Preset '.\profiles\qwen4-rtx-3060\candidate.ini' `
  -Model 'unsloth/Qwen4-35B-A3B-GGUF:Q4_K_M' -MinContext 131072 `
  -PromptFile '<prompt-1.txt>','<prompt-2.txt>','<prompt-3.txt>' `
  -FollowUp 'Write a 20-item review checklist covering the two ticket markers and regression tests.' `
  -Port 19931 -MaxTokens 520 -ShortMaxTokens 160 -TimeoutSeconds 420 -DirectIo
```

The near-full-context candidate changed only CPU share to 0.98. With the same 2,028.50 MiB logged cache and in-graph lookup still off, three fresh ~112K-token prompts each generated 520 tokens. Median decode was 30.31 tok/s (24.71–31.65), median prefill was 838 tok/s, and median cold request time was 154 s. Both markers were recalled in all three cached follow-ups. Dedicated GPU memory peaked at 9,313 MiB, shared GPU memory at 1,042 MiB, and available RAM fell to 2,504 MiB. The system page-write counter peaked at 396 writes/s; it does not isolate pagefile writes. The unchanged after-control finished at 10.59 tok/s median (10.51–10.94, three runs of 520 tokens), versus 11.65 tok/s in the preceding control. The controls drifted, but every candidate run beat every control run. Available RAM in the after-control stayed above 17,434 MiB with no sampled system page writes. Repeat the comparison for a precise speedup estimate and apply the fixed coding quality gate.

## Agent-session reference

On this 128K candidate, one Pi session produced 136–159 token turns at 20–26 tok/s and a 767-token turn at 32 tok/s. Prompt processing accounted for about 40% of request time. The worker logged about 2,030 MiB of MoE cache and a 2,892 MiB compute buffer (batch and microbatch 8,192; fit margin 2,048 MiB). These are session observations, not controlled results. They motivate testing short cached wall time and the prefill/cache tradeoff, rather than inferring agent speed from long decode alone.

## Paired 128K follow-up

The control uses the [128K preset](candidate.ini) with CPU share 0.98. Launch every control and candidate with `-DirectIo` to set `LLAMA_MOE_CACHE_DIRECT_IO=1` for the test process; this is not an INI setting. Test `ubatch-size = 2048`, then `fit-target = 1024`, then embedded MTP (`spec-type = draft-mtp`, `spec-draft-n-max = 1` or `2`). Each variant returns to the same control for all other settings; MTP depths are each compared with MTP off, not stacked on the microbatch or fit change. These option names are from b13721's help and [speculative decoding docs](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/speculative.md).

Primary metric: cached short-turn wall time. Keep batch size 8,192, use three fresh ~112K-token synthetic inventory fixtures per pass, and cap cold and cached output at 520 and 160 tokens. Use greedy sampling and no thinking. Require 1,536 MiB available RAM and at most 256 MiB sustained shared-memory growth. Separately compare loaded shared GPU memory against the controls: reject spill already present at load and do not verify a change with unexplained extra shared usage. The fixed quality score and context checks apply to every completed pass.

The first unchanged control stopped on its third run at **1,533 MiB** available RAM. Its two completed cached turns processed 62 new prompt tokens and generated 160 tokens each: **9.50–9.99 s wall**, **3.40–3.51 s prefill** and **6.02–6.41 s generation**. Cold decode was **26.40–30.64 tok/s** over 520 tokens. These two samples validate the timing path but are not a three-run control or a full quality score.

| Pass | Cached wall s, median (range) | Newly processed tokens (`prompt_n`) | Cached prompt / generation s, median | Cold prefill / decode tok/s, median | Quality | Min RAM MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `ubatch-size = 2048` | 8.29 (7.86–8.91) | 62 | 2.91 / 5.31 | 330 / 31.41 | 0/3 | 3,338 |
| Unchanged control | 9.83 (9.40–10.05) | 62 | 3.40 / 6.41 | 811 / 31.26 | 0/3 | 3,041 |
| `fit-target = 1024` | 8.89 (8.70–8.90) | 61–62 | 3.18 / 5.64 | 859 / 32.40 | 0/3 | 3,135 |
| Unchanged control | 9.64 (9.50–9.66) | 61–62 | 3.44 / 6.03 | 836 / 30.81 | 2/3 | 1,986 |
| MTP depth 1 | — | — | — | — | — | 1,342 |
| Unchanged control (incomplete) | 10.01 (one turn) | 62 | 3.56 / 6.38 | 839 / 24.49 | Incomplete | 3,732 |
| MTP depth 2 | — | — | — | — | — | 1,261 |
| Unchanged control (incomplete) | 12.84 (10.28–15.40; two turns) | 62–583 | 6.34 / 6.42 | 830 / 26.99 | Incomplete | 1,521 |

All recorded short turns generated 160 tokens. The final control hit the RAM guard on run 3; its 583-token prefill reused less of the preceding reply and is not comparable to the 61–62-token prefills. Regrading the saved responses with the expanded edge cases did not change any completed score.

The memory log showed about 1,042 MiB shared near readiness for the controls and smaller fit margin, 370 MiB for the smaller microbatch, and 1,238 MiB around the start of first prefill for both MTP depths. Shared allocations alone do not prove spill; the MTP runs failed the available-RAM guard regardless.

The smaller microbatch increased allocated MoE cache from **2,029 to 4,123 MiB** and cut the CUDA compute buffer from **2,764 to 979 MiB**. It lowered short-turn latency but more than doubled median cold wall time (357 s vs. 156 s in the completed control). Do not keep it on this evidence: the before-control aborted. The smaller fit margin increased the cache to **3,051 MiB** and peak dedicated memory from **9,331 to 10,353 MiB**. **Rejected:** it beat both wall-time ranges, but passed 0/3 quality tasks versus 2/3 after the change was reverted. Both MTP depths were **rejected** by the RAM guard during the first cold prefill. The fitter found no room for a MoE cache with either depth; neither reached decode. The intervening unchanged control was incomplete: its second cold response ended at 196 tokens, below the 500-token floor.

## Before/after and decisions

- **Keep context pinned for these tests.** It lets the fitter proceed and preserves the 128K target; that alone does not establish a speedup.
- **Retest first: CPU share 0.98.** The previous controls without it drifted and the candidate used much more RAM. Repeat the quality-gated comparison when the machine can sustain three valid runs per pass. The earlier batch-size result is also only a probe.
- **Retest for multi-conversation use: `cache-ram = 512` vs. the 8,192 MiB default.** Alternate Pi conversations, check actual reuse and RAM, and hold everything else fixed. The single-conversation benchmark does not answer this.
- **Defer load-mode tests unless headroom changes.** Omitting `load-mode` still used `mmap` on this host; pinning experts failed the RAM guard at 128K. Revisit only with more available RAM or a changed fitter/backend, not by relaxing the guard.
- **Ask before trying another build or quant.** A newer build and `UD-IQ4_XS` remain separate untested candidates and may require downloads. Depth 3 MTP was already rejected at 32K; see the paired follow-up for the shallower depths at 128K.

**Best command:** none verified.
