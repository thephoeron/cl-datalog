# Rules, programs and values

A rule says what follows, its **head**, and from what, its **body**. A rule with no body
is a **fact**. A **program** is rules that belong together.

There are three ways to make one:

- in a Lisp file, with the macro [`program`](#program-program-rules-program-lattices), which checks the
  rules when the file is compiled;
- from lists that come from elsewhere, with [`parse-rule`](#parse-rule);
- piece by piece, with [`make-rule`](#rule-make-rule-rule-head-rule-body-rule-tag-rule-scope)
  and the others,
  which is best when names are strings.

Rules and programs are never changed once made, and nothing here interns, reads, evaluates
or compiles anything it is given. Don't change the lists that the readers give.

## The language

| Written | Meaning |
| --- | --- |
| `(:- head element...)` | A rule: the head holds where every element of the body does |
| `(relation argument...)` | An atom. By itself in a program, a fact |
| `?x` | A variable: any symbol whose name starts with `?`, but `?` alone |
| anything else but a list | A constant. It is not evaluated, so `red` is the symbol `red` |
| `(:when test)` | A test, in a body: go on if it is true |
| `(not atom)` | A negation, in a body: go on if no fact matches the atom |
| `(:let ?x test)` | A computed value, in a body: `?x` has the value of the test |
| `(:count ?n element...)` | An aggregate, in a body: `?n` is the number of matches of the elements |
| `(:sum ?n ?x element...)` | Likewise the sum of `?x` over the matches, or with `:min` or `:max` the least or the greatest |

The name of a relation is a symbol or a string, but not a keyword, `nil`, `not` or a
variable. Two relations with the same name and different numbers of arguments are
different relations.

A rule must be **safe**: each variable in its head must get a value from its body, from an
atom, a computed value or an aggregate, and so must each variable that a test, a computed
value or a negation uses. Otherwise nothing says what values it may take.

**The order in a body.** First the atoms match, in whatever order is fastest. Then the other
elements get their turn in the order written, but each waits until the variables that it uses
have values. So `(:let ?z (+ ?y 1)) (:let ?y (* 2 ?x))` works either way round. What a rule
says doesn't depend on the order, but which tests run does: put `(:when (plusp ?n))` before
the `:let` that divides by `?n`.

## Negation

`(not (reached ?x))` holds where no fact matches. Each variable in it needs a value from
elsewhere in the body. What isn't said and doesn't follow is taken to be false, so a negation
must look at a relation that is complete. The rules are therefore put in **strata**, evaluated
one after another. A program in which a relation depends on what isn't in itself has no strata
and is refused with `unstratifiable-program`, when it is made. It might have no meaning, or
several.

```text
    stratum 1:   (cut-off ?x) <- (node ?x), (not (reached ?x))
                      |                          :
                      | needs                    : needs, complete
                      v                          v
    stratum 0:   (node ?x)               (reached ?y) <- (reached ?x), (road ?x ?y)
```

```lisp
(use-package '#:cl-datalog)

(answers (evaluate (program (reached "Oslo")
                            (:- (reached ?y) (reached ?x) (road ?x ?y))
                            (:- (cut-off ?x) (town ?x) (not (reached ?x))))
                   '((town "Oslo") (town "Voss") (town "Vik") (road "Oslo" "Voss")))
         '(cut-off ?x)) ;; => (("Vik"))
(macroexpand-1 '(program (:- (win ?x) (move ?x ?y) (not (win ?y))))) ;; signals unstratifiable-program
```

## Computed values

`(:let ?z (+ ?x ?y))` gives `?z` the value of the test. If `?z` has a value already, the two
are compared, as constants are, and the rule goes on if they are the same. The value must be
something that can be a [constant](#values).

A program that computes values may go on finding new facts for ever. The limits of `evaluate`
stop it, and those that you get without asking do too.

## Aggregates

An aggregate looks at every match of its elements, which are like the body of a rule, but for
aggregates, which it can't hold. A variable in it that something outside of it gives a value
has that value there, so the matches are those of one **group**. Every other variable in it is
its own.

```lisp
(defparameter *staff*
  (evaluate (program
              (:- (staff ?d ?n) (dept ?d) (:count ?n (works ?who ?d ?pay)))
              (:- (total ?d ?s) (dept ?d) (:sum ?s ?pay (works ?who ?d ?pay)))
              (:- (best ?d ?m) (dept ?d) (:max ?m ?pay (works ?who ?d ?pay))))
            '((dept "ink") (dept "glue") (works "Ada" "ink" 10) (works "Ben" "ink" 10)
              (works "Cy" "ink" 25)))
  "How many work where, and what they earn.")

(answers *staff* '(staff ?d ?n)) ;; => (("ink" 3) ("glue" 0))
(answers *staff* '(total ?d ?s)) ;; => (("ink" 45) ("glue" 0))
(answers *staff* '(best ?d ?m)) ;; => (("ink" 25))
```

- **The group comes from outside.** Without `(dept ?d)`, `?d` would be the aggregate's own, and
  the result that of all departments together.
- **A match is one set of values** for all the variables in the aggregate. Ada and Ben earn the
  same and count twice, because they differ in `?who`.
- **Of no match**, the number and the sum are 0. There is no least and no greatest, so the rule
  doesn't go on.
- **The second variable** of a sum, a least or a greatest must get its value from the elements
  of the aggregate, not from outside.
- **What is added or compared** must be a number, and a real one for `:min` and `:max`, or there
  is an `argument-error`. Of numbers that are equal, like `1` and `1.0`, a rational counts as
  less than a float, and a short float as less than a long one. A sum is worked out exactly and
  rounded once, to the longest kind of float in it. So no result depends on the order of the
  facts. A float that is infinite or no number has no exact value, and what your Lisp makes of
  it is an error in most of them.
- Like a negation, an aggregate needs its relations complete, and may be the reason that a
  program is refused.

## Programs

### program, program-rules, program-lattices

**Kind:** macro, class and its readers.
**Syntax:** `(program &body rules)`

The macro gives a program object, which can be held by a variable, a slot or an argument
like any other. It checks the rules when it is expanded, so a wrong rule is an error of
the compiler, except on ABCL, which signals it when the compiled file is loaded. The `test`
of a `:when` or a `:let` is any Lisp expression. It is compiled with the code around it, and
may use the variables and functions of that code. A symbol in it that starts with `?` is a
variable of the rule, unless it is quoted.

`program-rules` gives the list of rules, facts included, in the order written. A program can also
say that a relation has [one value for each key](lattices.md), with
`(:lattice (relation ?argument...) form)` among the rules. `program-lattices` gives a list of
lists of the name of such a relation, its number of arguments, and its `lattice`.

**Signals:** `malformed-rule`, `unsafe-rule`, `unstratifiable-program` or `no-term-key`, at
expansion.

```lisp
(defparameter *kinship*
  (program
    (:- (ancestor ?x ?y) (parent ?x ?y))
    (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
    (:- (older ?x ?y) (born ?x ?a) (born ?y ?b) (:when (< ?a ?b))))
  "Who descends from whom, and who is older.")

(length (program-rules *kinship*)) ;; => 3
(macroexpand-1 '(program (:- (p ?x ?y) (q ?x)))) ;; signals unsafe-rule
```

### make-program

**Kind:** function. **Syntax:** `(make-program rules &key lattices)`

The program of a list of rules. `lattices` is a list like the one that `program-lattices` gives.

**Signals:** `unstratifiable-program`, `argument-error`.

### combine-programs

**Kind:** function. **Syntax:** `(combine-programs &rest programs)`

The program of all the rules and lattices of some programs, in order. With it, a program can be spread
over several files.

**Signals:** `unstratifiable-program`, which programs can be together though none is alone;
`argument-error`.

```lisp
(length (program-rules (combine-programs *kinship* (program (person "Ada"))))) ;; => 4
```

## Rules from lists

### parse-rule

**Kind:** function. **Syntax:** `(parse-rule form &key operators tag scope)`

The rule that a list stands for, in the language above. The list may come from a stranger:
a test in it can call only the functions in `operators`, an alist from names, which are
symbols or strings, to functions. There are none unless you give some. A test is a
constant, a variable, or a list of an operator and tests, nested up to 100 deep, with 10,000
calls at most, and no more arguments in one than your Lisp allows. Every argument of an operator
is evaluated, in order.

The description of a parsed guard or computation is the test as it was written. `tag` and `scope` are as for
`make-rule`.

**Signals:** `malformed-rule`, `unsafe-rule` or `no-term-key`; `argument-error` if
`operators` isn't such an alist.

```lisp
(defparameter *rule*
  (parse-rule '(:- (adult ?who) (age ?who ?n) (:when (at-least ?n 18)))
              :operators (list (cons 'at-least #'>=)))
  "A rule from a list.")

(guard-description (second (rule-body *rule*))) ;; => (at-least ?n 18)
(parse-rule '(:- (gone) (:when (delete-file "notes.txt")))) ;; signals malformed-rule
```

## Rules piece by piece

In these functions a symbol like `?x` is a constant like any other. A variable is an
object, made with `make-logic-variable`.

### rule, make-rule, rule-head, rule-body, rule-tag, rule-scope

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-rule head body &key tag scope)`

`head` is a `datalog-atom`, and `body` a list of objects, each a `datalog-atom`, `guard`,
`negation`, `computation` or `aggregate`, which the readers give back in the same order. With an empty body the rule is a fact.

`tag` says where the rule or the fact comes from, and is a constant like any other. `scope`
says what the rule trusts, and can be any object. Both are `nil` unless given, and mean
something only to the functions that `evaluate` is given to
[work with tags](evaluation.md#tags-facts-that-remember-where-they-came-from).

**Signals:** `unsafe-rule`, `argument-error`; `no-term-key` for `tag`.

```lisp
(let ((file (make-logic-variable "file")))
  (rule-head (make-rule (make-atom "may-read" (list file))
                        (list (make-atom "right" (list file "read"))
                              (make-guard #'stringp (list file))))))
```

### datalog-atom, make-atom, atom-relation, atom-arguments

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-atom relation arguments)`

`relation` is a string or a symbol, and `arguments` a list of constants and variables.
Names and strings are copied.

**Signals:** `argument-error`; `no-term-key` for an argument that can't be a constant.

### logic-variable, make-logic-variable, logic-variable-name

**Kind:** class, its constructor and its reader.
**Syntax:** `(make-logic-variable name)`

`name` is a string or a symbol. In one rule, variables whose names are `equal` are the same
variable.

### guard, make-guard, guard-function, guard-variables, guard-description

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-guard function variables &key description)`

A test. `function` is called with the values of `variables`, a list of `logic-variable`
objects, in order, and the test passes if it returns true. `description` is anything you
want to know the guard by later, such as the expression it came from. It is kept and never
looked at.

### negation, make-negation, negation-atom

**Kind:** class, its constructor and its reader.
**Syntax:** `(make-negation atom)`

That no fact matches `atom`, a `datalog-atom`. See [Negation](#negation).

### computation, make-computation, computation-variable, computation-function, computation-variables, computation-description

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-computation variable function variables &key description)`

That `variable`, a `logic-variable`, has the value that `function` returns, called with the
values of `variables` in order. `description` is as for a guard. See
[Computed values](#computed-values).

### aggregate, make-aggregate, aggregate-operation, aggregate-variable, aggregate-term, aggregate-body

**Kind:** class, its constructor and its readers.
**Syntax:** `(make-aggregate operation variable term body)`

That `variable` has the result of `operation` over the matches of `body`, a list like that of
a rule. `operation` is `:sum`, `:min` or `:max`, of the values of the `logic-variable`
`term`, or `:count`, and then `term` is `nil`. See [Aggregates](#aggregates).

```lisp
(let ((x (make-logic-variable "x")) (n (make-logic-variable "n")))
  (answers (evaluate (make-program
                      (list (make-rule (make-atom "free" (list n))
                                       (list (make-aggregate
                                              :count n nil
                                              (list (make-atom "seat" (list x))
                                                    (make-negation
                                                     (make-atom "taken" (list x)))))))))
                     '(("seat" 1) ("seat" 2) ("seat" 3) ("taken" 2)))
           (make-atom "free" (list n)))) ;; => ((2))
```

## Values

A constant can be a number, a character, a string, a symbol, a vector of bytes, or an
object of any class that has a method for `term-key`.

### term-key

**Kind:** generic function. **Syntax:** `(term-key object)`

The key of a constant. **Two constants are the same exactly when their keys are `equal`.**
The methods here make numbers the same when type and value are (`1` is not `1.0`), strings
and characters when letter case agrees too, symbols when they are the same symbol, and
vectors of bytes when they hold the same bytes. A vector counts as one of bytes if it was
made with the element type `(unsigned-byte 8)`.

For a class of your own, write a method that returns a list that starts with the name of
the class, so that nothing else has that key. The key must not change while a program or a
model holds the object.

**Signals:** `no-term-key` for anything else, such as a list.

```lisp
(defclass day () ((number :initarg :number :reader day-number)))
(defmethod term-key ((object day)) (list 'day (day-number object)))

(equal (term-key (make-instance 'day :number 3)) (term-key 3)) ;; => nil
(term-key '(1 2)) ;; signals no-term-key
```
