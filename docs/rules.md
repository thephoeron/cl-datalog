# Rules, programs and values

A rule says what follows, its **head**, and from what, its **body**. A rule with no body
is a **fact**. A **program** is rules that belong together.

There are three ways to make one:

- in a Lisp file, with the macro [`program`](#program-program-rules), which checks the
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
| `(:when test)` | A test, in a body. It runs once every atom of the body has matched |

The name of a relation is a symbol or a string, but not a keyword, `nil`, `not` or a
variable. Two relations with the same name and different numbers of arguments are
different relations.

A rule must be **safe**: each variable in its head or in a test must also be in an atom of
its body. Otherwise nothing says what values it may take.

## Programs

### program, program-rules

**Kind:** macro, class and its reader.
**Syntax:** `(program &body rules)`

The macro gives a program object, which can be held by a variable, a slot or an argument
like any other. It checks the rules when it is expanded, so a wrong rule is an error of
the compiler, except on ABCL, which signals it when the compiled file is loaded. The `test` in `(:when test)` is any Lisp expression. It is compiled with
the code around it, and may use the variables and functions of that code. A symbol in it
that starts with `?` is a variable of the rule, unless it is quoted.

`program-rules` gives the list of rules, facts included, in the order written.

**Signals:** `malformed-rule`, `unsafe-rule` or `no-term-key`, at expansion.

```lisp
(use-package '#:cl-datalog)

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

**Kind:** function. **Syntax:** `(make-program rules)`

The program of a list of rules.

### combine-programs

**Kind:** function. **Syntax:** `(combine-programs &rest programs)`

The program of all the rules of some programs, in order. With it, a program can be spread
over several files.

```lisp
(length (program-rules (combine-programs *kinship* (program (person "Ada"))))) ;; => 4
```

## Rules from lists

### parse-rule

**Kind:** function. **Syntax:** `(parse-rule form &key operators tag scope)`

The rule that a list stands for, in the language above. The list may come from a stranger:
a test in it can call only the functions in `operators`, an alist from names, which are
symbols or strings, to functions. There are none unless you give some. A test is a
constant, a variable, or a list of an operator and tests, nested up to 100 deep. Every
argument of an operator is evaluated, in order.

The description of a parsed guard is the test as it was written. `tag` and `scope` are as for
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

`head` is a `datalog-atom`, and `body` a list of `datalog-atom` and `guard` objects, which
the readers give back in the same order. With an empty body the rule is a fact.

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
