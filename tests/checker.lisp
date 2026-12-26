;;;; tests/checker.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; A second evaluator, to check the first by. It shares no code with the library: it works on
;;;; rules and facts as lists, compares constants with EQUAL, and looks at every combination of
;;;; facts. It is as plain as it can be, and slow.

(in-package #:cl-datalog-test)

(defun variable-symbol-p (object)
  "True if OBJECT is a symbol like ?x."
  (and (symbolp object) object (char= #\? (char (symbol-name object) 0))))

(defun value-under (form bindings operators)
  "The value of the test FORM under BINDINGS, an alist from variables to values."
  (cond ((variable-symbol-p form) (cdr (assoc form bindings)))
        ((atom form) form)
        (t (apply (cdr (assoc (first form) operators :test #'equal))
                  (mapcar (lambda (f) (value-under f bindings operators)) (rest form))))))

(defun extend (bindings pattern fact)
  "BINDINGS with those that make PATTERN the same as FACT, or :NO if nothing does."
  (if (or (/= (length pattern) (length fact)) (not (equal (first pattern) (first fact))))
      :no
      (loop for p in (rest pattern) for f in (rest fact)
            for known = (and (variable-symbol-p p) (assoc p bindings))
            do (cond (known (unless (equal (cdr known) f) (return :no)))
                     ((variable-symbol-p p) (push (cons p f) bindings))
                     ((not (equal p f)) (return :no)))
            finally (return bindings))))

(defun all-matches (body facts operators)
  "A list of the bindings of each match of BODY in FACTS."
  (let ((matches (list '())))
    (dolist (element (remove :when body :key #'first))
      (setf matches (loop for bindings in matches
                          append (loop for fact in facts
                                       for more = (extend bindings element fact)
                                       unless (eq more :no) collect more))))
    (dolist (element (remove :when body :key #'first :test-not #'eq) matches)
      (setf matches (remove-if-not (lambda (b) (value-under (second element) b operators))
                                   matches)))))

(defun rule-parts (rule)
  "Two values: the head and the body of RULE, a list."
  (if (eq (first rule) :-) (values (second rule) (cddr rule)) (values rule '())))

(defun consequences (rule facts operators)
  "What RULE gives from FACTS."
  (multiple-value-bind (head body) (rule-parts rule)
    (loop for bindings in (all-matches body facts operators)
          collect (cons (first head)
                        (loop for a in (rest head)
                              collect (if (variable-symbol-p a) (cdr (assoc a bindings)) a))))))

(defun all-that-follows (rules facts operators)
  "FACTS and all that follows from them by RULES, each once."
  (loop with known = (remove-duplicates facts :test #'equal)
        for new = (set-difference
                   (remove-duplicates (loop for rule in rules
                                            append (consequences rule known operators))
                                      :test #'equal)
                   known :test #'equal)
        while new do (setf known (append new known))
        finally (return known)))

(defun same-set-p (a b)
  "True if the lists A and B have the same elements, by EQUAL, and neither has one twice."
  (flet ((table (list)
           (let ((table (make-hash-table :test 'equal)))
             (dolist (item list table) (setf (gethash item table) t)))))
    (let ((ta (table a)) (tb (table b)))
      (and (= (length a) (hash-table-count ta)) (= (length b) (hash-table-count tb))
           (= (length a) (length b))
           (every (lambda (item) (gethash item tb)) a)))))

(defun model-facts (model)
  "Every fact of MODEL, as a list, in order."
  (let ((facts '()))
    (map-facts (lambda (relation arguments tag) (declare (ignore tag))
                 (push (cons relation arguments) facts))
               model)
    (nreverse facts)))
