;;;; tests/tools/breaks.sexp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; The faults that deliberate-breaks.lisp puts into the library, one at a time:
;;;; (description file old-text new-text test...).

(("the check of an argument accepts everything"
  "src/conditions" "(if (typep value type)" "(if (or t (typep value type))"
  "argument-errors")
 ("a report prints circular values without a limit on length"
  "src/conditions" "(*print-length* 8)" "(*print-length* nil)"
  "reports-of-circular-values")
 ("the parent condition isn't a DATALOG-ERROR"
  "src/conditions" "(define-condition argument-error (datalog-error type-error)"
  "(define-condition argument-error (type-error)"
  "argument-errors"))
