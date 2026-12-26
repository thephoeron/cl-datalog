# Questions

These ask a finished model. They never change it.

### answers

**Kind:** function. **Syntax:** `(answers model pattern &key scope counter
(max-steps 100000000) max-seconds)`

The facts that match a pattern, as a list of lists of their arguments, each once, in the order
in which they were found. The pattern is an atom, as a list or an object. A variable in it
stands for anything, and for the same thing each time.

If the model has [tags](evaluation.md#tags-facts-that-remember-where-they-came-from), the pattern
sees what a rule with the scope `scope` would see. `counter`, `max-steps` and `max-seconds` are
as for [`evaluate`](evaluation.md#evaluate).

**Signals:** `malformed-rule`, `argument-error`, `limit-exceeded`.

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
