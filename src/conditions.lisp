;;;; src/conditions.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; What the library signals, and the check of an argument.

(in-package #:cl-datalog)

(defun %briefly (object)
  "OBJECT printed as by PRIN1, but short, on one line, and safe for circular data."
  (let* ((*print-length* 8) (*print-level* 5) (*print-circle* nil) (*print-pretty* nil)
         (*print-readably* nil)
         (text (prin1-to-string object)))
    (if (> (length text) 300) (concatenate 'string (subseq text 0 300) "...") text)))

(define-condition datalog-error (error)
  ()
  (:documentation "The parent of every condition that CL-DATALOG signals itself."))

(define-condition argument-error (datalog-error type-error)
  ((argument :initarg :argument :reader argument-error-argument
             :documentation "The name of the argument, a symbol."))
  (:report (lambda (condition stream)
             (format stream "~A must be of type ~A, and is ~A."
                     (argument-error-argument condition)
                     (%briefly (type-error-expected-type condition))
                     (%briefly (type-error-datum condition)))))
  (:documentation "An argument of a function of CL-DATALOG has the wrong type."))

(defun %check-argument (value type argument)
  "VALUE, if it is of TYPE. Otherwise signal an ARGUMENT-ERROR that names ARGUMENT."
  (if (typep value type)
      value
      (error 'argument-error :datum value :expected-type type :argument argument)))

(define-condition no-term-key (datalog-error)
  ((object :initarg :object :reader no-term-key-object :documentation "The object."))
  (:report (lambda (condition stream)
             (format stream "~A can't be a constant: ~S has no method for it."
                     (%briefly (no-term-key-object condition)) 'term-key)))
  (:documentation "An object was used as a constant, and TERM-KEY has no method for it."))

(define-condition malformed-rule (datalog-error)
  ((form :initarg :form :reader malformed-rule-form
         :documentation "The rule or the part of one that is wrong.")
   (reason :initarg :reason :reader malformed-rule-reason
           :documentation "What is wrong with it, a string."))
  (:report (lambda (condition stream)
             (format stream "In ~A, ~A." (%briefly (malformed-rule-form condition))
                     (malformed-rule-reason condition))))
  (:documentation "A list doesn't have the form of a rule, or of a part of one."))

(define-condition unsafe-rule (datalog-error)
  ((rule :initarg :rule :reader unsafe-rule-rule :documentation "The RULE.")
   (variables :initarg :variables :reader unsafe-rule-variables
              :documentation "The LOGIC-VARIABLEs that nothing gives a value."))
  (:report (lambda (condition stream)
             (format stream "In ~A, nothing gives a value to ~{~A~^, ~}."
                     (%briefly (%form (unsafe-rule-rule condition)))
                     (mapcar (lambda (v) (%briefly (%form v))) (unsafe-rule-variables condition)))))
  (:documentation "A variable in the head of a rule or in a test is in no atom of its body."))

(define-condition limit-exceeded (datalog-error)
  ((kind :initarg :kind :reader limit-exceeded-kind
         :documentation "What there is too much of: :STEPS, :FACTS, :ROUNDS or :SECONDS.")
   (limit :initarg :limit :reader limit-exceeded-limit :documentation "The limit, a number.")
   (reached :initarg :reached :reader limit-exceeded-reached
            :documentation "How far it got, a number."))
  (:report (lambda (condition stream)
             (format stream "The limit of ~A ~(~A~) was passed, at ~A."
                     (limit-exceeded-limit condition) (limit-exceeded-kind condition)
                     (limit-exceeded-reached condition))))
  (:documentation "Finding all that follows took more than was allowed."))

(define-condition unstratifiable-program (datalog-error)
  ((relations :initarg :relations :reader unstratifiable-program-relations
              :documentation "The names of the relations that form the loop."))
  (:report (lambda (condition stream)
             (format stream "What isn't in a relation is needed to know what is in it: ~{~A~^, ~}."
                     (mapcar #'%briefly (unstratifiable-program-relations condition)))))
  (:documentation "A relation depends on what isn't in itself, so the program has no one
meaning."))

(define-condition unbounded-lattice (datalog-error)
  ((relation :initarg :relation :reader unbounded-lattice-relation
             :documentation "The name of the relation."))
  (:report (lambda (condition stream)
             (format stream "The values of ~A might be raised for ever, so a limit on steps, rounds ~
                             or seconds must be given."
                     (%briefly (unbounded-lattice-relation condition)))))
  (:documentation "A relation has a lattice that isn't said to have finite height, and no limit
was given."))
