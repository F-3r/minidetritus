---
name: decompose
description: Break a complex task into smaller focused sub-tasks with clear intermediate deliverables. Use this skill when the user asks for planning, decomposition, staged execution, divide-and-conquer work, or when a large task would benefit from meaningful milestones, helper scripts, and meta-tooling that simplify later steps.
---

Use this skill when the task is too large, fuzzy, or multi-phase to attack as one block.

The goal is not to produce administrative checklists. The goal is to shape the work into a sequence of focused objectives that each produce something real:
- a working slice
- a visible user-facing improvement
- a validated intermediate artifact
- a reusable script, fixture, codemod, report, or diagnostic tool that makes the next steps faster and safer

## Core Standard

Decompose work into sub-tasks that are:
- **Focused**: each one has a narrow objective and a crisp success condition
- **Meaningful**: finishing it yields something worth showing the user
- **Executable**: small enough to complete and verify without carrying the whole project in your head
- **Progressive**: later tasks build on earlier tasks instead of duplicating effort
- **Instrumented**: when repetition or ambiguity exists, create helper tooling early

Avoid fake progress:
- “investigate codebase”
- “think about architecture”
- “refactor everything”
- “prepare for implementation”

Those may be necessary activities, but they are not good task boundaries by themselves. Convert them into outcomes with artifacts and proof.

## Planning Heuristic

Before writing the plan, compress the task into four things:

1. **Target outcome**
What must be true at the end for the user to consider the task done?

2. **Known constraints**
Tech stack, deadlines, safety constraints, compatibility requirements, repo norms, user preferences.

3. **Unknowns**
What facts are missing and actually threaten execution order?

4. **Natural seams**
Where can the work be split so each slice is independently useful or verifiable?

Then choose a decomposition that optimizes for momentum, not neatness.

## Preferred Shape Of A Plan

Good plans usually start with a thin vertical slice, then add tooling, then widen coverage:

1. Prove the path with the smallest end-to-end implementation.
2. Build the helper script/tool/codemod/harness that reduces repeated manual work.
3. Expand the solution across remaining cases with the new leverage.
4. Verify and harden with focused tests, diagnostics, or migration checks.

This is better than:

1. Read everything.
2. Design everything.
3. Implement everything.
4. Test everything.

## Meta Move: Build Tools For The Work

Go meta aggressively when it helps.

If a task contains repetition, broad surface area, or expensive manual checking, explicitly introduce an intermediate objective to build leverage:
- a search/report script to map the problem
- a codemod for repetitive edits
- a fixture generator
- a one-off migration verifier
- a parser or linter for a custom format
- a screenshot or DOM diff harness
- a local repro script
- a benchmark harness
- a data cleanup utility

The rule: if a small script can save repeated reasoning or reduce error rate across later steps, make the script early and use it.

Do not build meta-tooling as an excuse to avoid shipping. The helper must clearly simplify or de-risk later objectives.

## How To Define Each Sub-Task

For each objective, state:
- **Objective**: what narrow outcome this step delivers
- **Why now**: why it belongs at this point in the order
- **Artifact**: what concrete thing will exist afterward
- **Validation**: how success will be checked

A strong sub-task sounds like:
- “Implement one real import path end-to-end and prove it on a sample file”
- “Add a scanner script that inventories all legacy call sites and groups them by migration pattern”
- “Convert the dominant pattern with a codemod and run targeted tests on affected modules”

A weak sub-task sounds like:
- “Explore imports”
- “Handle edge cases”
- “Clean up code”

## Ordering Rules

Prefer this order:
- unblock unknowns that threaten the whole approach
- deliver one working slice
- build leverage for repetitive work
- scale coverage
- harden and verify

Do not front-load low-value cleanup unless it is a real blocker.

## What To Optimize For

Optimize for:
- early proof that the approach works
- intermediate outputs the user can inspect
- reduced cognitive load per step
- reuse of scripts/tools across later steps
- clear checkpoints where direction can be corrected cheaply

Do not optimize for:
- perfectly even task sizes
- exhaustive upfront analysis
- plans that only make sense if everything goes right

## Output Style

When presenting the plan, keep it compact and practical.

For each step, prefer a short block with:
- step name
- objective
- artifact
- validation

If relevant, mark which step should produce a helper script or tool and name the likely file or command shape.

## Example Pattern

For a broad migration, prefer:

1. Implement one representative case end-to-end.
Artifact: one migrated path working in code.
Validation: targeted test or manual repro passes.

2. Build an inventory or codemod tool for the dominant remaining patterns.
Artifact: script plus a report of affected files or automated edits.
Validation: dry run output matches the codebase reality.

3. Apply the tool to the high-volume cases and fix outliers manually.
Artifact: broad coverage across the codebase.
Validation: targeted suite passes; report shrinks to expected leftovers.

4. Add safety checks and regression coverage.
Artifact: tests, assertions, or validation script.
Validation: repeatable verification for future changes.

## Final Check

Before finalizing a plan, ask:
- Does each step produce something the user could review, run, or verify?
- Is at least one early step a real end-to-end slice?
- Did I introduce helper tooling where repetition or ambiguity makes it worthwhile?
- Are any steps still vague enough to hide risk?
- Can the next person execute each step without re-planning the whole project?

If not, tighten the plan until the answer is yes.
