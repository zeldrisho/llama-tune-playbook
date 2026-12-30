#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BinaryDirectory,
    [Parameter(Mandatory)] [string] $Preset,
    [Parameter(Mandatory)] [string] $Model,
    [Parameter(Mandatory)] [int] $MinContext,
    [string[]] $PromptFile = @(),
    [string] $FollowUp = '',
    [int] $Port = 19931,
    [int] $MinAvailableMiB = 1536,
    [int] $MaxSharedGrowthMiB = 256,
    [ValidateRange(0, 2147483647)] [Nullable[int]] $MaxLoadedSharedMiB,
    [ValidateRange(500, 2147483647)] [int] $MaxTokens = 520,
    [ValidateRange(100, 200)] [int] $ShortMaxTokens = 160,
    [int] $TimeoutSeconds = 300,
    [int] $LoadTimeoutSeconds = 900,
    [ValidateRange(1, 86400)] [int] $MonitorTimeoutSeconds = 900,
    [switch] $DirectIo,
    [switch] $Thinking,
    [switch] $Smoke,
    [switch] $Monitor
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Run this with Windows pwsh.exe, including when invoking it from WSL.' }
if ($Port -lt 1024 -or $Port -gt 65535 -or $MinContext -lt 1 -or $MinAvailableMiB -lt 1 -or $MaxSharedGrowthMiB -lt 1 -or $TimeoutSeconds -lt 1 -or $LoadTimeoutSeconds -lt 1) {
    throw 'Invalid port, context, memory limit, or timeout.'
}
if ($Smoke -and $Monitor) { throw 'Use either -Smoke or -Monitor, not both.' }
$prompts = @()
if (!$Smoke -and !$Monitor) {
    . (Join-Path $PSScriptRoot 'CodingQuality.ps1')
    if ($PromptFile.Count -lt $qualityTasks.Count) { throw "Supply at least $($qualityTasks.Count) distinct cold prompt files." }
    if ([string]::IsNullOrWhiteSpace($FollowUp)) { throw 'Supply a FollowUp prompt.' }
    $prompts = @($PromptFile | ForEach-Object { Get-Content -LiteralPath $_ -Raw })
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($prompt in $prompts) {
        if ([string]::IsNullOrWhiteSpace($prompt) -or !$seen.Add($prompt)) {
            throw 'Cold prompts must be distinct and nonempty.'
        }
    }
}

$bin = (Resolve-Path -LiteralPath $BinaryDirectory).ProviderPath
$exe = Join-Path $bin 'llama-server.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'llama-server.exe was not found in the binary directory.' }
$root = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('llama-tune-' + [guid]::NewGuid()))
Write-Host "Private run logs: $($root.FullName)"
$copy = Join-Path $root.FullName 'preset.ini'
Copy-Item -LiteralPath $Preset -Destination $copy
& $exe --version *> (Join-Path $root.FullName 'version.txt')
if ($LASTEXITCODE) { throw 'Could not read the server version.' }
& $exe --help *> (Join-Path $root.FullName 'help.txt')
if ($LASTEXITCODE) { throw 'Could not read server help.' }
$helpText = Get-Content -LiteralPath (Join-Path $root.FullName 'help.txt') -Raw
foreach ($option in '--host', '--port', '--offline', '--models-max', '--models-preset', '--no-models-autoload') {
    if ($helpText -notmatch ('(?m)(?<!\S)' + [regex]::Escape($option) + '(?=\s|,|$)')) { throw "This build does not advertise $option; refusing to start it with this runner." }
}
if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) { throw "Port $Port is already in use." }

if (-not ('RouterRequestStamp' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
public sealed class RouterRequestStamp {
    private readonly long start;
    private long completed;
    public RouterRequestStamp(Task task, long startTicks) {
        start = startTicks;
        if (task.IsCompleted) {
            Interlocked.Exchange(ref completed, Stopwatch.GetTimestamp());
        } else {
            task.ContinueWith(_ => Interlocked.Exchange(ref completed, Stopwatch.GetTimestamp()), CancellationToken.None, TaskContinuationOptions.ExecuteSynchronously, TaskScheduler.Default);
        }
    }
    public double ElapsedSeconds {
        get {
            long end = Interlocked.Read(ref completed);
            if (end == 0) end = Stopwatch.GetTimestamp();
            return (double)(end - start) / Stopwatch.Frequency;
        }
    }
}
'@
}

$start = @{
    FilePath = $exe
    WorkingDirectory = $bin
    ArgumentList = "--host 127.0.0.1 --port $Port --offline --log-verbosity 4 --models-max 1 --no-models-autoload --models-preset `"$copy`""
    RedirectStandardOutput = (Join-Path $root.FullName 'router.out')
    RedirectStandardError = (Join-Path $root.FullName 'router.err')
    PassThru = $true
}
if ($DirectIo) { $start.Environment = @{ LLAMA_MOE_CACHE_DIRECT_IO = '1' } }
$client = [Net.Http.HttpClient]::new()
$client.BaseAddress = [uri] "http://127.0.0.1:$Port/"
$client.Timeout = [timespan]::FromSeconds($TimeoutSeconds)
$server = $null
$ready = $null
$state = @{ SharedBaseline = $null; SharedHigh = 0; Loaded = $false }
$workers = [Collections.Generic.Dictionary[int, Diagnostics.Process]]::new()
$counterPaths = '\Memory\Available MBytes', '\Memory\Page Writes/sec', '\GPU Process Memory(*)\Shared Usage', '\GPU Process Memory(*)\Dedicated Usage'
# These Windows performance counter names are localized; fail closed if unavailable.

function Get-TestWorkers {
    if ($null -eq $server -or $server.HasExited) { return }
    foreach ($child in Get-CimInstance Win32_Process -Filter "ParentProcessId=$($server.Id)") {
        if ($server.HasExited) { return }
        if ($child.ExecutablePath -ne $exe -or $null -eq $child.CreationDate) { continue }
        $id = [int] $child.ProcessId
        if ($workers.ContainsKey($id)) {
            if (!$workers[$id].HasExited) {
                $workers[$id]
                continue
            }
            $workers[$id].Dispose()
            [void] $workers.Remove($id)
        }
        $worker = Get-Process -Id $id -ErrorAction SilentlyContinue
        if (!$worker) { continue }
        $retained = $false
        try {
            # Open the handle now; cleanup must not resolve a numeric PID again.
            $null = $worker.SafeHandle
            $created = $worker.StartTime.ToUniversalTime()
            # WMI reports creation time at microsecond precision.
            if (!$worker.HasExited -and !$server.HasExited -and $created -ge $server.StartTime.ToUniversalTime() -and
                [math]::Abs(($created - $child.CreationDate.ToUniversalTime()).TotalMilliseconds) -lt 1) {
                $workers.Add($id, $worker)
                $retained = $true
                $worker
            }
        } catch [InvalidOperationException], [ComponentModel.Win32Exception] {
            # The worker may exit between the CIM snapshot and opening its handle.
        } finally {
            if (!$retained) { $worker.Dispose() }
        }
    }
}

function Measure-Headroom {
    param([switch] $RequireWorkerGpu)
    $workerIds = @(Get-TestWorkers | Select-Object -ExpandProperty Id)
    # A process unrelated to the benchmark can exit while the wildcard counters are sampled.
    # Ignore its error, but require valid samples for the guards we actually use.
    $stats = (Get-Counter -Counter $counterPaths -ErrorAction SilentlyContinue).CounterSamples
    $available = ($stats | Where-Object { $_.Path -like '*available mbytes' -and $_.Status -in 0,1 } | Select-Object -First 1).CookedValue
    $writes = ($stats | Where-Object { $_.Path -like '*page writes/sec' -and $_.Status -in 0,1 } | Select-Object -First 1).CookedValue
    $gpu = @($stats | Where-Object { $_.InstanceName -match '^pid_(\d+)_' -and [int] $Matches[1] -in $workerIds })
    $sharedSamples = @($gpu | Where-Object Path -Like '*shared usage')
    $dedicatedSamples = @($gpu | Where-Object Path -Like '*dedicated usage')
    if ($RequireWorkerGpu -and (!$sharedSamples.Count -or !$dedicatedSamples.Count -or @($gpu | Where-Object { $_.Status -notin 0,1 }).Count)) {
        throw 'No valid GPU Process Memory sample for a benchmark worker; CUDA offload cannot be monitored.'
    }
    $shared = ($sharedSamples | Where-Object { $_.Status -in 0,1 } | Measure-Object CookedValue -Sum).Sum ?? 0
    $dedicated = ($dedicatedSamples | Where-Object { $_.Status -in 0,1 } | Measure-Object CookedValue -Sum).Sum ?? 0
    [pscustomobject] @{ Time = (Get-Date -Format o); AvailableMiB = $available; SharedMiB = $shared / 1MB; DedicatedMiB = $dedicated / 1MB; SystemPageWritesPerSec = $writes } |
        Export-Csv -LiteralPath (Join-Path $root.FullName 'memory.csv') -Append -NoTypeInformation
    if ($null -eq $available -or $available -lt $MinAvailableMiB) { throw "Available memory guard: $available MiB." }
    if ($null -ne $state.SharedBaseline -and $shared -gt $state.SharedBaseline + $MaxSharedGrowthMiB * 1MB) { $state.SharedHigh++ } else { $state.SharedHigh = 0 }
    if ($state.SharedHigh -ge 2) { throw 'Worker shared GPU memory rose above the configured growth guard.' }
    return $shared
}

function Invoke-Router([string] $Route, [hashtable] $Body) {
    $content = $null
    $response = $null
    $requestStart = [Diagnostics.Stopwatch]::GetTimestamp()
    try {
        if ($null -eq $Body) {
            $pending = $client.GetAsync($Route)
        } else {
            $content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Depth 10 -Compress), [Text.Encoding]::UTF8, 'application/json')
            $pending = $client.PostAsync($Route, $content)
        }
        $stamp = [RouterRequestStamp]::new($pending, $requestStart)
        while (!$pending.IsCompleted) {
            if ($server.HasExited) { throw 'Test router exited; inspect the private logs.' }
            $null = Measure-Headroom -RequireWorkerGpu:$state.Loaded
            Start-Sleep -Milliseconds 100
        }
        $response = $pending.GetAwaiter().GetResult()
        if (!$response.IsSuccessStatusCode) { throw "Router request $Route failed: $([int] $response.StatusCode)." }
        $data = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json
        return [pscustomobject] @{ Data = $data; Seconds = $stamp.ElapsedSeconds }
    } finally {
        if ($null -ne $response) { $response.Dispose() }
        if ($null -ne $content) { $content.Dispose() }
    }
}

function Save-Response($Run, $Phase, $Data) {
    $Data | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $root.FullName "$Phase-$Run.json")
}

function Save-TurnTiming($Run, $Phase, $Result, $MinimumTokens, $MaximumTokens) {
    $data = $Result.Data
    $t = $data.timings
    if (!$t -or $null -eq $t.cache_n -or !$data.choices[0].message.content -or
        $t.predicted_n -lt $MinimumTokens -or $t.predicted_n -gt $MaximumTokens -or
        $t.prompt_n -le 0 -or $t.prompt_ms -le 0 -or $t.predicted_ms -le 0) {
        throw "$Phase run $Run has missing timing data, empty output, or a token count outside $MinimumTokens-$MaximumTokens."
    }
    [pscustomobject] @{
        Run = $Run; Phase = $Phase; Seconds = $Result.Seconds
        PromptSeconds = $t.prompt_ms / 1000; GenerationSeconds = $t.predicted_ms / 1000
        Timings = $t
    } | ConvertTo-Json -Depth 6 -Compress | Add-Content -LiteralPath (Join-Path $root.FullName 'timings.jsonl')
}

try {
    $null = Get-Counter -Counter $counterPaths
    $server = Start-Process @start
    $null = $server.SafeHandle
    $deadline = (Get-Date).AddSeconds(30)
    do {
        if ($server.HasExited -or (Get-Date) -ge $deadline) { throw 'Test router did not open its port; inspect the private logs.' }
        $listener = @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
        if (@($listener | Where-Object OwningProcess -NE $server.Id).Count) { throw 'A different process acquired the test port.' }
        if (!$listener.Count) { Start-Sleep -Milliseconds 300 }
    } until ($listener.Count)

    $entries = (Invoke-Router 'v1/models').Data.data
    $entry = @($entries | Where-Object { $_.id -ceq $Model -or $Model -cin $_.aliases })
    if ($entry.Count -ne 1) { throw 'Supply exactly one model ID or alias visible in the router model list.' }
    $id = $entry[0].id
    $null = Invoke-Router 'models/load' @{ model = $id }
    $deadline = (Get-Date).AddSeconds($LoadTimeoutSeconds)
    do {
        $null = Measure-Headroom
        $loaded = (Invoke-Router 'v1/models').Data.data | Where-Object id -CEQ $id
        if ((Get-Date) -ge $deadline) { throw 'Worker did not load; inspect the private logs.' }
    } until ($loaded.status.value -eq 'loaded')
    if ([int] $loaded.context_length -lt $MinContext) { throw "Loaded context $($loaded.context_length) is below $MinContext." }
    if ($loaded.meta.n_ctx -and $loaded.meta.n_ctx -ne $loaded.context_length) { throw 'Worker and router context sizes disagree.' }
    Write-Host "Loaded $id at $($loaded.context_length) tokens per slot."
    $state.Loaded = $true
    $state.SharedBaseline = Measure-Headroom -RequireWorkerGpu
    Write-Host ('Loaded worker shared GPU memory: {0:0.##} MiB.' -f ($state.SharedBaseline / 1MB))
    if ($null -ne $MaxLoadedSharedMiB -and $state.SharedBaseline -gt $MaxLoadedSharedMiB * 1MB) {
        throw "Loaded worker shared GPU memory exceeds $MaxLoadedSharedMiB MiB."
    }
    if ($Smoke) {
        Write-Host 'Smoke check passed after loading the model.'
        return
    }
    if ($Monitor) {
        $ready = Join-Path $root.FullName 'ready.json'
        $pendingReady = "$ready.tmp"
        $stop = Join-Path $root.FullName 'stop'
        $apiBase = [uri]::new($client.BaseAddress, 'v1').AbsoluteUri
        [pscustomobject] @{
            BaseUrl = $apiBase
            Model = $id
            Context = [int] $loaded.context_length
            LoadedSharedMiB = $state.SharedBaseline / 1MB
        } | ConvertTo-Json | Set-Content -LiteralPath $pendingReady
        # Publish readiness only after the startup and loaded-memory checks pass.
        Move-Item -LiteralPath $pendingReady -Destination $ready
        Write-Host "Client endpoint: $apiBase (model $id). Create '$stop' to stop monitoring."
        $watch = [Diagnostics.Stopwatch]::StartNew()
        while (!(Test-Path -LiteralPath $stop -PathType Leaf)) {
            if ($server.HasExited) { throw 'Test router exited; inspect the private logs.' }
            if ($watch.Elapsed.TotalSeconds -ge $MonitorTimeoutSeconds) { throw 'Client monitoring timed out.' }
            $null = Measure-Headroom -RequireWorkerGpu
            Start-Sleep -Milliseconds 100
        }
        $null = Measure-Headroom -RequireWorkerGpu
        Write-Host 'Client monitoring finished.'
        return
    }

    $passed = 0
    for ($i = 0; $i -lt $prompts.Count; $i++) {
        $runNumber = $i + 1
        $messages = @(@{ role = 'user'; content = $prompts[$i] })
        $body = @{ model = $id; messages = $messages; max_tokens = $MaxTokens; temperature = 0; cache_prompt = $true; chat_template_kwargs = @{ enable_thinking = [bool] $Thinking } }
        $coldResult = Invoke-Router 'v1/chat/completions' $body
        $cold = $coldResult.Data
        Save-Response $runNumber 'Cold' $cold
        if ($cold.timings.cache_n -gt 64) { throw 'Cold request reused more than a short common prefix.' }
        if ($cold.timings.prompt_n -lt 0.8 * $MinContext) { throw 'Cold prompt is shorter than 80% of the requested context target.' }
        Save-TurnTiming $runNumber 'Cold' $coldResult 500 $MaxTokens

        $turn = @{ role = 'assistant'; content = $cold.choices[0].message.content }
        if ($cold.choices[0].message.reasoning_content) { $turn.reasoning_content = $cold.choices[0].message.reasoning_content }
        $history = $messages + @($turn)
        $body.messages = $history + @(@{ role = 'user'; content = $FollowUp })
        $body.max_tokens = $ShortMaxTokens
        $shortResult = Invoke-Router 'v1/chat/completions' $body
        Save-Response $runNumber 'FollowUp' $shortResult.Data
        $short = $shortResult.Data.timings
        if ($short.cache_n -lt 0.8 * $cold.timings.prompt_n) { throw 'Follow-up did not reuse most of the previous context.' }
        Save-TurnTiming $runNumber 'FollowUp' $shortResult 100 $ShortMaxTokens
        Write-Host ("Run {0}: {1:N1} prefill tok/s, {2:N1} long-decode tok/s; cached {3} tokens at {4:N1} tok/s in {5:N2}s wall ({6:N2}s prompt, {7:N2}s generation)" -f
            $runNumber, $cold.timings.prompt_per_second, $cold.timings.predicted_per_second, $short.predicted_n, $short.predicted_per_second,
            $shortResult.Seconds, ($short.prompt_ms / 1000), ($short.predicted_ms / 1000))

        if ($i -lt $qualityTasks.Count) {
            $task = $qualityTasks[$i]
            # Branch from the same history, but don't count quality requests in performance metrics.
            $body.messages = $history + @(@{ role = 'user'; content = $task.Prompt + "`nReturn only the corrected .NET regex pattern (no quotes, code fences or explanation). Use syntax supported by RegexOptions.NonBacktracking." })
            $body.max_tokens = 160
            $quality = (Invoke-Router 'v1/chat/completions' $body).Data
            Save-Response $runNumber 'quality' $quality
            if (!$quality.timings -or $quality.timings.cache_n -lt 0.8 * $cold.timings.prompt_n) { throw 'Quality task did not reuse most of the previous context.' }
            $ok = $quality.choices[0].finish_reason -eq 'stop' -and (Test-CodingPatch $task ([string] $quality.choices[0].message.content).Trim())
            if ($ok) { $passed++ }
            [pscustomobject] @{ Task = $task.Id; Passed = $ok } | ConvertTo-Json -Compress |
                Add-Content -LiteralPath (Join-Path $root.FullName 'quality.jsonl')
            Write-Host "Quality $($task.Id): $ok"
        }
    }
    Write-Host "Quality score: $passed/$($qualityTasks.Count)"
} finally {
    if ($Monitor -and $ready) { Remove-Item -LiteralPath $ready -ErrorAction SilentlyContinue }
    $client.Dispose()
    # Capture any worker not yet sampled, but only while the original router is alive.
    try { $null = Get-TestWorkers } catch { Write-Warning "Worker discovery during cleanup failed: $($_.Exception.Message)" }
    foreach ($process in (@($server) + @($workers.Values))) {
        if ($null -eq $process) { continue }
        try {
            if (!$process.HasExited) {
                $process.Kill()
                $process.WaitForExit()
            }
        } catch {
            if (!$process.HasExited) { Write-Warning "Cleanup failed for test process $($process.Id): $($_.Exception.Message)" }
        } finally {
            $process.Dispose()
        }
    }
}
