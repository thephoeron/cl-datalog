;;;; tests/cl-datalog.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite package :parent all :documentation "The package itself.")

(deftest the-package-uses-common-lisp-alone
    (:suite package :claim "CL-DATALOG uses COMMON-LISP and no other package")
  (expect-equal (list (find-package '#:common-lisp)) (package-use-list '#:cl-datalog)))

(deftest every-exported-symbol-is-defined
    (:suite package :claim "Every exported symbol names a function, a macro, a class or a variable")
  (do-external-symbols (symbol '#:cl-datalog)
    (expect (or (fboundp symbol) (find-class symbol nil) (boundp symbol))
            (string symbol))))
