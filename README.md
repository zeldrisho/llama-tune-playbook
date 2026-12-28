# llama.cpp tuning playbook

An agent-led procedure for measuring and tuning llama.cpp on your own hardware and model. Only Windows with CUDA has been tried; the [example run](docs/results/qwen4-rtx-3060.md) is not a portable preset or a validated speedup.

**Give your agent this prompt:** “Follow [AGENTS.md](AGENTS.md) to benchmark and tune llama.cpp for my machine, model, and workload.”

Keep machine-local paths and preferences in `.tuning.local.md` (gitignored), not in the published results.
