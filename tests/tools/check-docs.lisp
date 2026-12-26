;;;; tests/tools/check-docs.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Checks docs/ against the library, on SBCL. From the root of the repository:
;;;;   sbcl --non-interactive --no-userinit --load tests/tools/check-docs.lisp
;;;; It prints each problem and exits with 1 if there is any. These are problems:
;;;;   - an exported symbol that no entry names;
;;;;   - an entry that names no exported symbol;
;;;;   - a function or macro with no syntax, or with one that isn't its lambda list;
;;;;   - an example whose result isn't the one that the page shows.
;;;;
;;;; An entry starts with a heading of the third level that names its symbols:
;;;; "### name, other-name". Its syntax is the code after "**Syntax:**", where each
;;;; line or code span is the call of one name. Default values are compared only
;;;; where the page gives them.
;;;;
;;;; An example is a form in a ```lisp block, here or in README.md. The comment after
;;;; it is what it gives: ";; => VALUE", or ";; signals TYPE". A form with no such
;;;; comment is only run. The blocks of one page run in order, in one package. The system
;;;; cl-datalog/lattices counts as part of the library.

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(require :sb-introspect)
(push (uiop:getcwd) asdf:*central-registry*)
(asdf:load-system "cl-datalog/lattices")

(defpackage #:cl-datalog-check-docs (:use #:cl))
(in-package #:cl-datalog-check-docs)

(defparameter *packages* (list '#:cl-datalog '#:cl-datalog/lattices)
  "The packages whose exported symbols need an entry.")

(defvar *problems* 0 "How many problems were found.")

(defun problem (control &rest arguments)
  "Print a problem, and count it."
  (incf *problems*)
  (format t "~&PROBLEM: ~?~%" control arguments))

(defun page-lines (file)
  "The lines of FILE, without the CR that a checkout on Windows may leave."
  (with-open-file (in file :external-format :utf-8)
    (loop for line = (read-line in nil)
          while line collect (string-right-trim '(#\Return) line))))

(defun prefix-p (prefix string)
  "True if STRING starts with PREFIX."
  (and (<= (length prefix) (length string)) (string= prefix string :end2 (length prefix))))

(defun exported (name)
  "The exported symbol that NAME, in lower case, names, or NIL."
  (dolist (package *packages*)
    (multiple-value-bind (symbol status)
        (find-symbol (string-upcase (string-trim "`* " (substitute #\Space #\\ name))) package)
      (when (eq status :external) (return symbol)))))

;;; Entries

(defun split (string separator)
  "The parts of STRING between the characters SEPARATOR, trimmed."
  (loop with start = 0
        for end = (position separator string :start start)
        collect (string-trim " " (subseq string start end))
        while end do (setf start (1+ end))))

(defun entries (lines)
  "A list of (NAMES . LINES) for each entry in LINES."
  (let ((entries '()) (code nil))
    (dolist (line lines (mapcar (lambda (e) (cons (first e) (reverse (rest e))))
                                (reverse entries)))
      (when (prefix-p "```" line) (setf code (not code)))
      (cond ((and (not code) (prefix-p "### " line))
             (push (list (split (remove #\` (subseq line 4)) #\,)) entries))
            ((and (not code) (or (prefix-p "# " line) (prefix-p "## " line)))
             (push (list '()) entries))
            (entries (push line (rest (first entries))))))))

(defun calls (lines)
  "The forms of the syntax given in LINES: those of the code spans, or of the block of
code, after the word Syntax."
  (let* ((text (format nil "~{~A~%~}" lines))
         (start (search "**Syntax:**" text)))
    (when start
      (let* ((end (or (search (format nil "~%~%") text :start2 (+ start 14)) (length text)))
             (part (remove #\` (subseq text (+ start 11) end)))
             (*package* (find-package '#:cl-datalog))
             (*read-eval* nil))
        (loop with position = 0
              for open = (position #\( part :start position)
              while open
              collect (multiple-value-bind (form next)
                          (read-from-string part t nil :start open)
                        (setf position next)
                        form))))))

(defun parameters (lambda-list)
  "LAMBDA-LIST with each optional parameter as (NAME DEFAULT), and no &AUX, &WHOLE or
&ENVIRONMENT."
  (loop with kind = nil and skip = nil
        for item in lambda-list
        when (member item '(&aux)) do (loop-finish)
        if (member item '(&whole &environment)) do (setf skip t)
        else if skip do (setf skip nil)
        else if (member item lambda-list-keywords)
          collect (progn (setf kind item) (if (eq item '&body) '&rest item))
        else if (member kind '(&optional &key))
          collect (if (consp item)
                      (list (if (consp (first item)) (second (first item)) (first item))
                            (second item))
                      (list item nil))
        else collect item))

(defun same-parameters-p (written actual)
  "True if WRITTEN, from a page, is ACTUAL. A default that the page leaves out is no
difference."
  (let ((written (parameters written)) (actual (parameters actual)))
    (and (= (length written) (length actual))
         (every (lambda (w a)
                  (if (and (consp w) (consp a))
                      (and (string= (first w) (first a))
                           (or (null (second w)) (equalp (second w) (second a))))
                      (and (symbolp w) (symbolp a) (string= w a))))
                written actual))))

(defun reader-p (symbol)
  "True if SYMBOL names a reader: a generic function with none but reader methods, or, as for
conditions, a function of one argument whose name starts with that of an exported class."
  (and (not (macro-function symbol))
       (= 1 (length (sb-introspect:function-lambda-list symbol)))
       (or (and (typep (fdefinition symbol) 'standard-generic-function)
                (every (lambda (m) (typep m 'sb-mop:standard-reader-method))
                       (sb-mop:generic-function-methods (fdefinition symbol))))
           (do-external-symbols (class '#:cl-datalog nil)
             (when (and (find-class class nil)
                        (prefix-p (format nil "~A-" class) (string symbol)))
               (return t))))))

(defun check-entries (files)
  "Compare the entries of FILES with what the package exports."
  (let ((documented '()))
    (dolist (file files)
      (loop for (names . lines) in (entries (page-lines file))
            for calls = (calls lines)
            do (dolist (name names)
                 (let ((symbol (exported name)))
                   (cond ((null symbol)
                          (problem "~A: ~A is not exported" (file-namestring file) name))
                         (t
                          (when (member symbol documented)
                            (problem "~A: ~A has two entries" (file-namestring file) name))
                          (push symbol documented)
                          (when (and (fboundp symbol) (not (reader-p symbol)))
                            (let ((call (find symbol calls :key #'first))
                                  (actual (sb-introspect:function-lambda-list symbol)))
                              (cond ((null call)
                                     (problem "~A: ~A has no syntax" (file-namestring file) name))
                                    ((not (same-parameters-p (rest call) actual))
                                     (problem "~A: ~A has the syntax ~(~S~), and takes ~(~S~)"
                                              (file-namestring file) name (rest call)
                                              actual)))))))))))
    (dolist (package *packages*)
      (do-external-symbols (symbol package)
        (unless (member symbol documented)
          (problem "~(~A~) has no entry" symbol))))
    (format t "~&~D exported symbols have an entry.~%" (length documented))))

;;; Examples

(defun blocks (lines)
  "The text of each block of Lisp in LINES."
  (let ((blocks '()) (text nil))
    (dolist (line lines (nreverse blocks))
      (cond ((and (null text) (string= line "```lisp")) (setf text '("")))
            ((and text (prefix-p "```" line))
             (push (format nil "~{~A~%~}" (reverse text)) blocks)
             (setf text nil))
            (text (push line text))))))

(defun comment-after (text position)
  "The comment that follows POSITION in TEXT, on its line or those right after it, without
its semicolons, and the position after it."
  (let ((parts '()))
    (loop
      (let* ((start (or (position #\Space text :start position :test #'char/=) (length text)))
             (start (if (and (null parts) (< start (length text))
                             (char= #\Newline (char text start)))
                        (or (position #\Space text :start (1+ start) :test #'char/=)
                            (length text))
                        start)))
        (if (and (< start (length text)) (char= #\; (char text start)))
            (let ((end (or (position #\Newline text :start start) (length text))))
              (push (string-trim "; " (subseq text start end)) parts)
              (setf position (min (length text) (1+ end))))
            (return (values (format nil "~{~A~^ ~}" (nreverse parts)) position)))))))

(defun result-text (form)
  "What evaluating FORM gives, as a page writes it."
  (handler-case (let ((values (multiple-value-list (handler-bind ((warning #'muffle-warning))
                                                     (eval form)))))
                  (values (format nil "=> ~{~S~^, ~}" values) values))
    (error (condition) (format nil "signals ~(~A~)" (type-of condition)))))

(defun same-result-p (expected actual)
  "True if EXPECTED and ACTUAL read as the same objects."
  (flet ((forms (text)
           (let ((*read-eval* nil))
             (with-input-from-string (in (substitute #\Space #\, text))
               (loop for form = (read in nil in) until (eq form in) collect form)))))
    (handler-case (equalp (forms expected) (forms actual))
      (error () (string= expected actual)))))

(defun check-examples (file)
  "Run the examples of FILE and compare what they give."
  (let ((package (make-package (gensym (string-upcase (pathname-name file))) :use '(#:cl)))
        (compared 0) (forms 0))
    (let ((*package* package) (*print-pretty* nil) (*standard-output* *standard-output*))
      (dolist (text (blocks (page-lines file)))
        (let ((position 0))
          (loop
            (setf position (nth-value 1 (comment-after text position)))
            (multiple-value-bind (form next)
                (read-from-string text nil text :start position)
              (when (eq form text) (return))
              (incf forms)
              (multiple-value-bind (comment after) (comment-after text next)
                (let ((actual (result-text form)))
                  (cond ((or (prefix-p "=>" comment) (prefix-p "signals" comment))
                         (incf compared)
                         (unless (same-result-p comment actual)
                           (problem "~A: ~S~%  the page has ~A~%  it gives ~A"
                                    (file-namestring file) form comment actual)))
                        ((prefix-p "signals" actual)
                         (problem "~A: ~S ~A" (file-namestring file) form actual))))
                (setf position (max next after))))))))
    (format t "~&~A: ~D examples run, ~D with a result compared.~%"
            (file-namestring file) forms compared)))

(let ((pages (directory (merge-pathnames "docs/*.md" (uiop:getcwd)))))
  (check-entries pages)
  (mapc #'check-examples pages)
  (check-examples (merge-pathnames "README.md" (uiop:getcwd))))
(format t "~&~[No problem~:;~:*~D problem~:P~] found.~%" *problems*)
(uiop:quit (if (zerop *problems*) 0 1))
