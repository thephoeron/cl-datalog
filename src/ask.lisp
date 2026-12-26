;;;; src/ask.lisp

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

(defun %search-model-for (function terms body model scope counter)
  "Call FUNCTION, for each match of BODY in the finished MODEL, on a vector of numbers and on
another of the places in it that TERMS, a list of variables and constants, have. What BODY
trusts is SCOPE, and COUNTER counts the steps."
  (let* ((search (%make-search model counter scope :question t))
         (makers (%compile-body body search))
         (places (map 'simple-vector (lambda (term) (%argument-register term search)) terms))
         (registers (%finish-registers search)))
    (setf (%search-end search) (model-size model))
    (funcall (the function (%chain makers (lambda () (funcall function registers places)))))
    nil))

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
                                collect (%parse-element element operators))))
         (constants (%model-constants model)))
    (%call-counting
     counter max-steps max-seconds
     (lambda (counter)
       (%search-model-for (lambda (registers places)
                            (declare (type simple-vector registers places))
                            (apply function (loop for place across places
                                                  collect (%constant (svref registers place)
                                                                     constants))))
                          variables (rule-body rule) model scope counter)))))

(defun answers (model pattern &key scope counter (max-steps 100000000) max-seconds)
  "The facts of MODEL that match PATTERN, an atom, as a list of lists of their arguments, each
once, in the order in which they were found. PATTERN is an object or a list of a relation, and
of constants and variables. The other arguments are as for MAP-MATCHES."
  (%check-argument model 'model 'model)
  (let ((atom (%parse-atom pattern)) (found '()) (seen (make-hash-table))
        (constants (%model-constants model)))
    (%call-counting
     counter max-steps max-seconds
     (lambda (counter)
       (%search-model-for (lambda (registers places)
                            (declare (type simple-vector registers places))
                            (let ((key (%key-of-registers registers places)))
                              (unless (gethash key seen)
                                (setf (gethash key seen) t)
                                (push (loop for place across places
                                            collect (%constant (svref registers place) constants))
                                      found))))
                          (atom-arguments atom) (list atom) model scope counter)))
    (nreverse found)))
