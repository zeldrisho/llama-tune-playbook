# llama.cpp tuning playbook

An agent-led procedure for measuring and tuning llama.cpp on your own hardware and model. Only Windows with CUDA has been tried; the [example run](docs/results/qwen4-rtx-3060.md) is not a portable preset or a validated speedup.

**Give your agent this prompt:** “Use this playbook to benchmark and tune llama.cpp for my machine, model, and workload.”

## What the agent needs

Keep machine-local inputs in `.tuning.local.md` (gitignored): the binary folder, an already-cached model or local GGUF, minimum usable context, and a representative workload. If you already launch the server from a shortcut, app, or service, also record how it starts, which preset it reads, and the client it serves. The agent can detect hardware and inspect the binary itself. It should test a preset copy before proposing changes to the everyday launch.

## Run an isolated benchmark

Use the [Windows router runner](scripts/Measure-LlamaRouter.ps1) from Windows PowerShell 7.4 or later. From WSL, open `pwsh.exe` and use Windows paths for the binary, preset and prompts (`wslpath -w` converts WSL paths). The script runs on Windows because the server and GPU counters are on Windows; the repository can live on either filesystem.

```powershell
.\scripts\Measure-LlamaRouter.ps1 -BinaryDirectory '<binary folder>' `
  -Preset '<test preset.ini>' -Model '<router model ID>' -MinContext 65536 `
  -PromptFile '<prompt 1.txt>', '<prompt 2.txt>', '<prompt 3.txt>' `
  -FollowUp 'Give one regression test for your proposed change.'
```

Use different, comparable prompts for each cold run. The runner uses a separate loopback port and the local cache only, saves timings and memory samples in a private temp folder, and stops its own router and worker. Run it for each control and candidate; it does not pick or install a winner. Use `-Smoke` for a short launch check, and check the final candidate on a real task. The Windows GPU counters require English counter names; other systems can follow the procedure manually.

For everyday use with Pi, follow the [Pi llama.cpp guide](https://docs.earendil.com/pi/latest/llama-cpp): connect with `/login llama.cpp` and select the **preset** entry in `/model`, not the raw cache entry. After loading, check the context reported by the router and worker. If a change needs an environment variable, verify it reaches the worker through the way you actually launch the router.
