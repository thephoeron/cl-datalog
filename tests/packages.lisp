;;;; tests/packages.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-user)

(defpackage #:cl-datalog-test
  (:use #:cl #:cl-datalog #:cl-falsify)
  (:export #:all)
  (:documentation "The cl-falsify tests of CL-DATALOG. ALL is the suite of all of them."))

(in-package #:cl-datalog-test)

(defsuite all :documentation "Every test of CL-DATALOG.")
