# Questions and reasons

`answers`, `map-matches` and `explain` ask a finished model, and never change it. The strings and
vectors of bytes that they give are copies. `ask` answers one question without making the whole
model.

### answers

**Kind:** function. **Syntax:** `(answers model pattern &key scope counter
(max-steps 100000000) max-seconds)`

The facts that match a pattern, as a list of lists of their arguments, each once, in the order
in which they were found. The pattern is an atom, as a list or an object. A variable in it
stands for anything, and for the same thing each time.

If the model has [tags](evaluation.md#tags-facts-that-remember-where-they-came-from), the pattern
sees what a rule with the scope `scope` would see. `counter`, `max-steps` and `max-seconds` are
as for [`evaluate`](evaluation.md#evaluate).

**Signals:** `malformed-rule`, `argument-error`, `limit-exceeded`; `no-term-key` for something
in the pattern that can't be a constant.

```lisp
(use-package '#:cl-datalog)

(defparameter *family*
  (evaluate (program (:- (ancestor ?x ?y) (parent ?x ?y))
                     (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z)))
            '((parent "Ada" "Ben") (parent "Ben" "Cy") (born "Ada" 1950) (born "Ben" 1975)
              (born "Cy" 2001)))
  "Everything that follows from what we know of the family.")

(answers *family* '(ancestor "Ada" ?who)) ;; => (("Ada" "Ben") ("Ada" "Cy"))
(answers *family* '(ancestor ?x ?x)) ;; => nil
```

### map-matches

**Kind:** function. **Syntax:** `(map-matches function variables body model &key scope operators
counter (max-steps 100000000) max-seconds)`

Call `function` on the values of `variables` for each match of a whole body. `body` is a list
like the body of a rule, with any [element](rules.md#the-language), as lists or objects. As for
[`parse-rule`](rules.md#parse-rule), a test in a list can call the functions in `operators`
alone. `variables` is a list of symbols like `?x`, or of `logic-variable` objects, each of which
the body gives a value. The same values can come more than once, for matches that differ in
another variable or in a tag. A computed value needn't be in the model, and isn't added to it.

Returns `nil`. To stop early, leave with a non-local exit, such as `return-from`.

**Signals:** `malformed-rule`, `unsafe-rule`, `argument-error`, `limit-exceeded`; `no-term-key`
for a computed value that can't be a constant.

```lisp
(let ((ages '()))
  (map-matches (lambda (parent child) (push (- child parent) ages))
               '(?p ?c) '((parent ?x ?y) (born ?x ?p) (born ?y ?c)) *family*)
  (sort ages #'<)) ;; => (25 26)
```

**Some, every, none.** Each is a line or two:

```lisp
(defun some-match-p (body model)
  "True if BODY has a match in MODEL."
  (map-matches (lambda () (return-from some-match-p t)) '() body model)
  nil)

(defun every-match-p (test variables body model)
  "True if TEST passes for every match of BODY in MODEL. If there is none, that is true."
  (map-matches (lambda (&rest values)
                 (unless (apply test values) (return-from every-match-p nil)))
               variables body model)
  t)

(some-match-p '((ancestor "Ada" "Cy")) *family*) ;; => t
(some-match-p '((ancestor "Cy" ?who)) *family*) ;; => nil
(every-match-p (lambda (year) (> year 1900)) '(?y) '((born ?x ?y)) *family*) ;; => t
```

## One question alone

### ask

**Kind:** function. **Syntax:** `(ask program facts pattern &key counter (max-steps 100000000)
(max-facts 1000000) (max-rounds 1000000) max-seconds)`

What [`answers`](#answers) would give for `pattern` and the model of `program` and `facts`, in
any order, found without the parts of the model that have nothing to do with the question. It
starts from what the pattern says and looks only for what that needs, by the method known as
*magic sets*. To ask several questions, make a model once.

```lisp
(defparameter *roads*
  (program (:- (way ?x ?y) (road ?x ?y))
           (:- (way ?x ?z) (road ?x ?y) (way ?y ?z)))
  "How to get from one place to another.")

(ask *roads* '((road "Oslo" "Bergen") (road "Bergen" "Voss") (road "Rome" "Pisa"))
     '(way "Bergen" ?where)) ;; => (("Bergen" "Voss"))
```

- **It pays off when the question names something** and the answer needs a small part of the
  facts. If every argument is a variable, it does all the work of `evaluate` for that relation,
  and some more.
- **What a negation or an aggregate looks at is found in full**, with everything that this
  depends on, because it must be complete. The rest is still found only as far as the question
  needs it.
- **What it doesn't look at brings no error.** An `ask` may give answers where `evaluate` signals
  an error, or never ends, in a part of the program that the question doesn't need.
- **There are no tags.** A rule or a fact with a tag or a scope is an `argument-error`. Evaluate
  the program and ask the model.

The limits and `counter` are as for [`evaluate`](evaluation.md#evaluate) and hold for the whole
call. The facts that `max-facts` counts include some that say what is wanted.

How much it saves, for the places that can be reached from one place in a chain, a tree or a random
graph, is in [How fast it is](evaluation.md#how-fast-it-is).

**Signals:** `malformed-rule`, `argument-error`, `limit-exceeded`, `no-term-key`.

## Why a fact is there

### explain

**Kind:** function. **Syntax:** `(explain model fact &key scope counter (max-steps 100000000)
max-seconds)`

A [`proof`](#proof-proof-fact-proof-tag-proof-rule-proof-bindings-proof-premises) of `fact`, a
list or an atom without variables, or `nil` if the model hasn't got it. If a fact follows in
several ways, this is one of them. If the model has tags, it is the proof of the first such fact
that a rule with the scope `scope` would see.

A proof never goes in a circle: every fact in it was found after those that it rests on.

Evaluation keeps no notes for this. `explain` looks for the matches again, so it calls the
functions in your rules again, and they must give what they gave before.

**Signals:** `malformed-rule`, `argument-error`, `limit-exceeded`; `unexplained-fact` if a
function in a rule has changed its mind.

### proof, proof-fact, proof-tag, proof-rule, proof-bindings, proof-premises

**Kind:** class and its readers.

One step of a proof, and through its premises the whole of it.

| Reader | What it gives |
| --- | --- |
| `proof-fact` | The fact, as a list |
| `proof-tag` | Its tag, or `nil` |
| `proof-rule` | The rule that it follows by, or `nil` if it was given |
| `proof-bindings` | The values of the variables of the rule, as an alist from their names. A variable that only an aggregate has isn't there |
| `proof-premises` | A proof for each atom of the rule, in the order written |

A negation or an aggregate has no premise of its own. That there was no match, or how many there
were, is a fact about the whole model, and `proof-bindings` says for which values. A fact that
is used twice in a proof has the same object in both places.

```lisp
(defun print-proof (proof &optional (depth 0))
  "Print PROOF as an outline."
  (let ((*print-case* :downcase) (space (make-string (* 2 depth) :initial-element #\Space)))
    (format t "~&~A~S~:[ was given~;~]~%" space (proof-fact proof) (proof-rule proof)))
  (dolist (premise (proof-premises proof)) (print-proof premise (1+ depth))))

(defparameter *why*
  (explain *family* '(ancestor "Ada" "Cy"))
  "Why Ada is an ancestor of Cy.")

(proof-bindings *why*) ;; => ((?x . "Ada") (?z . "Cy") (?y . "Ben"))
(mapcar #'proof-fact (proof-premises *why*)) ;; => ((parent "Ada" "Ben") (ancestor "Ben" "Cy"))
(print-proof *why*)
```

prints this:

```text
(ancestor "Ada" "Cy")
  (parent "Ada" "Ben") was given
  (ancestor "Ben" "Cy")
    (parent "Ben" "Cy") was given
```
