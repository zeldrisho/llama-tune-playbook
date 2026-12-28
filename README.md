# llama.cpp tuning playbook

Find out which llama.cpp settings improve performance for your model, hardware, and workload without changing your live setup. Compare prompt processing, generation speed, and cached follow-up latency while checking that the model still meets your context and output quality requirements.

## Get started

Follow the [tuning guide](docs/tuning.md) to set up an isolated server, measure a baseline, and test one change at a time. The automated runner targets Windows with CUDA; you can follow the same procedure manually on other hosts.

If you're working with an agent, point it to the guide and tell it your model, hardware, and workload. Ask it to get your approval before downloading assets, changing live settings, or publishing results.

## Example results

The [Qwen4 on RTX 3060 profile](profiles/qwen4-rtx-3060/README.md) shows what worked on one machine and where the evidence fell short. Use it to plan tests, not as a preset to copy.

## License

[MIT](LICENSE)
