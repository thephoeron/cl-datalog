# Changelog

All notable changes to cl-datalog are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-26

The whole library reviewed, and the faults corrected that this found. The interface stays as it
was, and from here on it changes incompatibly only with a new major version. The tests pass on
LispWorks 8.1.2 for Windows too, where no version had been tested before.

### Changed

- A sum of floats is exact and rounded once, so it no longer depends on the order of the facts.
  A rule that isn't trusted could change that order, and so how a sum was rounded: by its last
  digits, or by all of it where large numbers cancel.
- `answers`, `map-matches`, `map-facts` and `explain` give copies of strings and vectors of bytes,
  not the objects in the model.
- A test in `parse-rule` may have 10,000 calls at most, and each no more arguments than the Lisp
  allows. A form whose parts are shared could take for ever to parse.

### Fixed

- `ask` and `explain` could call a test with a value that no rule had come to yet, because the
  question named it, and so signal an error of that test.
- `update` could keep a fact that no longer followed, in a program with tags, if one atom object
  stood in two places in a body.
- `max-seconds` wasn't looked at while facts were passed over that a rule doesn't trust. This was
  so since 0.1.0, and so were the next four.
- On SBCL, `program` didn't find a variable behind a comma in a backquoted list.
- `parse-rule` took a `logic-variable` object inside a test for a constant.
- `parse-rule` could take for ever, as said above.
- `add-steps` could signal a `type-error` for a huge count where no limit was set.

## [0.4.0] - 2026-12-26

### Added

- `update`, which gives a new model when some of the facts given have changed, without starting
  again.
- Relations with a lattice, which keep one value for each key: the clause `:lattice` of
  `program`, the argument `:lattices` of `make-program`, `program-lattices`, and the class
  `lattice` with `make-lattice`, `lattice-join` and `lattice-finite-height-p`.
- The condition `unbounded-lattice`, for a lattice that isn't said to have finite height where no
  limit is given.
- The system `cl-datalog/lattices`, whose `lattice-of` takes a lattice from hyperlattices.

## [0.3.0] - 2026-12-26

### Added

- `ask`, which answers one question without finding all that follows, by magic sets.
- `explain`, which says why a fact is in a model, as an object of the new class `proof`, and the
  condition `unexplained-fact`, for when a function in a rule has changed its mind.

## [0.2.0] - 2026-12-26

Full Datalog: rules can look at what isn't there, compute values, and count and add up.

### Added

- Negation, `(not ATOM)`, and the class `negation`.
- Computed values, `(:let VARIABLE FORM)`, and the class `computation`.
- Aggregates, `:count`, `:sum`, `:min` and `:max`, over the matches of an inner body, and the
  class `aggregate`.
- Strata: rules are evaluated in an order in which a relation is complete before anything looks
  at what isn't in it. A program without such an order is refused with the new condition
  `unstratifiable-program`, which names the relations of the loop.
- `:scope-tag`, an argument of `evaluate`. A program with tags and a negation or an aggregate
  needs it, so that what an untrusted source says can't change what is derived by its absence.

### Changed

- The tests of a body run in the order written, but each waits for the variables that it uses.

## [0.1.0] - 2026-12-26

The first release with all that cl-caveat needs.

### Added

- `answers`, which gives the facts that match a pattern, and `map-matches`, which calls a
  function on each match of a whole body and can be left at the first.
- Tags: facts that remember where they came from. `evaluate` takes `:tag-visible-p` and
  `:combine-tags`, `make-rule` and `parse-rule` take `:tag` and `:scope`, and `rule-tag` and
  `rule-scope` read them.
- `step-counter`, a count of steps that several calls share, and `add-steps`, with which a
  guard counts its own work.
- A guide for libraries that evaluate rules written by somebody else.

### Changed

- `map-facts` calls its function on the tag of each fact too, as a third argument.

## [0.0.4] - 2026-12-26

### Added

- `evaluate`, which finds all that follows from a program and some facts, by semi-naive or
  naive evaluation, with limits on steps, facts, rounds and time.
- `model`, what it returns, with readers and `map-facts`.
- The condition `limit-exceeded`.
- A script that times both strategies, which CI runs on every Lisp.

## [0.0.3] - 2026-12-26

### Added

- `program`, a macro that makes a program object out of rules in a Lisp file and checks
  them when it is expanded.
- `parse-rule`, which makes a rule out of a list and calls only the operators it is given.
- Rules, atoms, guards, variables and programs as objects, with `make-rule`, `make-atom`,
  `make-guard`, `make-logic-variable`, `make-program`, `combine-programs` and readers.
- `term-key`, a generic function that says when two constants are the same.
- The conditions `malformed-rule`, `unsafe-rule` and `no-term-key`.

## [0.0.2] - 2026-12-26

### Added

- The conditions `datalog-error`, the parent of all the library's own, and
  `argument-error`.
- Documentation in `docs/`, with a script that checks it.
- Tests with cl-falsify, as the system `cl-datalog/test`, and CI on seven Lisps.
- A pitch, a survey of prior art and a build plan.

### Changed

- The system no longer depends on trivial-types, which nothing used, and the package
  uses `common-lisp` alone.
- The sources are in `src/` and the tests in `tests/`.
- The copyright is held by the cl-datalog Authors, who are listed in the README.

### Removed

- The system `cl-datalog-test`, whose one test checked arithmetic. `cl-datalog/test`
  replaces it.
- The configuration for CircleCI.

## [0.0.1] - 2015-09-03

### Added

- The system definition and an empty package.
