# Repository Guidelines

## Project Structure

This playbook tunes llama.cpp on a user's machine and model. It includes a Windows router benchmark runner, but no bundled model data. The quick start is for humans; result examples describe individual runs, not portable presets.

## Tuning Procedure

Use `scripts/Measure-LlamaRouter.ps1` for one configuration; a single invocation is not a comparison.

1. **Discover.** Detect the GPU and dedicated VRAM, CPU, and installed and available RAM on the host. Read the version and `--help` from the user's server binary before choosing any options; use that build's help, not a flag list from another run. Check the ignored local config described in the README, then ask only for missing inputs: the binary folder, model, minimum usable context, and use case. Keep local paths and preferences in that config.
2. **Isolate.** Ask before downloading a model or changing existing configuration. Identify how the user normally launches the server, which preset and environment it inherits, and what client it serves. Save the current settings and benchmark a copy, not the live config. Use a separate test instance and a free port. Never restart the server you are running on; use a cloud-backed agent for the benchmark if necessary. Stop only processes you started. If you cannot run safely, mark the result unverified rather than guessing.
3. **Establish two baselines.** Measure the server with defaults first (supply only what is needed to load the model and isolate the server), then measure the saved user settings. Verify the actual per-slot context after loading. If a baseline cannot reach the minimum context or fails to load, record that failure; any smaller-context measurements are not like-for-like performance comparisons.
4. **Measure.** Use realistic prompts for the use case near the target context limit, with room for the reply and follow-up. Keep model, context budget for comparable runs, sampling, reasoning, output limits, and background load comparable. Record cold prompt processing, generation, and cached follow-up latency with cache reuse verified; use the median of at least three runs per configuration. Use a fresh, comparable prompt for each cold run and verify that it did not reuse a prior prefix. Never warm up and measure with the same prompt; this can inflate n-gram speculative results. Track dedicated and shared GPU memory, available RAM, and paging under load. Set memory stop conditions before testing; distinguish pagefile writes from file-backed reads.
5. **Compare.** Change one setting at a time. Run the unchanged control before and after each candidate and record run-to-run spread as well as the medians. If the two controls disagree, rerun the comparison rather than picking the more favorable control. Keep a change only if it beats both controls by more than the noise on the workload metric chosen in advance. Reject shared-GPU-memory spill, broken output, or failure to meet the minimum context, even if faster.
6. **Validate and report.** Run one real coding task end to end with the final candidate, checking the result (including relevant tests). Reject a faster configuration that fails it. Before proposing deployment, remove redundant options and confirm required environment settings reach the worker through the user's normal launcher. Record results per machine and model using the example format: environment, both baselines, best reproducible command if verified, before/after measurements, and what was rejected or deferred and why.

## Local Validation

### Documentation checks

Check Markdown links and run `git diff --check` before committing documentation. Say what was checked and what remains unverified.

## Documentation Style

Use short headings and fenced blocks for copyable commands. Take options from the installed binary's help rather than maintaining a flag list. Label measurements with the environment and distinguish startup checks from workload benchmarks.

## Commits and Pull Requests

Use the conventional commit and pull request format in [CONTRIBUTING.md](CONTRIBUTING.md). Explain what changed and why; report validation only when it changes the risk assessment or explains meaningful regression coverage. Keep local paths, preferences, model files, and raw logs out of commits.
