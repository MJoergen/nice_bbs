# nice_bbs

PLAN.md has the architecture, the decisions, and the stages. `make help` lists
the targets.

- `src/bbs.bas` must match the output of BASIC's `LIST`: its keywords, blanks,
  and indent. After each change to it, run `make format`, which has BASIC
  itself write it so. `make test` fails when it does not match.
