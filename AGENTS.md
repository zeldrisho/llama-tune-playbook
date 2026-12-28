# Repository Guidelines

## Project Structure

Follow [the tuning procedure](docs/tuning.md). The Windows benchmark runner is `scripts/Measure-LlamaRouter.ps1`; one invocation measures one configuration, not a comparison. Machine/model profiles belong under `profiles/`.

## Tuning Rules

- Research the installed build, model, and community reports before tuning. Use the binary's `--help` and source at its tag, not another setup's flags.
- Ask before downloading binaries, models, or tools, changing live settings, or committing a profile. Use an isolated router, a copied preset, and a free loopback port. Never stop a server you did not start or rely on the server under test to run the agent.
- Use fresh, comparable prompts, at least three runs per configuration, and an unchanged control before and after each candidate. Change one setting at a time. Reject insufficient context, shared-GPU-memory spill, and broken output; require the fixed coding quality gate and a win beyond control spread before recommending a winner.

## Local Validation

Run `git diff --check`, check Markdown links, and say what remains unverified when it affects review. Run a Windows smoke test when changing the runner if the hardware is available.

## Documentation Style

Use short headings and copyable commands. Label measured results with the build and hardware; keep community claims separate from local measurements. Use placeholders for local paths. Never commit private identifiers (including usernames in local paths), secrets, private prompts, raw logs, or model files. Explicitly authorized public attribution, such as a copyright notice, is allowed.

## Commits and Pull Requests

Follow [CONTRIBUTING.md](CONTRIBUTING.md).
