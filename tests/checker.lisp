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

(defun variables-in (form)
  "The variables in FORM, a rule or a part of one as a list, each once."
  (cond ((consp form) (union (variables-in (car form)) (variables-in (cdr form))))
        ((variable-symbol-p form) (list form))))

(defun aggregate-form-p (element)
  "True if ELEMENT of a body is an aggregate."
  (member (first element) '(:count :sum :min :max)))

(defun inner-body (aggregate)
  "What must match in AGGREGATE."
  (nthcdr (if (eq (first aggregate) :count) 2 3) aggregate))

(defun atoms-of (body)
  "The atoms of BODY, but for those inside others."
  (remove-if (lambda (e) (or (keywordp (first e)) (eq (first e) 'not))) body))

(defun others-of (body)
  "All of BODY but its atoms, in order."
  (remove-if (lambda (e) (atoms-of (list e))) body))

(defun given-by (element)
  "The variables that ELEMENT gives a value."
  (cond ((atoms-of (list element)) (variables-in element))
        ((or (eq (first element) :let) (aggregate-form-p element)) (list (second element)))))

(defun needed-by (element given)
  "The variables that must have a value before ELEMENT. GIVEN are all that its body gives."
  (cond ((aggregate-form-p element) (intersection (variables-in (inner-body element)) given))
        ((eq (first element) :let) (variables-in (third element)))
        (t (variables-in (second element)))))

(defun result-of (aggregate matches)
  "The result of AGGREGATE over the bindings MATCHES of what is in it, or :NONE."
  (let ((values (mapcar (lambda (b) (cdr (assoc (third aggregate) b))) matches)))
    (ecase (first aggregate)
      (:count (length matches))
      (:sum (reduce #'+ values :initial-value 0))
      (:min (if values (reduce #'min values :initial-value (first values)) :none))
      (:max (if values (reduce #'max values :initial-value (first values)) :none)))))

(defun after-element (element bindings facts operators)
  "A list of the bindings, none or one, that BINDINGS become by ELEMENT, which is no atom."
  (flet ((having (variable value)
           (let ((known (assoc variable bindings)))
             (cond ((null known) (list (acons variable value bindings)))
                   ((equal (cdr known) value) (list bindings))))))
    (case (first element)
      (:when (when (value-under (second element) bindings operators) (list bindings)))
      (not (when (every (lambda (fact) (eq :no (extend bindings (second element) fact))) facts)
             (list bindings)))
      (:let (having (second element) (value-under (third element) bindings operators)))
      (t (let ((result (result-of element (all-matches (inner-body element) facts operators
                                                       (list bindings)))))
           (unless (eq result :none) (having (second element) result)))))))

(defun all-matches (body facts operators &optional (matches (list '())))
  "A list of the bindings of each match of BODY in FACTS, each an addition to one of MATCHES."
  (let* ((bound (union (mapcar #'car (first matches)) (variables-in (atoms-of body))))
         (given (union bound (loop for e in body append (given-by e))))
         (waiting (others-of body)))
    (dolist (atom (atoms-of body))
      (setf matches (loop for bindings in matches
                          append (loop for fact in facts
                                       for more = (extend bindings atom fact)
                                       unless (eq more :no) collect more))))
    (loop while (and waiting matches)
          do (let ((next (find-if (lambda (e) (subsetp (needed-by e given) bound)) waiting)))
               (setf matches (loop for bindings in matches
                                   append (after-element next bindings facts operators))
                     bound (append (given-by next) bound)
                     waiting (remove next waiting :count 1))))
    matches))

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

(defun all-by-rounds (rules facts apply)
  "FACTS and all that follows from them by RULES, each once, where the function APPLY gives what
follows from a rule and facts directly."
  (loop with known = (remove-duplicates facts :test #'equal)
        for new = (set-difference
                   (remove-duplicates (loop for rule in rules append (funcall apply rule known))
                                      :test #'equal)
                   known :test #'equal)
        while new do (setf known (append new known))
        finally (return known)))

;;; Strata, by raising levels until they are right or higher than there are relations

(defun relation-of (atom)
  "The name and the number of arguments of ATOM."
  (list (first atom) (length (rest atom))))

(defun looked-at (body)
  "A list of conses for the atoms in BODY: a relation, and 1 if it must be complete, or 0."
  (loop for element in body
        append (cond ((eq (first element) 'not) (list (cons (relation-of (second element)) 1)))
                     ((aggregate-form-p element)
                      (loop for (relation) in (looked-at (inner-body element))
                            collect (cons relation 1)))
                     ((atoms-of (list element)) (list (cons (relation-of element) 0))))))

(defun levels-of (rules)
  "The number of the stratum of each of RULES, or :NONE if there are no strata."
  (let ((levels (make-hash-table :test 'equal)))
    (flet ((level (relation) (gethash relation levels 0)))
      (loop
        (let ((change nil))
          (dolist (rule rules)
            (multiple-value-bind (head body) (rule-parts rule)
              (loop for (relation . more) in (looked-at body)
                    for least = (+ more (level relation))
                    do (when (< (level (relation-of head)) least)
                         (setf (gethash (relation-of head) levels) least change t)))))
          (cond ((not change)
                 (return (loop for rule in rules
                               collect (level (relation-of (nth-value 0 (rule-parts rule)))))))
                ((loop for level being the hash-values of levels
                         thereis (> level (length rules)))
                 (return :none))))))))

(defun all-by-strata (rules plain-rules facts apply)
  "Like ALL-BY-ROUNDS, one stratum after another. PLAIN-RULES are RULES as lists."
  (let ((levels (levels-of plain-rules)))
    (loop for level from 0 to (reduce #'max levels :initial-value 0)
          do (setf facts (all-by-rounds (loop for rule in rules for l in levels
                                              when (= l level) collect rule)
                                        facts apply)))
    facts))

(defun all-that-follows (rules facts operators)
  "FACTS and all that follows from them by RULES, each once."
  (all-by-strata rules rules facts (lambda (rule known) (consequences rule known operators))))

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
