# Contributing

## Commit messages

Use a conventional prefix: `<type>(<scope>): <subject>` or `<type>: <subject>`. Allowed types are `feat`, `fix`, `ref`, `perf`, `docs`, `test`, `build`, `ci`, `chore`, `style`, `meta`, `license`, and `revert`.

Choose the narrowest accurate type and scope for the change, and describe the actual change in an imperative subject without a trailing period. Do not use vague subjects such as `update`, `cleanup`, `misc`, or `address feedback`. Use `!` only for a breaking change, and explain the affected contract in the body.

```text
docs: record 128K context probe results
fix: stop the router at the shared-memory guard
```

Keep machine-local paths, preferences, model files, and raw logs out of commits. The quick start in [README.md](README.md) explains the ignored local file for machine-specific inputs.

## Pull requests

Before opening or refreshing a pull request, inspect the current branch, the base branch, every commit in the branch, and the full diff. Branch from `main` rather than committing there. Keep the pull request title in the same conventional form and make it describe the whole branch change, not just the latest commit. Update it when later commits change the scope or approach.

Write the description as a cover note for reviewers, not a changelog, template, validation log, or file-by-file summary. Use the smallest structure that makes the change easier to review:

- **Small or obvious change:** one concise paragraph.
- **Feature, bug fix, or refactor:** the changed behavior and its effect; include the root cause, unchanged behavior, or non-obvious approach when relevant.
- **Contract or breaking change:** the affected API, schema, payload, config, permission, storage, or CLI surface, plus compatibility and migration guidance.
- **Operational, visual, or workflow change:** the user or operator effect, measured impact, and failure modes or flow where useful.
- **Broad or cross-cutting change:** the organizing principle, why the breadth is needed, and where review should start.

Describe concrete behavior and reviewer impact before implementation detail. Add motivation, risk, tradeoffs, migration notes, or review focus only when they help. Replace process jargon with specific behavior.

Do not add default `Summary`, `Changes`, or `Test Plan` sections. Omit routine validation unless it changes the risk assessment or explains meaningful regression coverage; for documentation, copy, or config changes, omit it by default. Use a reviewer aid only when it reduces reconstruction work, such as a compact before/after interface example, a small Mermaid diagram for an asynchronous flow, or a short rollout or review-order note. Do not paste commands, CI logs, validation dumps, commit logs, placeholders, or exhaustive file lists. Never include secrets, personal data, or support-ticket contents. Reference an issue only when it is verified (`Fixes` closes it; `Refs` only links it).

Open new pull requests as drafts. Write the body to a temporary Markdown file, then create the draft:

```bash
gh pr create --draft --title '<type>: <subject>' --body-file /tmp/pr-body.md
```

For an existing pull request, rewrite the title and body around the current full diff rather than narrating review history:

```bash
gh api -X PATCH repos/{owner}/{repo}/pulls/PR_NUMBER \
  -f title='<type>: <subject>' \
  -F body=@/tmp/pr-body.md
```

Skip refreshing the description for typo-only, formatting-only, and rename-only follow-ups.
