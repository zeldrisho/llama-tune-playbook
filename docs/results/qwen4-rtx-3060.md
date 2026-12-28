# Windows CUDA example: Qwen4 on an RTX 3060

**2026-12-28 · Performance unverified.** These observations are not transferable to another machine, model, or build. No tuned preset or verified best command is published here.

## Result format

- **Environment:** date, OS/backend, GPU and dedicated VRAM, CPU, RAM, model and quantization, llama.cpp build, workload, and target context.
- **Baselines:** defaults and the saved user settings, including actual context and any load or workload failures.
- **Best command:** the exact verified invocation with private paths replaced by placeholders, or “none verified.”
- **Before/after:** control before, candidate, and control after; report sample counts, medians and spread for cold prompt processing, generation, and cached follow-up, plus memory and real coding task results.
- **Rejected or deferred:** each change and why it did not qualify.

## Environment

Windows with CUDA; RTX 3060 (12 GiB dedicated VRAM), Core i5-12400F, 32 GB RAM, NVMe SSD. llama.cpp **b13721** (`9835ebd03`). The model was Unsloth Qwen4-35B-A3B GGUF, **`UD-Q4_K_M`**. Both GGUF shards were already available (35.18 GB total); the second contains the Engram table. The target was 16,384 tokens per slot for Pi coding with warm follow-up turns.

## Baselines and startup checks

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

## Before/after and decisions

- **Deferred: pin the context.** The logs confirm that pinning the context lets the MoE fitter proceed; with the context unset it probes before normal fitting reduces the context. A CUDA cache allocation is not proof of in-graph lookup or a speedup.
- **Deferred: remove explicit `mmap`.** The startup A/B confirmed explicit `mmap` was kept, but omitting it also ended up using `mmap` at the available RAM. See the [build's MoE cache notes](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/moe-cache.md) for the CUDA lookup restriction. A performance comparison still needs matched controls and available-RAM and pagefile-write observations; hard faults alone do not identify pagefile writes.
- **Deferred: `cache-ram = 512`.** The binary's help gives an 8,192 MiB default. There is no isolated evidence for the lower limit; compare it with the default while switching Pi conversations to check prompt-cache reuse. Do not attribute the earlier rise from about 0.5 to 10.8 GiB of available RAM to this setting: those were snapshots of different configurations, not an A/B.
- **Deferred: performance and final coding validation.** The historical result was a smoke test: 38 prompt tokens, 21 generated tokens, thinking off, and about 18 generated tokens/s. It was not a near-full-context benchmark. Two long coding-prompt probes on the saved settings were stopped before the first reply. In the retry, Windows had 20,561 MiB available before launch, the worker loaded at 16,384 tokens, and a 15,066-token prompt (before chat formatting) drove available RAM down to 737 MiB, below the 1,536 MiB stop threshold. The Windows page-write counter did not identify writes to the pagefile specifically. The baseline did not complete, so no timed candidate runs or final coding task followed.

**Best command:** none verified.
