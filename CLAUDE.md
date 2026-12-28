# nice_bbs

PLAN.md has the architecture, the decisions, and the stages. `make help` lists
the targets.

- `src/server.bas` must match the output of BASIC's `LIST` after `LISTO 7`: its
  keywords, blanks, indent, and the empty line before each section. After each change to it, run `make format`, which has BASIC
  itself write it so. `make test` fails when it does not match.
