# Windows CUDA example: Qwen4 on an RTX 3060

**2026-12-28 · Performance unverified.** These observations are not transferable to another machine, model, or build. Later probes reached 128K context with Q8 KV cache, but they used single runs per configuration without paired controls, so no tuned preset or verified best command is published here.

## Result format

- **Environment:** date, OS/backend, GPU and dedicated VRAM, CPU, RAM, model and quantization, llama.cpp build, workload, and target context.
- **Baselines:** defaults and the saved user settings, including actual context and any load or workload failures.
- **Best command:** the exact verified invocation with private paths replaced by placeholders, or “none verified.”
- **Before/after:** control before, candidate, and control after; report sample counts, medians and spread for cold prompt processing, generation, and cached follow-up, plus memory and real coding task results.
- **Rejected or deferred:** each change and why it did not qualify.

## Environment

Windows with CUDA; RTX 3060 (12 GiB dedicated VRAM), Core i5-12400F, 32 GB RAM, NVMe SSD. llama.cpp **b13721** (`9835ebd03`). The model was Unsloth Qwen4-35B-A3B GGUF, **`UD-Q4_K_M`**. Both GGUF shards were already available (35.18 GB total); the second contains the Engram table. The initial target was 16,384 tokens per slot for Pi coding with warm follow-up turns; the approved target later rose to 131,072. The long-context probes set `LLAMA_MOE_CACHE_DIRECT_IO=1` in the test process because this build cannot set environment variables in a preset.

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

The candidate did not clear the memory guard, so there is no verified faster 128K configuration. The logs show why a layer-offload count alone is misleading: the experts still occupy 19,216 MiB on the host. With `mmap`, misses are handled outside the graph, and unpinned expert reads use the SSD with direct I/O forced on. The logged cache is smaller at 128K than at 32K; the comparison does not isolate how much of the decode slowdown comes from cache capacity versus longer context.

## MoE cache calibration at 128K

A PowerShell harness collected routing traces with the `b13721` server and RAM/shared-memory guards. WSL Python used the matching upstream tuner's fit and replay functions; Windows Python was not needed. All six runs loaded 131,072 tokens per slot with `mmap`, forced expert direct I/O, Q8 KV, and in-graph lookup off. Each ran two short-prompt completions. These are calibration measurements, not near-full-context comparisons; the upstream first run also generates more tokens than the others.

| Requested cache | CPU share | Tokens generated | Generation | Minimum available RAM |
| ---: | ---: | ---: | ---: | ---: |
| 1,920 MiB | 0 | 4,096 | 23.34 tok/s | 16,156 MiB |
| 1,920 MiB | 0.50 | 1,024 | 19.11 tok/s | 7,876 MiB |
| 1,920 MiB | 0.95 | 1,024 | 33.43 tok/s | 7,487 MiB |
| 3,072 MiB | 0 | 1,024 | 23.71 tok/s | 16,799 MiB |
| 3,072 MiB | 0.50 | 1,024 | 25.69 tok/s | 8,351 MiB |
| 3,072 MiB | 0.95 | 1,024 | 35.72 tok/s | 7,770 MiB |

The worker logged 1,915.91 and 3,069.99 MiB of allocated cache for the two sizes. At the fixed 3,072 MiB cache request, the comparison over 1,024 generated tokens sent 40,220 misses to the CPU at share 0.95; the SSD reader logged fewer bytes than at share 0. The fitted model was within 2.6% of calibration timings and suggested share 0.98, predicting 40.57 tok/s at 3,072 MiB. That prediction is for a warm cache, not a measured 128K-workload result.

The near-full-context candidate changed only CPU share to 0.98. With the same 2,028.50 MiB logged cache and in-graph lookup still off, three fresh ~112K-token prompts each generated 520 tokens. Median decode was 30.31 tok/s (24.71–31.65), median prefill was 838 tok/s, and median cold request time was 154 s. Both markers were recalled in all three cached follow-ups. Dedicated GPU memory peaked at 9,313 MiB, shared GPU memory at 1,042 MiB, and available RAM fell to 2,504 MiB. The system page-write counter peaked at 396 writes/s; it does not isolate pagefile writes. The unchanged after-control finished at 10.59 tok/s median (10.51–10.94, three runs of 520 tokens), versus 11.65 tok/s in the preceding control. The controls drifted, but every candidate run beat every control run. Available RAM in the after-control stayed above 17,434 MiB with no sampled system page writes. Repeat the comparison for a precise speedup estimate; a real coding-task check is still pending.

## Before/after and decisions

- **Deferred: pin the context.** The logs confirm that pinning the context lets the MoE fitter proceed; with the context unset it probes before normal fitting reduces the context. A CUDA cache allocation is not proof of in-graph lookup or a speedup.
- **Deferred: remove explicit `mmap`.** The startup A/B confirmed explicit `mmap` was kept, but omitting it also ended up using `mmap` at the available RAM. See the [build's MoE cache notes](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/moe-cache.md) for the CUDA lookup restriction. A performance comparison still needs matched controls and available-RAM and pagefile-write observations; hard faults alone do not identify pagefile writes.
- **Deferred: `cache-ram = 512`.** The binary's help gives an 8,192 MiB default. There is no isolated evidence for the lower limit; compare it with the default while switching Pi conversations to check prompt-cache reuse. Do not attribute the earlier rise from about 0.5 to 10.8 GiB of available RAM to this setting: those were snapshots of different configurations, not an A/B.
- **Deferred: performance and final coding validation.** The historical result was a smoke test: 38 prompt tokens, 21 generated tokens, thinking off, and about 18 generated tokens/s. It was not a near-full-context benchmark. Two long coding-prompt probes on the saved settings were stopped before the first reply. In the retry, Windows had 20,561 MiB available before launch, the worker loaded at 16,384 tokens, and a 15,066-token prompt (before chat formatting) drove available RAM down to 737 MiB, below the 1,536 MiB stop threshold. The Windows page-write counter did not identify writes to the pagefile specifically. The baseline did not complete, so no timed candidate runs or final coding task followed.
- **Provisional: 128K with Q8 KV and batch 8192.** The cold-prefill gain and generation dip are from one run each, with no controls before and after, so they are not a verified speedup. The direct-I/O environment setting must reach the router process. The final candidate still needs repeated control/candidate/control runs and a real coding task.
- **Deferred: MTP draft depth.** The default depth 3 failed the shared-memory guard at 32K. Test depths 1 and 2 against the 128K candidate before keeping them.
- **Deferred: lower-bit weight quantization.** `UD-IQ4_XS` was not downloaded or tested.

**Best command:** none verified.
