# Tune llama.cpp

This procedure starts with your installed build and model, not another machine's preset. The automated runner uses Windows PowerShell and CUDA memory counters. On other hosts, use the same experiment design with an isolated server, its API timings, and platform-appropriate memory monitoring.

## 1. Inspect, then research

Before starting a server or benchmarking, read the active model's preset section and latest worker startup log. Compare requested settings with actual allocations:

```powershell
Select-String -Path '<preset.ini>' -Pattern '^\s*(\[|.*(?:ctx-size|parallel|batch-size|fit-target|moe-cache|load-mode|spec-type)\s*=)'
Select-String -Path '<worker.log>' -Pattern 'n_ctx_slot|n_ubatch|n_batch|compute buffer|fit.target|MoE cache|draft'
```

List suspects, not fixes: clipped slot context, a large compute buffer crowding out expert cache, large fit headroom, or extra draft buffers. For example, the [128K RTX 3060 profile](../profiles/qwen4-rtx-3060/README.md#agent-session-reference) logged about 2,030 MiB of MoE cache, a 2,892 MiB compute buffer (batch and microbatch 8,192), and a 2,048 MiB fit margin on llama.cpp b13721. That suggests testing microbatch and fit margin separately, not assuming that either should be smaller.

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

## 2. Set up the binary and model

For the Windows runner, check `pwsh --version` (7.4+) and `nvidia-smi`. See the [PowerShell install guide](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows) and [GitHub CLI](https://cli.github.com/) if those tools are missing. Python is not required for the runner. Reuse the existing build and weights when possible and ask before any downloads.

### Install llama.cpp into a fresh `bin/`

After approval, choose the [official release](https://github.com/ggml-org/llama.cpp/releases) tag and matching Windows architecture and backend. For CUDA, use a release supported by your NVIDIA driver. If the release splits the CUDA runtime into a separate archive, match its CUDA version and architecture. Do not overwrite a live install. Use GitHub CLI or download the same assets manually from the release.

```powershell
$repo = 'ggml-org/llama.cpp'
$tag = '<verified-release-tag>'
$metadata = gh api "repos/$repo/releases/tags/$tag"
if ($LASTEXITCODE) { throw "Could not read release metadata for $tag." }
$release = $metadata | ConvertFrom-Json -ErrorAction Stop
$release.assets | Select-Object name, digest

$stage = Join-Path $env:TEMP ('llama-release-' + [guid]::NewGuid())
$bin = '<new-install-directory>\bin'
if (Test-Path -LiteralPath $bin) { throw 'Choose a new install directory.' }
New-Item -ItemType Directory -Path $stage -ErrorAction Stop | Out-Null
$assets = '<exact-server-archive.zip>', '<exact-matching-runtime-archive.zip>' # omit runtime if bundled
foreach ($asset in $assets) {
  $digest = ($release.assets | Where-Object name -CEQ $asset).digest
  if ($digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "No published SHA-256 digest for $asset." }
  gh release download $tag --repo $repo --pattern $asset --dir $stage
  if ($LASTEXITCODE) { throw "Download failed: $asset" }
  $actual = (Get-FileHash -LiteralPath (Join-Path $stage $asset) -Algorithm SHA256 -ErrorAction Stop).Hash
  if ("sha256:$actual" -ine $digest) { throw "SHA-256 mismatch for $asset." }
}
New-Item -ItemType Directory -Path $bin -ErrorAction Stop | Out-Null
foreach ($asset in $assets) {
  Expand-Archive -LiteralPath (Join-Path $stage $asset) -DestinationPath $bin -ErrorAction Stop
}
& (Join-Path $bin 'llama-server.exe') --version
& (Join-Path $bin 'llama-server.exe') --help
```

The snippet stops before extraction if a digest is missing or mismatched. For an older release without asset digests, verify against publisher-provided checksums before extracting. Confirm the reported build and commit match the selected tag before loading weights.

### Get the model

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

Choose the primary metric ahead of time: e.g. cached short-turn wall time for agent work, or long generation throughput for bulk output. Prepare at least three different but comparable plain-text prompts **per** control/candidate pass. Model real work: for a coding workload, use a small public or synthetic project, a reproducible defect, and comparable generated source around it. Put any unique run marker early so the prompts share only a short prefix. Size them near the target (the runner requires at least 80%) with room for output, chat-template overhead, and a follow-up. Verify actual token counts after the server applies its chat template. Keep sampling, output budget, reasoning, and background activity consistent. Don't warm up on a measured prompt.

### When to use the bundled executables

- `llama-bench.exe`: screen prefill and decode throughput before spending time on paired server runs. `llama-batched-bench.exe`: screen throughput across parallel sequences. Use the installed build's `--help`; neither measures an agent's cached HTTP turns or checks coding quality.
- `llama-cli.exe`: sanity-check text generation. `llama-tokenize.exe`: size prompt fixtures. `llama-server.exe`: run the actual cached-chat comparison through the PowerShell runner below.
- `llama-gguf-split.exe`, `llama-imatrix.exe`, and `llama-quantize.exe` prepare GGUFs; `llama-perplexity.exe` evaluates perplexity, not coding-task success. `llama-mtmd-cli.exe` and `llama-tts.exe` are for multimodal and speech workflows, not this text benchmark.

Use Windows PowerShell 7.4+ (`pwsh.exe`). From WSL, use a checkout on the Windows filesystem and invoke the script by its native path. A symlink to a Windows checkout is fine: from the repo root, `wslpath -w "$(pwd -P)"` resolves the native path instead of a WSL network share. A checkout in the live config directory must not track binaries in `bin/`, live `models.user.ini`, models, or logs.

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
.\scripts\Measure-LlamaRouter.ps1 @run -PromptFile '<a1.txt>','<a2.txt>','<a3.txt>' `
  -FollowUp $followUp -MaxTokens 520 -ShortMaxTokens 160
```

Run the same command for the candidate, then the unchanged control, changing `Preset` and using fresh, matched prompt sets. Run each defaults/saved baseline separately first and record any load failure. `-Smoke` checks startup and context only. Check loaded `context_length` against the worker's `n_ctx_slot`. The runner requires at least 500 generated tokens for cold decode and 100–200 for the cached short turn (160 cap by default). Ask for enough output to reach those lengths. Include a representative amount of fresh material in `-FollowUp` (e.g. synthetic test output for a coding agent), held constant across settings. The runner also checks that the cold turn has negligible reuse and the short turn reuses most of the previous context. Inspect answers, not just cache-hit counts.

The first three conversations each get one untimed [synthetic coding task](../scripts/CodingQuality.ps1) branching from the same cached history. The tasks patch a validator, a parser, and a replacement routine. The runner tests the returned regex against fixed cases without executing model-generated code. Each task passes only if all cases pass; malformed or truncated patches fail. Compare the completed `quality.jsonl` scores: the candidate must pass at least as many tasks as **each** control. A comparison where both controls score zero cannot establish quality parity. This small gate checks for regressions, not general coding ability.

Set safety thresholds before testing. Monitor available RAM, dedicated and shared GPU memory, and paging; system page writes are not necessarily pagefile writes. The runner prints loaded worker shared memory, then uses it as the growth baseline. Compare loaded and peak values with the controls; reject spill already present at load, and do not verify a change with unexplained extra shared usage. The growth guard alone cannot detect spill at load. The Windows runner requires English counter names and prints a private temp directory with copied settings, logs, CSV, timings and response JSON. The responses can contain sensitive content. Remove the directory when finished and do not publish it.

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

For a MoE model that doesn't fit in VRAM, read the worker log on every run. A count of offloaded layers doesn't tell you where expert weights live. Record the effective load mode and host buffer, whether expert direct I/O was used, whether the log confirms lookup inside the graph, actual GPU cache size, CPU share, generation/batch threads, and fit margin. Expert direct I/O is not the same as model load mode. Pinned experts may be faster but can consume most of system RAM. Verify the same-tag docs before toggling either; make environmental changes for the test process only and measure one change at a time.

The upstream tuner is optional, not a prerequisite for the paired tests. b13721 uses only Python's standard library. Use native Windows Python when launching a Windows server; no uv or pip packages are required. If you already use uv, `uv python find --no-python-downloads` finds an installed interpreter to use in place of `python` below. Ask before installing Python or downloading the tuner.

With permission, obtain `scripts/moe-cache-tune.py` from the same ref using the Contents API. Read it and that tag's MoE cache notes before running. It starts several single-model servers and replays short-prompt routing traces; results rank candidates, not long-context winners. Use an interpreter matching the server OS, an explicit local first shard, and the same context, backend, expert placement, load mode, and thread settings. The exact arguments below are illustrative; verify them in your build. Use a new private output directory. Monitor RAM and GPU headroom throughout calibration and abort only processes you started if they exceed the guard. Do not assume the tuner's `--max-mib` bounds VRAM during its calibration runs; inspect that version's sizing logic. If native Python or safe monitoring is unavailable, defer or use a guarded PowerShell harness for measurements and replay the traces separately rather than driving a Windows executable from WSL Python.

```powershell
$path = 'scripts/moe-cache-tune.py' # upstream path, not a file in this repo
$tool = Join-Path $env:TEMP 'moe-cache-tune.py'
gh api -H 'Accept: application/vnd.github.raw+json' "${upstream}/contents/${path}?ref=$tag" | Set-Content $tool
python $tool --out '<private-calibration-directory>' -- '<binary-folder>\llama-server.exe' `
  -m '<first-gguf-shard>' -c 65536 -cmoe -lm mmap --offline
```

Record the exact calibration setup, raw speeds as summary numbers, and whether the fit was accepted. Re-test the proposed share or cache size independently without tracing, using near-full prompts. Never publish trace files as results.

## 6. Validate and apply

Check the completed quality scores, timing spreads, and memory guards before recommending a candidate. Show the measured benefit, memory cost, and risks, then ask before backing up and changing the live preset. Keep changes minimal and don't copy default values into the INI. Verify environment settings reach the worker via the normal launcher. If using Pi, follow the [llama.cpp integration guide](https://docs.earendil.com/pi/latest/llama-cpp), connect with `/login llama.cpp`, and choose the preset rather than the raw cache entry. Verify the loaded context after starting it normally. Keep an easy rollback to the backup. If a candidate passed validation but was not applied, say so in the final report and ask whether to update the live preset (for example, `models.user.ini`). If it was applied but the running server has not picked it up, remind the user to reload it through their normal launcher.

## 7. Record a profile

Use one `profiles/<name>/` per machine and model. Record hardware and build, model revision and files, workload and launcher, source notes, preset and environment, control/candidate timings, memory observations, output quality, rejected settings, and next steps. Link a test `.ini` or include it in the profile; mark it provisional when repeat measurements or the fixed quality gate are missing. Use placeholders for paths. Never publish personal names or usernames, secrets, private prompts, raw logs, binaries, or weights. Keep live `models.user.ini` ignored and ask the user before committing any profile.
