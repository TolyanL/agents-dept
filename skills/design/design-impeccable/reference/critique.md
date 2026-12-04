# Critique

A scored design review, run by one agent. There is no detector CLI, no browser overlay and no
sub-agents in this copy: the evidence is the code, the tokens and the screenshots.

## Method

1. **Scope.** Name the target (page, screen, component) and the mode: Persuade, Operate, Read or
   Experience.
2. **Evidence.** Take screenshots at 375, 768, 1280 and 1440 with `../../references/shots.sh`;
   read the source, the tokens and the states. Record contrast pairs with
   `../../references/contrast.py`. Never claim a browser overlay or a detector run.
3. **Score.** Read [critique-rubric.md](critique-rubric.md) and score each dimension; write one
   sentence of evidence per score, quoting the file or the screenshot.
4. **Rank.** Order findings by impact: P0 blocks the task or breaks the floor, P1 breaks clarity or
   trust, P2 costs conversion or craft, P3 is polish.
5. **Report.** Header: target, mode, date, screenshot paths, what was not measured. Then the
   scores, then at most five findings with file and line, then the first three fixes in order.

## Rules

- Separate observation from taste. "Padding is 8px where every other section is 24px" is an
  observation; "it feels cramped" is not enough on its own.
- Judge against the brief and the product's job, not against your preferences.
- A checklist that always passes says nothing; if the work is good, say so and name the one thing
  that would lift it.
- The report is read-only output: do not fix the findings in the same pass unless the task says so.
