# AniShelf - Developer Notes

## Workflow

- Use Makefile targets (`make help`). Don't run `make format` (rewrites the repo) unless asked; format touched files with `swift format -i <paths>`.
- Validate on the affected platform: iOS with `make test-sim`, and `make run-sim` for runtime or UI behavior (its library is disposable test data); macOS with `make build-mac`, `make run-mac-vm` for UI checks (a throwaway copy of the live library in the Mac VM; one agent at a time), and `make run-mac-lab` when asked to launch the same on this Mac.
- Use an already booted simulator when it's free; for parallel work, create and boot your own (`AniShelf-<task>`), pass `SIM=<name or UDID>` to Make, and delete it when done. Keep at most three booted in total.
- Do not run physical-device targets (`run-device`, `test`, `test-app`, `test-app-live-fetch`) unless explicitly asked.
- Create worktrees under `.worktrees/`, one per parallel task.
- Use the `docs-ai` skill before changing non-trivial behavior, and for substantial features and decision-shaping fixes. If the skill isn't installed, ask before writing a docs-ai record.

## Code Style

- New Swift files start with this header, using the real creation date:
  ```
  //
  //  FileName.swift
  //  AniShelf
  //
  //  Created by <OpenAI Codex | Claude Code> on behalf of Samuel He on YYYY/M/D.
  //
  ```
- Give scrollable content under a navigation bar (including each step of a multi-step sheet) `.preferredNavigationBarScrollEdgeEffect()`, then `.navigationTitle(...)`, `.inlineNavigationTitle()`, `.toolbar`. In sheets, put dismiss at `.cancellationAction` with `SheetCloseLabel`, draw save with `SheetConfirmLabel`, and put other buttons at `.sheetLeading`/`.sheetTrailing`; raw `.topBar*` placements break the Mac's sheet bar.
- Don't condition ordinary animations on `accessibilityReduceMotion`. Add Reduce Motion handling only for substantial spatial or continuous motion, and only after asking.

## Testing

- Run the smallest relevant target. Narrow app tests with `APP_TEST_ONLY='MyAnimeListTests/LibraryMetadataRefreshTests'` (whitespace-separated) and DataProvider tests with `DATAPROVIDER_TEST_FILTER='LibrarySyncTests'` (`|`-separated).
- Add the fewest tests that protect distinct behavior; extend existing ones where possible.

## Commits

- Commit only when asked; push only with explicit authorization. Use conventional commits: `<type>: <Imperative subject>`, no trailing period.
- Fold small corrections into the unpushed commit they fix; give non-trivial work, such as a fix that took real diagnosis, its own commit. Ask before rewriting pushed commits or commits you didn't create in this task.
- Other agents may share the working tree. Stage by path, never `git add -A`/`.`/`commit -a`; use `git add -p` when a file holds unrelated edits (often `Localizable.xcstrings`), and review the staged diff.

## Releases

- Use the `anishelf-release` skill for every release.

## SwiftData Migrations

- Never edit a shipped schema version in place; add a new version and stage.
- On a version bump, qualify model references in older schema files (`SchemaV2_7_3.AnimeEntrySeasonSummary`); once `CurrentSchema` advances, bare names resolve to the new types.
- Keep `MigrationPlan.swift` to orchestration. Extract on the old models (`migrationDTO()`), rebuild on the new ones, and reuse the shared DTO bridges (`AnimeEntryMigrationDTO`, `AnimeEntryDetailDTO`) instead of copying field lists.

## Localization

- Add `ja` and `zh-Hans` translations for new or changed user-facing text in `MyAnimeList/Resources/Localizable.xcstrings`, with no space between CJK and Latin text, digits, or placeholders (`关于AniShelf`, `%lld件`).
- Edit the catalog with `xcstrings-crud`. It can't set comments, `extractionState`, or substitutions; edit those by hand and keep keys sorted.
- Pass string literals straight to `LocalizedStringKey` APIs (`Text`, `Button`, `.help`…); use `LocalizedStringResource` for strings held in properties, models, or enums.

## Website

- When screenshots or user-facing feature names change, report the follow-up needed in `../anishelf-site`; edit it only when the task covers it.
