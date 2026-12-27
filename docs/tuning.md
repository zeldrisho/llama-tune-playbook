# Qwen4 tuning on a 12 GB RTX 3060

## What the server is doing

Pi connects to the llama.cpp router at `127.0.0.1:9931`. The router starts a model worker on demand using the INI preset. One server slot gets the full fitted context. Model weights are split between VRAM and the host; the large Engram table is in its own shard. The build supports reading eligible mapped tensors on demand, so both files must remain available on disk even when they are not fully resident in RAM.

## If automatic context comes up at 4K

In [b13721's fitter](https://github.com/ggml-org/llama.cpp/blob/b13721/common/fit.cpp#L496), context can be reduced **before** weights are moved off the GPU. The default floor is 4,096 tokens. Automatic fitting does not necessarily choose the largest context possible after partial offload.

This machine initially loaded at 4,096 tokens. The log also showed fitting reject a user-supplied tensor placement override. Removing `override-tensor = per_layer_token_embd=CPU` eliminated that error, but the next test still loaded at 4K. Adding `fit-ctx = 16384` while leaving `ctx-size` unset resulted in **16,384 tokens** in both the worker log (`n_ctx_slot`) and the loaded model's API metadata. Keeping `load-mode = mmap` avoids asking the server to preload the model into pinned host memory.

`moe-cache-fit = true` is an attempt, not a guarantee. The tested configuration reported that the model and context did not fit on the device even without the experts, so the optional **GPU MoE cache** was not enabled. Normal model fitting and inference still worked. Do not assume a speedup or stack manual expert placement, a GPU cache, and MTP without benchmarking. See the [MoE cache notes at b13721](https://github.com/ggml-org/llama.cpp/blob/b13721/docs/moe-cache.md).

## Measure before raising context

- **Verified smoke test:** 16K configured context, 38 prompt tokens and 21 output tokens, thinking off, about **18 generated tokens/s**. This was one short API request, not a filled-16K benchmark or an estimate of agent speed.
- **Memory snapshot:** about **10.8 GiB available RAM** and **11,710 MiB GPU memory in use** with the updated preset. The earlier configuration had only about **0.5 GiB available RAM**. These were point-in-time samples, not peak measurements.
- For a useful benchmark, try the same real Pi task and reasoning level at each setting. Record prompt processing, time to first token, generation speed, and whether tests pass. To test long context, actually fill the window with a realistic prompt and leave room for the reply. Compare steady-state runs separately from the first load.
- If trying a higher `fit-ctx`, restart the router after editing the INI. Check the active context after load. Revert if the model fails to load, Windows pages continuously, or latency becomes unacceptable. Leave MTP off until the baseline is stable.

High RAM usage does not wear out memory. NVMe reads during loading or Engram lookup are not the main endurance concern; sustained pagefile **writes** are. In Task Manager or Resource Monitor, watch available and committed memory, shared GPU memory, and disk activity during a real run. A hard fault can be a file-backed model read, not necessarily a pagefile write.

## Capture startup and worker logs

The normal shortcut logs to its console. For persistent logs, stop the existing server first, then run this from PowerShell:

```powershell
$bin = "$HOME\Downloads\llama-b13721-bin-win-cuda-13.5-x64"
$ini = "$HOME\.llama\models.user.ini"
$logDir = "$HOME\.llama\logs"
New-Item -ItemType Directory -Force $logDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Start-Process -FilePath "$bin\llama-server.exe" `
  -WorkingDirectory $bin `
  -ArgumentList "--models-preset `"$ini`"" `
  -RedirectStandardOutput "$logDir\qwen4-$stamp.stdout.log" `
  -RedirectStandardError "$logDir\qwen4-$stamp.stderr.log"
```

After asking Pi to load the model, search the latest logs for `n_ctx_slot`, `common_fit_params`, and `common_moe_cache_fit`. If the router is listening but the model hasn't loaded, the reported context can still be the GGUF's declared maximum.
