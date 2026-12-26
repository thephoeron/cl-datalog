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
  "The model of RULES and FACTS, objects made by TAGGED, with sets of sources for tags. What
follows from what isn't there comes from every source that the rule trusts."
  (apply #'evaluate (make-program rules) facts :tag-visible-p #'trusted-p :combine-tags #'logior
         :scope-tag #'identity options))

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
             (plain (remove-duplicates (mapcar #'butlast seen) :test #'equal))
             (variables '(?tag-1 ?tag-2 ?tag-3 ?tag-4))
             (atoms (loop for atom in (atoms-of body) for v in variables
                          collect (append atom (list v))))
             (absent (find 1 (looked-at body) :key #'cdr)))
        (loop for bindings in (all-matches (others-of body) plain *comparisons*
                                           (all-matches atoms seen *comparisons*))
              collect (list* (reduce #'logior (loop for v in variables
                                                    for known = (assoc v bindings)
                                                    when known collect (cdr known))
                                     :initial-value (if absent (logior tag scope) tag))
                             (first head)
                             (loop for a in (rest head)
                                   collect (if (variable-symbol-p a) (cdr (assoc a bindings)) a))))))))

(defun all-that-follows-tagged (rules facts)
  "FACTS and all that follows from them by RULES, with tags, each once."
  (all-by-strata rules (mapcar #'third rules) facts #'tagged-consequences))

;;; Random tagged programs

(defparameter *tagged-programs*
  (make-generator (lambda (prng)
                    (loop repeat (1+ (prng-below prng 5))
                          collect (list (ash 1 (prng-below prng 3)) (prng-below prng 8)
                                        (draw-program-rule prng))))
                  "programs, as lists of a tag, a scope and a rule")
  "Random programs from sources 0 to 2.")

(defparameter *tagged-full-programs*
  (make-generator (lambda (prng)
                    (loop for rule in (draw-full-program prng)
                          collect (list (ash 1 (prng-below prng 3)) (prng-below prng 8) rule)))
                  "programs, as lists of a tag, a scope and a rule, with negations and aggregates")
  "Random programs from sources 0 to 2, with every kind of element.")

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

(deftest tagged-models-with-every-element
    (:suite tags :trials 300 :evidence (:max-failure-rate 1/90)
     :claim "The same holds with negations, computations and aggregates, or there is an error")
  (with-factors ((rules *tagged-full-programs*) (facts *tagged-facts*) (strategy *strategies*))
    (let ((expected (or-type-error (lambda () (all-that-follows-tagged rules facts))))
          (found (or-type-error (lambda ()
                                  (tagged-facts (run-tagged rules facts :strategy strategy))))))
      (expect (if (eq expected :type-error)
                  (eq found :type-error)
                  (and (listp found) (same-set-p expected found)))))))

(defun check-untrusted-facts (rules facts more-rules more-facts trusting strategy)
  "Expect that MORE-RULES and MORE-FACTS, from the source with number 3, change nothing for who
doesn't trust it. Those of RULES whose bit in TRUSTING is 1 trust it."
  (block nil
    (flet ((sourced (list) (mapcar (lambda (item) (cons (logior 8 (first item)) (rest item))) list))
           (seen (model scope) (remove-if-not (lambda (f) (trusted-p scope (first f)))
                                              (tagged-facts model))))
      (let* ((rules (loop for (tag scope rule) in rules for i from 0
                          collect (list tag (if (logbitp i trusting) (logior 8 scope) scope) rule)))
             (extra-rules (loop for (tag scope rule) in (sourced more-rules)
                                collect (list tag (logior 8 scope) rule)))
             (before (run-tagged rules facts :strategy strategy))
             (after (if (eq :none (levels-of (mapcar #'third (append extra-rules rules))))
                        (return)
                        (run-tagged (append extra-rules rules) (append (sourced more-facts) facts)
                                    :strategy strategy))))
        (observe 'added (> (model-size after) (model-size before)))
        ;; 7 is everybody but source 3, and sees all that is without it.
        (expect (same-set-p (seen before 7) (seen after 7)))
        (dolist (scope '(1 5 7))
          (dolist (pattern '((e ?a ?b) (p ?a ?b) (q ?a) (r ?a ?b ?a)))
            (expect (same-set-p (answers before pattern :scope scope)
                                (answers after pattern :scope scope)))))))))

(deftest untrusted-facts-change-nothing
    (:suite tags :trials 1000 :evidence (:max-failure-rate 1/300)
     :claim "Adding facts and rules from a source changes nothing that is seen by who doesn't trust it")
  ;; The source that nobody else mentions is number 3. A rule may trust it.
  (with-factors ((rules *tagged-programs*) (facts *tagged-facts*) (strategy *strategies*)
                 (more-facts *tagged-facts*) (more-rules *tagged-programs*)
                 (trusting (integers 0 31)))
    (check-untrusted-facts rules facts more-rules more-facts trusting strategy)))

(deftest untrusted-facts-change-nothing-by-their-absence
    (:suite tags :trials 1000 :evidence (:max-failure-rate 1/300)
     :claim "The same holds for programs with negations, computations and aggregates")
  (with-factors ((rules *tagged-full-programs*) (facts *tagged-facts*) (strategy *strategies*)
                 (more-facts *tagged-facts*) (more-rules *tagged-full-programs*)
                 (trusting (integers 0 31)))
    (handler-case (check-untrusted-facts rules facts more-rules more-facts trusting strategy)
      ;; An aggregate met something that is no number.
      (argument-error ()))))

(deftest absence-has-the-tag-of-the-scope
    (:suite tags :claim "What follows from what isn't there is seen only by who trusts all that the rule does")
  (let ((rules '((1 3 (:- (free ?x) (seat ?x) (not (taken ?x)))))))
    (dolist (strategy *strategies*)
      (flet ((free (facts scope)
               (answers (run-tagged rules (cons '(1 seat 7) facts) :strategy strategy) '(free ?x)
                        :scope scope)))
        (expect-equal '((7)) (free '() 3))
        (expect-equal '() (free '((2 taken 7)) 3))
        (expect-equal '((7)) (free '((4 taken 7)) 3))
        ;; Otherwise, who trusts source 1 alone would see a difference made by source 2.
        (expect-equal '() (free '() 1))
        (expect-equal '() (free '((2 taken 7)) 1))))))

(deftest aggregates-count-a-match-once
    (:suite tags :claim "A match that several tags make is one match for an aggregate")
  (dolist (strategy *strategies*)
    (let ((model (run-tagged '((1 7 (:- (total ?n ?s) (:count ?n (p ?x)) (:sum ?s ?x (p ?x)))))
                             '((1 p 5) (2 p 5) (4 p 6) (8 p 9)) :strategy strategy)))
      (expect-equal '((2 11)) (answers model '(total ?n ?s) :scope 7)))))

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
      (expect (refused (list plain) '() :scope-tag #'identity))
      (expect (refused (list plain) '() :tag-visible-p #'trusted-p :combine-tags #'logior
                                        :scope-tag 'identity))
      (dolist (form '((:- (p 1) (not (q))) (:- (p ?n) (:count ?n (q)))))
        (let ((rules (list (parse-rule form))))
          (expect (not (refused rules '())))
          (expect (refused rules '() :tag-visible-p #'trusted-p :combine-tags #'logior))
          (expect (not (refused rules '() :tag-visible-p #'eql :combine-tags #'logior
                                          :scope-tag (constantly 0))))))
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

(deftest sums-of-floats-change-nothing
    (:suite tags :claim "Not even the sum of floats changes when somebody untrusted adds a rule")
  (let ((ours '((1 1 (:- (w ?k ?x) (u ?k ?x))) (1 1 (:- (v ?k ?x) (w ?k ?x)))
                (1 1 (:- (v ?k ?x) (src ?k ?x))) (1 1 (:- (total ?s) (:sum ?s ?x (v ?k ?x))))
                (1 1 (:- (n ?s) (:count ?s (w ?k ?x))))))
        ;; This moves v to a later stratum, so its facts are found in another order.
        (theirs '((4 4 (:- (v 9 0) (n ?x)))))
        (facts '((1 u 1 1d0) (1 src 2 1d16) (1 src 3 -1d16))))
    (dolist (strategy *strategies*)
      (dolist (rules (list ours (append ours theirs) (append theirs ours)))
        (expect-equal '((1d0)) (answers (run-tagged rules facts :strategy strategy) '(total ?s)
                                        :scope 1))))))

(deftest facts-that-nobody-sees-take-time
    (:suite tags :claim "A limit on time stops a rule that does nothing but pass over facts it doesn't see")
  ;; Three rules in one round: the first takes the time, the second passes over facts, and the
  ;; third shouldn't be reached.
  (let* ((x (make-logic-variable "x")) (a (make-atom 'a (list x))) (reached nil) (end 0)
         (rules (loop for element in (list (make-guard (lambda (x)
                                                         (loop while (< (get-internal-real-time) end))
                                                         x)
                                                       (list x))
                                           (make-atom 'b (list (make-logic-variable "y")))
                                           (make-guard (lambda (x) (setf reached x)) (list x)))
                      collect (make-rule (make-atom 'h '()) (list a element) :tag 1 :scope 1)))
         (facts (cons (fact-object '(1 a 1))
                      (loop for i below 5000 collect (fact-object (list 2 'b i))))))
    (dolist (strategy *strategies*)
      (setf end (+ (get-internal-real-time) (floor (* 6/10 internal-time-units-per-second))))
      (expect (typep (exceeded :seconds (lambda () (evaluate-tagged rules facts :strategy strategy
                                                                                :max-seconds 1/2)))
                     'limit-exceeded))
      (expect (not reached)))))
