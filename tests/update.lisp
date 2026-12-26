;;;; tests/update.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite updates :parent all :documentation "A new model from an old one.")

(defparameter *changes*
  (make-generator (lambda (prng)
                    (loop repeat (1+ (prng-below prng 3))
                          collect (list (loop repeat (prng-below prng 4) collect (draw-ground-fact prng))
                                        (loop repeat (prng-below prng 5) collect (prng-below prng 14)))))
                  "lists of changes, each some facts to add and the places of some to remove")
  "Random changes, one after another.")

(defun facts-after (facts add remove)
  "FACTS without those in REMOVE and with those in ADD."
  (append (set-difference facts (set-difference remove add :test #'equal) :test #'equal) add))

(defun check-changes (evaluate update facts changes contents)
  "Expect that UPDATE, a function of a model and facts to add and remove, gives a model with the
CONTENTS of one that EVALUATE makes of all the facts then, for each of CHANGES, one after another."
  (let ((model (funcall evaluate facts)))
    (loop for (add places) in changes
          for remove = (loop for i in places when (nth i facts) collect (nth i facts))
          do (let ((before (funcall contents model))
                   (new (funcall update model add remove)))
               (setf facts (facts-after facts add remove))
               (let ((expected (funcall contents (funcall evaluate facts))))
                 (expect (same-set-p expected (funcall contents new)))
                 (expect-equal (length expected) (model-size new))
                 (expect-equal before (funcall contents model)))
               (setf model new)))
    model))

(deftest updates-agree-with-evaluation
    (:suite updates :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "After facts are added and removed, UPDATE gives what evaluating again would")
  (with-factors ((rules *programs*) (facts *facts*) (changes *changes*) (strategy *strategies*))
    (let ((program (program-of rules)))
      (check-changes (lambda (facts) (evaluate program facts :strategy strategy))
                     (lambda (model add remove) (update model :add add :remove remove))
                     facts changes #'model-facts))))

(deftest updates-with-every-element
    (:suite updates :trials 800 :evidence (:max-failure-rate 1/200)
     :claim "The same holds with negations, computations and aggregates, unless there is an error")
  (with-factors ((rules *full-programs*) (facts *facts*) (changes *changes*))
    (let ((program (program-of rules)))
      (handler-case
          (check-changes (lambda (facts) (evaluate program facts))
                         (lambda (model add remove) (update model :add add :remove remove))
                         facts changes #'model-facts)
        (argument-error ())))))

(deftest updates-in-chains-of-negations
    (:suite updates :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "The same holds for programs where much depends on what isn't there")
  (with-factors ((rules (make-generator
                         (lambda (prng)
                           (loop for rules = (draw-dependent-rules prng)
                                 unless (eq :none (levels-of rules)) return rules))
                         "programs with strata, over relations without arguments"))
                 (first (integers 0 255)) (second (integers 0 255)))
    (flet ((facts (bits) (loop for name in '(a b c d e f g h) for i from 0
                               when (logbitp i bits) collect (list name))))
      (let* ((program (program-of rules)) (model (evaluate program (facts first))))
        (expect (same-set-p (model-facts (evaluate program (facts second)))
                            (model-facts (update model :add (facts second) :remove (facts first)))))))))

(deftest updates-with-tags
    (:suite updates :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "The same holds with tags")
  (with-factors ((rules *tagged-full-programs*) (facts *tagged-facts*) (changes *changes*)
                 (tags (list-of (integers 0 2) :min-length 12 :max-length 12)))
    (let ((changes (loop for (add places) in changes
                         collect (list (loop for fact in add for tag in tags
                                             collect (cons (ash 1 tag) fact))
                                       places))))
      (handler-case
          (check-changes (lambda (facts) (run-tagged rules facts))
                         (lambda (model add remove)
                           (update model :add (mapcar #'fact-object add)
                                         :remove (mapcar #'fact-object remove)))
                         facts changes #'tagged-facts)
        (argument-error ())))))

(deftest facts-of-updated-models-have-proofs
    (:suite updates :trials 300 :evidence (:max-failure-rate 1/90)
     :claim "Every fact of an updated model has a proof, and every one given is given in it")
  (with-factors ((rules *full-programs*) (facts *facts*) (changes *changes*))
    (handler-case
        (let* ((program (program-of rules))
               (model (loop with model = (evaluate program facts)
                            for (add places) in changes
                            for remove = (loop for i in places when (nth i facts) collect (nth i facts))
                            do (setf model (update model :add add :remove remove)
                                     facts (facts-after facts add remove))
                            finally (return model)))
               (all (mapcar (lambda (f) (cons nil f)) (model-facts model))))
          (loop for (nil . fact) in all
                for proof = (explain model fact)
                do (expect-equal '() (proof-errors proof (mapcar (lambda (f) (cons nil f)) facts) all
                                                   :rule-key #'no-tag))
                   (expect-equal (and (member fact facts :test #'equal) t)
                                 (null (proof-rule proof)))))
      (argument-error ()))))

(deftest updates-by-hand
    (:suite updates :claim "Facts of the program stay, what still follows stays, and the last word is ADD")
  (let ((model (evaluate (program (p 1) (:- (q ?x) (p ?x)) (:- (q ?x) (r ?x))) '((p 2) (r 2) (p 3)))))
    (flet ((after (&rest options) (model-facts (apply #'update model options))))
      (expect-equal (model-facts model) (after))
      (expect (same-set-p '((p 1) (p 3) (r 2) (q 1) (q 2) (q 3))
                          (after :remove '((p 1) (p 2) (q 1) (q 3) (p 9) (unknown)))))
      (expect (same-set-p '((p 1) (p 2) (p 3) (p 4) (r 2) (q 1) (q 2) (q 3) (q 4))
                          (after :remove '((p 2) (p 4)) :add '((p 2) (p 4) (p 4)))))
      ;; A fact that followed is now given too, and stays when its reason goes.
      (expect (same-set-p '((p 1) (r 2) (q 1) (q 2) (q 3))
                          (model-facts (update (update model :add '((q 3))) :remove '((p 2) (p 3)))))))
    (expect (same-set-p '((p 1) (p 2) (p 3) (r 2) (q 1) (q 2) (q 3)) (model-facts model)))
    (expect (eq (model-program model) (model-program (update model))))
    (expect-equal :semi-naive
                  (model-strategy (update (evaluate (program) '() :strategy :naive))))))

(deftest an-update-leaves-the-old-model-alone
    (:suite updates :claim "UPDATE adds no constant and no index to the model it starts from")
  (let* ((model (evaluate (program (:- (r ?x ?z) (e ?x ?y) (e ?y ?z)) (:- (s ?y) (r ?x ?y) (f ?x)))
                          '((e 1 2) (e 2 3) (e 3 4) (f 1)) :strategy :naive))
         (constants (cl-datalog::%model-constants model))
         (count (cl-datalog::%constants-count constants)))
    (update model :add '((e 4 5) (f 9)) :remove '((e 1 2) (f 1)))
    (expect-equal count (cl-datalog::%constants-count constants))
    (loop for relation being the hash-values of (cl-datalog::%model-relations model)
          do (expect-equal '() (cl-datalog::%relation-indexes relation)))))

(deftest one-atom-in-two-places
    (:suite updates :claim "With tags, a match of two facts goes with either, also if one object is both atoms")
  (let* ((x (make-logic-variable "x")) (atom (make-atom 'p (list x)))
         (rule (make-rule (make-atom 'h (list x)) (list atom atom) :tag 8 :scope 7))
         (facts '((1 p 1) (2 p 1))))
    (flet ((facts-of (facts) (tagged-facts (evaluate-tagged (list rule) (mapcar #'fact-object facts)))))
      (loop for (gone left) in (list facts (reverse facts))
            do (expect (same-set-p (facts-of (list left))
                                   (tagged-facts
                                    (update (evaluate-tagged (list rule) (mapcar #'fact-object facts))
                                            :remove (list (fact-object gone))))))))))

(deftest found-again-though-its-rule-does-not-see-it
    (:suite updates :claim "What follows again is found, though the rule doesn't trust its own tag")
  (let ((model (run-tagged '((1 2 (:- (h ?x) (p ?x))) (1 2 (:- (h ?x) (q ?x))))
                           '((2 p 1) (2 q 1)))))
    (expect (same-set-p '((2 p 1) (3 h 1))
                        (tagged-facts (update model :remove (list (fact-object '(2 q 1)))))))))

(deftest small-changes-take-few-steps
    (:suite updates :claim "Adding or removing an edge at the end of a chain takes a small part of the steps")
  (let* ((program (cdr (first *paths*))) (model (evaluate program (chain 200)))
         (longer (update model :add '((edge 200 201))))
         (shorter (update longer :remove '((edge 200 201)))))
    (expect-equal (+ 201 (/ (* 201 202) 2)) (model-size longer))
    (expect (same-set-p (model-facts model) (model-facts shorter)))
    (expect (< (model-steps longer) (/ (model-steps model) 20)))
    (expect (< (model-steps shorter) (/ (model-steps model) 20)))
    (expect-equal 0 (model-steps (update model)))))

(deftest what-update-refuses
    (:suite updates :claim "UPDATE refuses wrong facts and arguments, and its limits hold for the whole call")
  (let ((model (evaluate (cdr (first *paths*)) (chain 10))))
    (expect-signals argument-error (update '()))
    (expect-signals argument-error (update model :add 3))
    (expect-signals argument-error (update model :remove '((p 1) . 2)))
    (expect-signals argument-error (update model :add (list (parse-rule '(edge 1 2) :tag 1))))
    (expect-signals argument-error (update model :max-facts 1.5))
    (expect-signals argument-error (update model :max-rounds -1))
    (expect-signals malformed-rule (update model :add '((edge ?x 1))))
    (expect-signals malformed-rule (update model :remove '((edge ?x 1))))
    (flet ((change (&rest options)
             (lambda () (apply #'update model :add '((edge 10 11)) :remove '((edge 0 1)) options))))
      (let* ((new (funcall (change))) (steps (model-steps new)) (size (model-size new))
             (rounds (model-rounds new)))
        (expect-equal (+ 10 55) size)
        (loop for (kind key needed) in (list (list :steps :max-steps steps)
                                             (list :facts :max-facts size)
                                             (list :rounds :max-rounds rounds))
              do (expect-equal size (model-size (funcall (change key needed))))
                 (expect (typep (exceeded kind (change key (1- needed))) 'limit-exceeded)))
        (expect (typep (exceeded :facts (lambda () (update model :max-facts 3))) 'limit-exceeded))))))
