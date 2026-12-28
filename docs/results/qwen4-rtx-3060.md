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

| Configuration | Prompt tokens | Cold prefill | Generation | Cached follow-up | Minimum available RAM | Outcome |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| 32K, F16 KV, baseline (3 runs) | about 30,000 | 838 tok/s median | 15.3 tok/s median | 5.57 s | 14.6 GiB | Coding fixture passed 5 tests. |
| 64K, F16 KV | 59,020 | 800 tok/s | 10.8 tok/s | 4.98 s | 14.7 GiB | Recall passed; at most 9.9 system page writes/s. |
| 64K, Q8 KV | 59,021 | 814 tok/s | 12.5 tok/s | 4.69 s | 14.6 GiB | Recall passed; MoE cache about 3,550 MiB. |
| 96K, Q8 KV | 88,446 | 833 tok/s | 11.36 tok/s | 4.95 s | 16.9 GiB | Recall passed; peak dedicated GPU memory 9,318 MiB. |
| 128K, Q8 KV, automatic batch | 117,873 | 555 tok/s | 11.73 tok/s | 4.82 s | 17.6 GiB | Recall passed; fitter reduced to `-b 4096 -ub 4096`. |
| 128K, Q8 KV, batch 8192 | 117,872 | 801 tok/s | 10.40 tok/s | 5.23 s | 17.2 GiB | Recall passed; cold request took 28% less wall time than the automatic-batch run. |

The tested 128K candidate used one slot, `ctx-size = 131072`, `fit-target = 2048`, Q8 K and V cache, `batch-size = 8192`, and `ubatch-size = 8192`, keeping the historical `mmap`, MoE cache and 512 MiB prompt-cache settings. Its first-shard weights still load `UD-Q4_K_M`. A 32K probe with the default MTP depth of 3 aborted: shared GPU memory reached 948–950 MiB against a 692 MiB baseline and tripped the guard. Depth 1 and 2 were not tested.

## Before/after and decisions

- **Deferred: pin the context.** The logs confirm that pinning the context lets the MoE fitter proceed; with the context unset it probes before normal fitting reduces the context. A CUDA cache allocation is not proof of in-graph lookup or a speedup.
- **Deferred: remove explicit `mmap`.** The startup A/B confirmed explicit `mmap` was kept, but omitting it also ended up using `mmap` at the available RAM. See the [build's MoE cache notes](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/moe-cache.md) for the CUDA lookup restriction. A performance comparison still needs matched controls and available-RAM and pagefile-write observations; hard faults alone do not identify pagefile writes.
- **Deferred: `cache-ram = 512`.** The binary's help gives an 8,192 MiB default. There is no isolated evidence for the lower limit; compare it with the default while switching Pi conversations to check prompt-cache reuse. Do not attribute the earlier rise from about 0.5 to 10.8 GiB of available RAM to this setting: those were snapshots of different configurations, not an A/B.
- **Deferred: performance and final coding validation.** The historical result was a smoke test: 38 prompt tokens, 21 generated tokens, thinking off, and about 18 generated tokens/s. It was not a near-full-context benchmark. Two long coding-prompt probes on the saved settings were stopped before the first reply. In the retry, Windows had 20,561 MiB available before launch, the worker loaded at 16,384 tokens, and a 15,066-token prompt (before chat formatting) drove available RAM down to 737 MiB, below the 1,536 MiB stop threshold. The Windows page-write counter did not identify writes to the pagefile specifically. The baseline did not complete, so no timed candidate runs or final coding task followed.
- **Provisional: 128K with Q8 KV and batch 8192.** This is the configuration placed in the local preset after the probes. The cold-prefill gain and generation dip are from one run each, with no controls before and after, so they are not a verified speedup. The direct-I/O environment setting must reach the router process; setting it only for an isolated shell does not affect a shortcut launched elsewhere. The final candidate still needs repeated control/candidate/control runs and a real coding task.
- **Deferred: MTP draft depth.** The default depth 3 failed the shared-memory guard at 32K. Test depths 1 and 2 against the 128K candidate before keeping them.
- **Deferred: lower-bit weight quantization.** `UD-IQ4_XS` was not downloaded or tested.

**Best command:** none verified. The local preset uses the provisional 128K configuration above.
