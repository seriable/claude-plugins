# claude-plugins

English | [中文](README.md)

A Claude Code plugin marketplace. It currently contains:

## codex-lead

A full development workflow for any git project: Claude leads, Codex writes the code, and each reviews the other.

- **Full lifecycle**: requirements → design → plan → implement → review → merge → acceptance. You confirm the requirements; Codex reviews the documents read-only.
- **Isolated worktrees**: one branch and worktree per stage. Codex codes there (up to 3 subagents in parallel), and several stages can run at once.
- **Two-way review**: every round is reviewed read-only by a fresh Codex session plus a configurable number of parallel Claude reviewers; the lead verifies each finding and decides. Whoever wrote the code, the other side signs it off — the lead never signs off its own patches.
- **Disputes go to you**: each disagreement gets a fixed ID, the original raiser replies once, and if it is still unresolved you decide.
- **Safe merges**: the reviewed state is pinned as a snapshot commit, and anything changed after review must be re-reviewed. Merge transactions and full test runs take machine-wide locks and can be resumed after interruption. Addenda have a lifecycle, so a requirement that was never delivered blocks the merge.
- **Resumable**: the state file is only an index; recovery trusts git, logs and processes, so you can continue after clearing the conversation or moving machines.

### Install

In Claude Code:

```
/plugin marketplace add seriable/claude-plugins
/plugin install codex-lead@seriable-plugins
```

Then:

1. Once per machine: `/codex-lead:setup` (checks dependencies and enables subagents in the Codex config, with a backup; it does not change the global sandbox setting).
2. Once per project: `/codex-lead:init`, check the generated `.claude/codex-lead/config.env`, and fill in `project.md`.
3. For a large feature use `/codex-lead:plan <feature>`; for a small change `/codex-lead:stage <name> --quick`; or just say "let codex do …".

Requires git, the [Codex CLI](https://github.com/openai/codex) (logged in; with `codex exec resume` and `-o`), Python 3.7+, and Git Bash on Windows.

By default stage worktrees go in a `<repo>-wt` directory next to the repository (change it with `/codex-lead:init --wt-root`), and settings and locks live in `~/.codex-lead/`.

The plugin's prompts, templates and reports are written in Simplified Chinese; set `review_lang` to change the review language.

### Commands

| Command | Purpose |
|---|---|
| `/codex-lead:plan <feature>` | Requirements → design → plan |
| `/codex-lead:stage <stage> [--quick]` | Start a stage: worktree, brief, launch Codex |
| `/codex-lead:status` | Progress of every stage |
| `/codex-lead:resume [<stage>]` | Continue from where you stopped |
| `/codex-lead:accept <feature or stage>` | Acceptance: record status and evidence per criterion |
| `/codex-lead:config` | View settings |
| `/codex-lead:config set <name> <value> [--project]` | Change a setting (`--project`: current project only) |
| `/codex-lead:config unset <name> [--project]` | Reset to default |
| `/codex-lead:setup [--check]` | Machine-level Codex config |
| `/codex-lead:init` | Generate the project config |

### Settings

| Name | Meaning | Default |
|---|---|---|
| `reviewers` | Claude reviewers per round besides Codex (0–8) | 1 |
| `review_lang` | Language of review reports | Simplified Chinese |
| `review_rounds` | Rounds of full rework; after that only blockers and failures seen in real runs get fixed, constructed edge cases are recorded as known limitations | 2 |

Layering: defaults → `~/.codex-lead/settings.env` → project `.claude/codex-lead/config.env` → `local.env` → environment variables.

### Caveats

- Codex runs with `--dangerously-bypass-approvals-and-sandbox` (the Windows sandbox blocks test runs). Use it only in repositories you trust. Read-only review is enforced by prompts and before/after checks, not by isolation.
- The plugin never calls paid APIs on your behalf; real paid calls are made only by the lead within the scope you approve in `project.md`.

### Cost reference

In the author's own use, Claude Code is the cheaper side of this split. On a very heavy day, Codex cost about US$300 and Claude Code about US$100. Actual costs vary with project size, reviewer count and rework rounds; treat these as a rough guide.

## Development

```
bash tests/run.sh
```

Tests use a fake `codex` and never call real services.

## License

[MIT](LICENSE)
