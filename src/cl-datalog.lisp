;;;; src/cl-datalog.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; The language itself: rules written in a Lisp file, checked when it is compiled.

(in-package #:cl-datalog)

(defun %variables-of-test (form)
  "The symbols in FORM, a Lisp expression, that name variables of a rule, each once, in
order. What is quoted doesn't count."
  (let ((found '()))
    (labels ((walk (form)
               (cond ((%variable-symbol-p form) (pushnew form found))
                     ((and (consp form) (not (eq (first form) 'quote)))
                      (loop while (consp form) do (walk (pop form)))
                      (walk form)))))
      (walk form))
    (nreverse found)))

(defun %check-element (form)
  "The part of a body that FORM stands for, for the checks at compile time. Its test is
never called."
  (if (and (consp form) (eq (first form) :when))
      (if (and (%proper-list-p form) (= 2 (length form)))
          (make-guard (constantly nil)
                      (loop for symbol in (%variables-of-test (second form))
                            collect (%parse-variable symbol form))
                      :description (second form))
          (%malformed form "~S takes one test" :when))
      (%parse-element form '())))

(defun %check-rule (form)
  "The rule that FORM stands for, for the checks at compile time."
  (if (and (%proper-list-p form) (eq (first form) :-) (rest form))
      (make-rule (%parse-atom (second form)) (mapcar #'%check-element (cddr form)))
      (parse-rule form)))

(defgeneric %expansion (object)
  (:documentation "A form that makes OBJECT, a part of a rule, when it is evaluated.")
  (:method ((object t)) `(quote ,object))
  (:method ((object logic-variable)) `(make-logic-variable ',(logic-variable-name object)))
  (:method ((object datalog-atom))
    `(make-atom ',(atom-relation object) (list ,@(mapcar #'%expansion (atom-arguments object)))))
  (:method ((object guard))
    (let ((form (guard-description object)))
      `(make-guard (lambda ,(mapcar #'logic-variable-name (guard-variables object)) ,form)
                   (list ,@(mapcar #'%expansion (guard-variables object)))
                   :description ',form)))
  (:method ((object rule))
    `(make-rule ,(%expansion (rule-head object)) (list ,@(mapcar #'%expansion (rule-body object))))))

(defmacro program (&body rules)
  "The PROGRAM of RULES. A rule is (:- HEAD ELEMENT...), and any other list is a fact. A
symbol whose name starts with ? is a variable, and any other argument is a constant, which is
not evaluated. A part of a body is an atom, or (:when FORM), where FORM is a Lisp expression
over the variables. The rules are checked when the macro is expanded."
  (let ((checked (mapcar #'%check-rule rules)))
    (make-program checked)
    `(make-program (list ,@(mapcar #'%expansion checked)))))
