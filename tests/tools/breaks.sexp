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
  "src/rules" "(append (%missing needed all)
            missing" "(append (progn missing (%missing needed all))"
  "unsafe-rules")
 ("safety looks at tests alone"
  "src/rules" "'() (%atom-variables (rule-head rule)))))" "'() '())))"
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
  "src/rules" "(make-program (loop for program in programs append"
  "(make-program (loop for program in (reverse programs) append"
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
  "src/parse" "(%malformed form \"~S means nothing in a body\" (first form))"
  "(make-atom (first form) (rest form))"
  "malformed-rules")
 ("a question mark alone is a variable"
  "src/parse" "((= 1 (length (symbol-name symbol)))" "((= 0 (length (symbol-name symbol)))"
  "malformed-rules")
 ;; The macro
 ("the macro doesn't look for strata"
  "src/cl-datalog" "(make-program checked :lattices (loop" "(progn (loop"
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
  "src/model" "(when (and call-limit (> (- steps start) call-limit))"
  "(when (and call-limit (> (- steps start) (1+ call-limit)))"
  "limits-hold-exactly")
 ("a limit on facts stops one fact early"
  "src/model" "(when (>= size limit) (%limit-exceeded" "(when (>= (1+ size) limit) (%limit-exceeded"
  "limits-hold-exactly")
 ("the clock is never looked at"
  "src/model" "(when (> spent seconds)" "(when (> spent (+ 1000 seconds))"
  "a-limit-on-time")
 ("the clock is looked at between rounds alone"
  "src/model" "(if seconds (+ steps +steps-between-clocks+) +never+)" "+never+"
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
  "src/matching" "(:old (%search-old search))" "(:old (%search-end search))"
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
  "src/matching" "(if naive (first atoms) (%best-atom atoms (%search-bound search) size))"
  "(%best-atom atoms (%search-bound search) size)"
  "steps-of-naive-evaluation")
 ("a guard of one variable is taken to pass"
  "src/matching" "(lambda () (when (funcall caller) (funcall next)))"
  "(lambda () (funcall caller) (funcall next))"
  "models-are-all-that-follows")
 ("a guard of two variables gets them in the other order"
  "src/matching" "(funcall function (%value a search) (%value b search))"
  "(funcall function (%value b search) (%value a search))"
  "guards-of-every-size")
 ("an error in a guard is taken for no match"
  "src/matching" "(lambda () (when (funcall caller) (funcall next)))"
  "(lambda () (when (ignore-errors (funcall caller)) (funcall next)))"
  "errors-of-guards-come-through")
 ;; Evaluation
 ("semi-naive evaluation looks for new facts of the first atom alone"
  "src/evaluate" "when (or every (member relation growing))"
  "when (and (zerop position) (or every (member relation growing)))"
  "strategies-agree" "closures-with-known-sizes")
 ("semi-naive evaluation stops after the second round"
  "src/evaluate" "while (< end (%model-end model))" "while (and (< end (%model-end model)) (< (model-rounds model) 2))"
  "closures-with-known-sizes")
 ("a rule whose last new fact is its only one is passed over"
  "src/evaluate" "(>= (%row-place (svref (%rows-data rows) (1- (%rows-count rows)))) old)"
  "(> (%row-place (svref (%rows-data rows) (1- (%rows-count rows)))) old)"
  "strategies-agree" "closures-with-known-sizes")
 ("naive evaluation applies the first rule alone"
  "src/evaluate" "(dolist (function functions) (funcall (the function function) 0 end))"
  "(funcall (the function (first functions)) 0 end)"
  "strategies-agree")
 ("a limit on rounds lets one more through"
  "src/evaluate" "(when (and limit (>= (model-rounds model) limit))" "(when (and limit (> (model-rounds model) limit))"
  "limits-hold-exactly")
 ("a fact with a variable is taken for one with a symbol"
  "src/evaluate" "(when (%atom-variables atom)" "(when nil"
  "arguments-of-evaluate")
 ;; Tags
 ("a body sees every fact, whatever it trusts"
  "src/matching" "if (or (and tagged (not (%visible-p (%row-tag row) search)))
" "if (or nil
"
  "untrusted-facts-change-nothing" "tagged-models-are-all-that-follows" "a-worked-example-of-tags")
 ("what a body trusts is looked at after the match, so that its variables have changed"
  "src/matching" "(when (%agree-p row again registers same)
                                          (when (and tagged position)"
  "(when (and (%agree-p row again registers same) (%step counter) (or (not tagged) (%visible-p (%row-tag row) search)))
                                          (when (and tagged position)"
  "samples-of-scopes")
 ("untrusted facts take steps"
  "src/matching" "(and lattice (%replaced-p row)))
                                   do (%pass-over counter)"
  "(and lattice (%replaced-p row)))
                                   do (%step counter)"
  "samples-of-scopes")
 ("the answer for one tag is taken for another"
  "src/matching" "(and (< tag (length visible)) (svref visible tag))"
  "(and (< tag (length visible)) (svref visible (logand tag 7)))"
  "tags-of-many-kinds")
 ("a question sees every fact"
  "src/answers" "(%make-search model counter scope :question t)" "(%make-search model counter -1 :question t)"
  "a-worked-example-of-tags" "untrusted-facts-change-nothing")
 ("what follows has the tag of the rule alone"
  "src/matching" "(setf tag (%combine-tags tag (svref tags i) model finished))" "(progn tags i)"
  "tagged-models-are-all-that-follows" "untrusted-facts-change-nothing" "order-of-combining")
 ("what follows doesn't have the tag of the rule"
  "src/matching" "(%tag-number (rule-tag rule) model finished)" "(%tag-number 0 model finished)"
  "tagged-models-are-all-that-follows")
 ("tags are combined in the other order"
  "src/model" "(%constant first tags) (%constant second tags)" "(%constant second tags) (%constant first tags)"
  "order-of-combining")
 ("the combination of two tags is remembered for the first alone"
  "src/model" "(let ((key (%extend-key first second)) (tags" "(let ((key first) (tags"
  "tagged-models-are-all-that-follows" "order-of-combining")
 ("a tag on a rule that nothing looks at is let through"
  "src/evaluate" "(some (lambda (r) (and (typep r 'rule) (or (rule-tag r) (rule-scope r)))) rules)" "nil"
  "tags-need-both-functions")
 ("MAP-FACTS gives every fact the first tag"
  "src/model" "(%constant (%row-tag row) (%model-tags model))" "(%constant 0 (%model-tags model))"
  "one-fact-with-two-tags" "tagged-models-are-all-that-follows")
 ;; Questions
 ("ANSWERS gives a fact with two tags twice"
  "src/answers" "(setf (gethash key seen) t)" "(setf (gethash key seen) nil)"
  "one-fact-with-two-tags")
 ("ANSWERS gives the last answer first"
  "src/answers" "(nreverse found)" "found"
  "answers-agree-with-the-checker")
 ("a question adds a relation to the model"
  "src/matching" "((not (%search-question search)) (%relation-of atom model))"
  "(t (%relation-of atom model))"
  "answers-agree-with-the-checker" "matches-agree-with-the-checker" "questions-leave-the-model-alone")
 ("a question sees all but the last fact"
  "src/matching" "(%search-end search) (%model-end model)))
  search)" "(%search-end search) (max 0 (1- (%model-end model)))))
  search)"
  "answers-agree-with-the-checker")
 ;; Steps
 ("a counter is never compared with its own limit"
  "src/model" "(when (and limit (> steps limit)) (%limit-exceeded :steps limit steps))" ""
  "limits-of-a-shared-counter")
 ("the limit of a call counts the steps of the calls before it"
  "src/model" "(when (and call-limit (> (- steps start) call-limit))" "(when (and call-limit (> steps call-limit))"
  "limits-of-a-shared-counter")
 ("a call inside another leaves its own limit behind"
  "src/model" "(setf (%counter-call-limit counter) call-limit
                (%counter-call-start counter) call-start" "(setf"
  "calls-inside-calls")
 ("steps that a guard adds don't count"
  "src/model" "(min +many+ (+ (%counter-steps *counter*) count))" "(%counter-steps *counter*)"
  "steps-of-guards" "a-huge-step")
 ("steps that a guard adds pass a limit unseen"
  "src/model" "(when (> (%counter-steps *counter*) (%counter-stop *counter*)) (%check-counter *counter*))" "nil"
  "steps-of-guards" "a-huge-step")
 ;; Strata
 ("a loop through what isn't there is accepted"
  "src/strata" "(absent
                          (error" "((and nil absent)
                          (error"
  "programs-without-strata" "loops-by-name")
 ("a relation needn't be complete before what isn't in it is looked at"
  "src/strata" "(+ other-level (if absent 1 0))" "(+ other-level (if absent 0 0))"
  "models-with-every-element" "what-cannot-be-reached")
 ("what an aggregate looks at needn't be complete"
  "src/strata" "(typep element '(or negation aggregate))" "(typep element 'negation)"
  "programs-without-strata" "models-with-every-element")
 ("a negation inside an aggregate has no atom"
  "src/strata" "(mapcan #'%atoms-in (copy-list (aggregate-body element)))"
  "(%positive-atoms (aggregate-body element))"
  "programs-without-strata")
 ("a component of relations is closed too early"
  "src/strata" "(when way (lower (first (first way)) (gethash key lows)))" "nil"
  "programs-without-strata" "loops-by-name")
 ("an edge back to a relation on the way is overlooked"
  "src/strata" "((gethash next open)
                                     (lower key (gethash next numbers)))" "((gethash next open) nil)"
  "programs-without-strata" "loops-by-name")
 ;; Turns and safety
 ("an element doesn't wait for the variables that it needs"
  "src/rules" "(null (%missing (%needed-variables e given) bound))" "(or t (null given))"
  "unsafe-rules" "models-with-every-element")
 ("a negation needs no values"
  "src/rules" "(%atom-variables (negation-atom element)))" "'())"
  "unsafe-rules")
 ("what is inside an aggregate isn't checked"
  "src/rules" "when (typep element 'aggregate)
                    append" "when (typep element 'null)
                    append"
  "unsafe-rules")
 ("an aggregate doesn't wait for its group"
  "src/rules" "(intersection (%variables-in (aggregate-body element)) given :test #'%same-variable-p)"
  "(progn given '())"
  "unsafe-rules" "models-with-every-element")
 ("aggregates may be nested in a list"
  "src/parse" "(and (consp part) (%aggregate-name-p (first part)))" "(and (null part) (consp part))"
  "malformed-rules")
 ;; Negations, computations and aggregates
 ("a negation goes on where there is a match"
  "src/matching" "(unless (match-in-p (%relation-rows relation)) (funcall next))"
  "(when (match-in-p (%relation-rows relation)) (funcall next))"
  "models-with-every-element" "what-cannot-be-reached")
 ("a negation sees what its rule doesn't trust"
  "src/matching" "thereis (cond ((or (and tagged (not (%visible-p (%row-tag row) search)))"
  "thereis (cond ((or nil"
  "tagged-models-with-every-element" "untrusted-facts-change-nothing-by-their-absence"
  "absence-has-the-tag-of-the-scope")
 ("what follows from what isn't there has no tag for it"
  "src/matching" "(and (%model-visible model) (some #'%looks-at-absence-p (rule-body rule))"
  "(and nil (some #'%looks-at-absence-p (rule-body rule))"
  "untrusted-facts-change-nothing-by-their-absence" "absence-has-the-tag-of-the-scope")
 ("the tag of the scope isn't asked for"
  "src/evaluate" "(%check-argument scope-tag 'function 'scope-tag)" "nil"
  "tags-need-both-functions")
 ("a negation in naive evaluation takes no steps"
  "src/matching" "((or tagged naive)" "(tagged"
  "steps-of-negations")
 ("a computed value replaces the one that its variable has"
  "src/matching" "(let ((bound (%bound-p variable search)) (register"
  "(let ((bound (and nil (%bound-p variable search))) (register"
  "models-with-every-element" "totals-by-group")
 ("a new value in a question goes into the model"
  "src/matching" "(if (%search-question search)
        (or (%find-constant" "(if (and nil (%search-question search))
        (or (%find-constant"
  "questions-with-every-element")
 ("a new value in a question is taken for one of the model"
  "src/matching" "(+ (%search-known search) (%intern-constant object (%search-others search)))"
  "(%intern-constant object (%search-others search))"
  "questions-with-every-element" "questions-about-new-values")
 ("the least is the greatest"
  "src/matching" "(:min (best #'%less-p))" "(:min (best (lambda (a b) (%less-p b a))))"
  "models-with-every-element" "totals-by-group")
 ("equal numbers are as they come"
  "src/matching" "(and (= a b) (< (%rank a) (%rank b)))" "(and nil (< (%rank a) (%rank b)))"
  "numbers-that-are-equal")
 ("there is no result for an empty group"
  "src/matching" "(values (lambda () (setf result 0))
                        (lambda (value) (declare (ignore value)) (incf result))"
  "(values (lambda () (setf result nil))
                        (lambda (value) (declare (ignore value)) (setf result (1+ (or result 0))))"
  "models-with-every-element" "totals-by-group")
 ("a match that several tags make counts for each"
  "src/matching" "(setf seen (and tagged (make-hash-table)))" "(setf seen nil)"
  "aggregates-count-a-match-once" "tagged-models-with-every-element")
 ("a match is the value that is added, so equal ones count once"
  "src/matching" "(let* ((seen nil)" "(let* ((tagged t) (own (if register (vector register) own)) (seen nil)"
  "totals-by-group" "models-with-every-element")
 ("a variable of an aggregate keeps its value outside"
  "src/matching" "(setf (%search-bound search) outer)" "outer"
  "models-with-every-element")
 ("what isn't a number is left out of a sum"
  "src/matching" "(%check-argument value 'number operation)
                          (when" "(unless (numberp value) (setf value 0))
                          (when"
  "what-is-no-number" "models-with-every-element")
 ;; Asking
 ("what a negation looks at isn't found in full"
  "src/ask" "(loop for key being the hash-keys of full append (gethash key table))"
  "(progn full '())"
  "ask-agrees-with-every-element" "ask-agrees-in-chains-of-negations")
 ("what an incomplete relation depends on isn't complete"
  "src/ask" "(mapcar #'%relation-key (%complete-atoms rule lattices))"
  "(mapcar #'%relation-key (rest (%complete-atoms rule lattices)))"
  "ask-agrees-with-every-element" "ask-agrees-in-chains-of-negations")
 ("facts given for a relation with rules are forgotten"
  "src/ask" "(push (make-rule instead (list wanted given)) rules)" "(list wanted instead)"
  "ask-agrees-with-answers" "questions-of-every-shape")
 ("nothing is wanted of what a rule needs"
  "src/ask" "(when wanted (push (make-rule wanted (reverse matched)) rules))" "wanted"
  "ask-agrees-with-answers")
 ("one version stands for every way of asking"
  "src/ask" "(key (cons (%relation-key atom) flags))" "(key (list (%relation-key atom)))"
  "asking-in-several-ways")
 ("an argument counts as known before its atom has matched"
  "src/ask" "(funcall direct atom (%known-flags atom bound lattices))"
  "(funcall direct atom (%known-flags atom (append (%names-in atom) bound) lattices))"
  "ask-agrees-with-answers")
 ("a rule finds what nobody wants"
  "src/ask" "(matched (list wanted)) (rules '())" "(matched '()) (rules '())"
  "ask-looks-at-less")
 ("facts of every relation are kept"
  "src/ask" "(remove-if-not (lambda (atom) (gethash (%relation-key atom) relevant)) facts)"
  "(progn relevant facts)"
  "ask-looks-at-less")
 ("the facts of the program itself are left out"
  "src/ask" "unless (rule-body rule) collect (rule-head rule)" "unless t collect (rule-head rule)"
  "questions-of-every-shape")
 ("tags are ignored by ASK"
  "src/ask" "(%check-argument (rule-tag fact) 'null 'tag)" ""
  "what-ask-refuses")
 ("the question after the evaluation has a counter of its own"
  "src/ask" "(%answers atom model nil counter)" "(%answers atom model nil (%make-counter 1000000))"
  "limits-of-ask")
 ;; Explaining
 ("a fact is explained by facts found after it"
  "src/explain" "(setf row new-row (%search-end search) (%row-place row))"
  "(setf row new-row (%search-end search) (%model-end model))"
  "every-fact-has-a-proof")
 ("a proof ignores the tag of what follows"
  "src/explain" "(= (%row-tag row) (%combined-tag tag scope-tag search))"
  "(integerp (%combined-tag tag scope-tag search))"
  "the-first-of-several-facts")
 ("a premise is looked up without its tag"
  "src/explain" "(if (plusp (length tags)) (svref tags i) 0)" "(progn i tags 0)"
  "every-tagged-fact-has-a-proof")
 ("the head of a rule needn't agree with the fact"
  "src/explain" "always (or (not compare) (= number (svref registers register)))"
  "always (or t compare)"
  "every-fact-has-a-proof")
 ("a fact given is explained by a rule"
  "src/explain" "(if (%given-p (%row-place row) model)" "(if (< (%row-place row) 0)"
  "every-fact-has-a-proof")
 ("a fact that its asker doesn't trust is explained"
  "src/explain" "(or (not (%model-visible model)) (%visible-p tag search))" "t"
  "every-tagged-fact-has-a-proof")
 ("the last of several facts is explained"
  "src/explain" "(< (%row-place row) (%row-place first))" "(> (%row-place row) (%row-place first))"
  "the-first-of-several-facts")
 ("a proof is made anew for each use"
  "src/explain" "(loop for row in rows collect (gethash (%row-place row) proofs))"
  "(loop for row in rows collect (let ((p (gethash (%row-place row) proofs)))
                                                             (make-instance 'proof :fact (proof-fact p) :tag (proof-tag p) :rule (proof-rule p)
                                                                                   :bindings (proof-bindings p) :premises (proof-premises p))))"
  "explaining-changes-nothing")
 ("a combination of tags that isn't known goes into the finished model"
  "src/model" "(finished -1)" "((and finished nil) -1)"
  "explaining-changes-no-tags")
 ;; Updates
 ("what rested on a fact that went stays"
  "src/update" "(%later-rules by-others beside :every t)" "'()"
  "updates-agree-with-evaluation")
 ("what still follows from others isn't found again"
  "src/update" "else if gone" "else if (and nil gone)"
  "updates-agree-with-evaluation" "updates-by-hand")
 ("what a rule gave that looks at what isn't there stays"
  "src/update" "(when (%whole-p rule changed lattices) (push (with-body (rule-body rule)) all))" ""
  "updates-with-every-element" "updates-in-chains-of-negations")
 ("a rule that looks at what isn't there isn't tried everywhere"
  "src/update" "if (%whole-p rule changed lattices) collect" "if (and nil (%whole-p rule changed lattices)) collect"
  "updates-with-every-element" "updates-in-chains-of-negations")
 ("a relation that depends on a changed one isn't taken to change"
  "src/update" "(when (= before (hash-table-count changed)) (return changed))"
  "(when (<= 0 before) (return changed))"
  "updates-with-every-element" "updates-in-chains-of-negations")
 ("a fact that is given and goes as something that follows is lost"
  "src/update" "(and gone (not stays) (gethash" "(and gone (gethash"
  "updates-agree-with-evaluation" "updates-with-every-element")
 ("a fact of the program can be removed"
  "src/update" "(%places-of (append (others add) (others own)) model)" "(%places-of (others add) model)"
  "updates-by-hand")
 ("a fact that is added isn't known to be given"
  "src/update" "(when row (setf (gethash (%row-place row) given) t))" "row"
  "updates-by-hand" "facts-of-updated-models-have-proofs")
 ("an update changes the constants of the old model"
  "src/update" ":constants (%copy-constants (%model-constants model))" ":constants (%model-constants model)"
  "an-update-leaves-the-old-model-alone")
 ("an update makes indexes in the old model"
  "src/update" "(%relation-for-reading relation)" "relation"
  "an-update-leaves-the-old-model-alone")
 ("the facts looked for again have their old tag looked at"
  "src/matching" "(and (%model-visible (%search-model search)) (not (eq range :elsewhere)))"
  "(and (%model-visible (%search-model search)) t)"
  "found-again-though-its-rule-does-not-see-it" "updates-with-tags")
 ("the facts looked for again are cut off by their place"
  "src/matching" "(:elsewhere most-positive-fixnum)" "(:elsewhere (%search-end search))"
  "updates-agree-with-evaluation")
 ("an update forgets the rounds of its first part"
  "src/update" ":rounds (model-rounds beside)" ":rounds 0"
  "what-update-refuses")
 ;; Lattices
 ("the last value counts, not the join"
  "src/model" "(funcall (the function (lattice-join (%relation-lattice relation)))
                                      (%constant (svref old (+ +first-argument+ last)) constants)
                                      (%constant value constants))"
  "(%constant value constants)"
  "models-with-lattices" "shortest-ways")
 ("a value that was replaced is still seen"
  "src/matching" "(and lattice (%replaced-p row)))
" "(and lattice nil))
"
  "models-with-lattices")
 ("a negation sees values that were replaced"
  "src/matching" "(if (and row (not (%replaced-p row)))" "(if row"
  "models-with-lattices")
 ("a replaced value counts as a fact"
  "src/model" "(incf (%model-replaced model)))
          (setf (gethash key" ")
          (setf (gethash key"
  "models-with-lattices" "sizes-with-lattices")
 ("a value that isn't final is used as an argument"
  "src/lattice" "(zerop (%count-uses variable head-atoms))" "(or t (zerop (%count-uses variable head-atoms)))"
  "values-that-must-be-final")
 ("a value that isn't final is compared with a constant"
  "src/lattice" "(every (lambda (atom) (typep (%value-argument atom) 'logic-variable)) atoms)" "t"
  "values-that-must-be-final")
 ("a value that isn't final is compared with another"
  "src/lattice" "(= 1 (+ (%count-uses" "(<= 1 (+ (%count-uses"
  "values-that-must-be-final")
 ("a value that isn't final is looked for among what isn't there"
  "src/lattice" "(negation (plusp (%count-uses variable (list (negation-atom e)))))" "(negation nil)"
  "values-that-must-be-final")
 ("a value that isn't final is counted"
  "src/lattice" "(aggregate (member variable" "(null (member variable"
  "values-that-must-be-final")
 ("what is computed from a value that isn't final counts as final"
  "src/lattice" "(unless more (return growing))" "(when (listp more) (return growing))"
  "values-that-must-be-final")
 ("a lattice whose values may rise for ever needs no limit"
  "src/evaluate" "(unless (lattice-finite-height-p lattice)" "(unless (or t (lattice-finite-height-p lattice))"
  "values-that-rise-for-ever")
 ("a lattice is taken where there are tags"
  "src/evaluate" "(%check-argument lattices 'null 'lattices)" "lattices"
  "lattices-without-tags")
 ("two lattices for one relation are taken"
  "src/lattice" "(when other (%check-argument" "(when (and nil other) (%check-argument"
  "lattices-of-programs")
 ("the version of a relation made for a question has no lattice"
  "src/ask" "when item collect (list (car names) arity (third item))"
  "when (and nil item) collect (list (car names) arity (third item))"
  "questions-with-lattices")
 ("a value known in a question is taken for final"
  "src/ask" "(not (eql i value))" "(or t (eql i value))"
  "questions-with-lattices")
 ("a proof looks only at values that are final"
  "src/explain" "(null (intersection complete (%positive-atoms (rule-body rule))))" "(and nil complete)"
  "proofs-with-lattices")
 ("a proof takes a value for that of one rule"
  "src/explain" "(if (or (null origin) (eql (cdr origin) (svref row last)))" "(if (or t (null origin))"
  "proofs-with-lattices" "a-value-joined-in-steps")
 ("an update keeps the values of a relation that changes"
  "src/update" "(if (%relation-lattice relation)
                     (gethash (list name arity) changed)"
  "(if (%relation-lattice relation)
                     (and nil (gethash (list name arity) changed))"
  "updates-with-lattices")
 ("an update forgets what a relation with a lattice was given"
  "src/update" "(push atom (%model-joined new))" "atom"
  "updates-with-lattices")
 ("an update forgets where a value came from"
  "src/update" "(when (%relation-lattice relation) (%copy-origin row relation copy copies))" ""
  "proofs-of-values-after-an-update")
 ("a lattice whose join may be a set is taken"
  "src/lattices" "(unless (typep structure 'hyperlattices:lattice)" "(unless structure"
  "lattices-from-hyperlattices")
 ;; Found by a review of the whole
 ("a value that is asked for counts as one that a rule has found"
  "src/rules" "unless (typep atom '%wanted)" "unless (null atom)"
  "asked-values-run-no-tests-early" "functions-are-called-for-what-rules-find")
 ("a value of the fact to be explained counts as one that a rule has found"
  "src/matching" "(%turns body (mapcar #'make-logic-variable outside))"
  "(progn outside (%turns body (mapcar #'make-logic-variable (%search-bound search))))"
  "asked-values-run-no-tests-early" "functions-are-called-for-what-rules-find")
 ("floats are added as they come"
  "src/matching" "(incf real (rational (realpart value)))" "(incf real (realpart value))"
  "sums-of-floats-change-nothing" "sums-in-any-order")
 ("a sum has the type of the first float"
  "src/matching" "(or (null widest) (> (float-digits part) (float-digits widest)))" "(null widest)"
  "sums-in-any-order")
 ("the clock isn't looked at for facts that nobody sees"
  "src/model" "(zerop (mod (incf (%counter-passed counter)) +steps-between-clocks+))" "(null counter)"
  "facts-that-nobody-sees-take-time")
 ("steps can be added until they are more than a counter holds"
  "src/model" "(min +many+ (+" "(min +never+ (+"
  "huge-steps-without-a-limit")
 ("a model gives out its own strings"
  "src/answers" "collect (%own-copy (%value place search))" "collect (%value place search)"
  "strings-given-out-are-copies")
 ("MAP-FACTS gives out the strings of the model"
  "src/model" "collect (%own-copy (%constant (svref row i) (%model-constants model)))"
  "collect (%constant (svref row i) (%model-constants model))"
  "strings-given-out-are-copies")
 ("an update replaces an atom object in every place at once"
  "src/update" "(append before (list (funcall going element)) after)"
  "(substitute (funcall going element) element (rule-body rule) :test #'eq)"
  "one-atom-in-two-places")
 ("the calls of a test aren't counted"
  "src/parse" "(> (incf (first calls)) +most-calls+)" "(> (first calls) +most-calls+)"
  "a-test-with-too-many-calls")
 ("a variable as an object is a constant in a test"
  "src/parse" "((or (typep form 'logic-variable) (%variable-symbol-p form))" "((%variable-symbol-p form)"
  "variables-as-objects-in-tests")
 ("a comma hides a variable from the macro"
  "src/cl-datalog" "#+sbcl ((sb-int:comma-p form) (walk (sb-int:comma-expr form)))" ""
  "variables-behind-a-comma"))
