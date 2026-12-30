# Contributing

Start with the [tuning guide](docs/tuning.md). Contributions can improve the procedure, fix the benchmark scripts, or document a hardware-specific result. Put results and example presets in `benchmarks/`, and record the exact build, hardware, model, and workload. Keep community reports separate from your own measurements.

Keep binaries, model weights, live presets, secrets, private paths, benchmark prompts, and raw logs out of Git. Ask before downloading assets, changing live settings, or committing a profile.

## Validate your changes

- **Documentation:** Check changed links and run `git diff --check` before submitting any change.
- **Runner changes:** On Windows with PowerShell 7.4+ and CUDA, [define `$run`](docs/tuning.md#4-prepare-prompts-and-measure) and run `.\scripts\Measure-LlamaRouter.ps1 @run -Smoke` from the repository root. For changes to `-Monitor`, also verify readiness, client access, and cleanup after stop or timeout. Say if compatible hardware was unavailable.
- **Tuning changes:** Change one setting at a time. Use fresh, matched prompts and at least three trials per configuration, with the unchanged control measured before and after the candidate. Reject results with insufficient context, shared GPU memory spill, or broken output. Recommend a change only if it passes the fixed coding-quality gate and the gain exceeds control drift.

## Commits and pull requests

Use a conventional prefix for commit subjects and PR titles: `<type>(<scope>): <subject>` or `<type>: <subject>` (e.g., `fix(benchmark): retain process handles`). Choose the narrowest accurate type and scope. Write an imperative subject without a trailing period. Use `!` only for a breaking external contract and explain what breaks in the PR body.

Review the full diff against the base branch. The title should describe the main change across the branch, not just the latest commit. Write the body as a short note to reviewers: lead with what changed and who or what it affects. Add motivation, risk, migration guidance, or review focus when it helps. A small change usually needs one paragraph and no headings. When updating a PR, describe the resulting change, not the sequence of revisions.

Don't write a changelog or file-by-file summary, add boilerplate `Summary`, `Changes`, or `Test Plan` sections, or paste commands and logs. Mention validation only if it changes the risk assessment or demonstrates meaningful regression coverage. Reference only verified issues; use `Fixes` to close an issue and `Refs` to link without closing it.
