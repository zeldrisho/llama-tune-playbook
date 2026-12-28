# llama.cpp tuning playbook

An agent-led procedure for measuring and tuning llama.cpp on your own hardware and model. Only Windows with CUDA has been tried; the [example run](docs/results/qwen4-rtx-3060.md) is not a portable preset or a validated speedup.

**Give your agent this prompt:** “Use this playbook to benchmark and tune llama.cpp for my machine, model, and workload.”

## What the agent needs

Keep machine-local inputs in `.tuning.local.md` (gitignored): the binary folder, an already-cached model or local GGUF, minimum usable context, and a representative workload. If you already launch the server from a shortcut, app, or service, also record how it starts, which preset it reads, and the client it serves. The agent can detect hardware and inspect the binary itself. It should test a preset copy before proposing changes to the everyday launch.

## Run an isolated benchmark

Use the [Windows router runner](scripts/Measure-LlamaRouter.ps1) from Windows PowerShell 7.4 or later (`pwsh.exe`). If you work from WSL, keep the checkout on the Windows filesystem (under `/mnt/c`, for example) and run the script from its Windows path. A WSL symlink to that checkout is fine; use `wslpath -w "$(pwd -P)"` from the repo root to get the native path instead of a `\\wsl.localhost\…` path that Windows may treat as remote. Pass Windows paths for the binary directory, preset, and prompts.

If the checkout doubles as your local llama.cpp config directory, keep binaries in `bin/` and your live settings in `models.user.ini`. Both are ignored by Git. The runner copies the chosen preset before testing; it does not change your shortcut or live config.

```powershell
.\scripts\Measure-LlamaRouter.ps1 -BinaryDirectory '<binary folder>' `
  -Preset '<test preset.ini>' -Model '<router model ID>' -MinContext 65536 `
  -PromptFile '<prompt 1.txt>', '<prompt 2.txt>', '<prompt 3.txt>' `
  -FollowUp 'Give one regression test for your proposed change.'
```

Use different, comparable prompts for each cold run. The runner uses a separate loopback port and the local cache only, saves timings, memory samples, and generated responses (`cold-*.json`, `follow-*.json`) in a private temp folder that it leaves behind, and stops its own router and worker. Responses may contain sensitive prompt content; remove the folder when finished. Run it for each control and candidate; it does not pick or install a winner. Use `-Smoke` with only binary, preset, model, and context to stop after the model loads; check the final candidate on a real task. The Windows GPU counters require English counter names; other systems can follow the procedure manually.

For everyday use with Pi, follow the [Pi llama.cpp guide](https://docs.earendil.com/pi/latest/llama-cpp): connect with `/login llama.cpp` and select the **preset** entry in `/model`, not the raw cache entry. After loading, check the context reported by the router and worker. If a change needs an environment variable, verify it reaches the worker through the way you actually launch the router.
