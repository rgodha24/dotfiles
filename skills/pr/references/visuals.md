# Visuals for the PR body

Pick the smallest view that makes the key point clear. Usually one. Keep
only the calls, files, and states a reviewer needs. Adapted from Dex
Horthy's `show-me` via mattpocock/skills `pr`.

Whenever a visual shows a change (old vs new behavior or code), use a
```diff block with `+`/`-` lines so GitHub colors it, never ```text.
Use ```text only for a shape that has no before/after.

**Diff sketch**: what changes when the surrounding shape already exists.
Match the shape to the topic:

```diff
 on(save)
-  write content
+  if content is unchanged
+    return cached result
+  write new content
```

```diff
 submitForm
   createSession
+    expandSkillMention
     launchAgent
```

**Pseudocode**: logic or an algorithm.

```text
on push to editor branch
  if branch has no editor metadata
    skip
  sync commits into hocuspocus doc
```

**Call tree**: runtime control flow.

```text
onLoadDocument
  loadFromGit
  reconcileWithYdoc
    resolveConflicts
```

**Component tree**: UI structure, with state and package boundaries that matter.

```text
<EditorPage>
  useBranchState()
  <Topbar>
    <BranchDropdown> (packages/ui)
```

**File tree**: refactors that move responsibility around.

```text
src/
├── sync/        # owns git <-> ydoc sync
└── nav/         # nav writes only
```

**Mermaid**: any flow with arrows: requests between services, a process
talking to another, a state machine, steps that branch. Never draw these as
ASCII arrow art in ```text (`->`, `└─`, `▼`, columns of boxes): it wraps and
misaligns on GitHub. Use `sequenceDiagram` for who-calls-whom over time,
`flowchart` for steps and branches, `stateDiagram-v2` for states.

```mermaid
sequenceDiagram
  Editor->>Server: save
  Server->>Git: commit
  Git-->>Server: sha
```

Mermaid gotchas, since you can't see it render:
- No `<...>` in labels or messages: it's read as HTML and vanishes. Write
  `boot id` not `<boot id>`.
- No `;` in a sequence message or note: it ends the line.
- Quote flowchart labels that have punctuation: `A["tar + ssh, then apply"]`.
- `<br/>` for a line break inside a note or node.

Skip the visual entirely when the diff is small enough to read in one glance.
