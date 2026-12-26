;;;; src/parse.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Rules from lists. A list may come from a stranger, so nothing in it is called or
;;;; evaluated but the operators that the caller allows.

(in-package #:cl-datalog)

(defconstant +deepest-test+ 100
  "How deep the calls in a test that PARSE-RULE reads may be nested.")

(defun %malformed (form control &rest arguments)
  "Signal that FORM is no rule, or no part of one."
  (error 'malformed-rule :form form :reason (apply #'format nil control arguments)))

(defun %variable-symbol-p (object)
  "True if OBJECT is a symbol whose name starts with a question mark, and isn't a keyword."
  (and (symbolp object) (not (keywordp object))
       (plusp (length (symbol-name object)))
       (char= #\? (char (symbol-name object) 0))))

(defun %parse-variable (symbol form)
  "The variable that SYMBOL, in FORM, names."
  (if (= 1 (length (symbol-name symbol)))
      (%malformed form "a variable needs a name after the question mark")
      (make-logic-variable symbol)))

(defun %parse-atom (form)
  "The atom that FORM, a list of a relation and its arguments, stands for."
  (cond ((typep form 'datalog-atom) form)
        ((not (and (consp form) (%proper-list-p form)))
         (%malformed form "an atom is a list of a relation and its arguments"))
        ((or (not (typep (first form) '%name)) (keywordp (first form)) (eq (first form) 'not)
             (%variable-symbol-p (first form)))
         (%malformed form "~A can't name a relation" (%briefly (first form))))
        (t (make-atom (first form)
                      (loop for argument in (rest form)
                            collect (cond ((%variable-symbol-p argument)
                                           (%parse-variable argument form))
                                          ((consp argument)
                                           (%malformed form "~A is a list, and an argument is a ~
                                                             constant or a variable"
                                                       (%briefly argument)))
                                          (t argument)))))))

;;; Tests, with the operators that the caller allows

(defun %find-operator (name operators form)
  "The function that NAME stands for in OPERATORS, an alist."
  (or (cdr (assoc name operators :test #'equal))
      (%malformed form "~A is not among the operators allowed" (%briefly name))))

(defun %parse-test (form operators whole depth)
  "Two values: a function that takes the values of the variables as an alist and gives the
value of FORM, and the variables in FORM."
  (cond ((> depth +deepest-test+)
         (%malformed whole "its calls are nested more than ~D deep" +deepest-test+))
        ((%variable-symbol-p form)
         (let ((variable (%parse-variable form whole)))
           (values (lambda (values) (cdr (assoc form values))) (list variable))))
        ((atom form) (values (constantly form) '()))
        ((not (%proper-list-p form)) (%malformed whole "a call is a proper list"))
        (t (let ((operator (%find-operator (first form) operators whole))
                 (arguments '()) (variables '()))
             (dolist (argument (rest form))
               (multiple-value-bind (function used)
                   (%parse-test argument operators whole (1+ depth))
                 (push function arguments)
                 (setf variables (union variables used :test #'%same-variable-p))))
             (setf arguments (nreverse arguments))
             (values (lambda (values)
                       (apply operator (loop for a in arguments collect (funcall a values))))
                     variables)))))

(defun %parse-guard (form operators)
  "The guard that FORM, a list (:when TEST), stands for."
  (unless (= 2 (length form)) (%malformed form "~S takes one test" :when))
  (multiple-value-bind (function variables) (%parse-test (second form) operators form 1)
    (let ((names (mapcar #'logic-variable-name variables)))
      (make-guard (lambda (&rest values) (funcall function (pairlis names values)))
                  variables :description (second form)))))

;;; Bodies and rules

(defun %parse-element (form operators)
  "The part of a body that FORM stands for. An object that is one already stays as it is."
  (cond ((typep form '(or datalog-atom guard)) form)
        ((not (and (consp form) (%proper-list-p form)))
         (%malformed form "a part of a body is a list"))
        ((eq (first form) :when) (%parse-guard form operators))
        ((keywordp (first form)) (%malformed form "~S means nothing in a body" (first form)))
        (t (%parse-atom form))))

(defun %check-operators (operators)
  "Signal an ARGUMENT-ERROR unless OPERATORS is an alist from names to functions."
  (dolist (operator (%check-list operators 'operators))
    (%check-argument operator '(cons %name function) 'operators)))

(defun parse-rule (form &key operators tag scope)
  "The rule that the list FORM stands for: (:- HEAD ELEMENT...), or HEAD alone for a fact. A
symbol whose name starts with ? is a variable. A part of the body is an atom, or (:when TEST),
where TEST is a constant, a variable, or a list of an operator and tests. OPERATORS is an
alist from the names of the operators allowed, strings or symbols, to their functions; with
none, no test is allowed. TAG and SCOPE are as for MAKE-RULE. MALFORMED-RULE is signaled for
anything else."
  (%check-operators operators)
  (cond ((not (and (consp form) (%proper-list-p form)))
         (%malformed form "a rule is a list"))
        ((not (eq (first form) :-)) (make-rule (%parse-atom form) '() :tag tag :scope scope))
        ((null (rest form)) (%malformed form "a rule needs a head"))
        (t (make-rule (%parse-atom (second form))
                      (loop for element in (cddr form)
                            collect (%parse-element element operators))
                      :tag tag :scope scope))))
