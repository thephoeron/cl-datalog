# Building on cl-datalog

This page is for libraries that use cl-datalog inside, above all those that evaluate rules
written by somebody else.

## Rules from a stranger

A stranger's rules are data. Nothing in cl-datalog interns, reads, evaluates or compiles them.
What you have to do:

1. **Read them yourself, without `read`.** A reader of your own turns text or bytes into
   strings, numbers and lists. `read` would intern symbols and, with `*read-eval*`, run code.
2. **Name relations and variables by strings.** `make-atom` and `make-logic-variable` take
   strings, so no symbol is ever made. For rules as lists, whose variables are symbols, use
   symbols of your own that you look up in a table.
3. **Allow the operators you mean to allow.** Each is a Lisp function of yours. It is called
   with values from the stranger's rules, so it must check their types itself.
4. **Set limits.** The usual ones let an evaluation go on for seconds. Say how many steps,
   facts and rounds a stranger may cost you, and catch `limit-exceeded`. Limit the size of what
   you accept too: how many rules, how many elements and arguments in one, and how long a string.
   A body is matched by nested calls, one for each atom, so a rule with many thousands of them can
   exhaust the stack, and the time that one fact takes grows with the square of its number of
   arguments. A hundred of either is no trouble.
5. **Keep their facts apart from yours with tags,** if yours decide anything. With negations and
   aggregates that takes a `scope-tag` too, and a rule of theirs may leave a program without
   strata: see [Tags](evaluation.md#tags-facts-that-remember-where-they-came-from).
6. **Expect big numbers.** A rule that multiplies again and again makes numbers of any size, and
   takes few steps to do it. An operator of yours can refuse them, or add steps for their size.

## A worked example

A service keeps documents, and lets visitors add rules that narrow what a link of theirs can
do. A visitor's rule arrives as a list of strings, already taken apart by the service.

```lisp
(use-package '#:cl-datalog)

(defun argument-from (item)
  "The argument that ITEM, a list of a kind and a value, stands for."
  (destructuring-bind (kind value) item
    (cond ((equal kind "variable") (make-logic-variable value))
          ((equal kind "constant") value)
          (t (error "An argument of a kind we don't know.")))))

(defun atom-from (item)
  "The atom that ITEM, a list of a name and arguments, stands for."
  (make-atom (first item) (mapcar #'argument-from (rest item))))

(defun checked-less-p (a b)
  "True if the number A is less than B. The service decides what comparing other things means."
  (add-steps)
  (if (and (realp a) (realp b)) (< a b) (error "Only numbers can be compared.")))

(defun rule-from (head body tests tag scope)
  "The rule of a visitor. TESTS is a list of pairs of arguments, the first to be the lesser."
  (make-rule (atom-from head)
             (append (mapcar #'atom-from body)
                     (loop for (a b) in tests
                           collect (let ((x (argument-from a)) (y (argument-from b)))
                                     (make-guard (test-of x y) (variables-of x y)
                                                 :description (list "less" a b)))))
             :tag tag :scope scope))

(defun variables-of (&rest arguments)
  "Those of ARGUMENTS that are variables."
  (remove-if-not (lambda (a) (typep a 'logic-variable)) arguments))

(defun test-of (x y)
  "The function of a guard that compares X and Y, each a variable or a constant."
  (cond ((and (typep x 'logic-variable) (typep y 'logic-variable)) #'checked-less-p)
        ((typep x 'logic-variable) (lambda (x) (checked-less-p x y)))
        ((typep y 'logic-variable) (lambda (y) (checked-less-p x y)))
        (t (lambda () (checked-less-p x y)))))
```

The service's own facts have the tag 1, and the visitor's have the tag 2. The visitor's rule may
trust both. The service's question trusts the tag 1 alone, but for the one relation that the
visitor is asked to define, which it looks at by itself.

```lisp
(defparameter *visitor-rule*
  (rule-from '("open" ("variable" "doc"))
             '(("pages" ("variable" "doc") ("variable" "n")) ("asked" ("variable" "doc")))
             '((("variable" "n") ("constant" 100)))
             2 3)
  "Only documents of less than 100 pages.")

(defun allowed-p (document visitor-facts)
  "True if the visitor may open DOCUMENT."
  (handler-case
      (let* ((counter (make-step-counter :limit 1000))
             (ours (loop for (name . arguments) in `(("pages" "report" 80) ("pages" "atlas" 400)
                                                     ("public" "report") ("asked" ,document))
                         collect (make-rule (make-atom name arguments) '() :tag 1)))
             (model (evaluate (make-program (list *visitor-rule*)) (append ours visitor-facts)
                              :tag-visible-p (lambda (scope tag) (zerop (logandc2 tag scope)))
                              :combine-tags #'logior
                              :counter counter :max-facts 1000 :max-rounds 100)))
        (and (answers model (make-atom "public" (list document)) :scope 1 :counter counter)
             (answers model (make-atom "open" (list document)) :scope 3 :counter counter)
             t))
    (limit-exceeded () nil)))

(allowed-p "report" '()) ;; => t
(allowed-p "atlas" '()) ;; => nil

;; The visitor claims that the atlas is public. Nobody who decides that sees it.
(allowed-p "atlas" (list (make-rule (make-atom "public" '("atlas")) '() :tag 2))) ;; => nil
```

## What is promised, and what isn't

- **The same facts** for the same program, facts and strategy, on every Lisp, whatever the order
  of the rules, the facts and the atoms. The order in which you get them may differ.
- **The same number of steps** too, for the same order. Under `:naive`, steps are counted by the
  rules of Biscuit's specification. Under `:semi-naive`, how many it takes may change from one
  version to the next.
- **A whole model or none.** A limit or an error ends an evaluation, and nothing is returned.
- **Not the time of your own functions.** A guard that takes a minute takes a minute. Let it add
  steps with `add-steps`, and check the size of what it is given. It must not change a string or
  a vector that it is given.
- **Not hash tables that resist an attack.** Constants are looked up with the hash function of
  your Lisp. Whoever knows it can choose strings that make this slow, which costs time and no
  steps. The number of facts allowed limits the harm.
- **Not secrecy.** Whoever can ask a model with any scope, or walk through it with `map-facts`,
  can see every fact in it.

## Values of your own

Give each type of the other language that isn't a type of Lisp a class of its own, with a method
for [`term-key`](rules.md#term-key). A date isn't the integer that stands for it, and two sets
are the same whatever the order of their elements, if the method puts them in one.

## Threads

Programs, rules and finished models can be shared by threads. Each evaluation and each question
belongs to the thread that made it, and so does a step counter while it is being used.
