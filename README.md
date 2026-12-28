# llama.cpp tuning playbook

Find out which llama.cpp settings improve performance for your model, hardware, and workload without changing your live setup. Compare prompt processing, generation speed, and cached follow-up latency while checking that the model still meets your context and output quality requirements.

## Get started

The automated runner targets **Windows with CUDA and PowerShell 7.4+**. You can invoke it from WSL using native Windows PowerShell and a checkout on the Windows filesystem. On other hosts, use the same comparison procedure with your own memory monitoring. This repository does not ship llama.cpp binaries or model weights.

1. **[Inspect and set up llama.cpp](docs/setup.md).** Confirm your build, model revision, quant, and actual memory allocations. Reuse your existing installation and the default Hugging Face cache where possible.
2. **[Run an isolated benchmark](docs/tuning.md).** Copy the preset, choose a free loopback port, and smoke-test the minimum per-slot context before timing anything. Leave the live server alone.
3. **[Compare and validate](docs/tuning.md#5-compare-results-and-diagnose-moe).** Test one change between two passes of the unchanged control, with at least three fresh, matched prompts per pass. Report the benefit, memory cost, and quality result before deciding whether to apply it.

## What the benchmark measures

- **Cold turns:** prompt processing, generation throughput, and total wall time.
- **Cached follow-ups:** client-observed latency, newly processed tokens, and cache reuse. Use wall time at comparable output lengths if fast agent turns are the goal.
- **Context, memory, and quality:** verify the loaded per-slot context, watch available RAM and shared GPU memory, and check three fixed coding tasks separately from timing. A speedup does not count if it comes from less context, memory spill, or worse output.

## What’s in this repository

| Path | Purpose |
| --- | --- |
| [`docs/setup.md`](docs/setup.md) | Inspect the installed build, research the model, and fetch missing assets when needed. |
| [`docs/tuning.md`](docs/tuning.md) | Prepare presets and workloads, run paired measurements, and decide whether to apply a change. |
| [`scripts/Measure-LlamaRouter.ps1`](scripts/Measure-LlamaRouter.ps1) | Measure one router configuration per invocation. |
| [`scripts/CodingQuality.ps1`](scripts/CodingQuality.ps1) | Define the fixed coding tasks and their checks. |
| [`profiles/`](profiles/) | Hardware-specific results and example presets. |

## Example results

The [Qwen4 on RTX 3060 profile](profiles/qwen4-rtx-3060/README.md) reports a provisional 128K run: **30.31 tok/s median** versus **11.65** and **10.59 tok/s** in the two controls. Available RAM fell to **2,504 MiB**, the controls drifted, and the run predated the fixed coding-quality gate. Use it to plan tests, not as a preset to copy.

## Working with an agent

Give the agent the setup and tuning guides, your llama.cpp build, model and quant, hardware, target context, and representative workload. Ask it to inspect the current setup first and get approval before downloading assets, changing live settings, or publishing results. If the agent uses llama.cpp, move it to a different backend for the test so it does not run on the router under test.

See [CONTRIBUTING.md](CONTRIBUTING.md) for validation and how to share a profile without including private files or raw logs.

## License

[MIT](LICENSE)
