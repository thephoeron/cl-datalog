;;;; tests/explain.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite proofs :parent all :documentation "Why a fact is in a model.")

;;; A checker of proofs, that uses the second evaluator and the exported readers alone

(defun proof-errors (proof given facts &key (rule-key #'identity) (sees (constantly t))
                                         (operators *comparisons*))
  "What is wrong in PROOF, as a list of strings. GIVEN is a list of the facts given, and FACTS of
all those of the model, each with its tag in front if there are tags. RULE-KEY gives a tag from
a rule and those of the premises, and SEES says whether a rule sees a fact with a tag. OPERATORS
are those of the rules."
  (let ((errors '()) (checked '()))
    (labels ((fail (control &rest arguments)
               (push (apply #'format nil control arguments) errors))
             (instance (atom bindings)
               (cons (atom-relation atom)
                     (loop for a in (atom-arguments atom)
                           collect (if (typep a 'logic-variable)
                                       (cdr (assoc (logic-variable-name a) bindings :test #'equal))
                                       a))))
             (check (proof above)
               (cond ((member proof above) (fail "~A rests on itself" proof))
                     ((member proof checked))
                     (t (push proof checked)
                        (typecase (proof-rule proof)
                          (null (check-given proof))
                          (lattice (check-join proof above))
                          (t (check-step proof above))))))
             (check-join (proof above)
               (let ((premises (mapcar #'proof-fact (proof-premises proof))) (fact (proof-fact proof)))
                 (unless (and (= 2 (length premises))
                              (every (lambda (p) (equal (butlast p) (butlast fact))) premises)
                              (equal (first (last fact))
                                     (apply (lattice-join (proof-rule proof))
                                            (loop for p in premises collect (first (last p))))))
                   (fail "~A isn't the join of its premises" proof))
                 (dolist (premise (proof-premises proof)) (check premise (cons proof above)))))
             (check-given (proof)
               (unless (member (cons (proof-tag proof) (proof-fact proof)) given :test #'equal)
                 (fail "~A wasn't given" proof))
               (when (or (proof-premises proof) (proof-bindings proof))
                 (fail "~A was given and has premises" proof)))
             (check-step (proof above)
               (let* ((rule (proof-rule proof)) (bindings (proof-bindings proof))
                      (premises (proof-premises proof))
                      (body (mapcar #'part-as-list (rule-body rule)))
                      (atoms (remove-if-not (lambda (e) (typep e 'datalog-atom)) (rule-body rule)))
                      (seen (remove-duplicates
                             (loop for (tag . fact) in facts
                                   when (funcall sees rule tag) collect fact)
                             :test #'equal)))
                 (unless (equal (proof-fact proof) (instance (rule-head rule) bindings))
                   (fail "~A isn't the head of ~A" proof rule))
                 (unless (equal (mapcar #'proof-fact premises)
                                (loop for atom in atoms collect (instance atom bindings)))
                   (fail "the premises of ~A aren't the atoms of ~A" proof rule))
                 (unless (all-matches (others-of body) seen operators (list bindings))
                   (fail "a test of ~A fails for ~A" rule proof))
                 (unless (= (length bindings)
                            (length (remove-duplicates (mapcar #'car bindings) :test #'equal)))
                   (fail "~A binds a variable twice" proof))
                 (unless (every (lambda (p) (funcall sees rule (proof-tag p))) premises)
                   (fail "~A rests on what its rule doesn't see" proof))
                 (unless (equal (proof-tag proof)
                                (funcall rule-key rule (mapcar #'proof-tag premises)))
                   (fail "~A has the wrong tag" proof))
                 (dolist (premise premises) (check premise (cons proof above))))))
      (check proof '())
      errors)))

(defun no-tag (rule tags)
  "The tag of what follows where there are no tags."
  (declare (ignore rule tags))
  nil)

(deftest every-fact-has-a-proof
    (:suite proofs :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "Every fact of a model has a proof, in which each step is right and none rests on itself")
  (with-factors ((rules *full-programs*) (facts *facts*) (strategy *strategies*))
    (let ((model (or-type-error (lambda () (evaluate (program-of rules) facts :strategy strategy)))))
      (when (typep model 'model)
        (let* ((all (mapcar (lambda (f) (cons nil f)) (model-facts model)))
               (given (mapcar (lambda (f) (cons nil f)) facts)))
          (loop for (nil . fact) in all
                for proof = (explain model fact)
                do (expect-equal fact (proof-fact proof))
                   (expect-equal '() (proof-errors proof given all :rule-key #'no-tag))
                   (when (member fact facts :test #'equal) (expect (null (proof-rule proof))))))))))

(deftest every-tagged-fact-has-a-proof
    (:suite proofs :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "With tags too, and a proof rests on what each rule trusts alone")
  (with-factors ((rules *tagged-full-programs*) (facts *tagged-facts*) (strategy *strategies*)
                 (scope (integers 0 7)))
    (let ((model (or-type-error (lambda () (run-tagged rules facts :strategy strategy)))))
      (when (typep model 'model)
        (let ((all (tagged-facts model)))
          (loop for (nil . fact) in all
                for proof = (explain model fact :scope scope)
                do (if (notany (lambda (f) (and (equal fact (rest f)) (trusted-p scope (first f)))) all)
                       (expect-equal nil proof)
                       (progn
                         (expect-equal fact (proof-fact proof))
                         (expect (trusted-p scope (proof-tag proof)))
                         (expect-equal
                          '()
                          (proof-errors
                           proof facts all
                           :sees (lambda (rule tag) (trusted-p (rule-scope rule) tag))
                           :rule-key (lambda (rule tags)
                                       (reduce #'logior tags
                                               :initial-value
                                               (if (find 1 (looked-at (mapcar #'part-as-list
                                                                              (rule-body rule)))
                                                         :key #'cdr)
                                                   (logior (rule-tag rule) (rule-scope rule))
                                                   (rule-tag rule))))))))))))))

(deftest explaining-changes-nothing
    (:suite proofs :claim "EXPLAIN changes no model, and shares the proof of a fact that is used twice")
  (let* ((program (program (:- (b ?x) (a ?x)) (:- (c ?x ?y) (b ?x) (b ?y)) (:- (d) (c ?x ?x))))
         (model (evaluate program '((a 1)))) (before (model-facts model))
         (proof (explain model '(d))) (c (first (proof-premises proof))))
    (expect-equal '(c 1 1) (proof-fact c))
    (expect (eq (first (proof-premises c)) (second (proof-premises c))))
    (expect-equal '((?x . 1)) (proof-bindings proof))
    (expect (eq (third (program-rules program)) (proof-rule proof)))
    (expect-equal before (model-facts model))
    (expect (search "(D)" (let ((*package* (find-package '#:cl-datalog-test))) (princ-to-string proof))))
    (expect-equal nil (explain model '(d 1)))
    (expect-equal nil (explain model '(a 2)))
    (expect-equal nil (explain model '(unknown)))
    (expect-equal nil (proof-premises (explain model (make-atom 'a '(1)))))))

(deftest a-long-proof
    (:suite proofs :claim "The proof of the last of 3000 facts in a row is found without filling the stack")
  (let* ((model (evaluate (program (reached 0) (:- (reached ?y) (reached ?x) (edge ?x ?y))) (chain 3000)))
         (proof (explain model '(reached 3000))))
    (loop for i from 3000 downto 0
          do (expect-equal (list 'reached i) (proof-fact proof) :description "a step of the proof")
             (setf proof (first (proof-premises proof))))
    (expect-equal nil proof)))

(deftest what-a-proof-holds
    (:suite proofs :claim "A proof has the values of computed variables and of aggregates")
  (let* ((model (evaluate (program (:- (big ?d ?m) (dept ?d) (:count ?n (works ?w ?d))
                                       (:when (> ?n 1)) (:let ?m (* 2 ?n)) (not (closed ?d))))
                          '((dept "ink") (works 1 "ink") (works 2 "ink"))))
         (proof (explain model '(big "ink" 4))))
    (expect (same-set-p '((?d . "ink") (?m . 4) (?n . 2)) (proof-bindings proof)))
    (expect-equal '((dept "ink")) (mapcar #'proof-fact (proof-premises proof)))))

(deftest what-explain-refuses
    (:suite proofs :claim "EXPLAIN refuses what is no fact, and says so if a rule has changed its mind")
  (let* ((yes t) (model (evaluate (program (:- (q ?x) (p ?x) (:when yes))) '((p 1)))))
    (expect-signals malformed-rule (explain model '(p ?x)))
    (expect-signals argument-error (explain '() '(p 1)))
    (expect (explain model '(q 1)))
    (setf yes nil)
    (let ((condition (signaled 'unexplained-fact (lambda () (explain model '(q 1))))))
      (expect condition)
      (when condition
        (expect-equal '(q 1) (unexplained-fact-fact condition))
        (expect (search "No rule gives" (princ-to-string condition)))))
    (expect-equal '(p 1) (proof-fact (explain model '(p 1))))))

(deftest limits-of-explain
    (:suite proofs :claim "The limits on steps hold in EXPLAIN")
  (let* ((model (evaluate (cdr (first *paths*)) (chain 10))) (counter (make-step-counter)))
    (explain model '(path 0 10) :counter counter)
    (let ((steps (step-counter-steps counter)))
      (expect (plusp steps))
      (expect (explain model '(path 0 10) :max-steps steps))
      (expect-signals limit-exceeded (explain model '(path 0 10) :max-steps (1- steps))))))
(deftest the-first-of-several-facts
    (:suite proofs :claim "Of facts that differ in their tags alone, EXPLAIN takes the first that is seen")
  (let ((model (run-tagged '((1 7 (:- (p ?x) (q ?x)))) '((4 q 1) (2 p 1) (1 p 1) (1 q 1)))))
    (loop for (fact scope tag) in '(((p 1) 7 2) ((p 1) 2 2) ((p 1) 1 1) ((p 1) 5 1)
                                    ((q 1) 5 4) ((q 1) 3 1))
          do (expect-equal tag (proof-tag (explain model fact :scope scope))))
    (expect-equal nil (explain model '(p 1) :scope 4)))
  ;; It follows from the first fact too, but not with this tag.
  (let* ((model (run-tagged '((1 7 (:- (p ?x) (q ?x)))) '((2 q 1) (4 q 1))))
         (proof (explain model '(p 1) :scope 5)))
    (expect-equal 5 (proof-tag proof))
    (expect-equal '(4) (mapcar #'proof-tag (proof-premises proof)))))

(deftest explaining-changes-no-tags
    (:suite proofs :claim "Nothing is added to a model, though a function that a rule calls has changed its mind")
  (let* ((allowed '(2))
         (rule (parse-rule '(:- (q) (p ?x) (:when (allowed ?x))) :tag 1
                           :operators (list (cons 'allowed (lambda (x) (member x allowed))))))
         (model (evaluate (make-program (list rule))
                          (list (parse-rule '(p 1) :tag 2) (parse-rule '(p 2) :tag 3))
                          :tag-visible-p (constantly t)
                          :combine-tags (lambda (a b) (+ (* 10 a) b))))
         (tags (cl-datalog::%constants-count (cl-datalog::%model-tags model))))
    (setf allowed '(1 2))
    (let ((proof (explain model '(q))))
      (expect-equal 13 (proof-tag proof))
      (expect-equal '((p 2)) (mapcar #'proof-fact (proof-premises proof))))
    (expect-equal tags (cl-datalog::%constants-count (cl-datalog::%model-tags model)))))

(deftest a-long-proof
    (:suite proofs :claim "The proof of the last of 3000 facts in a row is found without filling the stack")
  (let* ((model (evaluate (program (reached 0) (:- (reached ?y) (reached ?x) (edge ?x ?y))) (chain 3000)))
         (proof (explain model '(reached 3000))))
    (loop for i from 3000 downto 0
          do (expect-equal (list 'reached i) (proof-fact proof) :description "a step of the proof")
             (setf proof (first (proof-premises proof))))
    (expect-equal nil proof)))

(deftest what-a-proof-holds
    (:suite proofs :claim "A proof has the values of computed variables and of aggregates")
  (let* ((model (evaluate (program (:- (big ?d ?m) (dept ?d) (:count ?n (works ?w ?d))
                                       (:when (> ?n 1)) (:let ?m (* 2 ?n)) (not (closed ?d))))
                          '((dept "ink") (works 1 "ink") (works 2 "ink"))))
         (proof (explain model '(big "ink" 4))))
    (expect (same-set-p '((?d . "ink") (?m . 4) (?n . 2)) (proof-bindings proof)))
    (expect-equal '((dept "ink")) (mapcar #'proof-fact (proof-premises proof)))))

(deftest what-explain-refuses
    (:suite proofs :claim "EXPLAIN refuses what is no fact, and says so if a rule has changed its mind")
  (let* ((yes t) (model (evaluate (program (:- (q ?x) (p ?x) (:when yes))) '((p 1)))))
    (expect-signals malformed-rule (explain model '(p ?x)))
    (expect-signals argument-error (explain '() '(p 1)))
    (expect (explain model '(q 1)))
    (setf yes nil)
    (let ((condition (signaled 'unexplained-fact (lambda () (explain model '(q 1))))))
      (expect condition)
      (when condition
        (expect-equal '(q 1) (unexplained-fact-fact condition))
        (expect (search "No rule gives" (princ-to-string condition)))))
    (expect-equal '(p 1) (proof-fact (explain model '(p 1))))))

(deftest limits-of-explain
    (:suite proofs :claim "The limits on steps hold in EXPLAIN")
  (let* ((model (evaluate (cdr (first *paths*)) (chain 10))) (counter (make-step-counter)))
    (explain model '(path 0 10) :counter counter)
    (let ((steps (step-counter-steps counter)))
      (expect (plusp steps))
      (expect (explain model '(path 0 10) :max-steps steps))
      (expect-signals limit-exceeded (explain model '(path 0 10) :max-steps (1- steps))))))
