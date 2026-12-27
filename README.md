# llama.cpp tuning playbook

Run **Unsloth Qwen4-35B-A3B `UD-Q4_K_M`** with Pi on Windows. This setup was tested with an RTX 3060 (12 GB VRAM), an i5-12400F, 32 GB RAM, an NVMe SSD, and llama.cpp **b13721** (`9835ebd03`).

## 1. Download the model

Run in PowerShell. The two GGUF shards total **35.18 GB**; the second shard is the Engram table. Keep both. This command skips the vision projector.

```powershell
$bin = "$HOME\Downloads\llama-b13721-bin-win-cuda-13.5-x64"
& "$bin\llama.exe" download -hf 'unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M' --no-mmproj
```

## 2. Add the router preset

Add or update this section in `%USERPROFILE%\.llama\models.user.ini`:

```ini
[unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M]
hf-repo = unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M
parallel = 1
mmproj-auto = false
flash-attn = on
load-mode = mmap
fit-ctx = 16384
moe-cache-fit = true
cache-ram = 512
```

`fit-ctx` sets the minimum that automatic fitting can reduce to; it does not pin `ctx-size`. The preset does not set reasoning effort or enable MTP.

## 3. Start the server and connect Pi

```powershell
& "$bin\llama-server.exe" --models-preset "$HOME\.llama\models.user.ini"
```

For a Windows shortcut, pass only `--models-preset "C:\Users\<username>\.llama\models.user.ini"` as the argument. Keep `llama-server.exe` as the target. Build b13721 rejects `--config` for this file. Do not put `-hf` on the server command line: it starts single-model mode rather than the router.

In Pi, run `/login llama.cpp`, use `http://127.0.0.1:9931`, then select the **preset** in `/model`. This build exposed it as `unsloth/Qwen4-35B-A3B-GGUF:Q4_K_M`, even though the preset loads Unsloth's **`UD-Q4_K_M`** weights. Use `/thinking` to choose the reasoning level.

```powershell
Invoke-RestMethod 'http://127.0.0.1:9931/v1/models' |
  Select-Object -ExpandProperty data |
  Select-Object id, context_length, @{Name='status'; Expression={$_.status.value}}
```

Check `context_length` **after the model is loaded**. Before that, the router can report the model's declared maximum instead of the active context.

See [tuning and troubleshooting](docs/tuning.md) for the 4K fallback, memory checks, and benchmark results. See the [Pi llama.cpp guide](https://docs.earendil.com/pi/latest/llama-cpp) for model management.
