# Inspect and set up llama.cpp

Use this guide to verify your build, model, and hardware before running the [tuning procedure](tuning.md). Reuse the existing binary and cached weights where possible.

## Inspect the current setup

Before starting a server or benchmarking, read the active model's preset section and latest worker startup log. Compare requested settings with actual allocations:

```powershell
Select-String -Path '<preset.ini>' -Pattern '^\s*(\[|(?:ctx-size|parallel|u?batch-size|fit-target|moe-cache-[\w-]+|load-mode|spec-type)\s*=)'
Select-String -Path '<worker.log>' -Pattern 'n_ctx_slot|n_ubatch|n_batch|compute buffer|fit.target|MoE (host )?cache|direct I/O|draft'
```

List suspects before picking fixes: clipped slot context, compute buffers crowding out the GPU expert cache, low host RAM, or extra draft buffers. Distinguish the GPU expert cache from any pinned host cache; both may show up in memory counters.

Record the OS, backend, GPU model and dedicated VRAM, CPU, installed and available RAM, and where the weights are stored. Record how you normally launch llama.cpp, including its arguments, preset, environment, client, and port. Pick the minimum per-slot context and the workload metric you care about, such as generation throughput or total cold-turn latency.

### Verify the build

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

### Research the model

Use the exact Hugging Face repository and pin the revision before downloading. Read the model card, file tree, and issue/discussion follow-ups. API listings can be paginated; follow `Link` headers if the files or discussions you need aren't in the first page.

```powershell
$modelRepo = '<owner/model-repository>'
$hf = "https://huggingface.co/api/models/$modelRepo"
Invoke-RestMethod $hf | Select-Object id,sha,cardData
$revision = '<full-commit-sha>' # choose the commit to benchmark
Invoke-RestMethod "$hf/tree/${revision}?recursive=true" | Select-Object path,size,type
(Invoke-RestMethod "$hf/discussions").discussions | Select-Object num,title,createdAt
```

Record available quants and the sizes of every shard you plan to use. Identify included or separate n-gram/embedding tables, MTP or draft models, and multimodal projectors (`mmproj`). Note the minimum known engine version or support commit and any reported issues with the quant, cache, or backend; mark unknown requirements rather than guessing.

Search model discussions, llama.cpp discussions/issues/PRs, and relevant blog posts or reviews. Open the sources and record the link, date, hardware, build, quant, allocated context, actual prompt depth, and claimed speed when available. Missing fields stay marked unknown. A claimed speed is a hypothesis, not a result for your machine.

## Set up the binary and model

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

Reuse the exact quant from the pinned Hugging Face snapshot. If any files are missing, ask before downloading them. Use a revision selector documented by your installed `llama.exe download --help` if available. Otherwise use the [Hugging Face CLI](https://huggingface.co/docs/huggingface_hub/en/guides/cli#download-a-specific-revision), if installed, to fetch only the required files at `$revision`:

```powershell
$requiredFiles = '<first-shard-path>', '<second-shard-path>' # list every required shard
hf download $modelRepo @requiredFiles --revision $revision
if ($LASTEXITCODE -ne 0) { throw 'Pinned model download failed.' }
```

Use repository-relative paths from the pinned tree. Do not fall back to online `llama.exe download -hf` without a revision selector: it can resolve a different snapshot. Verify the snapshot revision and every required shard, then set `model` to the absolute native path to the first GGUF shard. If you cannot obtain the pinned snapshot, stop rather than substituting another revision.

Next, [make isolated presets and measure](tuning.md#3-make-isolated-presets).
