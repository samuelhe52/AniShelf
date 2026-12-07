# AniShelf docs-ai rules

These add AniShelf specifics to the `write-ai-doc` skill.

- A SwiftData schema version or a new CloudKit field qualifies for an entry, even when the code change is small.
- Don't cite untracked or ignored paths such as `.build/`; write the observed result into the record instead.
- `docs/` holds public tutorials and images; internal design, history, contracts and runbooks go in `docs-ai/`. Asset-package READMEs stay with their assets.
- Files under an entry's `historical/` folder are preserved sources; don't edit them.
