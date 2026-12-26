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
  "src/values" "(coerce object 'simple-string))" "(string-downcase object))"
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
  "variables-of-tests-in-the-macro")
 ;; Relations
 ("the first row from a place on is looked for one too late"
  "src/relations" "(setf low (1+ middle))" "(setf low (+ 2 middle))"
  "strategies-agree")
 ("an index made late misses the rows already there"
  "src/relations" "(dotimes (i (%rows-count rows) index)
      (%put-in-index (svref data i) index))" "(progn data index)"
  "models-are-all-that-follows" "strategies-agree")
 ("a new row isn't put in the indexes"
  "src/relations" "(dolist (index (%relation-indexes relation))
    (%put-in-index row index))" "nil"
  "strategies-agree" "closures-with-known-sizes")
 ("keys of two numbers overlap"
  "src/relations" "(+ (ash key +key-bits+) number)" "(+ (ash key 1) number)"
  "models-are-all-that-follows")
 ;; Models
 ("a limit on steps stops one step late"
  "src/model" "(when (and limit (> steps limit))" "(when (and limit (> steps (1+ limit)))"
  "limits-hold-exactly")
 ("a limit on facts stops one fact early"
  "src/model" "(when (and limit (>= place limit))" "(when (and limit (>= (1+ place) limit))"
  "limits-hold-exactly")
 ("the clock is never looked at"
  "src/model" "(when (> spent seconds)" "(when (> spent (+ 1000 seconds))"
  "a-limit-on-time")
 ("the clock is looked at between rounds alone"
  "src/model" "(if seconds (+ steps +steps-between-clocks+) (1- (ash 1 62)))" "(1- (ash 1 62))"
  "a-limit-on-time")
 ("a fact that is there is added again"
  "src/model" "(unless (gethash key (%relation-table relation))" "(unless nil"
  "facts-in-order")
 ("MAP-FACTS gives the facts relation by relation"
  "src/model" "(setf (svref all (%row-place row)) (cons relation row))"
  "(setf (svref all (position 0 all)) (cons relation row))"
  "facts-in-order")
 ;; Matching
 ("a variable twice in one atom may have two values"
  "src/matching" "(when (%agree-p row again registers same)" "(when t"
  "models-are-all-that-follows")
 ("an older atom also sees the facts of the last round"
  "src/matching" "(if (eq range :old) (%search-old search) (%search-end search))" "(%search-end search)"
  "no-match-is-found-twice")
 ("the atom for new facts sees the old ones too"
  "src/matching" "(if (eq range :new)
                                            (%first-from (%search-old search) rows)
                                            0)" "0"
  "no-match-is-found-twice")
 ("rules see the facts of their own round"
  "src/matching" "while (< (%row-place row) end)" "while (< (%row-place row) (+ 2 end))"
  "strategies-agree" "steps-of-naive-evaluation")
 ("a step is counted for a match alone"
  "src/matching" "do (%step counter)
                                    (when (%agree-p row tested registers wanted)"
  "do (when (and (%agree-p row tested registers wanted) (progn (%step counter) t))"
  "steps-of-naive-evaluation")
 ("naive evaluation picks the order of the atoms itself"
  "src/matching" "(if naive (first atoms) (%best-atom atoms search))" "(%best-atom atoms search)"
  "steps-of-naive-evaluation")
 ("a guard of one variable is taken to pass"
  "src/matching" "(when (funcall function (value a)) (funcall next))"
  "(progn (funcall function (value a)) (funcall next))"
  "models-are-all-that-follows")
 ("a guard of two variables gets them in the other order"
  "src/matching" "(funcall function (value a) (value b))" "(funcall function (value b) (value a))"
  "guards-of-every-size")
 ("an error in a guard is taken for no match"
  "src/matching" "(lambda () (when (funcall function (value a)) (funcall next)))"
  "(lambda () (when (ignore-errors (funcall function (value a))) (funcall next)))"
  "errors-of-guards-come-through")
 ;; Evaluation
 ("semi-naive evaluation looks for new facts of the first atom alone"
  "src/evaluate" "when (member relation growing)" "when (and (zerop position) (member relation growing))"
  "strategies-agree" "closures-with-known-sizes")
 ("semi-naive evaluation stops after the second round"
  "src/evaluate" "(loop while (< end (model-size model))" "(loop while (and (< end (model-size model)) (< (model-rounds model) 2))"
  "closures-with-known-sizes")
 ("a rule whose last new fact is its only one is passed over"
  "src/evaluate" "(>= (%row-place (svref (%rows-data rows) (1- (%rows-count rows)))) old)"
  "(> (%row-place (svref (%rows-data rows) (1- (%rows-count rows)))) old)"
  "strategies-agree" "closures-with-known-sizes")
 ("naive evaluation applies the first rule alone"
  "src/evaluate" "(dolist (function functions) (funcall" "(dolist (function (list (first functions))) (funcall"
  "strategies-agree")
 ("a limit on rounds lets one more through"
  "src/evaluate" "(when (and limit (>= (model-rounds model) limit))" "(when (and limit (> (model-rounds model) limit))"
  "limits-hold-exactly")
 ("a fact with a variable is taken for one with a symbol"
  "src/evaluate" "(when (%atom-variables atom)" "(when nil"
  "arguments-of-evaluate"))
