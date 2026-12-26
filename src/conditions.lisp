;;;; src/conditions.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; What the library signals, and the check of an argument.

(in-package #:cl-datalog)

(defun %briefly (object)
  "OBJECT printed as by PRIN1, but short, on one line, and safe for circular data."
  (let ((*print-length* 8) (*print-level* 5) (*print-circle* t) (*print-pretty* nil)
        (*print-readably* nil))
    (prin1-to-string object)))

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
