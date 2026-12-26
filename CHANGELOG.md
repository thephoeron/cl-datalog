# Changelog

All notable changes to cl-datalog are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
