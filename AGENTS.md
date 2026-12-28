# Repository Guidelines

## Project Structure

This is a documentation-only playbook for running Unsloth Qwen4-35B-A3B with llama.cpp and Pi on Windows. There is no application source, test suite, or bundled model data.

- `README.md` is the quick start: download both GGUF shards, configure the router preset, start the server, and connect Pi.
- `docs/tuning.md` covers context fitting, memory use, benchmarks, and log capture. Put detailed troubleshooting there and link to it from the quick start when useful.

## Local Validation

There is no build step, automated test framework, or coverage target. Run `git diff --check` for whitespace issues, preview the Markdown, and verify relative links and command snippets.

For changes to commands or tuning settings, follow the quick start in Windows PowerShell. Start the router with `& "$bin\llama-server.exe" --models-preset "$HOME\.llama\models.user.ini"`, load the preset in Pi, and send a short inference request. Check `context_length` in `http://127.0.0.1:9931/v1/models` **after** the model loads and compare it with `n_ctx_slot` in the worker log. A short smoke test confirms inference works; it does not validate performance at a full context window. If you cannot run the setup, say what you checked and what remains unverified.

## Documentation Style

Use short, descriptive headings, inline code for flags and paths, and fenced `powershell` or `ini` blocks for copyable examples. Use relative links for repository pages. No formatter or linter is configured. State the llama.cpp build and hardware for measured results, and distinguish the preset's displayed model ID from the `UD-Q4_K_M` weights it loads.

## Commits and Pull Requests

The only existing commit is `chore: initial commit`. Use a short, imperative summary with a relevant prefix, such as `docs: clarify context verification`. In the PR, explain what changed and why, link related issues when available, and list what you validated. For tuning changes, include the tested build, hardware, and observed results. Keep GGUF shards and raw local logs out of the repository.
