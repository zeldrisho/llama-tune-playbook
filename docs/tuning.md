# Tune llama.cpp

This procedure starts with your installed build and model, not another machine's preset. The automated runner uses Windows PowerShell and CUDA memory counters. On other hosts, use the same experiment design with an isolated server, its API timings, and platform-appropriate memory monitoring.

## 1. Inventory and research

Record the OS, backend, GPU model and dedicated VRAM, CPU, installed and available RAM, and where the weights are stored. Record how you normally launch llama.cpp, including its arguments, preset, environment, client, and port. Pick the minimum per-slot context and the workload metric you care about, such as generation throughput or total cold-turn latency.

### llama.cpp build

Read `--version` and `--help` from the actual server executable. Derive the candidate release tag from the printed build number; verify that its commit matches the printed hash. If it is a fork or a custom build, use the actual upstream/fork commit or tag instead of assuming a match.

```powershell
& "<binary-folder>\llama-server.exe" --version
& "<binary-folder>\llama-server.exe" --help

$upstream = 'repos/ggml-org/llama.cpp'
$tag = '<verified-build-tag-or-commit>'
gh api "$upstream/commits/$tag" --jq .sha
$path = 'tools/server/README.md'
gh api -H 'Accept: application/vnd.github.raw+json' "${upstream}/contents/${path}?ref=$tag"
gh api "${upstream}/releases?per_page=20" --jq '.[] | [.tag_name,.published_at,.prerelease] | @tsv'
$newTag = '<newer-tag-with-a-compatible-build>'
gh api "$upstream/compare/$tag...$newTag" --jq '.commits[] | .commit.message | split("\n")[0]'
```

Repeat the Contents API call for relevant docs and source at that ref: model implementation, fitting/cache code, backend kernels, or server context handling. Open the relevant issues and PRs, check whether their commits are in the installed build, and record what a newer release might fix for this architecture, backend, and workload. Release lists include prerelease builds; `releases/latest` alone can miss them. An upgrade is a separate candidate, not a change to make mid-comparison.

### Model and community reports

Use the exact Hugging Face repository and pin the revision before downloading. Read the model card, file tree, and issue/discussion follow-ups. API listings can be paginated; follow `Link` headers if the files or discussions you need aren't in the first page.

```powershell
$repo = '<owner/model-repository>'
$hf = "https://huggingface.co/api/models/$repo"
Invoke-RestMethod $hf | Select-Object id,sha,cardData
Invoke-RestMethod "$hf/tree/main?recursive=true" | Select-Object path,size,type
(Invoke-RestMethod "$hf/discussions").discussions | Select-Object num,title,createdAt
```

Record available quants and the sizes of every shard you plan to use. Identify included or separate n-gram/embedding tables, MTP or draft models, and multimodal projectors (`mmproj`). Note the minimum known engine version or support commit and any reported issues with the quant, cache, or backend; mark unknown requirements rather than guessing.

Search model discussions, llama.cpp discussions/issues/PRs, and relevant blog posts or reviews. Open the sources and record the link, date, hardware, build, quant, allocated context, actual prompt depth, and claimed speed when available. Missing fields stay marked unknown. A claimed speed is a hypothesis, not a result for your machine.

## 2. Get the binary and model

Reuse the existing build and cached weights when possible. Ask before downloading anything. If needed, open the release for the verified tag and select the binary package for your OS, architecture, and GPU backend. Extract the full distribution (including its runtime libraries) into a separate directory and verify the build again. The release asset names are discoverable with `gh api "$upstream/releases/tags/$tag" --jq '.assets[].name'`.

If the model isn't cached, choose the exact quant and fetch its required shards from the pinned revision, not just its first file. Optional sidecars should only be downloaded when that feature is part of the experiment. With the Hugging Face CLI, you can download the quant directory when the tree confirms that layout:

```powershell
hf download '<owner/model-repository>' --revision '<revision>' --include '<quant-directory>/*' --local-dir '<model-directory>'
```

Check filenames, sizes and, when available, checksums against the source. For a split GGUF, keep the shard names and layout intact and point llama.cpp at the first shard.

## 3. Make isolated presets

Back up the live settings, but don't edit them yet. Make a minimal defaults preset, a copy of the user's settings, and a separate candidate. Start the defaults preset with just the model selector and add only what's needed to benchmark it safely. If it can't reach the minimum context, record the failure rather than treating a smaller-context run as a speed baseline. Use the exact loaded model ID, not a similarly named cache entry selected without the preset.

```ini
[benchmark-model]
model = <absolute-native-path-to-first-gguf-shard>
```

Use the verified build's preset documentation and `--help` to choose options. In the candidate, pin per-slot context appropriately and change one setting relative to a control that meets the target. Use absolute native paths inside the preset because the runner copies it to a temp directory. Use a free loopback port and don't stop or benchmark on the live router. If the agent itself uses llama.cpp, switch it to a different backend before testing.

## 4. Prepare prompts and measure

Choose the pass/fail check and primary metric ahead of time. Prepare at least three different but comparable plain-text prompts **per** control/candidate pass. Model real work: for a coding workload, use a small public or synthetic project, a reproducible defect, and comparable generated source around it. Put any unique run marker early so the prompts share only a short prefix. Size them near the target (the runner requires at least 80%) with room for output, chat-template overhead, and a follow-up. You can use the installed `llama-tokenize` if available; verify actual token count after the server applies the template. Keep sampling, output budget, reasoning, and background activity consistent. Don't warm up on a measured prompt.

Use Windows PowerShell 7.4+ (`pwsh.exe`). From WSL, use a checkout on the Windows filesystem and invoke the script by its native path. A symlink to a Windows checkout is fine: from the repo root, `wslpath -w "$(pwd -P)"` resolves the native path instead of a WSL network share. A checkout in the live config directory must not track binaries in `bin/`, live `models.user.ini`, models, or logs.

```powershell
$run = @{
  BinaryDirectory = '<binary-folder>'
  Preset = '<control-before.ini>'
  Model = '<router-model-id>'
  MinContext = 65536 # replace with your per-slot target
  Port = 19931      # use a free local port
}
.\scripts\Measure-LlamaRouter.ps1 @run -Smoke
.\scripts\Measure-LlamaRouter.ps1 @run -PromptFile '<a1.txt>','<a2.txt>','<a3.txt>' `
  -FollowUp 'State the two fixture markers and one regression test.' -MaxTokens 520
```

Run the same command for the candidate, then the unchanged control, changing `Preset` and using fresh, matched prompt sets. Run each defaults/saved baseline separately first and record any load failure. `-Smoke` checks startup and context only. For decode tests, choose prompts that actually produce at least 500 tokens and verify `Timings.predicted_n`; a maximum alone doesn't enforce a minimum. Check `context_length` **after** the model loads and compare it with the worker's `n_ctx_slot`. Confirm that the cold prefix reuse is negligible and the follow-up reused most of the prior context. Inspect answers, not just cache-hit counts.

Set safety thresholds before testing. Monitor available RAM, dedicated and shared GPU memory, and paging; system page writes are not necessarily pagefile writes. Reject shared GPU memory spill and guard failures. The Windows runner requires English counter names and prints a private temp directory with copied settings, logs, CSV, timings and response JSON. The responses can contain sensitive content. Remove the directory when finished and do not publish it.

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
Show-Spread 'Cached follow-up seconds' $follow.Seconds
```

Keep a change only if it improves the chosen metric beyond the spread of both controls without breaking the task, missing the context target, or running out of memory. If controls drift, repeat rather than picking a favorable baseline. Follow-up wall times aren't directly comparable when answers are very different lengths; report those counts alongside latency.

For a MoE model that doesn't fit in VRAM, read the worker log on every run. A count of offloaded layers doesn't tell you where expert weights live. Record the effective load mode and host buffer, whether expert direct I/O was used, whether the log confirms lookup inside the graph, actual GPU cache size, CPU share, generation/batch threads, and fit margin. Expert direct I/O is not the same as model load mode. Pinned experts may be faster but can consume most of system RAM. Verify the same-tag docs before toggling either; make environmental changes for the test process only and measure one change at a time.

With permission, obtain `scripts/moe-cache-tune.py` from the same ref using the Contents API. Read it and that tag's MoE cache notes before running. It starts several single-model servers and replays short-prompt routing traces; results rank candidates, not long-context winners. Use a native Python interpreter matching the server OS, an explicit local first shard, and the same context, backend, expert placement, load mode, and thread settings. The exact arguments below are illustrative; verify them in your build. Use a new private output directory. Monitor RAM and GPU headroom throughout calibration and abort only processes you started if they exceed the guard. Do not assume the tuner's `--max-mib` bounds VRAM during its calibration runs; inspect that version's sizing logic. If native Python or safe monitoring is unavailable, defer or use a guarded PowerShell harness for measurements and replay the traces separately rather than driving a Windows executable from WSL Python.

```powershell
$path = 'scripts/moe-cache-tune.py' # upstream path, not a file in this repo
$tool = Join-Path $env:TEMP 'moe-cache-tune.py'
gh api -H 'Accept: application/vnd.github.raw+json' "${upstream}/contents/${path}?ref=$tag" | Set-Content $tool
python $tool --out '<private-calibration-directory>' -- '<binary-folder>\llama-server.exe' `
  -m '<first-gguf-shard>' -c 65536 -cmoe -lm mmap --offline
```

Record the exact calibration setup, raw speeds as summary numbers, and whether the fit was accepted. Re-test the proposed share or cache size independently without tracing, using near-full prompts. Never publish trace files as results.

## 6. Validate and apply

Run a real task with the candidate and check the answer and relevant tests. Re-run the comparison if the controls drifted. Show the measured benefit, memory cost, and risks, then ask before backing up and changing the live preset. Keep changes minimal and don't copy default values into the INI. Verify environment settings reach the worker via the normal launcher. If using Pi, follow the [llama.cpp integration guide](https://docs.earendil.com/pi/latest/llama-cpp), connect with `/login llama.cpp`, and choose the preset rather than the raw cache entry. Verify the loaded context after starting it normally. Keep an easy rollback to the backup. If a candidate passed validation but was not applied, say so in the final report and ask whether to update the live preset (for example, `models.user.ini`). If it was applied but the running server has not picked it up, remind the user to reload it through their normal launcher.

## 7. Record a profile

Use one `profiles/<name>/` per machine and model. Record hardware and build, model revision and files, workload and launcher, source notes, preset and environment, control/candidate timings, memory observations, output quality, rejected settings, and next steps. Link a test `.ini` or include it in the profile; mark it provisional when repeat or real-task validation is missing. Use placeholders for paths. Never publish personal names or usernames, secrets, private prompts, raw logs, binaries, or weights. Keep live `models.user.ini` ignored and ask the user before committing any profile.
