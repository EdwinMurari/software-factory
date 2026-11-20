# Ticket lenses

**Status:** ready-for-agent

## Problem

The set stage is slow, and most of its work is not about the set.

Evidence from three runs (`living-room`, `search-words`, `direct-candidate-sources`):

- 53 lens rounds ran. Only 3 were clean.
- 209 fix items. 148 (71%) were code-quality or test-gap items.
- Those items are local to one ticket's code. They do not need the full diff.
- Only 45 items (22%) were bugs or performance problems.
- A late quality fix rewrites code that the ticket review passed. Later rounds then find new bugs in it.

## Warning: this is close to a design that was removed

The old factory ran three loops on each ticket, one after the other: review, quality, tests. The `ticket-set-flow` spec removed the quality loop and the test loop (story 14). The reasons were:

- Review and fix rounds took 79% of the active time.
- The quality loop changed code, and the spec review did not check that change.

This draft must not bring those problems back. It differs in two ways:

1. One loop, not three. All ticket lenses review the same commit at the same time.
2. One fixer per round. The next round checks its change with all ticket lenses, the spec review included.

## Proposed change

**Ticket stage.** Each round, three lenses review the ticket branch in parallel:

| Lens | Skill | Role |
|---|---|---|
| Spec | `code-review` | `REVIEWER` |
| Quality | `thermo-nuclear-code-quality-review` | `DESIGN_REVIEWER` |
| Tests | `principle-test-behavior-not-implementation` | `REVIEWER` |

- The diff is the ticket branch against the integration branch.
- The ticket file is the spec for all three lenses.
- One fixer gets all findings of the round.
- The loop ends when all three lenses are clean on the same commit.
- The round limit stays at 15.
- No judge call is added to the ticket loop.

**Set stage.** Four lenses review the full diff:

- `code-review`
- `thermo-nuclear-review`
- `thermo-nuclear-code-quality-review`
- `performance-optimization`

The quality lens stays at the set stage, because only the full diff shows duplication across tickets. The test lens runs at the ticket stage only.

The judge, the rulings, the proof and the landing do not change.

## Prompts

`<skill>` is the skill reference for the CLI of the role. `<ticket>` is the path of the ticket file.

**Ticket lens, spec and quality:**

```
Use <skill> on git diff <integration>...HEAD. The spec source is the ticket <ticket>.
<read-only line>
```

**Ticket lens, tests:**

```
Use <skill> on git diff <integration>...HEAD. The spec source is the ticket <ticket>.
Review the tests in the diff. No tautological test.
<read-only line>
```

**Ticket fix:**

```
Fix every finding in <reports of this round>. The ticket is <ticket> and the spec is <set>/spec.md. Earlier rounds: <reports or none>. A finding that came back was not fixed at its cause: fix the cause.
```

The spec lens prompt and the fix prompt are the current texts. The only change to the fix prompt is that it can name more than one report.

## Tickets

1. [Three lenses in each ticket round](issues/01-three-lenses-in-each-ticket-round.md)
2. [Four lenses on the ticket set](issues/02-four-lenses-on-the-set.md), blocked by 01

## Expected result

- Quality and test items cost one ticket-size review, not five full-diff reviews.
- The structure of a ticket is settled before other tickets build on it.
- Ticket loops run in parallel. The set loop is serial, so it gets shorter.
- The set loop looks for cross-ticket bugs, cross-ticket duplication and performance problems.
- The set quality lens can still ask for refactors of ticket code. The saving is then smaller than with three set lenses.

## What this does not fix

- The test lens can always name one more untested case. This continues at the ticket stage.
- A weak design still loops. Ticket 05 of `news-screening-scale` took 14 rounds.
- The total number of review rounds will not go down. The cost of each round will.

## Decisions (20 November 2026)

1. The set stage keeps the quality lens.
2. The ticket round limit stays at 15.
3. No trial set. The layout becomes the default at once.

## Not in scope

- A round limit or a severity limit. The user rejected these on 20 November 2026.
- Changes to the proof, `interrogate` or the landing.
