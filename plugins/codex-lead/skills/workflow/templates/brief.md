You are implementing stage <STAGE> of `<DESIGN DOC PATH>` (read it fully first, especially <SECTIONS>). Also read: <PACKAGES / READMEs / NOTES SECTIONS>.

You work in the git worktree `<WORKTREE>` on branch `<BRANCH>`; do not commit. You run **without a sandbox**: run tests and builds yourself and fix failures before you finish. Because there is no sandbox: only modify files inside this worktree (never touch `<MAIN CHECKOUT>`, the main checkout, or anything else outside the worktree), never read secret files (`.env`, API key files, credentials), never call real paid models or external paid services (use scripted/mocked outputs), never run git commands that commit, push, reset or switch branches.

## Project rules
<PASTE THE "给 Codex 的规则" SECTION OF .claude/codex-lead/project.md, OR DELETE THIS SECTION>

## Goal
<ONE PARAGRAPH: what this stage delivers and why; which later stages will build on it>

## Deliverables
1. <...>

## Scope rules
- May modify: <comma-separated globs, e.g. `src/a/**`, `test/a/**` — parsed by brief.sh as this stage's ownership>
- Must not modify: <...; files owned by other stages: ...>
- No new external dependencies unless listed here: <...>

## Parallel work with subagents
First, as coordinator, make the shared changes yourself (types, schemas, registries, package skeletons) so subagents start from a stable base. Then spawn up to 3 subagents (`spawn_agent` / `wait_agent`; use all 3 when the work splits that way) for independent parts: <SPLIT>. Give each subagent explicit file ownership; shared files (registries, schema, READMEs, the notes file) are edited only by you after subagents finish. Then integrate, run the full checks — <TYPECHECK / FORMAT COMMANDS FROM config.env>, and the full test suite **only through the machine-wide lock**: `bash '<SKILL>/scripts/lock.sh' run full-suite -- <CL_TEST>` — and fix everything. Targeted tests of the packages you changed may run without the lock.

## Acceptance (quick path only; otherwise see plan.md)
| AC | Criterion | Evidence expected | Status (lead fills at acceptance: pass / fail / unverified / deferred-by-user) | Evidence | Version | Environment |
|---|---|---|---|---|---|---|
| AC-01 | <observable result> | <test name / log / screenshot> | | | | |

## Tests (`<PREFIX>-Txx`)
- <behavior-level tests that prove the semantics, not just "no exception">
- Any text that will be shown to users or models must be real text: add a test that it contains no `??` placeholders (Windows encoding loss).
- Never weaken an existing negative test or golden result to make the suite pass. If a contract change requires editing an old test, keep the failing scenario and assert the new correct behaviour; list every edited old test in your summary.

## Docs and notes
- <README updates>
- <If CL_NOTES_FILE is set:> Append "<STAGE>" to `<NOTES FILE>`, continuing the existing numbering: every decision and deviation.

Do not stop to ask for confirmation and do not end with only a plan: implement everything, then the lead reviews the diff.

When done, print a concise summary: files created/changed, test counts you actually ran, decisions and deviations, known limitations, anything not done.
