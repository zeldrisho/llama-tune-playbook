# Repository Guidelines

## Project Structure

This repository is a llama.cpp tuning playbook, not the llama.cpp source tree. Start with [docs/tuning.md](docs/tuning.md). `scripts/Measure-LlamaRouter.ps1` measures one router configuration per invocation; `scripts/CodingQuality.ps1` defines fixed coding tasks and their checks. Keep published measurements and example INI files in model directories such as `benchmarks/qwen4-35b-a3b/`, and document the hardware in each profile.

## Local Development and Testing

- Run `git diff --check` and verify changed Markdown links. There is no repository build or standalone unit-test suite.
- For runner changes, use Windows PowerShell 7.4+ (`pwsh.exe`, also from WSL) and a compatible Windows CUDA build. From the repository root, use `.\scripts\Measure-LlamaRouter.ps1 @run -Smoke` to check startup and loaded context. Define `$run` as shown in the tuning procedure. Note if the hardware smoke test was unavailable.
- For tuning changes, run the full benchmark with fresh, matched prompt sets and at least three trials per configuration. Change one setting at a time and measure the unchanged control before and after the candidate. Reject insufficient context, shared-memory spill, or broken output. Recommend a candidate only if it meets the fixed coding-quality gate and the improvement exceeds control drift.

## Style and Naming

Match the surrounding code: four-space indentation and `Verb-Noun` names for PowerShell functions. Preserve llama.cpp option spelling in INI presets. Keep Markdown headings short and commands copyable. Label measurements with the exact build and hardware, and distinguish them from community reports.

## Safe Local Configuration

Check the installed binary’s `--help` and its tagged source before choosing flags. Use a copied preset, an isolated offline router, and a free loopback port. Never stop a server you did not start. Keep the agent supervising the benchmark on a separate backend from the client under test. Ask before downloading assets, changing live settings, or committing a profile. Keep binaries, weights, live presets, secrets, private paths, prompts, and raw logs out of Git.

## Commits and Pull Requests

Follow [CONTRIBUTING.md](CONTRIBUTING.md). Use imperative Conventional Commit subjects and PR titles, such as `fix(benchmark): retain process handles`. Explain what changed and why, link only verified issues, and report validation when it matters for review.
