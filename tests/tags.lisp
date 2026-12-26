;;;; tests/tags.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite tags :parent all :documentation "Facts that remember where they came from.")

;;; The tags of these tests are sets of sources, as integers: bit K is source K. A rule trusts a
;;; set of sources, and sees the facts whose sources are all in it. That is Biscuit's way.

(defun trusted-p (scope tag)
  "True if every source in TAG is in SCOPE."
  (zerop (logandc2 tag scope)))

(defun evaluate-tagged (rules facts &rest options)
  "The model of RULES and FACTS, objects made by TAGGED, with sets of sources for tags."
  (apply #'evaluate (make-program rules) facts :tag-visible-p #'trusted-p :combine-tags #'logior
         options))

(defun tagged (tagged-rule)
  "The object for TAGGED-RULE, a list of a tag, a scope and a rule as a list."
  (destructuring-bind (tag scope rule) tagged-rule
    (parse-rule rule :operators *comparisons* :tag tag :scope scope)))

(defun tagged-facts (model)
  "Every fact of MODEL as a list of its tag, its relation and its arguments."
  (let ((facts '()))
    (map-facts (lambda (relation arguments tag) (push (list* tag relation arguments) facts)) model)
    (nreverse facts)))

;;; The second evaluator, with tags

(defun tagged-consequences (tagged-rule facts)
  "What TAGGED-RULE gives from FACTS, lists of a tag, a relation and arguments."
  (destructuring-bind (tag scope rule) tagged-rule
    (multiple-value-bind (head body) (rule-parts rule)
      ;; A tag is one more argument, under a variable that no rule has.
      (let* ((seen (loop for (fact-tag . fact) in facts
                         when (trusted-p scope fact-tag) collect (append fact (list fact-tag))))
             (variables '(?tag-1 ?tag-2 ?tag-3 ?tag-4))
             (atoms (loop for atom in (remove :when body :key #'first) for v in variables
                          collect (append atom (list v))))
             (tests (remove :when body :key #'first :test-not #'eq)))
        (loop for bindings in (all-matches (append atoms tests) seen *comparisons*)
              collect (list* (reduce #'logior (loop for v in variables
                                                    for known = (assoc v bindings)
                                                    when known collect (cdr known))
                                     :initial-value tag)
                             (first head)
                             (loop for a in (rest head)
                                   collect (if (variable-symbol-p a) (cdr (assoc a bindings)) a))))))))

(defun all-that-follows-tagged (rules facts)
  "FACTS and all that follows from them by RULES, with tags, each once."
  (loop with known = (remove-duplicates facts :test #'equal)
        for new = (set-difference
                   (remove-duplicates (loop for rule in rules append (tagged-consequences rule known))
                                      :test #'equal)
                   known :test #'equal)
        while new do (setf known (append new known))
        finally (return known)))

;;; Random tagged programs

(defparameter *tagged-programs*
  (make-generator (lambda (prng)
                    (loop repeat (1+ (prng-below prng 5))
                          collect (list (ash 1 (prng-below prng 3)) (prng-below prng 8)
                                        (draw-program-rule prng))))
                  "programs, as lists of a tag, a scope and a rule")
  "Random programs from sources 0 to 2.")

(defparameter *tagged-facts*
  (make-generator (lambda (prng)
                    (loop repeat (prng-below prng 14)
                          collect (list* (ash 1 (prng-below prng 3)) (draw-ground-fact prng))))
                  "facts, as lists of a tag, a relation and arguments")
  "Random facts from sources 0 to 2.")

(defun fact-object (tagged-fact)
  "TAGGED-FACT, a list of a tag, a relation and arguments, as a rule without a body."
  (make-rule (make-atom (second tagged-fact) (cddr tagged-fact)) '() :tag (first tagged-fact)))

(defun run-tagged (rules facts &rest options)
  "The model of RULES and FACTS, both as lists."
  (apply #'evaluate-tagged (mapcar #'tagged rules) (mapcar #'fact-object facts) options))

(deftest tagged-models-are-all-that-follows
    (:suite tags :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "With tags, a model has each fact once for each tag it follows with, and no other")
  (with-factors ((rules *tagged-programs*) (facts *tagged-facts*) (strategy *strategies*))
    (expect (same-set-p (all-that-follows-tagged rules facts)
                        (tagged-facts (run-tagged rules facts :strategy strategy))))))

(deftest untrusted-facts-change-nothing
    (:suite tags :trials 1000 :evidence (:max-failure-rate 1/300)
     :claim "Adding facts and rules from a source changes nothing that is seen by who doesn't trust it")
  ;; The source that nobody else mentions is number 3. A rule may trust it.
  (with-factors ((rules *tagged-programs*) (facts *tagged-facts*) (strategy *strategies*)
                 (more-facts *tagged-facts*) (more-rules *tagged-programs*)
                 (trusting (integers 0 31)))
    (flet ((sourced (list) (mapcar (lambda (item) (cons (logior 8 (first item)) (rest item))) list))
           (seen (model scope) (remove-if-not (lambda (f) (trusted-p scope (first f)))
                                              (tagged-facts model))))
      (let* ((rules (loop for (tag scope rule) in rules for i from 0
                          collect (list tag (if (logbitp i trusting) (logior 8 scope) scope) rule)))
             (extra-rules (loop for (tag scope rule) in (sourced more-rules)
                                collect (list tag (logior 8 scope) rule)))
             (before (run-tagged rules facts :strategy strategy))
             (after (run-tagged (append extra-rules rules) (append (sourced more-facts) facts)
                                :strategy strategy)))
        (observe 'added (> (model-size after) (model-size before)))
        ;; 7 is everybody but source 3, and sees all that is without it.
        (expect (same-set-p (seen before 7) (seen after 7)))
        (dolist (scope '(1 5 7))
          (dolist (pattern '((e ?a ?b) (p ?a ?b) (q ?a) (r ?a ?b ?a)))
            (expect (same-set-p (answers before pattern :scope scope)
                                (answers after pattern :scope scope)))))))))

(deftest a-worked-example-of-tags
    (:suite tags :claim "A rule that trusts sources 0 and 1 never sees what source 2 says")
  (let* ((rules '((1 3 (:- (ok ?f) (resource ?f) (right ?f "read")))))
         (facts '((1 resource "file2") (2 right "file1" "read"))))
    (dolist (strategy *strategies*)
      (flet ((granted (more trust)
               (answers (run-tagged rules (append more facts) :strategy strategy) '(ok ?f)
                        :scope trust)))
        (expect-equal '() (granted '() 7))
        (expect-equal '() (granted '((4 right "file2" "read")) 7))
        (expect-equal '(("file2")) (granted '((2 right "file2" "read")) 7))
        ;; What follows from sources 0 and 1 is seen by who trusts both.
        (expect-equal '() (granted '((2 right "file2" "read")) 1))
        (expect-equal '(("file2")) (granted '((2 right "file2" "read")) 3))))))

(deftest order-of-combining
    (:suite tags :claim "The tag of a rule comes first, and then those of its facts in the order of the atoms")
  (dolist (strategy *strategies*)
    (let* ((rule (parse-rule '(:- (all ?x) (a ?x) (b ?x) (c ?x 1)) :tag "r"))
           (model (evaluate (make-program (list rule))
                            (loop for (tag . fact) in '(("1" a 7) ("3" c 7 1) ("2" b 7))
                                  collect (make-rule (make-atom (first fact) (rest fact)) '()
                                                     :tag tag))
                            :strategy strategy :tag-visible-p (constantly t)
                            :combine-tags (lambda (a b) (concatenate 'string a b)))))
      (expect-equal '("r123" all 7) (first (last (tagged-facts model)))))))

(deftest one-fact-with-two-tags
    (:suite tags :claim "A fact with two tags is kept twice, and is one answer")
  (let ((model (run-tagged '() '((1 p 1) (2 p 1) (1 p 1)))))
    (expect-equal '((1 p 1) (2 p 1)) (tagged-facts model))
    (expect-equal '((1)) (answers model '(p ?x) :scope 3))
    (let ((calls 0))
      (map-matches (lambda () (incf calls)) '() '((p ?x)) model :scope 3)
      (expect-equal 2 calls))))

(deftest tags-of-many-kinds
    (:suite tags :claim "More tags than a table starts with are told apart, and NIL is the tag of what has none")
  (let* ((facts (loop for i below 200 collect (fact-object (list i 'p 1))))
         (model (evaluate (program (q 1)) (cons '(p 2) facts) :tag-visible-p (lambda (scope tag) (eql scope tag))
                          :combine-tags #'list)))
    (expect-equal 202 (model-size model))
    (dolist (scope '(0 7 63 64 199)) (expect-equal '((1)) (answers model '(p ?x) :scope scope)))
    (expect-equal '((2)) (answers model '(p ?x)))
    (expect-equal '((1)) (answers model '(q ?x)))
    (expect-equal '() (answers model '(p ?x) :scope 200))))

(deftest tags-need-both-functions
    (:suite tags :claim "A tag or a scope without functions, or one function without the other, is refused")
  (flet ((refused (rules facts &rest options)
           (signaled 'argument-error
                     (lambda () (apply #'evaluate (make-program rules) facts options)))))
    (let ((plain (parse-rule '(p 1))))
      (expect (refused (list (parse-rule '(p 1) :tag 1)) '()))
      (expect (refused (list (parse-rule '(:- (p 1) (q)) :scope 1)) '()))
      (expect (refused (list plain) (list (parse-rule '(p 2) :tag 1))))
      (expect (refused (list plain) '() :tag-visible-p #'trusted-p))
      (expect (refused (list plain) '() :combine-tags #'logior))
      (expect (not (refused (list plain) '())))
      (expect (not (refused (list plain) '() :tag-visible-p #'trusted-p :combine-tags #'logior))))
    (expect-signals no-term-key (parse-rule '(p 1) :tag (list 1)))
    (expect-signals malformed-rule (evaluate (program) (list (parse-rule '(:- (p) (q))))))))

(deftest rules-give-their-tags
    (:suite tags :claim "A rule gives the tag and the scope it was made with, or NIL")
  (let ((rule (make-rule (make-atom 'p '()) '() :tag "a" :scope '(any object))))
    (expect-equal "a" (rule-tag rule))
    (expect-equal '(any object) (rule-scope rule))
    (expect-equal nil (rule-tag (parse-rule '(p))))
    (expect-equal nil (rule-scope (parse-rule '(p))))))
