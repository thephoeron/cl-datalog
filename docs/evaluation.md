# Evaluation

`evaluate` works out everything that follows from a program and some facts, and returns it as
a **model**. It changes neither, and keeps nothing between calls. A finished model never
changes, so any number of threads may read it, and evaluate other things, at once.

### evaluate

**Kind:** function. **Syntax:** `(evaluate program facts &key (strategy :semi-naive)
tag-visible-p combine-tags scope-tag counter (max-steps 100000000) (max-facts 1000000)
(max-rounds 1000000) max-seconds)`

`program` is a [program](rules.md#program-program-rules-program-lattices). `facts` is a list of facts, each a
list like `(parent "Ada" "Ben")`, a `datalog-atom` without variables, or a `rule` without a
body, which can have a tag. They are added to those in the program.

**Strategies.** The [strata](rules.md#negation) of a program are evaluated one after another. A
program without negations and aggregates has one. Each goes in rounds. In a round, the rules see
the facts known when it began, and the stratum ends with a round that finds nothing new.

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
| `max-steps` | Facts compared with an atom, whether they match or not, those in negations and aggregates included |
| `max-facts` | Facts in the model, those given included |
| `max-rounds` | Rounds, the last one, which finds nothing, included |
| `max-seconds` | Seconds of real time, a real number |

The first three depend on the program, the facts and the strategy alone, never on the
machine. The time is looked at once a round and every 4096 facts that are compared or passed
over, so an evaluation may take a little longer than its limit, and a slow test can take as long
as it likes.

A program without computed values always ends by itself, unless `combine-tags` makes new
[tags](#tags-facts-that-remember-where-they-came-from) for ever. One with a
[`:let`](rules.md#computed-values) may need a limit to end, and has one unless you take all of
them away.

`counter` is a [step counter](#step-counter-make-step-counter-step-counter-steps) that this
call shares with others, or `nil`. `max-steps` counts the steps of this call alone.

**Tests.** A test or a computation is called once every atom of the body has matched, and the
elements [before it](rules.md#the-language). An error in one ends the evaluation and comes
through as it is; it is never taken for "no match".

`tag-visible-p`, `combine-tags` and `scope-tag` are described under
[Tags](#tags-facts-that-remember-where-they-came-from).

**Signals:** `limit-exceeded`; `malformed-rule` or `no-term-key` for a wrong fact;
`no-term-key` for a computed value that can't be a constant; `argument-error`.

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

### update

**Kind:** function. **Syntax:** `(update model &key add remove counter (max-steps 100000000)
(max-facts 1000000) (max-rounds 1000000) max-seconds)`

The model of the same program when some of the facts given have changed: those in `remove` are
taken away, and those in `add` are added. The old model stays as it is. The new one has the
facts that `evaluate` would find, usually in fewer steps, and in another order. The functions in
rules must still give what they gave when the old model was made, because the facts that stay
aren't tested again.

- **Removing a fact that wasn't given does nothing,** even if it follows from others. Neither does
  removing one that the program itself has. A fact in both lists is added.
- **What rested on a fact that went** goes too, and then what still follows in another way is
  found again. A rule whose negation or aggregate looks at a relation that may have changed is
  applied again in full, and so is one with a [lattice](lattices.md).
- **It copies the model,** so the time it takes grows with the size of the model, although the
  steps don't.
- With tags, facts to add or remove are rules without a body, with their tags. Other facts have
  the tag `nil`.

The limits are as for `evaluate`, and hold for this call. The new model is `:semi-naive`,
whatever the old one was.

**Signals:** as for `evaluate`.

```lisp
(defparameter *new-map*
  (update *map* :add '((road "Voss" "Oslo")) :remove '((road "Bergen" "Voss")))
  "The road from Bergen is closed, and there is one from Voss.")

(answers *new-map* '(reach ?x ?y)) ;; => (("Oslo" "Bergen") ("Voss" "Oslo") ("Voss" "Bergen"))
(answers *map* '(reach "Bergen" ?y)) ;; => (("Bergen" "Voss"))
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
of its relation, a new list of its arguments, and its tag, which is `nil` if the model has no
tags. Returns `nil`.

```lisp
(let ((all '()))
  (map-facts (lambda (relation arguments tag) (push (list* tag relation arguments) all)) *map*)
  (first all)) ;; => (nil reach "Oslo" "Voss")
```

## Tags: facts that remember where they came from

Give `evaluate` two functions, and each fact has a **tag**: where it came from, how much it is
trusted, or anything else that can be worked out from the facts it follows from.

- `tag-visible-p` is called with the `scope` of a rule and the tag of a fact, and says whether
  the rule sees the fact. What a rule doesn't see is passed over before anything else is done
  with it, and takes no step.
- `combine-tags` is called with two tags and gives one. What follows from a rule has the tag of
  the rule, combined with that of the fact for its first atom, the result with that of the
  next, and so on, in the order in which the atoms were written.

A program with a negation or an aggregate needs a third one, and is an `argument-error`
without it:

- `scope-tag` is called with the scope of a rule and gives the tag of everything that such a
  rule sees. What follows from a rule with a negation or an aggregate has that tag combined
  into its own, at the end. That something isn't there rests on all that the rule sees, and
  not on any one fact.

All of them must give the same result each time for the same arguments, and the results of
`combine-tags` and `scope-tag` must be something that can be a [constant](rules.md#values). The
library calls each once for the same arguments where it can, and remembers what it gave.

A fact that follows in two ways with two tags is kept twice, once with each. The facts given
have the tags of the rules they are, or `nil`. A tag or a scope in a program that is evaluated
without the two functions is an `argument-error`, so that no rule can trust something in vain.

Here the tags are sets of sources, as integers: 1 for us, 2 for Ada and 4 for a stranger. A
rule sees facts that come from those it trusts alone, and what follows comes from all of them.

```lisp
(defparameter *access*
  (make-program
   (list (parse-rule '(:- (may-read ?who ?file) (owner ?file ?owner) (lets ?owner ?who ?file))
                     :tag 1 :scope (logior 1 2))))
  "Who may read what: our rule, which trusts us and Ada.")

(defun access (&rest facts)
  "Who may read what, by FACTS, lists of a source and a fact."
  (evaluate *access* (loop for (source fact) in facts collect (parse-rule fact :tag source))
            :tag-visible-p (lambda (scope tag) (zerop (logandc2 tag scope)))
            :combine-tags #'logior))

(defparameter *asked*
  (access '(1 (owner "notes" "Ada")) '(2 (lets "Ada" "Ben" "notes"))
          '(4 (lets "Ada" "Eve" "notes")))
  "Eve says that Ada lets her read the notes.")

(answers *asked* '(may-read ?who ?file) :scope 3) ;; => (("Ben" "notes"))
(answers *asked* '(may-read ?who ?file) :scope 1) ;; => nil
```

The second question trusts nobody but us, and the answer rests on what Ada said.

With tags and scopes like these, **adding facts or rules from a source changes nothing that is
seen by whoever doesn't trust that source.** That is what the tests
`untrusted-facts-change-nothing` and `untrusted-facts-change-nothing-by-their-absence` try to
falsify, with random programs. It depends on the functions: what `combine-tags` gives must be
visible only to those who see both of its arguments, and what `scope-tag` gives only to those who
see everything that a rule with that scope can see. For sets like these, where the scope is
itself a set of sources, `scope-tag` is `#'identity`. Otherwise, who trusts us alone would see
that Ada has *not* objected to something, and learn of it when she does.

What an untrusted source can do is bring no answer at all, or the same facts in another order:

- **Strata** are decided for all the rules of a program together, so a stranger's rule can make a
  program be refused. Take no negations and aggregates from strangers, or be ready to leave their
  rules out.
- **An error** ends the evaluation, whoever's rule it is in: an operator that refuses a value, or
  a sum over something that is no number.
- **Limits** count everybody's steps, facts and rounds.
- **One object for equal constants** is kept, the first one that comes. It makes no difference
  unless a [`term-key`](rules.md#term-key) of yours gives one key to objects that you can tell
  apart.

The sets of three sources are ordered like this. A rule that trusts `{1,2}` sees the tags at or
below it:

```text
          {1,2,4}
         /   |   \
        /    |    \
    {1,2}  {1,4}  {2,4}
      |  \ /   \ /  |
      |   X     X   |
      |  / \   / \  |
     {1}    {2}    {4}
        \    |    /
         \   |   /
            { }
```

## Steps that several calls share

### step-counter, make-step-counter, step-counter-steps

**Kind:** class, its constructor and its reader.
**Syntax:** `(make-step-counter &key limit)`, `(step-counter-steps step-counter)`

A count of the steps of every call of `evaluate`, `answers` and `map-matches` that it is given
to. With a `limit`, the call that passes it signals `limit-exceeded`, and so does each one
after that. Use a counter in one thread at a time.

### add-steps

**Kind:** function. **Syntax:** `(add-steps &optional (count 1))`

Count more steps in the evaluation or the question that is going on in this thread. It is for
guards, and for functions that `map-matches` calls, whose own work should count. It signals
`limit-exceeded` if that is too many, does nothing outside of those calls, and returns `nil`.

```lisp
(let ((counter (make-step-counter :limit 100)))
  (evaluate (program (:- (even ?x) (number ?x) (:when (progn (add-steps 10) (evenp ?x)))))
            '((number 1) (number 2)) :counter counter)
  (step-counter-steps counter)) ;; => 22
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

The same script asks what can be reached from one node, by `evaluate` and then `answers`, and by
[`ask`](asking.md#ask):

| Graph | Size | Answers | Whole model: ms | steps | ASK: ms | steps |
| --- | --- | --- | --- | --- | --- | --- |
| chain | 100 | 50 | 0.94 | 15150 | 0.14 | 204 |
| chain | 300 | 150 | 10.40 | 135450 | 0.39 | 604 |
| tree | 10 | 2 | 4.17 | 55302 | 1.45 | 12 |
| random graph | 300 | 243 | 16.67 | 233682 | 0.66 | 1236 |
