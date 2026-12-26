# Pitch: CL-DATALOG — a portable Datalog engine for Common Lisp, with rules as plain Lisp data, values of any type, and facts that remember where they came from

Date: 2026-12-26 · Status: **approved by Colin on 2026-12-26; built, up to 1.0.0.**
Author: Claude (Anthropic) · Orchestrator: "the Phoeron" Colin J.E. Lupton

This is the plan for the library in this repository, which has held only its
scaffolding from 2015 until now. [SURVEY.md](SURVEY.md) has the prior art, and
[BUILD-PLAN.md](BUILD-PLAN.md) the milestones and the decisions, D1 to D7.

## The case

Datalog says what follows from what. A program is a set of facts and rules:

```text
ancestor(x, y) if parent(x, y)
ancestor(x, z) if parent(x, y) and ancestor(y, z)
```

An engine works out every fact that follows, and stops. The order of the rules
doesn't matter, and recursion needs no care about loops, unlike in Prolog. That
suits questions about who may do what, what depends on what, and what can be
reached from where.

**The goal:** a library that a Common Lisp programmer can use for such rules
inside a larger program, on every implementation this project supports, and
that is safe to give rules written by a stranger.

The first library waiting for it is cl-caveat, which is planned too. It is to
check [Biscuit][spec] tokens, whose restrictions are written in a kind of
Datalog that arrives inside the token.

## Premises checked

| Premise | Result | Source or reason |
| --- | --- | --- |
| cl-datalog has code to review | **Disputed** | `cl-datalog.lisp` holds only `in-package`, and the package exports nothing. The system loads on SBCL 2.6.11, and its one test checks arithmetic |
| cl-caveat needs a full Datalog | **Disputed in part** | Biscuit's Datalog has no negation ([specification][spec], "Semantics") and no aggregates or computed values in rules. What it needs beyond the plain kind is origins, typed values and a step count. See "What cl-caveat needs" |
| Common Lisp has one other Datalog, cl-grph | **Disputed** | There are at least nine. One is strong and MIT-licensed. See D1 and [SURVEY.md](SURVEY.md) |
| Semi-naive evaluation is right for everything | **Disputed** | It is for speed. But Biscuit counts steps as if every rule were matched against all facts in each round. On its own example, that is 18 steps, and semi-naive evaluation takes 9. So the engine has both |
| Origins can be an addition to a general engine, not a special engine | **Verified for 14 cases** | See "Tried first" |
| Naive and semi-naive evaluation give the same facts, origins included | **Corroborated** | 400 random programs, of which 200 derived something, on SBCL |
| `EQUAL` is enough to compare values | **Disputed** | Two byte vectors with the same bytes aren't `EQUAL` ([CLHS][clhs-equal]). `EQUALP` ignores letter case |
| Evaluation always ends | **Verified, with a condition** | It does when rules make no new values, as in Biscuit. With computed values it may not ([Krötzsch][modern], section 7.2), so limits apply |
| A complete Datalog has recursion, stratified negation and aggregation | **Unverified** | The author's reading. D2 and D3 say what comes when |
| trivial-types is needed | **Disputed** | Nothing uses it, and it failed on CMUCL in baphomet's CI |
| It all works on LispWorks 8.1 for Windows | **Corroborated** | All 148 tests of version 1.0.0 pass on LispWorks 8.1.2, 64-bit, run by hand on 2026-12-26. Unverified when the plan was approved |

## Design

### Rules

```lisp
(defparameter *kinship*
  (cl-datalog:program
    (:- (ancestor ?x ?y) (parent ?x ?y))
    (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
    (:- (has-child ?x) (parent ?x ?y))
    (:- (childless ?x) (person ?x) (not (has-child ?x)))
    (:- (older ?x ?y) (born ?x ?a) (born ?y ?b) (:when (< ?a ?b))))
  "Who descends from whom, who has no child, and who is older.")

(defparameter *family*
  (cl-datalog:evaluate *kinship*
                       '((parent "Ada" "Ben") (parent "Ben" "Cy")
                         (person "Ada") (person "Ben") (person "Cy")
                         (born "Ada" 1950) (born "Cy" 2001)))
  "Everything that follows from what we know of the family.")

(cl-datalog:answers *family* '(ancestor "Ada" ?who))
;; => (("Ada" "Ben") ("Ada" "Cy"))
(cl-datalog:answers *family* '(childless ?who))
;; => (("Cy"))
```

This example ran as shown on the throwaway engine under "Tried first".

- A rule starts with `:-`, then its head, then its body. A form without `:-` is
  a fact. A symbol whose name starts with `?` is a variable.
- `(not ...)` is negation (0.2.0). `(:when form)` is any Lisp expression over
  the rule's variables, compiled with the rest of the file.
- **`program` is a macro and not a definer (D4).** It returns an object, so a
  program is held by a variable, a slot or an argument like any other. It adds
  what a function can't: rules are checked when the file is compiled, so an
  unbound variable or a negation that depends on itself is a compile-time
  error, and `:when` becomes native code.

### Rules as data

`program` is a thin layer on functions: `make-atom`, `make-rule`, `make-guard`
and `make-program`. A library that gets its rules from elsewhere uses those.

- **The names of relations and variables may be strings or symbols.** Nothing
  from a stranger is interned, read or evaluated.
- **`parse-rule`** turns a list into a rule. A test in it may name only
  operators from a table that the caller gives.
- **Every part can be read back in its original order**, and a guard carries
  the caller's own description of itself beside its function. So cl-caveat can
  write rules out again exactly.
- Rules and programs are CLOS objects, and evaluation compiles them to
  closures, never with `compile`.

### Values

A constant can be any Lisp object. Two constants are the same when their keys
are `EQUAL`, and `(term-key object)` gives the key. It is a generic function
with methods for numbers, characters, strings, symbols, and vectors of bytes,
and a caller adds methods for its own classes. Each distinct key gets a small
integer once, and the engine compares only integers after that.

So a date and an integer with the same number stay apart, as Biscuit asks, if
the caller makes dates a class of their own.

### Evaluation

- `evaluate` takes a program and facts, and returns a **model**. It changes
  neither, and a finished model never changes. There is no global state, so
  many threads can evaluate and query at once.
- **Two strategies, one meaning.** `:semi-naive`, the default, joins each round
  only with what the round before found ([Green et al.][now], section 3.1).
  `:naive` matches every rule against everything in each round. It is slow and
  plain, which makes it the reference that the fast one is tested against, and
  the one whose steps count as Biscuit's do.
- **Indexes** are hash tables, one for each combination of bound arguments
  that a rule uses, built when first needed.
- **Limits** on steps, facts, rounds and time. Passing one signals
  `limit-exceeded` with what was reached. The first three don't depend on the
  machine.
- **A guard sees complete matches only**, after every atom of the body. So an
  error in a guard doesn't depend on the order of joins. It stops the
  evaluation and is never taken for "no match".

### Origins

A fact can carry a **tag**. The caller gives two functions: one combines the
tags of the matched facts and of the rule into the new fact's tag, and one says
which tags a rule may see. The same fact with two tags is kept twice. Without
them, there are no tags and no cost.

For Biscuit, a tag is a set of blocks, combining is union, and a rule sees the
tags that are subsets of what it trusts. In a token with a first block `0`, an
added block `1` and the checking service `S`, the tags form this lattice. A
rule that trusts `{S,0}` sees the facts at or below it, on the left:

```text
             {S,0,1}
            /   |   \
           /    |    \
      {S,0}   {0,1}   {S,1}
        |  \  /   \  /  |
        |   \/     \/   |
        |   /\     /\   |
        |  /  \   /  \  |
       {0}     {S}     {1}
          \     |     /
           \    |    /
              { }
```

So whatever the added block claims, its facts sit under a `1` and the rule
never sees them. That is the property to test: **adding facts that a rule
doesn't trust never changes what it derives.** Tags of this kind are close to
the provenance of [Green, Karvounarakis and Tannen][semirings].

### Asking

- `answers` gives the facts that match a pattern.
- `map-matches` calls a function on the bindings of each match of a whole
  body, and can stop at the first. "Some match", "every match passes" and "no
  match" are each a line on top of it.
- From 0.3.0, `ask` answers one question by deriving only what it needs, by
  magic sets ([Green et al.][now], section 3.3), and `explain` gives the proof
  of a fact.

### Errors

One condition class for each: a malformed rule, an unsafe rule (a variable that
no positive atom binds), negation that depends on itself, and a limit passed.
Each carries the rule and, where it applies, the variable or the relations.

## What cl-caveat needs

Its pitch lists eight needs. Each was checked against Biscuit's
[specification][spec] at commit b0f8521, and holds. "Extension point" means that
cl-datalog offers the place and cl-caveat fills it.

| Need | Where it goes |
| --- | --- |
| 1. Origins and trust scopes | **Extension point:** tags. What a block, `authority`, `previous` or a public key means stays in cl-caveat |
| 2. Typed values and expressions | **Extension point:** `term-key` for values, guards for expressions. The types and operations stay in cl-caveat, since they are Biscuit's own |
| 3. Checked arithmetic, and errors that stop | **Shared.** Overflow and type errors are signaled by cl-caveat's guards. The engine lets them through and never counts one as "no match" |
| 4. A deterministic step limit | **In the engine,** by `:naive` evaluation. One counter can be shared between calls, and guards can add their own steps to it |
| 5. Rules and expressions as data | **In the engine** for rules; an expression is the description that its guard carries |
| 6. Some, every or no match | **In the engine:** `map-matches`. `check if`, `check all` and `reject if` stay in cl-caveat |
| 7. Safety checks and separate worlds | **In the engine** |
| 8. Host functions | **Extension point:** a guard is a Lisp function |

Three findings for cl-caveat's own plan:

- **Use `:naive`.** With the usual limit of 1000 steps, the paths in a chain of
  8 edges take 1908 steps by Biscuit's count, and 332 semi-naively. A semi-naive
  checker would accept a token that others refuse. The specification allows
  small differences in the count, because the order of facts is free, but asks
  implementations to follow its counting rules.
- **`check all` with no match fails** in the Rust implementation and in sample
  025. The specification's wording leaves it open.
- **The Rust implementation has three more limits** besides steps: 1000 facts,
  100 rounds and one millisecond. The specification doesn't mention them in its
  section on limits.

## Tried first

A throwaway engine of about 250 lines, not part of this repository, tested the
riskiest claims on SBCL 2.6.11:

- **Origins as tags.** The facts and rules of ten of Biscuit's published samples were
  copied by hand, 14 cases in all: samples 001, 007, 008, 010, 012, 013, 019, 023,
  024 and 025, some with several requests. For all 14, the engine derived the
  same facts with the same origins, the same result of the checks, and **the
  same number of steps** as the Rust implementation reports. One step count
  first differed (3 against 6), because the engine tried a failing fact
  earlier, and agreed when facts were tried in the order they were added.
- **Two strategies.** 400 random programs with recursion, origins and negation
  gave the same facts both ways.
- **The `program` macro** refused an unsafe rule and a negation that depends on
  itself when its form was expanded.

What it didn't test: signatures, or anything read from a real token; speed; and
any other Lisp.

## Scope

| Version | What it adds |
| --- | --- |
| 0.0.2 | This repository brought up to standard |
| 0.1.0 | Recursive rules, guards, any values, both strategies, indexes, limits, tags, `map-matches`: all that cl-caveat needs |
| 0.2.0 | Stratified negation, aggregates (`count`, `sum`, `min`, `max`), computed values |
| 0.3.0 | Goal-directed queries, explanations |
| 0.4.0 | Updates without starting again, relations that hold lattice elements |
| 1.0.0 | After a full code review |

**Semantics.** Relations are sets. Negation and aggregates are stratified: a
relation may be negated or counted only once it is complete. Programs where that
isn't possible are refused, because they have no single agreed meaning.

**Lattices** (0.4.0) let a relation keep one value for each key, such as the
shortest distance, and improve it as rules fire, which stratified aggregates
can't do through recursion. This ends when the lattice has finite height and
the functions are monotone ([Flix][flix], section 7).
[hyperlattices](https://github.com/thephoeron/hyperlattices) already has
lattices with a checked `join`, so it would supply them through a system of
its own, `cl-datalog/lattices`, and the engine itself stays without it. Only
ordinary lattices: with a join that is a set, no source was found that says
what a rule should mean.

**Left out:** a parser for Datalog's textbook syntax, storage on disk,
transactions and history, parallel evaluation, negation without strata, and
Biscuit itself.

**cl-datomic**, also a placeholder of 2015, lists cl-datalog as a dependency.
Datomic answers queries itself, as far as I know, so cl-datomic may need a way
to write queries more than an engine. Its documentation couldn't be read here.
Nothing in this plan is shaped by it.

## Trust

Rules from a stranger are data. The engine never interns, reads, evaluates or
compiles any of it, and every evaluation has limits by default. A guard is the
caller's own code and is trusted as such.

What it doesn't promise: a limit bounds the work, not the time of a slow guard,
and a caller who shares a model with a stranger shares every fact in it.

## Portability

- Common Lisp alone, with no dependency for the engine. Integers are Lisp
  integers, so nothing depends on the size of a fixnum.
- CI on SBCL, CCL, ECL, ABCL, Clasp, CLISP and CMUCL; only SBCL has to pass.
- LispWorks 8.1 for Windows is checked by hand by Colin. The tests of version
  1.0.0 pass there.
- Tests use [cl-falsify](https://github.com/thephoeron/cl-falsify). No other
  library of this project gives a clear advantage in the engine.

## Unverified

- Speed, on any Lisp. There are no figures yet, and none are claimed.
- That cl-falsify and the engine run on all seven Lisps; CI will show it.
- What the sites of Soufflé, Datomic, Racket and Biscuit's own documentation
  say. They were refused from here.
- The papers were read through a tool that answers questions about a document,
  not line by line.
- Nobody has reviewed the origin rules for security. Before 1.0 of cl-caveat,
  someone who knows Biscuit should.

## About this plan

Claude (Anthropic) wrote the pitch, the survey and the build plan. "the
Phoeron" Colin J.E. Lupton began the library in 2015, asked for this plan, sets
its requirements and maintains it.

[spec]: https://github.com/eclipse-biscuit/biscuit/blob/b0f852155eb6c3ddc9df4911423dd19dd84c755d/SPECIFICATIONS.md
[now]: https://courses.cs.washington.edu/courses/cse544/20wi/papers/datalog-NOW-2013.pdf
[modern]: https://iccl.inf.tu-dresden.de/w/images/1/1a/Modern-Datalog-lecture-notes-RW2025.pdf
[semirings]: https://www.cs.ucdavis.edu/~green/papers/pods07.pdf
[flix]: https://plg.uwaterloo.ca/~olhotak/pubs/pldi16.pdf
[clhs-equal]: https://www.lispworks.com/documentation/HyperSpec/Body/f_equal.htm
