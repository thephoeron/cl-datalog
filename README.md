# cl-datalog

[![CI](https://github.com/thephoeron/cl-datalog/actions/workflows/ci.yml/badge.svg)](https://github.com/thephoeron/cl-datalog/actions/workflows/ci.yml)
[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)

A Common Lisp DSL for Datalog: the declarative logic programming language

**Status: being built.** [PITCH.md](PITCH.md) has the scope and design,
[SURVEY.md](SURVEY.md) the prior art, and [BUILD-PLAN.md](BUILD-PLAN.md) the
milestones and decisions. [CHANGELOG.md](CHANGELOG.md) says what is done.

## Use

cl-datalog is portable Common Lisp and depends on no other library. It isn't in
Quicklisp, so clone it where ASDF or Quicklisp looks:

```sh
git clone https://github.com/thephoeron/cl-datalog ~/quicklisp/local-projects/cl-datalog
```

Then load it with `(ql:quickload "cl-datalog")`. The documentation is in
[docs/](docs/index.md).

## Tests

The tests use [cl-falsify](https://github.com/thephoeron/cl-falsify), which isn't in
Quicklisp either. Clone it beside cl-datalog, load `cl-datalog/test` with
Quicklisp once, and run `(asdf:test-system "cl-datalog")`.

Each test makes a claim that could turn out false. One that passes is corroborated,
not proven.

GitHub Actions runs them on Linux x86-64. Only SBCL has to pass for a run to pass.

| Lisp | Version | Result |
| --- | --- | --- |
| SBCL | 2.6.11 (sbcl.org binary) | passes |
| Clozure CL | 1.14 (GitHub release) | passes |
| ECL | 21.2.1 (Ubuntu's package) | passes |
| ABCL | 1.9.2 (abcl.org binary) | passes |
| Clasp | 3.0.1-432-g90f0ff882 (the developers' nightly Ubuntu 24.04 package) | passes |
| CLISP | 2.49.93+ (Ubuntu's package) | passes |
| CMUCL | 21f (common-lisp.net binary) | passes |

These are the results for version 0.0.4. LispWorks isn't in CI, and the library is untested there.

Three scripts run from the root of the repository, on SBCL:

- `sbcl --non-interactive --load tests/tools/coverage.lisp` measures branch coverage
  with sb-cover, and writes a report to `coverage/`.
- `sbcl --non-interactive --load tests/tools/check-docs.lisp` checks that the
  documentation has every exported symbol, the right arguments and examples that
  give what it says.
- `sbcl --non-interactive --load tests/tools/deliberate-breaks.lisp` puts one fault
  after another into the library, and checks that the tests find each.

## Authors

The cl-datalog Authors, who hold its copyright, are:

- "the Phoeron" Colin J.E. Lupton, who began the library in 2015, sets its
  requirements, directs the work and maintains it.
- Claude (Anthropic), who wrote the plan, the engine, its tests and its
  documentation in 2026.

## License

MIT. See [LICENSE](LICENSE).
