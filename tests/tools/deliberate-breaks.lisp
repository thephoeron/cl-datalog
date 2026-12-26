;;;; tests/tools/deliberate-breaks.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Shows that the tests can fail. From the root of the repository, on SBCL:
;;;;   sbcl --non-interactive --no-userinit --load tests/tools/deliberate-breaks.lisp
;;;; For each fault below, it copies the source file, puts the fault into the copy by
;;;; replacing one piece of text, loads the copy over the library, and runs the tests
;;;; named with it. A fault that no named test falsifies is a gap in the tests: it is
;;;; printed, and the script exits with 1. The sources are never changed.
;;;; To run a part, set BREAKS_PART to 1/4, 2/4 and so on.

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(push (uiop:getcwd) asdf:*central-registry*)
(ql:quickload "cl-datalog/test" :silent t)

(defpackage #:cl-datalog-breaks (:use #:cl))
(in-package #:cl-datalog-breaks)

(defparameter *breaks*
  (with-open-file (in (merge-pathnames "tests/tools/breaks.sexp" (uiop:getcwd))
                      :external-format :utf-8)
    (let ((*read-eval* nil)) (read in)))
  "A list of (DESCRIPTION FILE OLD NEW . TESTS), each a string.")

(defun text-of (file)
  "The text of FILE, with LF alone at the end of each line."
  (with-open-file (in file :external-format :utf-8)
    (with-output-to-string (out)
      (loop for line = (read-line in nil)
            while line do (write-line (string-right-trim '(#\Return) line) out)))))

(defun source (name)
  "The path of the source file NAME."
  (merge-pathnames (format nil "~A.lisp" name) (uiop:getcwd)))

(defun load-quietly (file)
  "Compile and load FILE, and leave no output."
  (handler-bind ((warning #'muffle-warning))
    (let ((*error-output* (make-broadcast-stream)) (*standard-output* (make-broadcast-stream)))
      (uiop:with-temporary-file (:pathname fasl :type "fasl")
        (load (compile-file file :output-file fasl))))))

(defun files-after (name)
  "NAME and every source file loaded after it, since a change in a macro, an inline
function or a structure reaches those."
  (let ((all (mapcar (lambda (c) (format nil "src/~A" (asdf:component-name c)))
                     (asdf:component-children (asdf:find-system "cl-datalog")))))
    (or (member name all :test #'string=) (list name))))

(defun with-fault (file old new function)
  "Call FUNCTION while FILE is loaded with NEW in place of OLD, and then load it as it is."
  (let* ((text (text-of (source file)))
         (at (search old text)))
    (cond ((null at) (error "~A doesn't hold ~S" file old))
          ((search old text :start2 (1+ at)) (error "~A holds ~S more than once" file old)))
    (unwind-protect
         (progn
           (uiop:with-temporary-file (:pathname copy :type "lisp")
             (with-open-file (out copy :direction :output :if-exists :supersede
                                       :external-format :utf-8)
               (write-string (subseq text 0 at) out)
               (write-string new out)
               (write-string (subseq text (+ at (length old))) out))
             (load-quietly copy))
           (dolist (later (rest (files-after file))) (load-quietly (source later)))
           (funcall function))
      (dolist (each (files-after file)) (load-quietly (source each))))))

(defun falsified-tests (names)
  "Those of the tests NAMES that don't pass now, in two minutes each at most."
  (loop for name in names
        for symbol = (or (find-symbol (string-upcase name) '#:cl-datalog-test)
                         (error "There is no test ~A" name))
        for report = (sb-ext:with-timeout 120 (cl-falsify:run symbol :seed 20261226 :print nil))
        unless (cl-falsify:report-passed-p report) collect name))

(defun part-of (list)
  "The part of LIST that BREAKS_PART asks for."
  (let ((part (uiop:getenv "BREAKS_PART")))
    (if (and part (plusp (length part)))
        (let ((k (parse-integer part :junk-allowed t))
              (n (parse-integer part :start (1+ (position #\/ part)))))
          (loop for item in list for i from 0 when (= (mod i n) (1- k)) collect item))
        list)))

(let ((missed 0) (breaks (part-of *breaks*)))
  (loop for (description file old new . tests) in breaks
        for found = (handler-case (with-fault file old new (lambda () (falsified-tests tests)))
                      (error (condition) (format nil "~A" condition)))
        do (cond ((stringp found) (incf missed) (format t "~&BROKEN ENTRY ~A: ~A~%" description found))
                 ((null found) (incf missed) (format t "~&NOT FOUND: ~A~%" description))
                 (t (format t "~&found by ~{~A~^, ~}: ~A~%" found description)))
           (finish-output))
  (format t "~&~D of ~D faults found.~%" (- (length breaks) missed) (length breaks))
  (uiop:quit (if (zerop missed) 0 1)))
