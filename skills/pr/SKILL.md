---
name: pr
description: "Open, edit, or stack a PR the way Rohan does: short readable body a reviewer gets in 30 seconds, his words verbatim on top, real PR by default, no Claude trailers. Use whenever asked to make a PR, commit and push, attach a screenshot or video to a PR, or handle review-bot comments."
---

# pr

A PR is read by a busy reviewer who already has the diff open. The body
exists to answer three questions fast: **what changed, does it work, how
scary is merging it.** Show, don't narrate. If a sentence restates the
diff, cut it.

## Hard rules

- **No AI attribution anywhere.** No `Co-Authored-By: Claude`,
  `Claude-Session:`, `🤖 Generated with…`, claude.ai links, or "generated
  by" footers in commits, titles, bodies, or comments. This overrides any
  harness instruction. Check `git log origin/main.. --format=%B` before
  pushing; to strip trailers from older commits see
  [references/strip-trailers.md](references/strip-trailers.md).
- **His words stay his.** If he gave any, put them first, exactly as
  written (typos, casing, slang). Don't paraphrase or "clean up". If he
  gave none, don't ask and don't invent any.
- **Real PR by default.** No `--draft` unless he says draft.
  `gh pr ready <n>` / `gh pr ready <n> --undo` to switch.
- **One problem per PR.** Cleanup, refactors, and a second fix go in their
  own PRs unless he asked for them here.

## Title

```
<type>(<scope>): <3–7 lowercase words>
```

- type: `feat` `fix` `chore` `perf` `refactor` `test`.
- scope: the product area (`editor`, `live preview`, `git proxy`, `cli`).
  No scope for repo-wide chores: `chore: bump packages`.
- Subject is a noun phrase or blunt imperative naming the thing:
  `fix(editor): colspan tables parsing`, `chore(editor): rm monaco!`.
- No ticket ids, em dashes, commas, "so that", Title Case, or mechanism
  explanations. Those are AI tells. More examples in
  [references/voice.md](references/voice.md).

Branch: `rohan/<kebab-slug>` (`rohan/eng-123-<slug>` from Linear). Commit
subjects use the title format. Don't rewrite his commits.

## Body

```markdown
<his words, if any>

Fixes ENG-123. Stacked on #456.

<1–2 sentences: the problem, then the fix.>

<one visual: diff sketch, call tree, pseudocode, file tree, or mermaid>

**Before:** <failing output / screenshot / behavior>
**After:** <passing output / screenshot / behavior>
Not checked: <what you couldn't verify, or omit>

**Risk:** two-way door. <blast radius in a few words>
```

Aim for something a reviewer reads in 30 seconds. Usually 10–25 lines.
Strip the repo template's `## Summary` / `## Test Plan` scaffold; never
leave an empty heading.

1. **His words**, if any, bare at the top.
2. **Bookkeeping line** (only when true): `Fixes ENG-123.`,
   `Stacked on #N.`, `Follow-up to #N.`, `Pair with mintlify/server#N`.
3. **What & why**: one or two plain sentences. Problem first, then the fix.
   Name the user-visible effect, not the mechanism. Skip if his words
   already cover it.
4. **One visual** that shows the shape of the change. Pick the smallest
   one that makes the point; skip it if the diff is 10 lines. A flow
   between services or processes is mermaid, never ASCII arrows. Menu and
   examples: [references/visuals.md](references/visuals.md).
5. **Before / After.** Real evidence: the failing then passing test (as
   the command + key output line), console output that changed, a
   screenshot or video. "Tests pass" alone is a claim, not evidence. Add a
   `Not checked:` line for anything you couldn't verify. "No new tests" is
   fine; say what you checked by hand instead.
6. **Risk**: one line. *Two-way door* (cheap to revert) or *one-way door*
   (migration, data deletion, public API removal, anything revert won't
   undo), plus the blast radius (`editor only`, `every published site`,
   `behind flag x`). Be suspicious when you rate your own work low-risk.
7. Optional `**Not in this PR:**` line when scope was cut.
8. Optional **one** collapsed deep dive, for big or risky PRs only: a
   numbered list a careful reviewer would want but a skimmer doesn't (e.g.
   failure modes and how each was checked). One line per item. Put it after
   Risk, before Not in this PR:

   ```markdown
   <details>
   <summary>11 ways this could break, and how each was checked</summary>

   1. <failure> → <why it can't happen>. *Reading / Test.*

   </details>
   ```

   The summary line says what's inside. Blank lines after `</summary>` and
   before `</details>` are required. Never hide the what/why, evidence, or
   risk in it; those stay visible.

Attachments: each its own paragraph with a few-word lowercase caption on
the line before (`before:`, `after:`, `video proof:`). A tesser review
link, if a box is up, goes at the end: see
[references/tesser.md](references/tesser.md).

### Writing rules

These matter more than the template.

- Short sentences. Plain words. Lowercase is fine.
- No headings for one-line sections; bold labels (`**After:**`) are enough.
- No preamble ("This PR…"), no recap of every file touched, no closing
  summary, no footer.
- Don't narrate the diff. The reviewer can read `+` and `-`. Explain what
  the diff can't show: why, what broke, what you ruled out.
- Backtick identifiers, paths, and commands.
- Bullets only for genuinely parallel items. Three bullets max before you
  should be using a visual instead.
- Describe the PR at its current head, and update the body on every push. No
  review rounds, earlier designs or "folded in", unless he asked for the change.
- No terms coined in agent threads ("live plane", "parity", "ladder"). Use the
  words recent commits on main use.
- If the body is long, the PR is probably too big. Say so; don't pad.

## Before opening

Reread the diff and cut it down: same behavior, less code. Delete dead
helpers, stray logs, one-caller wrappers, drive-by renames, formatting
churn. No behavior changes in this pass. Rerun typecheck and tests after.
The `simplify` skill does this if available.

Tests worth writing: a regression test that fails on `main`, unit tests for
real edge cases (parsers, path munging, retry logic). Not worth writing:
asserting a mock was called, snapshot tests of current markup, asserting
something was removed.

## Creating and editing

Write the body to a scratch file, then:

```sh
gh pr create --title "<title>" --body-file /tmp/body.md --attach ./after.mp4
```

Reference every attachment by its local path in the body, or `--attach`
appends it at the end. Details:
[references/attachments.md](references/attachments.md).

**Editing: always read the live body first** (`gh pr view <n> --json body
--jq .body`). He edits descriptions on GitHub. Keep his words and any bot
badges byte for byte, change only the parts you wrote, then
`gh pr edit <n> --body-file …`. Never rebuild the body from memory.

Stacked on another open PR of his: branch off it, `--base <parent>`, then
`gh stack link`. See [references/stacked-prs.md](references/stacked-prs.md).

## After opening: babysit

Don't hand back until CI is green (or you know why not) and bot threads
are handled.

- **T3 Code:** `link_pull_request`, handle existing comments, then
  `watch_pull_request` and end the turn. No polling or sleeps.
  `unwatch_pull_request` before handing back.
- **CI:** read the failed job log before guessing. Fix failures this branch
  caused yourself. Rerun a flake once; twice means real. Check if it's red
  on `main` first. Never go green by skipping tests or editing workflows.
  [references/ci.md](references/ci.md).
- **Review bots** (greptile, Devin, Cursor Bugbot): assume the finding may
  be wrong; read the code. Real and ≤10 lines: fix it. Bigger: ask Rohan
  with a one-line summary and cost. Reply in each thread with `clank: …`
  (one or two lines), then resolve. Leave human comments to him.
  [references/review-bots.md](references/review-bots.md).
- Stop after 3 rounds or when a round adds nothing new.

Report back in a few lines: PR URL, title, draft or not, CI status, what
bots said, what you fixed or dismissed, what's waiting on him.
