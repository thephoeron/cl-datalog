;;;; tests/tools/breaks.sexp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; The faults that deliberate-breaks.lisp puts into the library, one at a time:
;;;; (description file old-text new-text test...).

(("the check of an argument accepts everything"
  "src/conditions" "(if (typep value type)" "(if (or t (typep value type))"
  "argument-errors")
 ("a report prints wide values without a limit on length"
  "src/conditions" "(if (> (length text) 300)" "(if (> (length text) 300000)"
  "reports-of-circular-values")
 ("the parent condition isn't a DATALOG-ERROR"
  "src/conditions" "(define-condition argument-error (datalog-error type-error)"
  "(define-condition argument-error (type-error)"
  "argument-errors")
 ;; Values
 ("a vector of bytes has the key of the string with those codes"
  "src/values" "(cons :bytes (map 'string #'code-char object))" "(map 'string #'code-char object)"
  "keys-tell-constants-apart")
 ("strings are the same whatever their letter case"
  "src/values" "\"Strings are the same when they have the same characters, letter case included.\"
  object)" "\"\" (string-downcase object))"
  "keys-tell-constants-apart")
 ("any vector has a key"
  "src/values" "(if (%byte-vector-p object)
      ;;" "(if t
      ;;"
  "objects-without-a-key")
 ("a table keeps the caller's own string as a key"
  "src/values" "(gethash (if (stringp key) (copy-seq key) key) numbers)" "(gethash key numbers)"
  "constants-are-kept-from-changes")
 ("a table keeps the caller's own string as the constant"
  "src/values" "(setf (svref objects number) (%own-copy object)" "(setf (svref objects number) object"
  "constants-are-kept-from-changes")
 ("a table that grows forgets what it held"
  "src/values" "(replace (make-array (* 2 number)) objects)" "(make-array (* 2 number))"
  "numbers-of-constants")
 ;; Rules
 ("safety looks at the head alone"
  "src/rules" "(needed (append (%atom-variables (rule-head rule))
                         (mapcan (lambda (e) (copy-list (%needed-variables e))) (rule-body rule))))"
  "(needed (%atom-variables (rule-head rule)))"
  "unsafe-rules")
 ("safety looks at tests alone"
  "src/rules" "(needed (append (%atom-variables (rule-head rule))" "(needed (append '()"
  "unsafe-rules")
 ("variables with equal strings as names are different variables"
  "src/rules" "(equal (logic-variable-name a) (logic-variable-name b))"
  "(eq (logic-variable-name a) (logic-variable-name b))"
  "constructors-read-back" "nothing-is-interned")
 ("a list of an odd length isn't taken for a proper one"
  "src/rules" "((null (cdr fast)) (return t))" "((null (cdr fast)) (return nil))"
  "rules-read-back")
 ("a dotted list is taken for a proper one"
  "src/rules" "((atom (cdr fast)) (return nil))" "((atom (cdr fast)) (return t))"
  "malformed-rules")
 ("COMBINE-PROGRAMS puts the rules in the other order"
  "src/rules" "(make-program (loop for program in programs
                      append" "(make-program (loop for program in (reverse programs)
                      append"
  "combined-programs")
 ;; Lists
 ("an unknown operator is looked up in Common Lisp"
  "src/parse" "(%malformed form \"~A is not among the operators allowed\" (%briefly name))"
  "(fdefinition name)"
  "no-operators-by-default" "malformed-rules")
 ("the arguments of an operator are in the other order"
  "src/parse" "(setf arguments (nreverse arguments))" "(setf arguments (reverse (nreverse arguments)))"
  "tests-of-parsed-rules")
 ("a test may be nested one call deeper"
  "src/parse" "(cond ((> depth +deepest-test+)" "(cond ((> depth (1+ +deepest-test+))"
  "depth-of-tests")
 ("an unknown keyword in a body names a relation"
  "src/parse" "((keywordp (first form)) (%malformed form \"~S means nothing in a body\" (first form)))"
  "((keywordp (first form)) (make-atom (first form) (rest form)))"
  "malformed-rules")
 ("a question mark alone is a variable"
  "src/parse" "(if (= 1 (length (symbol-name symbol)))" "(if (= 0 (length (symbol-name symbol)))"
  "malformed-rules")
 ;; The macro
 ("the macro leaves the checks to the program that it makes"
  "src/cl-datalog" "(let ((checked (mapcar #'%check-rule rules)))
    (make-program checked)" "(let ((checked rules))"
  "what-the-macro-refuses")
 ("the macro takes a quoted symbol for a variable"
  "src/cl-datalog" "(and (consp form) (not (eq (first form) 'quote)))" "(consp form)"
  "tests-of-the-macro-see-the-code-around-them")
 ("the variables of a test are in the other order"
  "src/cl-datalog" "(nreverse found)" "found"
  "variables-of-tests-in-the-macro"))
