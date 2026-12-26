# Survey of prior art: CL-DATALOG

Date: 2026-12-26 · Goes with [PITCH.md](PITCH.md) and [BUILD-PLAN.md](BUILD-PLAN.md)
Author: Claude (Anthropic) · Orchestrator: "the Phoeron" Colin J.E. Lupton

## Summary

**A Datalog engine in Common Lisp is not new.** Nine projects hold one. The
strongest, [logic-protocol][lp] with [logic-backend-datalog][lb], already has
stratified negation, aggregates, incremental updates and proofs, under the MIT
License. None of the nine is in Quicklisp, and one, [vivace-graph][vg], is in
Ultralisp, where its rules work on its own graph database.

What none of the nine was found to have:

- facts that carry their origin into evaluation, and rules that see only the
  origins they trust, which is what [Biscuit][spec] rests on;
- values of any type, with their identity defined by the caller. Most compare
  with `EQUAL`, under which two byte vectors with the same bytes differ, and
  loam with `EQUALP`, under which `"Read"` and `"read"` are the same;
- goal-directed evaluation by rewriting (magic sets).

A survey made earlier the same day for a capability-token library named one
Datalog in Common Lisp, cl-grph. It searched for tokens, not for Datalog. This
one replaces it.

This is a **metadata survey**. It searched names, descriptions and code-search
hits, then read the README and the engine's source in the closest candidates.
Name and description matching can miss a feature buried in a larger library.
None of the nine was loaded or run, so what a project does is what its source
and README say.

## What was searched

- **Quickdocs**: datalog, datomic, prolog, logic, deductive, rule-engine,
  relational, unification, minikanren, rete. No Datalog.
- **Quicklisp** dist 2026-11-29 and **Ultralisp** dist 20261226102000,
  `systems.txt` by name. No system has "datalog" in its name. Ultralisp's own
  search has no result for "datalog" or "stratified".
- **GitHub code search**, Common Lisp: datalog (337 hits, the first 60 looked
  at), "semi-naive" (29), "stratif negation datalog" (28), "magic-set" (40, all
  the theorem prover SNARK or unrelated), "magic sets" (0), and `.asd` files
  naming datalog (57).
- **GitHub repository search** answered HTTP 502, so a repository that code
  search doesn't index could be missed.
- **Web:** Common Lisp with Datalog, semi-naive and stratified negation.

Not read, though they came up: [lsw2](https://github.com/alanruttenberg/lsw2),
[clicl](https://github.com/timothyhinrichs/clicl),
[Fluxion](https://github.com/parenworks/Fluxion) and
[open-ontology](https://github.com/bjacobso/open-ontology).
[lisp-sandbox](https://github.com/fiddlerwoaroof/lisp-sandbox) has a
`datalog.lisp` of experiments with triples, not an engine.

## Datalog engines in Common Lisp

| Project | Last commit | License | Evaluation | Negation, aggregates | Fits as a general engine? |
| --- | --- | --- | --- | --- | --- |
| [logic-protocol][lp] 0.10.0, [logic-backend-datalog][lb] 0.8.1 | 2026-12-26 | MIT | Semi-naive, and incremental by delete and re-derive | Both, stratified | Yes; see below |
| [constraint-logic-protocol][cp] 0.4.0 | 2026-12-26 | MIT | Rules with linear constraints, on the two above | Negation; aggregates not checked | A different kind of rule |
| [vivace-graph][vg], `graph-db/rules` | 2026-12-21 | MIT | Semi-naive, on claims stored in its graph | Stratified negation | Only with its database |
| [rhema][rh] | 2026-12-17 | MIT-0 | Semi-naive, with explanations | Stratified negation | SBCL only, by its README |
| [cl-dbd][db] 0.1 | 2026-10-04 | MIT | Semi-naive | Stratified negation | Facts and rules are global variables |
| [athanor][at] | 2026-12-26 | MIT | Every rule over all facts, for at most 100 rounds | `not`, evaluated without ordering the rules | Part of a larger system |
| [loam][lo] 0.0.1 | 2025-01-21 | MIT or Apache-2.0 | Rounds over deltas | Relations that keep a lattice join; negation not found | A prototype by its own word; needs SQLite |
| [cl-grph][gr] 3.1.1 | 2026-01-13 | MIT | Top-down; refuses rules with two recursive goals | `not`, `or`, `not-join` in queries | Labelled edges of a graph only |
| [cartulary][ca] | 2026-12-14 | AGPL-3.0 | Forward rules and tabled backward rules | Negated patterns; aggregates not checked | Rules of its own knowledge base; AGPL |

cl-datalog is MIT, so no code of cartulary can be copied into it. Nothing is
copied from the others either.

### logic-protocol, the closest

It is a careful piece of work: a checker that shares no code with the engine,
a model of the update algorithm checked by TLC, budgets on every operation,
and conditions with restarts. **For a program over symbols, strings and
rationals, it does today more than cl-datalog 0.1.0 is planned to do.**

It can't serve as it stands under a capability-token library:

- **Values.** A constant is a string, a rational or a symbol
  ([terms.lisp][lp-terms]). Biscuit also has byte arrays, dates, sets, arrays
  and maps.
- **Names.** A relation is a symbol. Names in a token come from strangers, and
  each would have to be interned.
- **Tests in rules.** The built-ins are a fixed list of eight:
  `= /= < <= > >= glob prefix`.
- **Origins.** A fact has none. Writing the origin into an extra argument
  doesn't help, since the union and subset of origins would need built-ins.

By its workflow files it is tested on SBCL and ECL. It depends on one library
of the same author, atomic-protocol.

## Neighbours in Quicklisp

Not Datalog, but often used for the same problems: [cl-prolog2][p2] (drives
external Prologs), paiprolog, screamer (constraint search), lisa (a production
system), and cl-kanren, cl-kanren-trs and si-kanren (miniKanren). They search
depth-first or fire rules with side effects, where Datalog computes one least
set of facts.

## Outside Common Lisp

- **[Biscuit][spec]** and its Rust implementation, [biscuit-rust][br]. Their
  parts on the language, evaluation, checks and limits were read; see PITCH.md.
- **[Flix][flix]** (Madsen, Yee and Lhoták, PLDI 2016): Datalog whose
  relations may hold lattice elements. It terminates with the least model when
  every lattice is complete and of finite height and every function is strict
  and monotone (section 7).
- **Soufflé, Datafrog, Ascent, DataScript and Racket's `datalog`** are well
  known, but their sites couldn't be opened from here, so nothing is claimed
  about them.

## Papers behind the design

| Point | Source |
| --- | --- |
| Range restriction, stratified negation, semi-naive evaluation, magic sets, counting, delete and re-derive | [Green, Huang, Loo and Zhou, *Datalog and Recursive Query Processing*][now], sections 2.1, 2.3, 3.1, 3.3, 4.1 and 4.2 |
| Values made by rules can stop evaluation from ending; whether it ends is undecidable in general | [Krötzsch, *Modern Datalog*][modern], section 7.2 |
| Tags of joined facts combine; evaluation with tags from a finite distributive lattice works | [Green, Karvounarakis and Tannen, *Provenance Semirings*, PODS 2007][semirings], section 3 and section 8 |
| Datalog as a base for trust management, and which constraints stay tractable | [Li and Mitchell, *Datalog with Constraints*, PADL 2003][dc], sections 2.3 and 3. Biscuit's specification cites it |
| Magic sets can turn a stratified program into one that isn't, and a way round it | [Tekle and Liu, ICLP 2019, EPTCS 306][tekle] |

These were read through a tool that answers questions about a document, not
line by line, and the first two only up to the tool's length limit. The arXiv
page of the last has one version and gives the DOI of the published paper,
10.4204/EPTCS.306.28.

## Naming check

No library called cl-datalog was found in Quicklisp or Ultralisp, nor another
on GitHub's code search. loam defines a package named `datalog`, so this
library doesn't take that as a nickname.

[lp]: https://github.com/egao1980/logic-protocol/tree/82e3a3871beb06d376da68eaf9c670c6bc8b1ff2
[lp-terms]: https://github.com/egao1980/logic-protocol/blob/82e3a3871beb06d376da68eaf9c670c6bc8b1ff2/src/terms.lisp
[lb]: https://github.com/egao1980/logic-backend-datalog/tree/c99733c971ce94a6f9392a17261727a3a629474f
[cp]: https://github.com/egao1980/constraint-logic-protocol/tree/0120ab3153e45dda28810298d07a43e5c3477101
[vg]: https://github.com/kraison/vivace-graph/tree/6e9c8ff5bb97e24913a06a4894ef69b30ae3a833
[rh]: https://github.com/exokomodo/rhema/tree/ab33cbbf88c28539c0e001e8941ea3352ed588cd
[db]: https://github.com/atzmueller/cl-dbd/tree/a3af05f7cb2875c55e733a1984986b6f040e8378
[at]: https://github.com/Aneesh495/athanor/tree/2264353f5447148e9750899454c28f966a2a4536
[lo]: https://github.com/lurk-lab/loam/tree/9794b9b01b575087ca1c19d6ebe1dc1c7ce3c7d0
[gr]: https://github.com/inconvergent/cl-grph/tree/d9d5eddeebf4eeaa2dcffc62791406961ed74e4f
[ca]: https://github.com/htayj/cartulary/tree/121bb78af626fd4bc62228b00466f2619d3c8d44
[p2]: https://github.com/guicho271828/cl-prolog2
[spec]: https://github.com/eclipse-biscuit/biscuit/blob/b0f852155eb6c3ddc9df4911423dd19dd84c755d/SPECIFICATIONS.md
[br]: https://github.com/eclipse-biscuit/biscuit-rust/tree/61a5b2ead0b6157cbbf27f78b8188496db4d8c91
[flix]: https://plg.uwaterloo.ca/~olhotak/pubs/pldi16.pdf
[now]: https://courses.cs.washington.edu/courses/cse544/20wi/papers/datalog-NOW-2013.pdf
[modern]: https://iccl.inf.tu-dresden.de/w/images/1/1a/Modern-Datalog-lecture-notes-RW2025.pdf
[semirings]: https://www.cs.ucdavis.edu/~green/papers/pods07.pdf
[dc]: https://www.cs.purdue.edu/homes/ninghui/papers/cdatalog_padl03.pdf
[tekle]: https://arxiv.org/abs/1909.08246
