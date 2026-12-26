;;;; src/packages.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-user)

(defpackage #:cl-datalog
  (:use #:cl)
  (:export
   ;; Conditions
   #:datalog-error
   #:argument-error
   #:argument-error-argument)
  (:documentation "Datalog for Common Lisp: facts, rules, and all that follows from them."))
