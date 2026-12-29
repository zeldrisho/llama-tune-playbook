# Qwen4 on an RTX 3060

**Short-task result, 2026-12-30:** With an 8 GiB host expert cache, median time to a correct answer was **16.29 s** at **28.24 tok/s** decode. The 6 GiB controls took **19.70 s** and **18.71 s**, and the 8 GiB pass kept at least **8,738 MiB** of Windows RAM available. This supports the larger cache for short coding tasks, not near-full 128K work. The deployed preset uses **6 GiB** to leave more Windows commit headroom.

## Setup

- **Hardware:** RTX 3060 (12 GiB VRAM), Core i5-12400F, 32 GB RAM, NVMe SSD.
- **Software:** Windows, llama.cpp [b13802](https://github.com/ggml-org/llama.cpp/releases/tag/b13802) (`cf8334daa`), Windows x64 CUDA 13.5 package, PowerShell 7.6.11.
- **Model:** `unsloth/Qwen4-35B-A3B-GGUF`, `UD-Q4_K_M`, [revision `3260a77`](https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/tree/3260a77d6f04ad2a5b227b1915b6a1d148140fad). The core and Engram shards are 23,664,328,800 and 11,520,258,240 bytes. Both were already cached. No vision projector or speculative draft was loaded.
- **Preset:** Copy [`candidate.ini`](candidate.ini) and replace the model path with the absolute Windows path to the first shard. All passes used one 131,072-token slot, Q8 KV, batch and microbatch 8,192, `mmap`, and effective CPU share `0` (omitted). The fitter logged a 2,028.50 MiB CUDA expert cache and six generation and batch threads. Expert direct I/O was verified in the worker log (`LLAMA_MOE_CACHE_DIRECT_IO=1`).

The [host tier](https://github.com/ggml-org/llama.cpp/pull/33248) caches experts in host RAM before GPU uploads. It is separate from CPU computation of misses and from Engram lazy reads, which the worker enables automatically for the large Engram tensor. Set `moe-cache-host-mib` explicitly when comparing sizes; omitting it lets the fitter choose a host tier. The no-host-cache control sets it to `0` explicitly.

## Short coding tasks

Each pass sent three fresh, matched Python code-tracing tasks over HTTP, with reasoning `high`, greedy sampling, and exact checks of the final arrays. Only the requested host cache size changed within each comparison. The runner required at least 1,536 MiB available RAM and allowed at most 256 MiB of sustained shared-memory growth over the loaded baseline. All passes met both guards.

| Comparison | Pass | Correct | Correct-answer time, median (range) | Decode, median | Minimum available RAM |
| --- | --- | ---: | ---: | ---: | ---: |
| Host cache off vs. 4 GiB | Off, before | 3/3 | 35.49 s (30.66–37.30) | 11.44 tok/s | 15,691 MiB |
| | 4 GiB | 3/3 | 25.36 s (22.73–26.45) | 17.51 tok/s | 11,339 MiB |
| | Off, after | 3/3 | 38.71 s (34.14–39.00) | 11.35 tok/s | 15,822 MiB |
| 4 vs. 6 GiB | 4 GiB, before | 3/3 | 27.01 s (22.72–29.70) | 17.05 tok/s | 11,592 MiB |
| | 6 GiB | 3/3 | 19.52 s (18.50–20.15) | 23.32 tok/s | 10,583 MiB |
| | 4 GiB, after | 3/3 | 26.09 s (20.90–27.64) | 17.54 tok/s | 12,557 MiB |
| 6 vs. 8 GiB | 6 GiB, before | 3/3 | 19.70 s (18.15–20.22) | 23.33 tok/s | 10,870 MiB |
| | 8 GiB | 3/3 | 16.29 s (14.93–17.30) | 28.24 tok/s | 8,738 MiB |
| | 6 GiB, after | 2/3 | 18.71 s (17.49–19.92) | 22.92 tok/s | 10,737 MiB |

The last control's incorrect answer took 24.35 s and is excluded from correct-answer timing. One miss on different prompts does not establish a quality difference. The 8 GiB pass was 13–17% faster by median correct-answer time, though its slowest answer was only 0.19 s ahead of the fastest control answer. This is a short-task screen, not the fixed coding-quality gate.

The 8 GiB worker allocated 8,191.20 MiB of pinned host cache, reported 9,246 MiB of shared GPU memory, and peaked at about 9,213 MiB dedicated during the tasks. The additional reported shared memory tracks the intentional host allocation, not demonstrated VRAM spill. The 6 GiB controls reported 7,194 MiB shared and about 9,189 MiB dedicated.

## Pi review probes

Single read-only repo reviews at reasoning `high` used the [guarded client workflow](../../docs/tuning.md#monitor-an-external-client). Both runs reached the eight-minute client deadline without a final review or a memory-guard violation. The tool calls and token counts differed, so the decode rates do not establish a controlled latency gain.

| Host cache | Long-turn decode | Minimum available RAM | Final review |
| --- | ---: | ---: | --- |
| 4 GiB | ~18.5 tok/s | 11,667 MiB | Timed out |
| 6 GiB | ~23.0 tok/s | 9,640 MiB | Timed out |

Completed turns reached about 42K occupied tokens at most. The 8 GiB cache has not completed a long-review or near-full 128K validation. Community speeds for other quantizations, drafts, or reasoning modes do not predict this workload.

## Live deployment

After a smoke test, the normal shortcut loaded a 131,072-token slot at CPU share 0. The live checks below are snapshots, not matched speed or memory measurements.

| Host cache | Visible turn decode | Available RAM | Windows commit headroom |
| --- | ---: | ---: | ---: |
| 8 GiB | 26.58 tok/s (428 output tokens) | 8.96 GiB | 0.83 GiB |
| 6 GiB | 28.09 tok/s (1,306 output tokens) | 10.39 GiB | ~2.45 GiB |

Pagefile usage was about 188 MiB at both snapshots. Low commit headroom did not mean the machine was out of physical RAM or paging heavily. The different turn lengths and cache histories do not overturn the matched short-task speed result. The local preset was switched to 6 GiB for the extra commit headroom; the example matches it. Keep a binary and preset backup and monitor both memory limits on long tasks.
