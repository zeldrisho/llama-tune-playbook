# Tune llama.cpp

This procedure starts with your installed build and model, not another machine's preset. The automated runner uses Windows PowerShell and CUDA memory counters. On other hosts, use the same experiment design with an isolated server, its API timings, and platform-appropriate memory monitoring.

## 1. Inspect, then research

Follow the [inspection and research checklist](setup.md#inspect-the-current-setup) to record your build, allocations, hardware, and workload. Choose a minimum per-slot context and a primary metric before testing.

## 2. Set up the binary and model

Reuse the verified build and cached weights where possible. The [setup guide](setup.md#set-up-the-binary-and-model) covers Windows prerequisites, installing into a fresh `bin/`, and [getting the model](setup.md#get-the-model) without starting a server.

## 3. Make isolated presets

Back up the live settings, but don't edit them yet. Make a minimal defaults preset, a copy of the user's settings, and a separate candidate. Start the defaults preset with just the model selector and add only what's needed to benchmark it safely. If it can't reach the minimum context, record the failure rather than treating a smaller-context run as a speed baseline. Use the exact loaded model ID, not a similarly named cache entry selected without the preset.

```ini
[benchmark-model]
model = <absolute-native-path-to-first-gguf-shard>
```

Use the verified build's preset documentation and `--help` to choose options. Start from a control that meets the context target and change one setting in the candidate. Use absolute native paths because the runner copies the preset to a temp directory. Use a free loopback port, leave the live router alone, and keep the agent supervising the benchmark on a separate backend.

## 4. Prepare prompts and measure

Choose the primary metric ahead of time: e.g. cached short-turn wall time for agent work, or long generation throughput for bulk output. Prepare at least three different but comparable plain-text prompts **per** control/candidate pass. Model real work: for a coding workload, use a small public or synthetic project, a reproducible defect, and comparable generated source around it. Put any unique run marker early so the prompts share only a short prefix. Size them near the target (the runner requires at least 80%) with room for output, chat-template overhead, and a follow-up. Verify actual token counts after the server applies its chat template. Keep sampling, output budget, reasoning, and background activity consistent. Don't warm up on a measured prompt.

Use `llama-tokenize.exe` to estimate prompt size or `llama-bench.exe` to screen raw prefill and decode. Neither measures cached HTTP turns, so use the router runner for the comparison.

Use Windows PowerShell 7.4+ (`pwsh.exe`). From WSL, use a checkout on the Windows filesystem and invoke the script by its native path. From the repo root, `wslpath -w "$(pwd -P)"` resolves a checkout reached through a symlink.

```powershell
$run = @{
  BinaryDirectory = '<binary-folder>'
  Preset = '<control-before.ini>'
  Model = '<router-model-id>'
  MinContext = 65536 # replace with your per-slot target
  Port = 19931      # use a free local port
}
$followUp = @'
Synthetic test output from the inventory sync patch:
PASS test_empty_snapshot: 0 adapters emitted
FAIL test_reversed_regions: expected [north/42, south/42], got [north/42, north/42]
FAIL test_retry_preserves_input: expected state=pending after retry, got state=active
FAIL test_last_record_kept: expected 3 records, got 2 (missing west/19)
Write a 20-item patch review checklist using these failures. Include the two fixture
markers, likely fault locations, and regression tests.
'@
.\scripts\Measure-LlamaRouter.ps1 @run -Smoke
.\scripts\Measure-LlamaRouter.ps1 @run -PromptFile '<a1.txt>','<a2.txt>','<a3.txt>' -FollowUp $followUp
```

Measure the unchanged control before and after the candidate, using fresh, matched prompts for each pass. Record load failures separately. `-Smoke` checks startup, the context floor, available RAM, valid worker GPU counters, and `-MaxLoadedSharedMiB` if supplied; it does not send a workload. Ask for enough output to reach **at least 500 cold tokens and 100 cached tokens**. The default caps are 520 and 160 respectively. Keep `-FollowUp` fixed, with a representative amount of fresh material. Check answer quality and that the cold turn reused little while the follow-up reused most of the previous context.

The first three conversations each get one untimed [synthetic coding task](../scripts/CodingQuality.ps1) branching from the same cached history. The tasks patch a validator, a parser, and a replacement routine. The runner tests the returned regex against fixed cases without executing model-generated code. Each task passes only if all cases pass; malformed or truncated patches fail. Compare the completed `quality.jsonl` scores: the candidate must pass at least as many tasks as **each** control. A comparison where both controls score zero cannot establish quality parity. This small gate checks for regressions, not general coding ability.

Set safety thresholds before testing. Monitor available RAM, dedicated and shared GPU memory, and paging; system page writes are not necessarily pagefile writes. Check Windows commit headroom separately (Task Manager's **Committed** limit minus usage, or `\Memory\Commit Limit` minus `\Memory\Committed Bytes`). The RAM guard does not check commit, and Windows can be short on commit even when physical RAM is available.

The runner uses loaded worker shared memory as its growth baseline. Compare loaded and peak values with the controls and reject unexplained shared usage, including spill already present at load. The Windows counters require English names. The printed private run directory contains copied settings, logs, and possibly sensitive responses. Remove it when finished and do not publish it.

### Monitor an external client

For a Pi or other agent workload, start the same isolated router with `-Monitor` instead of supplying prompt files. Wait for the client endpoint message or `ready.json` in the printed private run directory; it contains the OpenAI-compatible loopback base URL ending in `/v1`, loaded model ID, context, and shared GPU baseline. Point only the client under test at that endpoint. For a router client that asks for the server root rather than the API base, omit `/v1`. Set thinking and sampling in the client: monitor mode does not submit prompts or score answers.

```powershell
.\scripts\Measure-LlamaRouter.ps1 @run -Monitor
```

When the client finishes, create `stop` from a second shell: `New-Item -ItemType File -Path '<private-run-directory>\stop'`. A guard violation or the `-MonitorTimeoutSeconds` deadline (900 seconds by default) also stops the router. Use `-MaxLoadedSharedMiB` for a justified startup ceiling, accounting for intentional pinned allocations; the growth guard still uses the loaded baseline. Client runs supplement the paired quality-gated benchmark.

## 5. Compare results and diagnose MoE

Use `timings.jsonl` only from runs that passed the guards and output checks. The following PowerShell summarises one invocation; repeat for the other runs. Compare the median and range for each metric rather than picking the fastest sample.

```powershell
$rows = Get-Content '<run-directory>\timings.jsonl' | ForEach-Object { $_ | ConvertFrom-Json }
$cold = $rows | Where-Object Phase -eq Cold
$follow = $rows | Where-Object Phase -eq FollowUp
function Show-Spread($Name, $Values) {
  $sorted = @($Values | Sort-Object)
  if (!$sorted.Count) { return }
  $lo = [int][math]::Floor(($sorted.Count - 1) / 2)
  $hi = [int][math]::Floor($sorted.Count / 2)
  [pscustomobject]@{ Metric=$Name; N=$sorted.Count; Min=$sorted[0]
    Median=($sorted[$lo]+$sorted[$hi])/2; Max=$sorted[-1] }
}
Show-Spread 'Prefill tok/s' $cold.Timings.prompt_per_second
Show-Spread 'Generation tok/s' $cold.Timings.predicted_per_second
Show-Spread 'Cold seconds' $cold.Seconds
Show-Spread 'Fresh prompt tokens in cached turn' $follow.Timings.prompt_n
Show-Spread 'Cached output tokens' $follow.Timings.predicted_n
Show-Spread 'Cached generation tok/s' $follow.Timings.predicted_per_second
Show-Spread 'Cached wall seconds' $follow.Seconds
Show-Spread 'Cached prompt seconds' $follow.PromptSeconds
Show-Spread 'Cached generation seconds' $follow.GenerationSeconds
```

Call a change verified only if its entire range on the primary metric beats both control ranges, it passes the quality gate, and it meets the context and memory guards. If controls drift, repeat rather than picking a favorable baseline. Compare short-turn wall times at similar output lengths. Report generated and newly processed token counts so extra work from cache misses is visible. Wall time is client-observed; the server's prompt and generation times exclude overhead such as request handling.

For MoE offload, verify the worker's actual load mode, pinned or pageable host buffers, GPU and host expert cache sizes, CPU share, direct I/O, in-graph lookup, threads, and fit margin. Expert direct I/O is separate from model load mode. Pinned buffers can account for shared GPU memory without device-memory spill, but still consume system RAM. Use same-tag docs, process-local environment overrides, and one change at a time.

### Optional MoE calibration

The [vendored tuner](../scripts/moe-cache-tune.py) uses Python's standard library. Use native Windows Python for a Windows server. Check the [pinned source](../NOTICE) against your build; if it differs, ask before fetching the matching script.

```powershell
python .\scripts\moe-cache-tune.py --out '<private-calibration-directory>' -- '<binary-folder>\llama-server.exe' `
  -m '<first-gguf-shard>' -c 65536 -cmoe -lm mmap --moe-cache-host-mib '<host-tier-MiB>' --offline
```

Use the same explicit host-tier size as the workload (`0` to disable) on builds whose `--help` lists the option. Adapt the remaining flags to your build, context, backend, and expert placement. The tuner ranks GPU expert-cache sizes and CPU shares from short traces; it does not sweep host-tier size or validate long agent turns.

Use a fresh, disposable output directory outside the checkout for each calibration, especially when arguments, the executable, weights, or environment change. The vendored script can delete existing files if the command changes or reuse stale results if only the effective settings change. Keep notes elsewhere. `--max-mib` limits the replay sweep, not live allocations; don't pass values below 64 MiB. Guard RAM and GPU memory externally and enforce a startup deadline. If a draft model causes repeated device-memory reports, verify cache room independently instead of relying on the tuner’s estimate. Discard runs that fail to shut down cleanly, lack final cache statistics, or report a rejected fit. Keep traces private and retest without tracing on the actual workload.

## 6. Validate and apply

Check the completed quality scores, timing spreads, and memory guards before recommending a candidate. Show the measured benefit, memory cost, and risks, then ask before backing up and changing the live preset. Keep changes minimal and don't copy default values into the INI. Verify environment settings reach the worker via the normal launcher. If using Pi, follow the [llama.cpp integration guide](https://docs.earendil.com/pi/latest/llama-cpp), connect with `/login llama.cpp`, and choose the preset rather than the raw cache entry. Verify the loaded context after starting it normally. Keep an easy rollback to the backup. If a candidate passed validation but was not applied, say so in the final report and ask whether to update the live preset (for example, `models.user.ini`). If it was applied but the running server has not picked it up, remind the user to reload it through their normal launcher.

## 7. Record a profile

Use one `benchmarks/<name>/` per machine and model. Record hardware and build, model revision and files, workload and launcher, source notes, preset and environment, control/candidate timings, memory observations, output quality, rejected settings, and next steps. Link a test `.ini` or include it in the profile; mark it provisional when repeat measurements or the fixed quality gate are missing. Use placeholders for paths. Never publish personal names or usernames, secrets, private prompts, raw logs, binaries, or weights. Keep live `models.user.ini` ignored and ask the user before committing any profile.
