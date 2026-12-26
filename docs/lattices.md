# Relations with one value for each key

The shortest way from one town to another, the latest date on which something was seen, the
set of all who may have had a key: rules find many candidates for each of these, and only
their *join* matters. A relation can have a **lattice**, which says how two values become one.
Its last argument is then the value, the others are the key, and the model keeps one fact for
each key.

```lisp
(use-package '#:cl-datalog)

(defparameter *distances*
  (program
    (:lattice (distance ?from ?to ?km) (make-lattice #'min :finite-height t))
    (:- (distance ?x ?y ?n) (road ?x ?y ?n))
    (:- (distance ?x ?z ?n) (distance ?x ?y ?a) (road ?y ?z ?b) (:let ?n (+ ?a ?b))))
  "The shortest way between two towns.")

(defparameter *map*
  (evaluate *distances* '((road "Oslo" "Bergen" 463) (road "Oslo" "Voss" 357)
                          (road "Voss" "Bergen" 100) (road "Bergen" "Oslo" 463)))
  "Some roads, in kilometres.")

(answers *map* '(distance "Oslo" "Bergen" ?km)) ;; => (("Oslo" "Bergen" 457))
```

An [aggregate](rules.md#aggregates) can't do this. `:min` needs every distance there is before
it starts, and with roads that go in circles there is no end to them. A lattice joins values
while the rules still use them.

`(:lattice (relation ?argument...) form)` stands among the rules of a
[`program`](rules.md#program-program-rules-program-lattices). `form` is a Lisp expression that
gives a `lattice`. Values are compared as [constants](rules.md#values) are.

## What a join must be

Joining must be associative and commutative, and joining a value with itself must change
nothing. Then the result doesn't depend on the order in which values are found, and there is
an order in which the join of two values is the least one above both. *Raising* a value means
going up in that order: with `min`, up is towards smaller numbers. Here is the order for the
sets of three sources, whose join is `logior` if a set is an integer:

```text
             7 = {a,b,c}
            /     |     \
     3 = {a,b} 5 = {a,c} 6 = {b,c}
          |   \ /   \ /   |
          |    X     X    |
          |   / \   / \   |
      1 = {a}  2 = {b}  4 = {c}
            \     |     /
               0 = { }
```

**Evaluation ends** if no value can be raised for ever, which is so when the lattice has finite
height, and if the rules make no new keys for ever. The library can't see the first in a
function, so it takes your word: `:finite-height t`. Without it, `evaluate`, `ask` and `update`
signal [`unbounded-lattice`](conditions.md#unbounded-lattice-unbounded-lattice-relation) unless
you give a limit on steps, rounds or seconds yourself. Lengths that are natural numbers have no
finite height, but they can only fall so far, and that is enough. With a road of a negative
length they could fall for ever.

## What a rule may do with a value

While the rules of one stratum are applied, a value may still be raised. A rule may use such a
value where a greater one can only add to what the rule gives:

- in a `:let` that computes a value for the head, if the head has a lattice too;
- as that value itself;
- in a `:when`.

**The functions must be monotone**: when a value is raised, what a `:let` makes of it must be
raised or stay, and a test that passed must still pass. `(+ ?a ?b)` is monotone for `min`, and
so is `(< ?km 100)`, but `(> ?km 100)` isn't. The library can't check that. If one isn't, the
result can depend on the order of the facts.

Anywhere else, the value has to be final: in a key, in the head of a relation without a lattice,
compared with a constant or with another atom, or in a negation or an aggregate. The relation
is then completed first, in a [stratum](rules.md#negation) of its own, and a program in which
that isn't possible is refused with `unstratifiable-program`.

```lisp
(defparameter *near*
  (program
    (:lattice (distance ?from ?to ?km) (make-lattice #'min :finite-height t))
    (:- (distance ?x ?y ?n) (road ?x ?y ?n))
    (:- (distance ?x ?z ?n) (distance ?x ?y ?a) (road ?y ?z ?b) (:let ?n (+ ?a ?b)))
    (:- (as-far ?x ?y ?z) (distance ?x ?y ?n) (distance ?x ?z ?n)))
  "Here, distances are compared once they are final.")

(macroexpand-1 '(program (:lattice (level ?x ?n) (make-lattice #'max))
                         (:- (level ?y ?x) (level ?x ?y)))) ;; signals unstratifiable-program
```

## With the rest of the library

- **`answers`, `map-matches` and `map-facts`** see the final values alone, and `model-size` and
  `max-facts` count one fact for each key.
- **`ask`** works as always. A value in the question is compared with the final one.
- **`explain`** gives a proof for the final value. If it is the join of values that several rules
  gave, and none of them alone, `proof-rule` is the `lattice`, and the two premises are proofs of
  the values that were joined. A proof may rest on a value that has been raised since.
- **`update`** finds the relations with a lattice again in full if anything they depend on has
  changed.
- **Tags** can't be used in a program with a lattice.

### lattice, make-lattice, lattice-join, lattice-finite-height-p

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-lattice join &key finite-height)`

`join` is a function of two values that gives the least one above both. `finite-height` is your
word that no value can be raised for ever.

For rules as data, [`make-program`](rules.md#make-program) takes the lattices of relations as a
list of lists `(name number-of-arguments lattice)`, and `program-lattices` gives them back.

## Lattices from hyperlattices

The system `cl-datalog/lattices` takes lattices from
[hyperlattices](https://github.com/thephoeron/hyperlattices), 2.0.0 or later, which checks the
laws when a lattice is made. Load it with `(ql:quickload "cl-datalog/lattices")`.

### lattice-of

**Kind:** function, in the package `cl-datalog/lattices`. **Syntax:** `(lattice-of structure)`

The `lattice` whose join is that of `structure`, which must be a `lattice` of hyperlattices: a
chain, a Boolean lattice, a product of lattices, or one of your own from
`lattice-from-order`. It is known to have finite height if it has finitely many elements, or is
the lattice of projections on a space.

The elements must be able to be [constants](rules.md#values). Numbers, symbols and strings are.
For pairs, like those of a product, write a method for `term-key`, or number the elements.

A structure whose join may be a set, like most hyperlattices, is refused. No publication was found
that says what a rule should mean there.

**Signals:** `argument-error`.

```lisp
(defparameter *trust*
  (hyperlattices:lattice-from-order
   '(:unknown :claimed :checked :disputed)
   (lambda (a b) (or (eq a b) (eq a :unknown) (eq b :disputed))))
  "What we think of a claim. Claimed and checked together make a dispute.")

(answers (evaluate (program (:lattice (status ?claim ?s) (cl-datalog/lattices:lattice-of *trust*))
                            (:- (status ?c ?s) (says ?who ?c ?s)))
                   '((says "Ada" "sea level" :claimed) (says "Ben" "sea level" :checked)
                     (says "Cy" "sunrise" :checked)))
         '(status ?claim ?s)) ;; => (("sea level" :disputed) ("sunrise" :checked))
```
