;;;; src/parse.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Rules from lists. A list may come from a stranger, so nothing in it is called or
;;;; evaluated but the operators that the caller allows.

(in-package #:cl-datalog)

(defconstant +deepest-test+ 100
  "How deep the calls in a test that PARSE-RULE reads may be nested.")

(defconstant +most-calls+ 10000
  "How many calls a test that PARSE-RULE reads may have.")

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
  (cond ((typep symbol 'logic-variable) symbol)
        ((not (%variable-symbol-p symbol))
         (%malformed form "~A stands where a variable should" (%briefly symbol)))
        ((= 1 (length (symbol-name symbol)))
         (%malformed form "a variable needs a name after the question mark"))
        (t (make-logic-variable symbol))))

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

;;; Expressions, with the operators that the caller allows

(defun %find-operator (name operators form)
  "The function that NAME stands for in OPERATORS, an alist."
  (or (cdr (assoc name operators :test #'equal))
      (%malformed form "~A is not among the operators allowed" (%briefly name))))

(defun %parse-call (form operators whole depth calls)
  "Two values: a function that takes the values of the variables as an alist and gives the
value of FORM, and the variables in FORM. CALLS is a list of the number of calls so far."
  (cond ((> depth +deepest-test+)
         (%malformed whole "its calls are nested more than ~D deep" +deepest-test+))
        ((or (typep form 'logic-variable) (%variable-symbol-p form))
         (let* ((variable (%parse-variable form whole)) (name (logic-variable-name variable)))
           (values (lambda (values) (cdr (assoc name values :test #'equal))) (list variable))))
        ((atom form) (values (constantly form) '()))
        ((not (%proper-list-p form)) (%malformed whole "a call is a proper list"))
        ;; A list whose parts are shared can be much larger to walk through than to keep.
        ((> (incf (first calls)) +most-calls+)
         (%malformed whole "it has more than ~D calls" +most-calls+))
        ((>= (length form) call-arguments-limit)
         (%malformed whole "a call has too many arguments"))
        (t (let ((operator (%find-operator (first form) operators whole))
                 (arguments '()) (variables '()))
             (dolist (argument (rest form))
               (multiple-value-bind (function used)
                   (%parse-call argument operators whole (1+ depth) calls)
                 (push function arguments)
                 (setf variables (union variables used :test #'%same-variable-p))))
             (setf arguments (nreverse arguments))
             (values (lambda (values)
                       (apply operator (loop for a in arguments collect (funcall a values))))
                     variables)))))

(defun %expressions (operators)
  "A function that parses an expression in a form: it gives a function of the values of the
variables of the expression, in order, and a list of those variables."
  (lambda (expression form)
    (multiple-value-bind (function variables) (%parse-call expression operators form 1 (list 0))
      (let ((names (mapcar #'logic-variable-name variables)))
        (values (lambda (&rest values) (funcall function (pairlis names values)))
                variables)))))

;;; Bodies and rules. EXPRESSIONS is a function like those that %EXPRESSIONS makes.

(defun %aggregate-name-p (object)
  "True if OBJECT is the name of an operation of aggregates."
  (member object '(:count :sum :min :max)))

(defun %parse-aggregate (form expressions)
  "The aggregate that FORM, a list of an operation, a variable, a term unless it is :COUNT, and
the parts of a body, stands for."
  (let ((parts (if (eq (first form) :count) 2 3)))
    (unless (> (length form) parts)
      (%malformed form "~S takes ~:[a variable, another~;a variable~] and what must match"
                  (first form) (= parts 2)))
    (make-aggregate (first form)
                    (%parse-variable (second form) form)
                    (and (= parts 3) (%parse-variable (third form) form))
                    (loop for part in (nthcdr parts form)
                          ;; Looked at before it is parsed, so that a stranger's list can't
                          ;; nest them until the stack is full.
                          when (or (typep part 'aggregate)
                                   (and (consp part) (%aggregate-name-p (first part))))
                            do (%malformed form "an aggregate can't hold another")
                          collect (%parse-element part expressions)))))

(defun %parse-lattice (form)
  "Two values: the relation with a lattice that FORM, (:lattice (RELATION ARGUMENT...) EXPRESSION),
speaks of, as a list of a name and a number of arguments, and EXPRESSION."
  (unless (and (%proper-list-p form) (= 3 (length form)))
    (%malformed form "~S takes a relation with its arguments and an expression" (first form)))
  (let ((atom (%parse-atom (second form))))
    (unless (atom-arguments atom) (%malformed form "a relation with a lattice needs an argument"))
    (values (%relation-key atom) (third form))))

(defun %parse-element (form expressions)
  "The part of a body that FORM stands for. An object that is one already stays as it is."
  (flet ((check-length (length parts)
           (unless (= length (length form)) (%malformed form "~S takes ~A" (first form) parts))))
    (cond ((typep form '%element) form)
          ((not (and (consp form) (%proper-list-p form)))
           (%malformed form "a part of a body is a list"))
          ((%aggregate-name-p (first form)) (%parse-aggregate form expressions))
          (t (case (first form)
               (:when
                (check-length 2 "one test")
                (multiple-value-bind (function variables) (funcall expressions (second form) form)
                  (make-guard function variables :description (second form))))
               (:let
                (check-length 3 "a variable and an expression")
                (multiple-value-bind (function variables) (funcall expressions (third form) form)
                  (make-computation (%parse-variable (second form) form) function variables
                                    :description (third form))))
               (not
                (check-length 2 "one atom")
                (make-negation (%parse-atom (second form))))
               (t (if (keywordp (first form))
                      (%malformed form "~S means nothing in a body" (first form))
                      (%parse-atom form))))))))

(defun %parse-rule (form expressions tag scope)
  "The rule that FORM stands for."
  (cond ((not (and (consp form) (%proper-list-p form)))
         (%malformed form "a rule is a list"))
        ((not (eq (first form) :-)) (make-rule (%parse-atom form) '() :tag tag :scope scope))
        ((null (rest form)) (%malformed form "a rule needs a head"))
        (t (make-rule (%parse-atom (second form))
                      (loop for element in (cddr form)
                            collect (%parse-element element expressions))
                      :tag tag :scope scope))))

(defun %check-operators (operators)
  "Signal an ARGUMENT-ERROR unless OPERATORS is an alist from names to functions."
  (dolist (operator (%check-list operators 'operators))
    (%check-argument operator '(cons %name function) 'operators)))

(defun parse-rule (form &key operators tag scope)
  "The rule that the list FORM stands for: (:- HEAD ELEMENT...), or HEAD alone for a fact. A
symbol whose name starts with ? is a variable. A part of the body is an atom, (not ATOM),
(:when TEST), (:let VARIABLE TEST), or an aggregate: (:count VARIABLE ELEMENT...), or :sum,
:min or :max with a second variable, (:sum VARIABLE VARIABLE ELEMENT...). A TEST is a constant,
a variable, or a list of an operator and tests. OPERATORS is an alist from the names of the
operators allowed, strings or symbols, to their functions; with none, no call is allowed.
TAG and SCOPE are as for MAKE-RULE. MALFORMED-RULE is signaled for anything else."
  (%check-operators operators)
  (%parse-rule form (%expressions operators) tag scope))
