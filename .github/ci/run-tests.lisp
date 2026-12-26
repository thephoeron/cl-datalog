;;;; .github/ci/run-tests.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Load CL-DATALOG and its tests from this checkout through Quicklisp and run
;;;; them. Print CL-DATALOG-TESTS-PASSED and exit with 0 only when they pass, and
;;;; exit with 1 otherwise. The workflow looks for the line as well as the exit
;;;; code, because on ECL an internal error can end the run with exit code 0.

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))

(format t "~&IMPLEMENTATION: ~A ~A~%"
        (lisp-implementation-type) (lisp-implementation-version))

(push (uiop:getcwd) asdf:*central-registry*)

(handler-case
    (progn
      (ql:quickload "cl-datalog/test")
      (asdf:test-system "cl-datalog")
      (format t "~&CL-DATALOG-TESTS-PASSED~%")
      (finish-output)
      (uiop:quit 0))
  (serious-condition (condition)
    (format *error-output* "~&Test run failed: ~S: ~A~%" (type-of condition) condition)
    (finish-output *error-output*)
    (uiop:quit 1)))
