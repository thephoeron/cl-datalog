# Evaluation

`evaluate` works out everything that follows from a program and some facts, and returns it as
a **model**. It changes neither, and keeps nothing between calls. A finished model never
changes, so any number of threads may read it, and evaluate other things, at once.

### evaluate

**Kind:** function. **Syntax:** `(evaluate program facts &key (strategy :semi-naive)
(max-steps 100000000) (max-facts 1000000) (max-rounds 1000000) max-seconds)`

`program` is a [program](rules.md#program-program-rules). `facts` is a list of facts, each a
list like `(parent "Ada" "Ben")`, or a `datalog-atom` without variables. They are added to
those in the program.

**Strategies.** An evaluation goes in rounds. In each, the rules see the facts known when it
began, and it ends with a round that finds nothing new.

- `:semi-naive` looks in each round only for matches that have a fact of the round before in
  them, and finds facts by their known arguments in hash tables.
- `:naive` matches every rule against all the facts in every round. It is slow and plain,
  and the tests check the other strategy against it. Its steps are counted by the rules of
  [Biscuit's specification](https://github.com/eclipse-biscuit/biscuit/blob/b0f852155eb6c3ddc9df4911423dd19dd84c755d/SPECIFICATIONS.md),
  "Steps in rule evaluation".

Both find the same facts.

**Limits.** Each is a number, or `nil` for none. An evaluation may reach a limit, and passing
it signals `limit-exceeded`, so a model is always complete.

| Limit | What it counts |
| --- | --- |
| `max-steps` | Facts compared with an atom, whether they match or not |
| `max-facts` | Facts in the model, those given included |
| `max-rounds` | Rounds, the last one, which finds nothing, included |
| `max-seconds` | Seconds of real time, a real number |

The first three depend on the program, the facts and the strategy alone, never on the
machine. The time is looked at once a round and every 4096 steps, so an evaluation may take
a little longer than its limit, and a slow test can take as long as it likes.

A program without computed values always ends by itself.

**Tests.** A guard is called once every atom of the body has matched. An error in one ends the
evaluation and comes through as it is; it is never taken for "no match".

**Signals:** `limit-exceeded`; `malformed-rule` or `no-term-key` for a wrong fact;
`argument-error`.

```lisp
(use-package '#:cl-datalog)

(defparameter *reach*
  (program
    (:- (reach ?x ?y) (road ?x ?y))
    (:- (reach ?x ?z) (reach ?x ?y) (road ?y ?z)))
  "What can be reached from where.")

(defparameter *map*
  (evaluate *reach* '((road "Oslo" "Bergen") (road "Bergen" "Voss")))
  "All that follows from two roads.")

(evaluate *reach* '((road 1 2) (road 2 1)) :max-facts 5) ;; signals limit-exceeded
```

### model, model-program, model-strategy, model-size, model-steps, model-rounds

**Kind:** class and its readers.

What `evaluate` returns. `model-size` is the number of facts, those given included.
`model-steps` and `model-rounds` say what it took to find them, and `model-program` and
`model-strategy` what was evaluated and how.

```lisp
(list (model-size *map*) (model-strategy *map*)) ;; => (5 :semi-naive)
```

### map-facts

**Kind:** function. **Syntax:** `(map-facts function model)`

Call `function` on each fact of a model, in the order in which they were found: on the name
of its relation, and a new list of its arguments. Returns `nil`.

```lisp
(let ((all '()))
  (map-facts (lambda (relation arguments) (push (cons relation arguments) all)) *map*)
  (first all)) ;; => (reach "Oslo" "Voss")
```

## How fast it is

`tests/tools/timings.lisp` times both strategies on chains, trees and random graphs. CI runs
it on every Lisp and puts the tables in the summary of each job. These figures are from SBCL
2.6.11 on one machine, a virtual one with 4 processors, and say nothing about another.

| Graph | Size | Facts found | Semi-naive: ms | steps | Naive: ms | steps |
| --- | --- | --- | --- | --- | --- | --- |
| chain | 10 | 65 | 0.04 | 110 | 0.05 | 4345 |
| chain | 20 | 230 | 0.06 | 420 | 0.49 | 60690 |
| chain | 40 | 860 | 0.16 | 1640 | 6.12 | 909380 |
| chain | 100 | 5150 | 0.95 | 10100 | | |
| chain | 300 | 45450 | 7.43 | 90300 | | |
| chain | 1000 | 501500 | 112.00 | 1001000 | | |
| tree | 4 | 128 | 0.09 | 196 | 0.09 | 8458 |
| tree | 6 | 768 | 0.17 | 1284 | 1.69 | 311778 |
| tree | 8 | 4096 | 0.82 | 7172 | 44.00 | 8910298 |
| tree | 10 | 20480 | 3.85 | 36868 | | |
| tree | 14 | 458752 | 108.00 | 851972 | | |
| random graph | 10 | 76 | 0.04 | 162 | 0.06 | 5294 |
| random graph | 20 | 233 | 0.08 | 547 | 0.43 | 42911 |
| random graph | 40 | 996 | 0.51 | 2722 | 7.14 | 561441 |
| random graph | 100 | 8215 | 3.70 | 24153 | | |
| random graph | 300 | 58227 | 26.00 | 176053 | | |
