---
name: docs-ai
description: Read and maintain a project's docs-ai/ decision records. Use before changing non-trivial existing behavior, when investigating why code works the way it does, when a comment cites `docs-ai NNN`, and when planning or finishing a substantial feature or decision-shaping fix. Use only in projects that have already adopted docs-ai/, never create docs-ai/ unprompted.
---

# docs-ai

`docs-ai/` is the project's curated product and design history. Future humans and agents use it to understand why the project is built this way. Read `docs-ai/README.md` for the index and `docs-ai/workflow.md` for project-specific rules. The project workflow takes precedence.

Adapted from [onevcat/Prowl](https://github.com/onevcat/Prowl/blob/main/.claude/skills/write-ai-doc/SKILL.md).

## Reading

- Before changing behavior that a `docs-ai NNN` comment explains, read that record.
- When delegating, name the records that apply.

## When to write one

Create a numbered entry when either condition holds.

- A substantial feature introduces an enduring product or architecture decision.
- A non-trivial fix reveals a root cause, design choice or behavior that should guide future implementation.

Skip reviews, audits, routine investigations, debugging, test runs, status reports, formatting, dependency bumps and docs-only changes unless explicitly requested. Time spent and interesting findings alone do not qualify. When in doubt, skip.

## What to keep

Write for the next agent changing this behavior. What would it have to rediscover by running an experiment, investigating a failure or asking the maintainer? Preserve that. Link existing explanations.

- Explain what constraint drove the decision, what could break if reversed, and any trade-off accepted. Mention rejected alternatives only when seriously considered and still informative. Never invent a rationale. Label inferences and say when the reason is unknown.
- Make the decision understandable without opening the source. Explain mechanisms that establish cause and effect. Use searchable symbols to locate surprising behavior. Skip file inventories and implementation walkthroughs.
- Keep numbers that distinguish approaches, establish a fix or define a meaningful constraint. Omit incidental tuning and layout values.
- Skip routine pass reports. Keep regression cases, failures that shaped the fix and test names that locate non-obvious coverage. Qualify each claim where it appears. Report only checks you ran.

**One decision**

> Limiting concurrent decoding failed to limit cache growth because the image library retained decoded images across batches. Exports now reuse cached images without adding entries. Across 64 disk hits, added cache cost fell from about 207 MB to zero. Device memory pressure remains unverified.

**Several independent decisions**

| Choice                                                                | Reason                                                                         |
| --------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| Show the time before the title in the inline widget.                  | The system truncates the end of the line, so a long title could hide the time. |
| Show a calendar date for episodes airing seven or more days from now. | A weekday alone made an episode eight days away look due tomorrow.             |

## Workflow

- **New entry.** Increment the highest three-digit directory number. Create `docs-ai/NNN-<kebab-slug>/000-plan.md` before coding. After implementation, write `001-action.md` and set the plan status to `Implemented ([action](001-action.md))`. For work in slices, write an amendment per slice and one action log when the last slice lands or the entry is superseded.
- **Amend an existing entry.** For a related fix or extension, add the next numbered file starting at `002-<topic>.md`. Append a dated link under Amendments in the plan. The plan is the sole complete index. Link individual amendments elsewhere when they save rediscovery.
- **Update earlier records.** Correct outdated descriptions in place and mention the correction in the amendment. Preserve the original rationale beside a reversal and mark it `Superseded by [00N](00N-topic.md)`. Mark closed issues `Resolved in [00N](00N-topic.md)`.
- **Point to it from the code.** Where a later edit could unknowingly undo the decision, explain the constraint in a comment that stands on its own, and append `(docs-ai NNN)`, or `(docs-ai NNN.00M)` for an amendment. Don't annotate every file you touched. When a decision is superseded, update the comments that cite it.
- **Redesign.** When work replaces the overall approach, create a new entry. Cross-link the plans and mark the old one `Superseded by [NNN-new-slug](../NNN-new-slug/000-plan.md)`.

Include docs with the change when a commit is authorized.

## Templates

Omit empty sections and example rows. In action logs and amendments, include material unresolved issues, deliberately deferred work, release prerequisites and migration hazards under Open issues.

### 000-plan.md

```markdown
# NNN — <Title>: Plan

|                 |                                       |
| --------------- | ------------------------------------- |
| **Status**      | Planned                               |
| **Anchor date** | YYYY-MM-DD                            |
| **Related**     | [NNN-other](../NNN-other/000-plan.md) |

## Background

The problem or observed failure and why it matters.

## Goals

What must change. Include non-goals when the exclusion is deliberate.

## Design / Approach

Specify behavior, ownership, data flow and boundaries. Merge with Decisions
when the reasoning is clearer beside the design.

## Alternatives & decisions

Which choices mattered and why.

## Validation and acceptance criteria

What must hold and how to check it.

## Amendments

- Updated YYYY-MM-DD: <one-line change> — see [002-topic.md](002-topic.md)
```

### 001-action.md

Compare the result with the plan. Record material deviations and their causes. Summarize across slices without recapping each amendment.

```markdown
# NNN — <Title>: Action Log

## Timeline

| Date       | Change      | Ref                         |
| ---------- | ----------- | --------------------------- |
| YYYY-MM-DD | <milestone> | <PR or commit if available> |

## Outcome & current state (as of YYYY-MM-DD)

What shipped and where to find it, especially when responsibility spans
subsystems. Include removals that affect users, compatibility, stored data
or future design choices.

## Deviations from plan

## Evidence

Observations that establish the outcome.

## Open issues
```

### Amendment (002+)

Short amendments can give context and decision in a paragraph or two without section headings.

```markdown
# NNN.00M — <Topic>

## Context

The problem or requirement that prompted the change.

## Decision

What changed and why.

## Evidence

## Open issues

## Refs

Separate implementation commits, useful source anchors or related decisions.
```

## Writing rules

- Write concise, factual English. Prefer tables for timelines and independent decisions.
- Format filenames and symbols as inline code. Verify repo-relative paths and label proposed or removed paths explicitly. Use relative links between records.
- Put short commit hashes in Timeline or Refs.
- Numbered records preserve decision history. Record later changes through amendments. Update unnumbered living documents in place and link to them where needed.
- Keep each `docs-ai/README.md` row current with the entry's status, plan link and action log link when available.
