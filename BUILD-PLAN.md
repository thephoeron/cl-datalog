# cl-datalog build plan

This is the implementation plan for [PITCH.md](PITCH.md), laid out as a
hierarchy three levels deep:

1. **Milestones** (`M1`, `M2`, ...): each becomes a GitHub milestone.
2. **Features** (`F1.1`, `F1.2`, ...): each becomes an issue in its milestone.
3. **Tasks** (the bullets under a feature): each becomes a sub-issue of
   that feature's issue. A feature with only one task stays a single issue,
   with no sub-issue.

Colin approved this plan on 2026-12-26, all eight milestones together, so work
goes from one to the next without a stop for approval. It is all done on one
draft pull request, or on the next one if that is merged first. One pull request
is open at a time, and history is never rewritten. The survey is done; see
[SURVEY.md](SURVEY.md).

**All eight milestones are done.** The [changelog](CHANGELOG.md) says what came with each
version, and [What differs from the plan](#what-differs-from-the-plan) where the library isn't
as planned.

## Decisions

**Decided on 2026-12-26,** when Colin approved the plan: each as it was
proposed. The other choices stay here for the record.

- **D1, an engine of its own, or one that exists** (before M1). MIT-licensed
  [logic-protocol][lp] already has negation, aggregates, updates and proofs,
  and is further along than this library will be at 0.2.0.
  - *Build (decided).* cl-caveat can't use logic-protocol as it stands: its
    constants are strings, rationals and symbols, its relations are symbols, its
    tests are a fixed list of eight, and its facts have no origin. It isn't in
    Quicklisp or Ultralisp.
  - *Use it, and ask its author for those four.* Less work if the author agrees,
    but the design and the pace would be someone else's. Writing to the author
    would need Colin's own yes.
- **D2, the order** (before M1). Biscuit has no negation and no aggregates, so
  cl-caveat doesn't need all of Datalog.
  - *What cl-caveat needs first (decided):* 0.1.0 has it after M4, and the rest
    follows in 0.2.0 to 0.4.0.
  - *All of Datalog first:* one larger first release. cl-caveat waits for three
    more milestones.
- **D3, which Datalog** (before M5). Decided: stratified negation and
  aggregates, and any other program is refused with the relations that form the
  loop. The other way, the well-founded semantics, gives every program a
  meaning, but adds a third answer, "undefined", that every caller must handle.
- **D4, how a program is written** (before M2). Decided: the macro. These were
  the two forms.

  ```lisp
  ;; Decided: a macro that returns a program object.
  (defparameter *kinship*
    (cl-datalog:program
      (:- (ancestor ?x ?y) (parent ?x ?y))
      (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z)))
    "Who descends from whom.")

  ;; Not chosen: definers.
  (cl-datalog:defprogram kinship ()
    "Who descends from whom.")
  (cl-datalog:defrule kinship (ancestor ?x ?y) (parent ?x ?y))
  (cl-datalog:defrule kinship (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
  ```

  The definers let one program grow over several files, as methods do, and let
  an editor redefine a single rule. They need a global table of programs, and a
  loop through negation can be seen only when the last file is loaded. The macro
  has no global state and checks the whole program at compile time. Programs
  from several files are joined with `combine-programs`.
- **D5, lattices** (before M7). Decided: from hyperlattices, in a system of
  its own, `cl-datalog/lattices`, so that the engine has no dependency.
- **D6, changes to what is here** (before M1). Decided: the table under M1,
  which lists them all. The package name `cl-datalog` stays.
- **D7, the look of rules** (before M2). Decided: `:-` for a rule, `?x` for a
  variable, `not` for negation and `:when` for a test. `:-` reads as the keyword
  named `-`, so no package has to export it.

**Already settled by this project's rules, and applied here:** cl-falsify for
tests, CI on seven Lisps with SBCL required, SemVer 2, MIT, `:author` Claude
(Anthropic) and `:maintainer` "the Phoeron" Colin J.E. Lupton. Copyright is
held by "the cl-datalog Authors", with a list of them in the README. LICENSE
says 2015–2026, and each file the years of its own commits.

## Standards for every milestone

- Common Lisp by the [LLTHW style guide][llthw]; scripts in Common Lisp too.
  No reader conditional where a portable way exists.
- The version change is the milestone's last commit, with a changelog entry
  for each change that a user can see.
- Tests in cl-falsify. Every exported symbol tested, branch coverage measured
  on SBCL with sb-cover and attached to the pull request, and each test shown
  able to fail by a fault put in on purpose. Each states a prediction that could
  be false. Trial counts are chosen to bound the failure rate, and seeds are
  recorded. A pass is reported as corroborated, never as proven. Tools of
  cl-falsify that aren't used are named, with the reason.
- Tests read CR LF and LF the same way.
- Documentation and tests are part of each feature. A feature is done when each
  symbol it exports has its entry in `docs/` and its tests in `tests/`. Hasse
  diagrams where an order is explained.
- CI on Linux, one job for each of SBCL, CCL, ECL, ABCL, Clasp, CLISP and
  CMUCL, from their latest binary releases (Clasp from its developers' nightly
  package), each showing its own result. SBCL's checksum is verified, and only
  SBCL must pass. It runs when Lisp source, a system definition or the workflow
  changes, on push and pull request, and by hand.
- After a run, one GitHub issue for each implementation that fails, with the
  log lines and the cause. A bug here is fixed on the pull request that showed
  it. If a dependency is the cause, that Lisp's job is dropped, and the README
  and the pull request say so.
- Each milestone lists what may behave differently on LispWorks 8.1 for
  Windows.

## M1. Bring the repository up to standard

What was here before this milestone, against those standards.

| Now | Change | Why |
| --- | --- | --- |
| `.asd`: depends on trivial-types | Drop it | Nothing uses it |
| `.asd`: defines a package for itself; names systems by symbol | Plain `defsystem` with strings, as in hyperlattices | Fewer packages, one style |
| `.asd`: version written in it, no homepage, source or bug tracker | `VERSION` file; add the three | Standard |
| `cl-datalog-test.asd`, on Prove | `cl-datalog/test`, on cl-falsify, in `cl-datalog.asd` | Standard. The one test checks arithmetic, not this library |
| Package uses `cl-user` and trivial-types | Uses `cl` only | `cl-user` holds whatever the user's session holds |
| Sources at top level, tests in `t/` | `src/` and `tests/` | As in hyperlattices |
| File headers with `;;` | `;;;;`, with copyright | Style guide |
| `circle.yml` | Replace with a GitHub Actions workflow | It has a chat webhook's address in it, and CI moved |
| README: badges for CircleCI, Coveralls, Quickdocs and Gitter | Only badges that are true: CI and license | cl-datalog isn't in Quicklisp |
| README without use, tested Lisps or authors | Add them | Standard |
| `docs/index.md`, one line | The minimal theme, as in hyperlattices, and a landing page | Standard |
| No changelog | Add one, from 0.0.1 | Standard |
| LICENSE: MIT, 2015, one name | As above | Copyright of the new work |

### F1.1 System and package

- Apply D6 to the system definition, the package, the headers and LICENSE.
- Define the conditions: one parent, `datalog-error`, and the functions that
  check arguments.

### F1.2 Tests and continuous integration

- Set up `tests/`, `cl-datalog/test` and a runner that exits non-zero on
  failure, and the sb-cover script.
- Add the workflow, and list each implementation, version and result in the
  README.

### F1.3 Documentation

- The theme, the landing page, and one entry for each exported symbol.
- A script in Common Lisp that fails when an exported symbol has no entry, an
  entry has no symbol, or a lambda list is wrong. CI runs it on SBCL.

## M2. Rules as data

### F2.1 Values

- `term-key` with its methods, and the table that gives each key an integer.
- Test as properties: equal keys mean the same constant and nothing else does.
  Cases to include: byte vectors, strings that differ in letter case, 1 and 1.0,
  and an integer against a caller's own class with the same number.

### F2.2 Rules and programs

- The classes for atoms, guards, rules and programs, their constructors and
  readers, and `combine-programs`.
- The safety check, and a condition that names the variable and the rule.
- `parse-rule`, with the caller's table of operators.
- Test that a rule reads back as it was written, that wrong forms of every kind
  give the documented condition, and that no package gains a symbol.

### F2.3 The `program` macro

- The macro over F2.2, with its checks at compile time and `:when` as native
  code. As D4 decides.
- Test in a file compiled on every Lisp in CI: no warning for a right program,
  and an error for an unsafe one.

## M3. Evaluation

### F3.1 Naive evaluation

- Relations, matching, and rounds until nothing is new. Written to be read: it
  is the reference for everything after it.
- An independent checker for the tests, which shares no code with the engine:
  every fact of a model must follow from a rule, and no rule may still add one.
- Known answers: closures of chains, cycles, trees and complete graphs, whose
  sizes have formulas.

### F3.2 Semi-naive evaluation

- Rules compiled to closures, rounds over what is new, and indexes for each
  combination of bound arguments.
- Test as a property that both strategies give the same model on random
  programs, and that the order of rules, facts and atoms changes nothing.
- Measure on chains, trees and random graphs, naive against semi-naive, on each
  Lisp in CI. Report the figures with the machine, and no comparison with
  engines that weren't run.

### F3.3 Limits

- Steps, facts, rounds and time, their defaults, and `limit-exceeded`.
- Test each limit at its value and one past it, and that a model is never
  returned after a limit was passed.

## M4. What cl-caveat needs, and 0.1.0

### F4.1 Tags

- The two functions of the caller, facts kept once for each tag, and a filter
  before matching.
- Test the property that matters most: for random programs, adding facts that a
  rule doesn't trust never changes what it derives. Show that the test fails
  when the filter is moved after matching or left out.

### F4.2 Guards and steps

- Guards on complete matches, their errors passed on, and their own steps.
- Steps counted by Biscuit's rules under `:naive`, with a counter that can be
  shared between calls. Known answers: the 18 steps of the specification's own
  example, and the counts of the ten samples named in the pitch, written again
  as cl-datalog programs with their source and license.
- Test that a guard's error comes through under both strategies.

### F4.3 Asking

- `answers`, and `map-matches` over a body with a scope and an early end.
- Test "some", "every" and "no match" against the independent checker.

### F4.4 Release 0.1.0

- The documentation's guide for libraries that build on this one, with a small
  worked example of rules from a stranger.
- A code review of what is in 0.1.0. Colin merges, tags and releases.

## M5. Full Datalog, and 0.2.0

### F5.1 Stratified negation

- Dependencies between relations, strata, and a condition that names the loop
  when there is none. As D3 decides.
- Test against the checker, one stratum at a time.

### F5.2 Aggregates

- `count`, `sum`, `min` and `max`, over the distinct matches of a group, and
  what each gives for an empty group.
- Test against the same sums made by plain Lisp over the answers.

### F5.3 Computed values

- A body form that binds a variable to the value of a Lisp expression. Rules can
  then make new values, so evaluation may not end by itself.
- Test that a program that counts upwards for ever ends in `limit-exceeded`.

## M6. Questions and reasons, and 0.3.0

### F6.1 Goal-directed queries

- `ask`, by magic sets, for programs without negation.
- With negation, the rewritten program may no longer be stratified
  ([Tekle and Liu][tekle]). Then `ask` evaluates the strata below in full, and
  the documentation says so.
- Test as a property that `ask` gives the same answers as a full evaluation, and
  measure how many facts it saves.

### F6.2 Explanations

- `explain`: one proof of a fact as data, with the rule and the facts at each
  step, and never a circular one.
- Test each proof with a checker of its own.

## M7. Change and lattices, and 0.4.0

### F7.1 Updates

- A new model from an old one and a list of facts added and removed, without
  starting again, by delete and re-derive ([Green et al.][now], section 4.2).
- Test as a property that the result equals a fresh evaluation, for random
  programs and random changes, with negation.

### F7.2 Lattices

- Relations that keep one lattice element for each key, and the system
  `cl-datalog/lattices` over hyperlattices, as D5 decides.
- Refuse a lattice that isn't known to have finite height, unless limits are
  given.
- Known answers: shortest paths on small graphs, and reachability as the
  two-element lattice, which must equal the plain relation.

## M8. Full review and 1.0.0

### F8.1 Full code review

- Review the whole library for correctness, portability, declarations, safety
  and system definition, and fix what it finds.
- By hand, not in CI: run random programs on logic-backend-datalog too, for the
  part of the language both have, and look into every difference.

### F8.2 Release

- Confirm branch coverage, or list each branch not reached with the reason.
- Check the documentation page by page.
- Set the version to 1.0.0. Colin merges, tags and releases.

## What differs from the plan

- **Tags with negations and aggregates** (F5.1, F5.2) need a third function, `scope-tag`. That a
  fact isn't there rests on everything a rule trusts, so what follows from it needs a tag that says
  so. Without one, a source could be seen by those who don't trust it.
- **`ask`** (F6.1) takes negations and aggregates too, and finds in full only what they look at. It
  doesn't take tags.
- **A lattice** (F7.2) can't be used together with tags: the join of two values would need the tag
  of both, and then hide a value from whoever trusts one of them alone.
- **A lattice needs no hyperlattices.** `make-lattice` takes any function, and
  `cl-datalog/lattices` adds those of hyperlattices, version 2.0.0 or later.
- **Four conditions were added:** `unstratifiable-program`, `unexplained-fact`, `no-term-key` and
  `unbounded-lattice`.

## What the review found

- **The review** (F8.1) found nine faults, which version 1.0.0 corrects. Each has a test now that
  finds it when it is put back.
- **Against logic-backend-datalog 0.8.1,** 32,000 random programs were run by hand on 2026-12-26,
  with atoms, negations, comparisons, computed values and all four aggregates. Wherever both
  libraries took a program, both derived the same facts. Where one refused it, the reason was the
  language: there, `=` can give a value to either side, a sum can add a value from outside, two aggregates
  that use the same name share that variable, and the elements of an aggregate can't name its
  result. No refusal among 40,000 random rules had another reason.

[lp]: https://github.com/egao1980/logic-protocol
[llthw]: https://github.com/thephoeron/LLTHW/blob/469f87c/book/1-01-07-style-guide.md
[now]: https://courses.cs.washington.edu/courses/cse544/20wi/papers/datalog-NOW-2013.pdf
[tekle]: https://arxiv.org/abs/1909.08246
