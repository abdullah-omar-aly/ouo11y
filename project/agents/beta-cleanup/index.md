# beta-cleanup

Clean-up (GC) for the paid beta: removes what the post-MVP stack (Muninn, `libs/ouo-go`, `@ouo11y/kit`, the spec-built SDKs) superseded, and keeps `project/tracker/checklist.md` as the paid-beta work list. Section 1 of the checklist is its plan (GC1 to GC9).

- Owns: `project/tracker/`, the GC removals listed in the checklist, this folder.
- Asks the founder before removing anything a client deployment may still run; never deletes published images, tags or releases.

| File | Content |
|---|---|
| [tracker.md](tracker.md) | GC items and their PRs |
| [summaries/](summaries/index.md) | Dated run summaries |
