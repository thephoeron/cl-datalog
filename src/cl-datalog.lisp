;;;; src/cl-datalog.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; The language itself: rules written in a Lisp file, checked when it is compiled.

(in-package #:cl-datalog)

(defun %variables-of-lisp (form)
  "The symbols in FORM, a Lisp expression, that name variables of a rule, each once, in
order. What is quoted doesn't count."
  (let ((found '()))
    (labels ((walk (form)
               (cond ((%variable-symbol-p form) (pushnew form found))
                     ;; SBCL reads a comma as an object, and nothing portable looks inside.
                     #+sbcl ((sb-int:comma-p form) (walk (sb-int:comma-expr form)))
                     ((and (consp form) (not (eq (first form) 'quote)))
                      (loop while (consp form) do (walk (pop form)))
                      (walk form)))))
      (walk form))
    (nreverse found)))

(defun %lisp-expression (expression form)
  "What stands for EXPRESSION, any Lisp form in FORM, for the checks at compile time: a function
that is never called, and the variables."
  (values (constantly nil)
          (loop for symbol in (%variables-of-lisp expression)
                collect (%parse-variable symbol form))))

(defgeneric %expansion (object)
  (:documentation "A form that makes OBJECT, a part of a rule, when it is evaluated.")
  (:method ((object t)) `(quote ,object))
  (:method ((object logic-variable)) `(make-logic-variable ',(logic-variable-name object)))
  (:method ((object datalog-atom))
    `(make-atom ',(atom-relation object) ,(%list-expansion (atom-arguments object))))
  (:method ((object guard))
    `(make-guard ,@(%function-expansion (guard-variables object) (guard-description object))))
  (:method ((object negation)) `(make-negation ,(%expansion (negation-atom object))))
  (:method ((object computation))
    `(make-computation ,(%expansion (computation-variable object))
                       ,@(%function-expansion (computation-variables object)
                                              (computation-description object))))
  (:method ((object aggregate))
    `(make-aggregate ,(aggregate-operation object) ,(%expansion (aggregate-variable object))
                     ,(and (aggregate-term object) (%expansion (aggregate-term object)))
                     ,(%list-expansion (aggregate-body object))))
  (:method ((object rule))
    `(make-rule ,(%expansion (rule-head object)) ,(%list-expansion (rule-body object)))))

(defun %list-expansion (objects)
  "A form that makes a list of OBJECTS."
  `(list ,@(mapcar #'%expansion objects)))

(defun %function-expansion (variables form)
  "The arguments that give a constructor the function of VARIABLES that FORM, a Lisp expression,
is the body of."
  `((lambda ,(mapcar #'logic-variable-name variables) ,form)
    ,(%list-expansion variables)
    :description ',form))

(defun %lattice-form-p (form)
  "True if FORM, a part of a program, says that a relation has a lattice."
  (and (consp form) (eq (first form) :lattice)))

(defmacro program (&body rules)
  "The PROGRAM of RULES. A rule is (:- HEAD ELEMENT...), and any other list is a fact. A
symbol whose name starts with ? is a variable, and any other argument is a constant, which is
not evaluated. A part of a body is an atom, (not ATOM), (:when FORM), (:let VARIABLE FORM), or
an aggregate, as for PARSE-RULE, where FORM is any Lisp expression over the variables. The
rules are checked when the macro is expanded. Among the rules, (:lattice (RELATION VARIABLE...)
FORM) says that RELATION has one value, its last argument, for each key, the others, and FORM
gives the LATTICE that joins two values."
  (let ((checked (loop for rule in (remove-if #'%lattice-form-p rules)
                       collect (%parse-rule rule #'%lisp-expression nil nil)))
        (lattices (loop for form in (remove-if-not #'%lattice-form-p rules)
                        collect (multiple-value-list (%parse-lattice form)))))
    ;; Which lattice it is makes no difference to the checks.
    (make-program checked :lattices (loop with any = (make-lattice #'max)
                                          for (key) in lattices collect (append key (list any))))
    `(make-program ,(%list-expansion checked)
                   :lattices (list ,@(loop for ((relation arity) form) in lattices
                                           collect `(list ',relation ,arity ,form))))))
