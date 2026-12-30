# llama.cpp tuning playbook

Benchmark llama.cpp on your hardware without touching the live server. Compare latency and throughput while checking context, memory, and coding quality.

## Get started

The automated runner targets **Windows with CUDA and PowerShell 7.4+**. You can invoke it from WSL using native Windows PowerShell and a checkout on the Windows filesystem. On other hosts, use the same comparison procedure with your own memory monitoring. This repository does not ship llama.cpp binaries or model weights.

1. **[Inspect and set up llama.cpp](docs/setup.md).** Confirm your build, model revision, quant, and actual memory allocations. Reuse your existing installation and the default Hugging Face cache where possible.
2. **[Run an isolated benchmark](docs/tuning.md).** Copy the preset, choose a free loopback port, and smoke-test the minimum per-slot context before timing anything. Leave the live server alone.
3. **[Compare and validate](docs/tuning.md#5-compare-results-and-diagnose-moe).** Test one change between two passes of the unchanged control, with at least three fresh, matched prompts per pass. Report the benefit, memory cost, and quality result before deciding whether to apply it.

## Repository map

| Path | Purpose |
| --- | --- |
| [`docs/setup.md`](docs/setup.md) | Inspect the installed build, research the model, and fetch missing assets when needed. |
| [`docs/tuning.md`](docs/tuning.md) | Prepare presets and workloads, run paired measurements, and decide whether to apply a change. |
| [`scripts/Measure-LlamaRouter.ps1`](scripts/Measure-LlamaRouter.ps1) | Measure cold and cached turns, or monitor a client under RAM and GPU guards. |
| [`scripts/CodingQuality.ps1`](scripts/CodingQuality.ps1) | Define the fixed coding tasks and their checks. |
| [`scripts/moe-cache-tune.py`](scripts/moe-cache-tune.py) | Optional upstream calibration for the GPU expert cache and CPU share. |
| [`benchmarks/`](benchmarks/) | Hardware-specific results and example presets. |

## Example results

In the [Qwen4 on RTX 3060 profile](benchmarks/qwen4-35b-a3b/README.md), median short-task **time to a correct answer** was **16.29 s** at 8 GiB (3/3 correct) and **19.70 s** and **18.71 s** in the two 6 GiB controls (3/3 and 2/3). The incorrect answer is excluded from timing. These were short prompts in a 128K slot, not a near-full context benchmark.

See [CONTRIBUTING.md](CONTRIBUTING.md) for validation and profile submissions.

## License

[MIT](LICENSE)
