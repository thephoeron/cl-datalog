;;;; src/rules.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Rules and programs as objects. Nothing here interns, reads, evaluates or compiles what
;;;; it is given.

(in-package #:cl-datalog)

(deftype %name ()
  "What a relation or a variable may be named by."
  '(and (or string symbol) (not null)))

(defun %check-name (name argument)
  "NAME, copied if it is a string, or an ARGUMENT-ERROR."
  (%own-copy (%check-argument name '%name argument)))

(defun %proper-list-p (object)
  "True if OBJECT is a list that ends, and ends in NIL."
  (loop with slow = object
        for fast = object then (cddr fast)
        do (cond ((null fast) (return t))
                 ((atom fast) (return nil))
                 ((null (cdr fast)) (return t))
                 ((atom (cdr fast)) (return nil)))
           (setf slow (cdr slow))
           (when (eq slow (cddr fast)) (return (null slow)))))

(defun %check-list (list argument)
  "A copy of LIST, or an ARGUMENT-ERROR if it isn't a proper list."
  (if (%proper-list-p list)
      (copy-list list)
      (error 'argument-error :datum list :expected-type 'list :argument argument)))

;;; Classes

(defclass logic-variable ()
  ((name :initarg :name :reader logic-variable-name
         :documentation "A string or a symbol. Variables of one rule with EQUAL names are the
same variable."))
  (:documentation "A variable of a rule."))

(defclass datalog-atom ()
  ((relation :initarg :relation :reader atom-relation
             :documentation "The name of the relation, a string or a symbol.")
   (arguments :initarg :arguments :reader atom-arguments
              :documentation "A list of constants and LOGIC-VARIABLEs."))
  (:documentation "A relation applied to arguments, as in (parent ?x \"Ben\")."))

(defclass guard ()
  ((function :initarg :function :reader guard-function
             :documentation "A function of the values of the variables, in order.")
   (variables :initarg :variables :reader guard-variables
              :documentation "A list of LOGIC-VARIABLEs.")
   (description :initarg :description :reader guard-description
                :documentation "Whatever the caller wants to know the guard by."))
  (:documentation "A test in the body of a rule: a Lisp function that must return true."))

(defclass rule ()
  ((head :initarg :head :reader rule-head
         :documentation "The DATALOG-ATOM that follows.")
   (body :initarg :body :reader rule-body
         :documentation "A list of what it follows from, in the order written.")
   (tag :initarg :tag :reader rule-tag
        :documentation "Where the rule comes from: any constant, or NIL.")
   (scope :initarg :scope :reader rule-scope
          :documentation "What the rule trusts: any object, or NIL."))
  (:documentation "What follows, and from what. A rule with no body is a fact."))

(defclass program ()
  ((rules :initarg :rules :reader program-rules
          :documentation "A list of RULEs, facts included, in the order written."))
  (:documentation "Rules that belong together, checked."))

;;; Printing: as the lists that PARSE-RULE reads.

(defgeneric %form (object)
  (:documentation "OBJECT, a part of a rule, as a list like those that PARSE-RULE reads.")
  (:method ((object t)) object)
  (:method ((object logic-variable))
    (let ((name (logic-variable-name object)))
      (if (stringp name) (list :variable name) name)))
  (:method ((object datalog-atom))
    (cons (atom-relation object) (mapcar #'%form (atom-arguments object))))
  (:method ((object guard))
    (list :when (or (guard-description object)
                    (cons (guard-function object) (mapcar #'%form (guard-variables object))))))
  (:method ((object rule))
    (list* :- (%form (rule-head object)) (mapcar #'%form (rule-body object)))))

(macrolet ((print-as-form (class)
             `(defmethod print-object ((object ,class) stream)
                "As the list it could be read from, cut short if it is long."
                (print-unreadable-object (object stream :type t)
                  (write-string (%briefly (%form object)) stream)))))
  (print-as-form logic-variable)
  (print-as-form datalog-atom)
  (print-as-form guard)
  (print-as-form rule))

(defmethod print-object ((object program) stream)
  "How many rules it has."
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~D rule~:P" (length (program-rules object)))))

;;; Constructors

(defun make-logic-variable (name)
  "A variable named NAME, a string or a symbol other than NIL."
  (make-instance 'logic-variable :name (%check-name name 'name)))

(defun make-atom (relation arguments)
  "The relation named RELATION, a string or a symbol other than NIL, applied to ARGUMENTS, a
list of constants and LOGIC-VARIABLEs. A symbol in it is a constant, whatever its name."
  (let ((arguments (%check-list arguments 'arguments)))
    (make-instance 'datalog-atom
                   :relation (%check-name relation 'relation)
                   :arguments (loop for argument in arguments
                                    unless (typep argument 'logic-variable)
                                      do (term-key argument)
                                    collect (%own-copy argument)))))

(defun make-guard (function variables &key description)
  "A test that passes where FUNCTION, called with the values of VARIABLES in order, returns
true. VARIABLES is a list of LOGIC-VARIABLEs. DESCRIPTION is kept and never looked at."
  (dolist (variable (%check-list variables 'variables))
    (%check-argument variable 'logic-variable 'variables))
  (make-instance 'guard :function (%check-argument function 'function 'function)
                        :variables (copy-list variables)
                        :description description))

(defun %same-variable-p (a b)
  "True if A and B are the same variable of one rule."
  (equal (logic-variable-name a) (logic-variable-name b)))

(defun %atom-variables (atom)
  "The variables in the arguments of ATOM, each once, in order."
  (remove-duplicates (remove-if-not (lambda (a) (typep a 'logic-variable)) (atom-arguments atom))
                     :test #'%same-variable-p :from-end t))

(defgeneric %needed-variables (element)
  (:documentation "The variables that ELEMENT of a body needs to have a value already.")
  (:method ((element datalog-atom)) '())
  (:method ((element guard)) (guard-variables element)))

(defgeneric %given-variables (element)
  (:documentation "The variables that ELEMENT of a body gives a value.")
  (:method ((element datalog-atom)) (%atom-variables element))
  (:method ((element guard)) '()))

(defun %check-safety (rule)
  "RULE, if every variable that needs a value gets one. Otherwise signal UNSAFE-RULE."
  (let* ((given (mapcan (lambda (e) (copy-list (%given-variables e))) (rule-body rule)))
         (needed (append (%atom-variables (rule-head rule))
                         (mapcan (lambda (e) (copy-list (%needed-variables e))) (rule-body rule))))
         (unbound (set-difference needed given :test #'%same-variable-p)))
    (when unbound
      (error 'unsafe-rule :rule rule
                          :variables (remove-duplicates (remove-if-not (lambda (v) (member v unbound))
                                                                       needed)
                                                        :test #'%same-variable-p :from-end t)))
    rule))

(defun make-rule (head body &key tag scope)
  "The rule that HEAD, a DATALOG-ATOM, follows from BODY, a list of DATALOG-ATOMs and GUARDs.
With an empty BODY it is a fact. Every variable in HEAD or in a guard must be in an atom of
BODY, or UNSAFE-RULE is signaled. TAG says where the rule comes from, and SCOPE what it
trusts. They are for the functions that EVALUATE is given to work with tags."
  (dolist (element (%check-list body 'body))
    (%check-argument element '(or datalog-atom guard) 'body))
  (%check-safety (make-instance 'rule :head (%check-argument head 'datalog-atom 'head)
                                      :body (copy-list body)
                                      :tag (progn (term-key tag) (%own-copy tag))
                                      :scope scope)))

(defun make-program (rules)
  "The program of RULES, a list of RULEs."
  (dolist (rule (%check-list rules 'rules))
    (%check-safety (%check-argument rule 'rule 'rules)))
  (make-instance 'program :rules (copy-list rules)))

(defun combine-programs (&rest programs)
  "The program of all the rules of PROGRAMS, in order."
  (make-program (loop for program in programs
                      append (program-rules (%check-argument program 'program 'programs)))))
