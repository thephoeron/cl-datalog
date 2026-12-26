;;;; tests/ask.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite goals :parent all :documentation "Answering one question alone.")

(defparameter *patterns*
  (make-generator (lambda (prng) (draw-pattern prng '(?a ?b) *relations*))
                  "atoms over ?a, ?b and constants")
  "Random questions.")

(defun asked (program facts pattern &rest options)
  "The answers of ASK, once it is checked that none comes twice."
  (let ((answers (apply #'ask program facts pattern options)))
    (expect-equal (length answers) (length (remove-duplicates answers :test #'equal)))
    answers))

(deftest ask-agrees-with-answers
    (:suite goals :trials 800 :evidence (:max-failure-rate 1/200)
     :claim "ASK gives what ANSWERS gives for the whole model")
  (with-factors ((rules *programs*) (facts *facts*) (pattern *patterns*))
    (let ((program (program-of rules)))
      (expect (same-set-p (answers (evaluate program facts) pattern)
                          (asked program facts pattern))))))

(deftest ask-agrees-with-every-element
    (:suite goals :trials 800 :evidence (:max-failure-rate 1/200)
     :claim "The same holds with negations, computations and aggregates, unless the model is an error")
  (with-factors ((rules *full-programs*) (facts *facts*) (pattern *patterns*))
    (let* ((program (program-of rules))
           (whole (or-type-error (lambda () (answers (evaluate program facts) pattern)))))
      ;; What ASK doesn't look at brings no error.
      (unless (eq whole :type-error)
        (expect (same-set-p whole (asked program facts pattern)))))))

(deftest ask-agrees-in-chains-of-negations
    (:suite goals :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "ASK is right in programs where much is asked of what isn't there")
  (with-factors ((rules (make-generator
                         (lambda (prng)
                           (loop for rules = (draw-dependent-rules prng)
                                 unless (eq :none (levels-of rules)) return rules))
                         "programs with strata, over relations without arguments")))
    (let* ((program (program-of rules)) (model (evaluate program '((h) (g)))))
      (dolist (name '(a b c d e f g h))
        (expect-equal (answers model (list name)) (asked program '((h) (g)) (list name)))))))

(deftest asking-in-several-ways
    (:suite goals :claim "ASK is right where one relation is asked about by different arguments")
  (dolist (rules '(((:- (r ?x ?y) (e ?x ?y)) (:- (r ?x ?y) (e ?x ?z) (r ?y ?z)))
                   ((:- (r ?x ?y) (e ?x ?y)) (:- (r ?x ?y) (r ?y ?x)))
                   ((:- (r ?x ?y) (e ?x ?y)) (:- (r ?x ?y) (r ?a ?x) (r ?a ?b) (r ?y ?b)))
                   ((:- (r ?x ?y) (e ?x ?y)) (:- (r ?x ?y) (e ?y ?z) (r ?z ?x)))))
    (let* ((program (program-of rules)) (facts '((e 1 2) (e 2 3) (e 3 4) (e 5 4) (e 6 6)))
           (model (evaluate program facts)))
      (dolist (pattern '((r ?x ?y) (r 1 ?y) (r 3 ?y) (r ?x 4) (r ?x 2) (r ?x ?x) (r 2 1) (r 1 5)))
        (expect (same-set-p (answers model pattern) (asked program facts pattern))
                (format nil "~A ~A" pattern rules))))))

(defun facts-needed (program facts pattern)
  "How many facts are in the model that ASK makes for PATTERN."
  (cl-datalog::%call-counting
   nil nil nil
   (lambda (counter)
     (model-size (cl-datalog::%directed-model program facts (cl-datalog::%parse-atom pattern)
                                              nil nil counter)))))

(deftest ask-looks-at-less
    (:suite goals :claim "A question about one node of a chain finds a number of facts in proportion to it")
  (loop for (name . program) in *paths*
        do (dolist (pattern '((path 90 ?x) (path 90 95) (path ?x 10)))
             (let ((needed (facts-needed program (chain 100) pattern)))
               ;; The whole model has 5150.
               (expect-equal (if (eq '?x (third pattern)) 10 (if (eql 95 (third pattern)) 1 10))
                             (length (asked program (chain 100) pattern)))
               (when (eql 90 (second pattern))
                 (expect (<= needed (if (equal name "left") 130 200)))))))
  ;; Relations that have nothing to do with the question aren't even kept.
  (expect-equal 3 (facts-needed (program (:- (q ?x) (p ?x)) (:- (s ?x) (r ?x)))
                                (cons '(p 1) (loop for i below 50 collect (list 'r i))) '(q 1))))

(deftest questions-of-every-shape
    (:suite goals :claim "ASK answers about facts given, both given and derived, unknown, and of no argument")
  (let ((program (program (likes "Ada" "tea") (:- (likes ?x "water") (thirsty ?x))
                          (:- (happy) (likes ?x ?y) (has ?y)) (:- (fact ?x) (fact ?y) (next ?y ?x)))))
    (flet ((check (expected facts pattern) (expect (same-set-p expected (asked program facts pattern)))))
      (check '(("Ada" "tea") ("Ben" "water") ("Cy" "milk")) '((thirsty "Ben") (likes "Cy" "milk"))
             '(likes ?x ?y))
      (check '(("Cy" "milk")) '((thirsty "Ben") (likes "Cy" "milk")) '(likes "Cy" ?y))
      (check '(()) '((has "tea")) '(happy))
      (check '() '((has "milk")) '(happy))
      (check '() '() '(unknown ?x))
      (check '((3)) '((unknown 3)) '(unknown ?x))
      (check '((0) (1) (2)) '((fact 0) (next 0 1) (next 1 2) (next 5 6)) '(fact ?x))
      (check '((2)) '((fact 0) (next 0 1) (next 1 2) (next 5 6)) '(fact 2))
      (check '() '((fact 0) (next 0 1) (next 1 2) (next 5 6)) '(fact 6)))
    (expect-equal '(("tea")) (asked program '() (make-atom 'likes (list "Ada" (make-logic-variable "x"))))
                  :test (lambda (expected got) (equal expected (list (rest (first got))))))))

(deftest ask-ends-where-the-model-does-not
    (:suite goals :claim "Rules that go on for ever don't matter to a question that doesn't need them")
  (let ((program (program (n 0) (:- (n ?y) (n ?x) (:let ?y (1+ ?x))) (:- (q ?x) (p ?x)))))
    (expect-equal '((1)) (asked program '((p 1)) '(q ?x)))
    (expect-signals limit-exceeded (ask program '((p 1)) '(n 3) :max-facts 100))))

(deftest what-ask-refuses
    (:suite goals :claim "ASK refuses tags, wrong arguments and wrong facts, those it doesn't need included")
  (let ((program (program (:- (q ?x) (p ?x)))))
    (flet ((tagged-program (&rest options)
             (make-program (list (apply #'parse-rule '(:- (q ?x) (p ?x)) options)))))
      (expect-signals argument-error (ask (tagged-program :tag 1) '() '(q ?x)))
      (expect-signals argument-error (ask (tagged-program :scope 1) '() '(q ?x))))
    (expect-signals argument-error (ask program (list (parse-rule '(p 1) :tag 1)) '(q ?x)))
    (expect-signals argument-error (ask '() '() '(q ?x)))
    (expect-signals argument-error (ask program 3 '(q ?x)))
    (expect-signals argument-error (ask program '() '(q ?x) :max-facts -1))
    (expect-signals argument-error (ask program '() '(q ?x) :max-rounds "1"))
    (expect-signals malformed-rule (ask program '((r ?x)) '(q ?x)))
    (expect-signals malformed-rule (ask program '() 'q))
    (expect-signals malformed-rule (ask program (list (parse-rule '(:- (p 1) (q 1)))) '(q ?x)))))

(deftest limits-of-ask
    (:suite goals :claim "The limits of ASK hold for the whole call, and a counter counts all of it")
  (let ((counter (make-step-counter)))
    ;; All of these are taken by the question at the end.
    (ask (program) '((p 1) (p 2) (p 3)) '(p ?x) :counter counter)
    (expect-equal 3 (step-counter-steps counter)))
  (let* ((program (cdr (second *paths*))) (counter (make-step-counter))
         (answers (ask program (chain 20) '(path 3 ?x) :counter counter))
         (steps (step-counter-steps counter)))
    (expect-equal 17 (length answers))
    (expect-equal answers (ask program (chain 20) '(path 3 ?x) :max-steps steps))
    (expect (typep (exceeded :steps (lambda () (ask program (chain 20) '(path 3 ?x)
                                                    :max-steps (1- steps))))
                   'limit-exceeded))
    (expect (typep (exceeded :rounds (lambda () (ask program (chain 20) '(path 3 ?x) :max-rounds 2)))
                   'limit-exceeded))
    (expect (typep (exceeded :facts (lambda () (ask program (chain 20) '(path 3 ?x) :max-facts 20)))
                   'limit-exceeded))))

(deftest asked-values-run-no-tests-early
    (:suite goals
     :claim "Neither ASK nor EXPLAIN calls a test on a value of the question that no rule has come to")
  (flet ((check (program facts fact)
           (let ((model (evaluate program facts)))
             (expect-equal (answers model fact) (asked program facts fact))
             (expect-equal (and (answers model fact) fact)
                           (let ((proof (explain model fact))) (and proof (proof-fact proof)))))))
    ;; The test waits for ?z, which the question gives, but which the rule makes 2.
    (let ((program (program (:- (r ?z) (p ?x) (:when (< 1 (/ 10 ?z))) (:let ?z (+ ?x 1)))
                            (:- (r ?x) (q ?x)))))
      (dolist (z '(0 1 2 3)) (check program '((p 1) (q 0) (q 3)) (list 'r z))))
    (check (program (:- (cheap ?i ?p) (base ?i ?b) (:when (< ?p 100)) (:let ?p (* 2 ?b))))
           '((base "tea" 10)) '(cheap "tea" "free"))
    (check (program (:- (r ?n) (:when (plusp ?n)) (:let ?m (/ 1 ?n)) (:count ?n (p ?x)) (:when (<= ?m 1)))
                    (:- (r ?x) (q ?x)))
           '((p 1) (p 2) (q 0)) '(r 0))))

(deftest functions-are-called-for-what-rules-find
    (:suite goals :trials 500 :evidence (:max-failure-rate 1/120)
     :claim "ASK and EXPLAIN call no function on values that evaluating doesn't call it on")
  (with-factors ((rules *full-programs*) (facts *facts*) (pattern *patterns*))
    (let* ((calls (make-hash-table :test 'equal)) (noting t) (strange '())
           (*comparisons* (loop for (name . function) in *comparisons*
                                collect (let ((name name) (function function))
                                          (cons name
                                                (lambda (&rest arguments)
                                                  (let ((call (cons name arguments)))
                                                    (cond (noting (setf (gethash call calls) t))
                                                          ((not (gethash call calls)) (push call strange))))
                                                  (apply function arguments))))))
           (program (program-of rules))
           (model (or-type-error (lambda () (evaluate program facts)))))
      (when (typep model 'model)
        (setf noting nil)
        (ask program facts pattern)
        (dolist (fact (model-facts model)) (explain model fact))
        (expect-equal '() strange)))))
