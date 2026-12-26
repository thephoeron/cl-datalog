;;;; tests/cl-datalog.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite package :parent all :documentation "The package itself.")
(defsuite program-macro :parent all :documentation "Programs written in a Lisp file.")

(deftest the-package-uses-common-lisp-alone
    (:suite package :claim "CL-DATALOG uses COMMON-LISP and no other package")
  (expect-equal (list (find-package '#:common-lisp)) (package-use-list '#:cl-datalog)))

(deftest every-exported-symbol-is-defined
    (:suite package :claim "Every exported symbol names a function, a macro, a class or a variable")
  (do-external-symbols (symbol '#:cl-datalog)
    (expect (or (fboundp symbol) (find-class symbol nil) (boundp symbol))
            (string symbol))))

(defparameter *kinship*
  (program
    (person "Ada")
    (:- (ancestor ?x ?y) (parent ?x ?y))
    (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
    (:- (older ?x ?y) (born ?x ?a) (born ?y ?b) (:when (< ?a ?b)))
    (:- (childless ?x) (person ?x) (not (parent ?x "Ada")))
    (:- (age ?x ?n) (born ?x ?y) (:let ?n (- 2026 ?y)))
    (:- (sizes ?n ?m) (:count ?n (parent ?x ?y) (:when (stringp ?x))) (:max ?m ?k (born ?x ?k))))
  "A program compiled with this file.")

(deftest programs-from-the-macro
    (:suite program-macro :claim "PROGRAM makes the rules it is given, with tests as native functions")
  (expect-equal '((:- (person "Ada"))
                  (:- (ancestor ?x ?y) (parent ?x ?y))
                  (:- (ancestor ?x ?z) (parent ?x ?y) (ancestor ?y ?z))
                  (:- (older ?x ?y) (born ?x ?a) (born ?y ?b) (:when (< ?a ?b)))
                  (:- (childless ?x) (person ?x) (not (parent ?x "Ada")))
                  (:- (age ?x ?n) (born ?x ?y) (:let ?n (- 2026 ?y)))
                  (:- (sizes ?n ?m) (:count ?n (parent ?x ?y) (:when (stringp ?x)))
                   (:max ?m ?k (born ?x ?k))))
                (mapcar #'part-as-list (program-rules *kinship*)))
  (let ((guard (third (rule-body (fourth (program-rules *kinship*))))))
    (expect-equal '(?a ?b) (mapcar #'logic-variable-name (guard-variables guard)))
    (expect (funcall (guard-function guard) 1950 2001))
    (expect (not (funcall (guard-function guard) 2001 1950)))))

(deftest variables-of-tests-in-the-macro
    (:suite program-macro :claim "The variables of a test are in the order in which it names them, each once")
  (let* ((form '(program (:- (p) (q ?x ?y ?z) (:when (list ?z (list ?x ?z) ?y '?w)))))
         (guard (second (rule-body (first (program-rules (funcall (compile nil `(lambda () ,form)))))))))
    (expect-equal '(?z ?x ?y) (mapcar #'logic-variable-name (guard-variables guard)))))

(deftest tests-of-the-macro-see-the-code-around-them
    (:suite program-macro :claim "A test may use the variables and functions of the code around it")
  (flet ((test-of (limit)
           (flet ((over (x) (> x limit)))
             (guard-function
              (second (rule-body (first (program-rules
                                         (program (:- (p ?x) (q ?x)
                                                      (:when (over ?x))))))))))))
    (expect (funcall (test-of 3) 4))
    (expect (not (funcall (test-of 4) 4))))
  (expect-no-signal (macroexpand-1 '(program (:- (p ?x) (q ?x) (:when (eq ?x '?y)))))))

(deftest variables-behind-a-comma
    (:suite program-macro :claim "A variable in a backquoted list is found, on the Lisps that read commas as objects too")
  ;; Expanded when the test runs, not when this file is compiled.
  (let ((program (eval '(program (:- (h ?x ?y) (p ?x ?y) (:when (member ?y `(,(+ ?x 4) 7))))))))
    (expect-equal '((1 5)) (answers (evaluate program '((p 1 5) (p 1 6))) '(h ?x ?y)))))

(deftest what-the-macro-refuses
    (:suite program-macro :claim "PROGRAM signals an error for a wrong rule when it is expanded")
  (flet ((refused-with (form) (type-of (signaled 'datalog-error (lambda () (macroexpand-1 form))))))
    (expect-equal 'unsafe-rule (refused-with '(program (:- (p ?x ?y) (q ?x)))))
    (expect-equal 'unsafe-rule (refused-with '(program (p ?x))))
    (expect-equal 'unsafe-rule (refused-with '(program (:- (p) (q ?x) (:when (< ?x ?y))))))
    (expect-equal 'unsafe-rule (refused-with '(program (:- (p ?n) (:count ?n (q ?x) (not (r ?y)))))))
    (expect-equal 'unstratifiable-program (refused-with '(program (:- (p ?x) (q ?x) (not (p ?x))))))
    (expect-equal 'malformed-rule (refused-with '(program p)))
    (expect-equal 'malformed-rule (refused-with '(program (:-))))
    (expect-equal 'malformed-rule (refused-with '(program (:- (p) q))))
    (expect-equal 'malformed-rule (refused-with '(program (:- (p) . 3))))
    (expect-equal 'malformed-rule (refused-with '(program (:- (p) (q) (:when)))))
    (expect-equal 'malformed-rule (refused-with '(program (:- (p) (:when . 3)))))
    (expect-equal 'malformed-rule (refused-with '(program (:- (p) (q ?x) (:when (< ? ?x))))))
    (expect-equal 'malformed-rule (refused-with '(program (p '(1 2)))))
    (expect-equal 'no-term-key (refused-with '(program (p #(1 2)))))))

(defun compiles-and-loads-p (text)
  "True if a file that holds TEXT compiles and loads without a warning or an error."
  (uiop:with-temporary-file (:pathname source :stream out :type "lisp" :direction :output)
    (write-string text out)
    :close-stream
    (let ((clean t) (output nil) (*error-output* (make-broadcast-stream))
          (*standard-output* (make-broadcast-stream)))
      (unwind-protect
           (handler-case
               (handler-bind ((warning (lambda (c) (setf clean nil) (muffle-warning c))))
                 (multiple-value-bind (compiled warnings failure) (compile-file source)
                   (setf output compiled)
                   (and output (not warnings) (not failure)
                        (load output)
                        clean)))
             (error () nil))
        (when (and output (probe-file output)) (delete-file output))))))

;;; ABCL compiles the file with the wrong rule and signals the error only when it is loaded.

(deftest files-with-programs
    (:suite program-macro
     :claim "A file with a right program compiles and loads with no warning, and one with a wrong rule doesn't")
  (flet ((file (rules)
           (format nil "(in-package #:cl-datalog-test)~%(defparameter *compiled-program* ~
                        (program ~A) \"A program.\")~%" rules)))
    (expect (compiles-and-loads-p
             (file "(p 1) (:- (r ?x) (p ?x)) (:- (s ?x) (p ?x) (:when (< ?x 2)))")))
    (expect (not (compiles-and-loads-p (file "(:- (r ?x ?y) (p ?x))"))))
    (expect (not (compiles-and-loads-p (file "(:- (r ?x) (p ?x) (:when (< ?x ?y)))"))))))
