# cl-datalog

[![CI](https://github.com/thephoeron/cl-datalog/actions/workflows/ci.yml/badge.svg)](https://github.com/thephoeron/cl-datalog/actions/workflows/ci.yml)
[![MIT License](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)

A Common Lisp DSL for Datalog: the declarative logic programming language

[PITCH.md](PITCH.md) has the scope and design, [SURVEY.md](SURVEY.md) the prior
art, and [BUILD-PLAN.md](BUILD-PLAN.md) the milestones and decisions, all of them
done. [CHANGELOG.md](CHANGELOG.md) says what came with each version.

## Use

cl-datalog is portable Common Lisp and depends on no other library. It isn't in
Quicklisp, so clone it where ASDF or Quicklisp looks:

```sh
git clone https://github.com/thephoeron/cl-datalog ~/quicklisp/local-projects/cl-datalog
```

Then load it with `(ql:quickload "cl-datalog")`. The system `cl-datalog/lattices` is separate, and
needs hyperlattices 2.0.0 or later. If your Quicklisp has an older one, clone it the same way.

A program is rules, and an evaluation finds all that follows from them and some facts:

```lisp
(use-package '#:cl-datalog)

(defparameter *kinship*
  (program
    (:- (ancestor ?x ?y) (parent ?x ?y))
    (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
    (:- (older ?x ?y) (born ?x ?a) (born ?y ?b) (:when (< ?a ?b))))
  "Who descends from whom, and who is older.")

(defparameter *family*
  (evaluate *kinship* '((parent "Ada" "Ben") (parent "Ben" "Cy")
                        (born "Ada" 1950) (born "Cy" 2001)))
  "Everything that follows from what we know of the family.")

(answers *family* '(ancestor "Ada" ?who)) ;; => (("Ada" "Ben") ("Ada" "Cy"))
(answers *family* '(older ?x ?y)) ;; => (("Ada" "Cy"))
(proof-premises (explain *family* '(ancestor "Ada" "Cy")))
;; Two proofs: that Ada is a parent of Ben, and that Ben is an ancestor of Cy.
```

- The order of the rules doesn't matter, and recursion needs no care about loops.
- Rules are checked when the file is compiled, and `:when` holds any Lisp expression.
- Rules can also be data. One written by a stranger is never interned, read, evaluated or
  compiled, and every evaluation has limits.
- Rules can say what isn't there, compute values, and count, add up or compare matches. A
  program whose negations have no clear meaning is refused when it is made.
- A constant can be a number, a string, a symbol, a character, bytes, or an object of a class of
  yours.
- Facts can remember where they came from, so that what one source says never changes what is
  derived for those who don't trust it.
- One question can be answered without finding everything, and a model can say why a fact is in
  it.
- When facts change, a model can be brought up to date without starting again.
- A relation can keep the best value for each key, such as the shortest distance, with lattices
  of your own or from [hyperlattices](https://github.com/thephoeron/hyperlattices).

The documentation is in [docs/](docs/index.md), and [a guide](docs/guide.md) shows how to evaluate rules written by somebody else.

## Tests

The tests use [cl-falsify](https://github.com/thephoeron/cl-falsify), which isn't in
Quicklisp either, and hyperlattices. Clone them beside cl-datalog, load `cl-datalog/test` with
Quicklisp once, and run `(asdf:test-system "cl-datalog")`.

Each test makes a claim that could turn out false. One that passes is corroborated,
not proven.

GitHub Actions runs them on Linux x86-64, and only SBCL has to pass for a run to pass. LispWorks
isn't in CI, so its tests are run by hand.

| Lisp | Version | Result |
| --- | --- | --- |
| SBCL | 2.6.11 (sbcl.org binary) | passes |
| Clozure CL | 1.14 (GitHub release) | passes |
| ECL | 21.2.1 (Ubuntu's package) | passes |
| ABCL | 1.9.2 (abcl.org binary) | passes |
| Clasp | 3.0.1-432-g90f0ff882 (the developers' nightly Ubuntu 24.04 package) | passes |
| CLISP | 2.49.93+ (Ubuntu's package) | passes |
| CMUCL | 21f (common-lisp.net binary) | passes |
| LispWorks | 8.1.2 (64-bit, on Windows, by hand on 2026-12-26) | passes |

These are the results for version 1.0.0. On Windows,
`powershell -NoProfile -ExecutionPolicy Bypass -File tests/tools/run-tests-lispworks.ps1` runs
the tests with LispWorks.

Four scripts run from the root of the repository, on SBCL:

- `sbcl --non-interactive --load tests/tools/coverage.lisp` measures branch coverage
  with sb-cover, and writes a report to `coverage/`.
- `sbcl --non-interactive --load tests/tools/check-docs.lisp` checks that the
  documentation has every exported symbol, the right arguments and examples that
  give what it says.
- `sbcl --non-interactive --load tests/tools/deliberate-breaks.lisp` puts one fault
  after another into the library, and checks that the tests find each.
- `sbcl --non-interactive --load tests/tools/timings.lisp` times both strategies. It runs on any
  of these Lisps, and CI puts what it prints in the summary of each job.

## Authors

The cl-datalog Authors, who hold its copyright, are:

- "the Phoeron" Colin J.E. Lupton, who began the library in 2015, sets its
  requirements, directs the work and maintains it.
- Claude (Anthropic), who wrote the plan, the engine, its tests and its
  documentation in 2026.

## License

MIT. See [LICENSE](LICENSE).
