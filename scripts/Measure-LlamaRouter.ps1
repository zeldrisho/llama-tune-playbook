#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $BinaryDirectory,
    [Parameter(Mandatory)] [string] $Preset,
    [Parameter(Mandatory)] [string] $Model,
    [Parameter(Mandatory)] [int] $MinContext,
    [Parameter(Mandatory)] [string[]] $PromptFile,
    [Parameter(Mandatory)] [string] $FollowUp,
    [int] $Port = 19931,
    [int] $MinAvailableMiB = 1536,
    [int] $MaxSharedGrowthMiB = 256,
    [int] $MaxTokens = 160,
    [int] $TimeoutSeconds = 300,
    [switch] $DirectIo,
    [switch] $Thinking,
    [switch] $Smoke
)

$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Run this with Windows pwsh.exe, including when invoking it from WSL.' }
if ($Port -lt 1024 -or $Port -gt 65535 -or $MinContext -lt 1 -or $MinAvailableMiB -lt 1 -or $MaxSharedGrowthMiB -lt 1 -or $MaxTokens -lt 1 -or $TimeoutSeconds -lt 1) { throw 'Invalid port, context, memory limit, or request limit.' }
if (!$Smoke -and $PromptFile.Count -lt 3) { throw 'Supply at least three distinct cold prompt files, or use -Smoke for a startup check.' }
$prompts = @($PromptFile | ForEach-Object { Get-Content -LiteralPath $_ -Raw })
if (@($prompts | Sort-Object -Unique).Count -ne $PromptFile.Count -or (@($prompts | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count)) {
    throw 'Cold prompts must be distinct and nonempty.'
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

$start = @{
    FilePath = $exe
    WorkingDirectory = $bin
    ArgumentList = "--host 127.0.0.1 --port $Port --offline --models-max 1 --no-models-autoload --models-preset `"$copy`""
    RedirectStandardOutput = (Join-Path $root.FullName 'router.out')
    RedirectStandardError = (Join-Path $root.FullName 'router.err')
    PassThru = $true
}
if ($DirectIo) { $start.Environment = @{ LLAMA_MOE_CACHE_DIRECT_IO = '1' } }
$client = [Net.Http.HttpClient]::new()
$client.BaseAddress = [uri] "http://127.0.0.1:$Port/"
$client.Timeout = [timespan]::FromSeconds($TimeoutSeconds)
$server = $null
$state = @{ SharedBaseline = $null; SharedHigh = 0 }
$counterPaths = '\Memory\Available MBytes', '\Memory\Page Writes/sec', '\GPU Process Memory(*)\Shared Usage', '\GPU Process Memory(*)\Dedicated Usage'
# These Windows performance counter names are localized; fail closed if unavailable.

function Measure-Headroom {
    $stats = (Get-Counter -Counter $counterPaths).CounterSamples
    $available = ($stats | Where-Object Path -Like '*available mbytes' | Select-Object -First 1).CookedValue
    $writes = ($stats | Where-Object Path -Like '*page writes/sec' | Select-Object -First 1).CookedValue
    $workerIds = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($server.Id)" | Select-Object -ExpandProperty ProcessId)
    $gpu = @($stats | Where-Object { $_.InstanceName -match '^pid_(\d+)_' -and [int] $Matches[1] -in $workerIds })
    $shared = ($gpu | Where-Object Path -Like '*shared usage' | Measure-Object CookedValue -Sum).Sum ?? 0
    $dedicated = ($gpu | Where-Object Path -Like '*dedicated usage' | Measure-Object CookedValue -Sum).Sum ?? 0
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
    try {
        if ($null -eq $Body) {
            $pending = $client.GetAsync($Route)
        } else {
            $content = [Net.Http.StringContent]::new(($Body | ConvertTo-Json -Depth 10 -Compress), [Text.Encoding]::UTF8, 'application/json')
            $pending = $client.PostAsync($Route, $content)
        }
        while (!$pending.IsCompleted) {
            if ($server.HasExited) { throw 'Test router exited; inspect the private logs.' }
            $null = Measure-Headroom
        }
        $response = $pending.GetAwaiter().GetResult()
        if (!$response.IsSuccessStatusCode) { throw "Router request $Route failed: $([int] $response.StatusCode)." }
        return ($response.Content.ReadAsStringAsync().GetAwaiter().GetResult() | ConvertFrom-Json)
    } finally {
        if ($null -ne $response) { $response.Dispose() }
        if ($null -ne $content) { $content.Dispose() }
    }
}

try {
    $null = Get-Counter -Counter $counterPaths
    $server = Start-Process @start
    $deadline = (Get-Date).AddSeconds(30)
    do {
        if ($server.HasExited -or (Get-Date) -ge $deadline) { throw 'Test router did not open its port; inspect the private logs.' }
        $listener = @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue)
        if (@($listener | Where-Object OwningProcess -NE $server.Id).Count) { throw 'A different process acquired the test port.' }
        if (!$listener.Count) { Start-Sleep -Milliseconds 300 }
    } until ($listener.Count)

    $entries = (Invoke-Router 'v1/models').data
    $entry = @($entries | Where-Object { $_.id -ceq $Model -or $Model -cin $_.aliases })
    if ($entry.Count -ne 1) { throw 'Supply exactly one model ID or alias visible in the router model list.' }
    $id = $entry[0].id
    $null = Invoke-Router 'models/load' @{ model = $id }
    $deadline = (Get-Date).AddSeconds(90)
    do {
        $null = Measure-Headroom
        $loaded = (Invoke-Router 'v1/models').data | Where-Object id -CEQ $id
        if ((Get-Date) -ge $deadline) { throw 'Worker did not load; inspect the private logs.' }
    } until ($loaded.status.value -eq 'loaded')
    if ([int] $loaded.context_length -lt $MinContext) { throw "Loaded context $($loaded.context_length) is below $MinContext." }
    if ($loaded.meta.n_ctx -and $loaded.meta.n_ctx -ne $loaded.context_length) { throw 'Worker and router context sizes disagree.' }
    Write-Host "Loaded $id at $($loaded.context_length) tokens per slot."
    $state.SharedBaseline = Measure-Headroom

    for ($i = 0; $i -lt $prompts.Count; $i++) {
        $messages = @(@{ role = 'user'; content = $prompts[$i] })
        $body = @{ model = $id; messages = $messages; max_tokens = $MaxTokens; temperature = 0; cache_prompt = $true; chat_template_kwargs = @{ enable_thinking = [bool] $Thinking } }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $cold = Invoke-Router 'v1/chat/completions' $body
        $coldSeconds = $clock.Elapsed.TotalSeconds
        if (!$cold.timings -or !$cold.choices[0].message.content) { throw 'No timing data or decoded response was returned.' }
        if ([int] $cold.timings.cache_n -gt 64) { throw 'Cold request reused more than a short common prefix.' }
        if (!$Smoke -and $cold.timings.prompt_n -lt 0.8 * $MinContext) { throw 'Cold prompt is shorter than 80% of the requested context target.' }
        $turn = @{ role = 'assistant'; content = $cold.choices[0].message.content }
        if ($cold.choices[0].message.reasoning_content) { $turn.reasoning_content = $cold.choices[0].message.reasoning_content }
        $body.messages = $messages + @($turn, @{ role = 'user'; content = $FollowUp })
        $clock.Restart()
        $follow = Invoke-Router 'v1/chat/completions' $body
        $followSeconds = $clock.Elapsed.TotalSeconds
        if (!$Smoke -and (!$follow.timings -or $follow.timings.cache_n -lt 0.8 * $cold.timings.prompt_n)) { throw 'Follow-up did not reuse most of the previous context.' }
        [pscustomobject] @{ Run = $i + 1; ColdSeconds = $coldSeconds; Cold = $cold.timings; FollowUpSeconds = $followSeconds; FollowUp = $follow.timings } |
            ConvertTo-Json -Depth 6 -Compress | Add-Content -LiteralPath (Join-Path $root.FullName 'timings.jsonl')
        $cold, $follow | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $root.FullName "responses-$($i + 1).json")
        Write-Host ("Run {0}: {1:N1} prompt tok/s, {2:N1} generation tok/s, {3:N2}s cached follow-up" -f ($i + 1), $cold.timings.prompt_per_second, $cold.timings.predicted_per_second, $followSeconds)
    }
} finally {
    $client.Dispose()
    if ($null -ne $server -and !$server.HasExited) {
        $server.Kill($true)
        $server.WaitForExit()
    }
}
