;;;; src/answers.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Asking a finished model. Nothing here changes it.

(in-package #:cl-datalog)

(defun %variable-object (variable)
  "VARIABLE as a LOGIC-VARIABLE. It may be one, or a symbol like ?x."
  (cond ((typep variable 'logic-variable) variable)
        ((%variable-symbol-p variable) (%parse-variable variable variable))
        (t (error 'argument-error :datum variable :expected-type 'logic-variable
                                  :argument 'variables))))

(defun %map-body (function terms body model scope counter)
  "Call FUNCTION, for each match of BODY in the finished MODEL, on what is searched and on a list
of the registers in it that TERMS, a list of variables and constants, have. What BODY trusts
is SCOPE, and COUNTER counts the steps."
  (declare (type function function))
  (let* ((search (%start-question (%make-search model counter scope :question t)))
         (makers (%compile-body body search))
         (places (loop for term in terms collect (%argument-register term search))))
    (%finish-registers search)
    (funcall (the function (%chain makers (lambda () (funcall function search places)))))
    nil))

(defun %values-at (places search)
  "A list of the constants whose numbers are in the registers PLACES of SEARCH. A string or a
vector of bytes is a copy, so that the caller can't change the model."
  (loop for place in places collect (%own-copy (%value place search))))

(defun map-matches (function variables body model
                    &key scope operators counter (max-steps 100000000) max-seconds)
  "Call FUNCTION on the values of VARIABLES, a list of variables in BODY, for each match of BODY
in MODEL. BODY is a list of atoms and tests, each an object or a list like those of a rule,
where a test calls OPERATORS alone, as for PARSE-RULE. To stop early, leave with a non-local
exit, such as RETURN-FROM. If MODEL has tags, BODY sees the facts that a rule with SCOPE would
see. COUNTER, MAX-STEPS and MAX-SECONDS are as for EVALUATE. Return NIL."
  (%check-argument function 'function 'function)
  (%check-argument model 'model 'model)
  (%check-operators operators)
  (let* ((variables (mapcar #'%variable-object (%check-list variables 'variables)))
         ;; A rule, so that the same checks are made.
         (rule (make-rule (make-atom 'match variables)
                          (loop for element in (%check-list body 'body)
                                collect (%parse-element element (%expressions operators))))))
    (%call-counting
     counter max-steps max-seconds
     (lambda (counter)
       (%map-body (lambda (search places) (apply function (%values-at places search)))
                  variables (rule-body rule) model scope counter)))))

(defun %answers (atom model scope counter)
  "The facts of MODEL that match ATOM, as for ANSWERS. COUNTER counts the steps."
  (let ((found '()) (seen (make-hash-table)))
    (%map-body (lambda (search places)
                 (let ((key (%key-of-registers (%search-registers search)
                                               (coerce places 'simple-vector))))
                   (unless (gethash key seen)
                     (setf (gethash key seen) t)
                     (push (%values-at places search) found))))
               (atom-arguments atom) (list atom) model scope counter)
    (nreverse found)))

(defun answers (model pattern &key scope counter (max-steps 100000000) max-seconds)
  "The facts of MODEL that match PATTERN, an atom, as a list of lists of their arguments, each
once, in the order in which they were found. PATTERN is an object or a list of a relation, and
of constants and variables. The other arguments are as for MAP-MATCHES."
  (%check-argument model 'model 'model)
  (let ((atom (%parse-atom pattern)))
    (%call-counting counter max-steps max-seconds
                    (lambda (counter) (%answers atom model scope counter)))))
