;;;; tests/evaluation.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite evaluation :parent all :documentation "What follows from a program and facts.")

(defparameter *strategies* '(:semi-naive :naive) "Both strategies.")

(defparameter *comparisons*
  (list (cons '< (lambda (a b) (string< (princ-to-string a) (princ-to-string b))))
        (cons 'same #'equal) (cons "not" #'not)
        ;; One of few values, so that nothing goes on for ever.
        (cons 'size (lambda (x) (if (integerp x) (mod x 4) 3)))
        (cons 'next (lambda (x) (case x (0 1) (1 2) (2 0) (t x)))))
  "Operators that take any constant.")

(defun program-of (rules)
  "The program of RULES, lists."
  (make-program (mapcar (lambda (r) (parse-rule r :operators *comparisons*)) rules)))

;;; Random programs: few constants and few relations, so that much follows.

(defparameter *relations* '((e 2) (f 1) ("g" 3) (p 2) (q 1) (r 3) (p 1) (z 0))
  "The relations of random programs, with how many arguments they take.")

(defun draw-pattern (prng variables relations)
  "An atom of one of RELATIONS as a list, over VARIABLES and a few constants."
  (destructuring-bind (name arity) (pick relations prng)
    (cons name (loop repeat arity
                     collect (if (and variables (plusp (prng-below prng 6)))
                                 (pick variables prng)
                                 (pick '(0 1 2 "a") prng))))))

(defun draw-ground-fact (prng)
  "A fact as a list."
  (draw-pattern prng '() (subseq *relations* 0 5)))

(defun draw-tests (prng bound)
  "No test or one, as a list, over the variables BOUND."
  (when (and bound (zerop (prng-below prng 3)))
    (let ((test (list (pick '(< same) prng) (pick bound prng) (pick (cons 1 bound) prng))))
      (list (list :when (if (draw (booleans) prng) (list "not" test) test))))))

(defun draw-program-rule (prng)
  "A safe rule as a list. Its tests stand anywhere in the body."
  (let* ((atoms (loop repeat (1+ (prng-below prng 3))
                      collect (draw-pattern prng '(?x ?y ?z ?w) *relations*)))
         (bound (variables-in atoms)) (tests (draw-tests prng bound)))
    (list* :- (draw-pattern prng bound (subseq *relations* 3))
           (if (draw (booleans) prng) (append tests atoms) (append atoms tests)))))

(defparameter *programs*
  (make-generator (lambda (prng) (loop repeat (1+ (prng-below prng 5))
                                       collect (draw-program-rule prng)))
                  "programs, as lists of rules")
  "Random programs.")

(defparameter *facts*
  (make-generator (lambda (prng) (loop repeat (prng-below prng 14) collect (draw-ground-fact prng)))
                  "lists of facts")
  "Random facts.")

(deftest models-are-all-that-follows
    (:suite evaluation :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "Under both strategies, a model has the facts given and all that follows, and no other")
  (with-factors ((rules *programs*) (facts *facts*) (strategy *strategies*))
    (let ((expected (all-that-follows rules facts *comparisons*))
          (model (evaluate (program-of rules) facts :strategy strategy)))
      (observe 'derived (> (length expected) (length (remove-duplicates facts :test #'equal))))
      (expect (same-set-p expected (model-facts model)))
      (expect-equal (length expected) (model-size model)))))

(deftest strategies-agree
    (:suite evaluation :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "Both strategies find the same facts, and the semi-naive one in no more rounds")
  (with-factors ((rules *programs*) (facts *facts*))
    (let ((semi (evaluate (program-of rules) facts))
          (naive (evaluate (program-of rules) facts :strategy :naive)))
      (expect (same-set-p (model-facts naive) (model-facts semi)))
      (expect-equal (model-rounds naive) (model-rounds semi)))))

(defun shuffle (list prng)
  "The elements of LIST in a random order."
  (let ((vector (coerce list 'vector)))
    (loop for i from (1- (length vector)) downto 1
          do (rotatef (aref vector i) (aref vector (prng-below prng (1+ i)))))
    (coerce vector 'list)))

(deftest order-changes-nothing
    (:suite evaluation :trials 300 :evidence (:max-failure-rate 1/100)
     :claim "The order of the rules, of the facts and of the parts of a body changes no model")
  (with-factors ((rules *programs*) (facts *facts*) (strategy *strategies*)
                 (seed (integers 0 1000000)))
    (let* ((prng (make-prng seed))
           (others (shuffle (mapcar (lambda (r) (list* :- (second r) (shuffle (cddr r) prng))) rules)
                            prng)))
      (expect (same-set-p (model-facts (evaluate (program-of rules) facts :strategy strategy))
                          (model-facts (evaluate (program-of others) (shuffle facts prng)
                                                 :strategy strategy)))))))

(deftest no-match-is-found-twice
    (:suite evaluation :trials 300 :evidence (:max-failure-rate 1/100)
     :claim "Semi-naive evaluation finds each match of a body in the model once, and no other")
  (with-factors ((rules *programs*) (facts *facts*))
    (let* ((counts (mapcar #'list rules))
           (counted (loop for rule in rules for count in counts
                          for atoms = (remove :when (cddr rule) :key #'first)
                          collect (let ((count count) (parsed (parse-rule (list* :- (second rule) atoms))))
                                    (setf (cdr count) 0)
                                    (make-rule (rule-head parsed)
                                               (append (rule-body parsed)
                                                       (list (make-guard (lambda ()
                                                                           (incf (cdr count)))
                                                                         '())))))))
           (all (model-facts (evaluate (make-program counted) facts))))
      (loop for (rule . count) in counts
            for atoms = (remove :when (cddr rule) :key #'first)
            do (expect-equal (length (all-matches atoms all '())) count)))))

;;; Known answers

(defparameter *paths*
  (list (cons "left" (program (:- (path ?x ?y) (edge ?x ?y))
                              (:- (path ?x ?z) (path ?x ?y) (edge ?y ?z))))
        (cons "right" (program (:- (path ?x ?y) (edge ?x ?y))
                               (:- (path ?x ?z) (edge ?x ?y) (path ?y ?z))))
        (cons "both" (program (:- (path ?x ?y) (edge ?x ?y))
                              (:- (path ?x ?z) (path ?x ?y) (path ?y ?z)))))
  "Three ways to say what a path is.")

(defun chain (n)
  "N edges in a row."
  (loop for i below n collect (list 'edge i (1+ i))))

(defun ring (n)
  "N edges in a circle."
  (loop for i below n collect (list 'edge i (mod (1+ i) n))))

(defun complete (n)
  "Edges from each of N nodes to each other one."
  (loop for i below n append (loop for j below n unless (= i j) collect (list 'edge i j))))

(defun tree (depth)
  "The edges from each node of a full binary tree to its children, DEPTH levels of them."
  (loop for i from 1 below (expt 2 depth) append (list (list 'edge i (* 2 i))
                                                       (list 'edge i (1+ (* 2 i))))))

(defun path-count (program edges strategy)
  "How many paths PROGRAM finds in EDGES."
  (count 'path (model-facts (evaluate program edges :strategy strategy)) :key #'first))

(deftest closures-with-known-sizes
    (:suite evaluation
     :claim "The number of paths in chains, rings, complete graphs and trees is what the formula says")
  (dolist (strategy *strategies*)
    (loop for (name . program) in *paths*
          do (flet ((check (edges count)
                      (expect-equal count (path-count program edges strategy)
                                    :description (format nil "~A ~A ~A" name strategy edges))))
               (dolist (n '(0 1 2 7 12))
                 (check (chain n) (/ (* n (1+ n)) 2)))
               (dolist (n '(1 2 6 10)) (check (ring n) (* n n)))
               (dolist (n '(2 3 6)) (check (complete n) (* n n)))
               ;; A node at depth k has k ancestors.
               (dolist (d '(1 3 4))
                 (check (tree d) (loop for k from 1 to d sum (* k (expt 2 k)))))))))

(deftest a-large-closure
    (:suite evaluation :claim "A chain of 300 edges has 45150 paths")
  (expect-equal 45150 (path-count (cdr (first *paths*)) (chain 300) :semi-naive)))

(deftest same-generation
    (:suite evaluation :claim "In a full binary tree, a node is of the same generation as those of its depth")
  (let ((program (program (:- (same ?x ?x) (edge ?x ?y))
                          (:- (same ?x ?y) (edge ?a ?x) (same ?a ?b) (edge ?b ?y)))))
    (dolist (strategy *strategies*)
      (let ((facts (model-facts (evaluate program (tree 4) :strategy strategy))))
        (expect-equal (+ 1 4 16 64 256) (count 'same facts :key #'first))))))

(deftest steps-by-the-rules-of-biscuit
    (:suite evaluation
     :claim "Naive evaluation takes the 18 steps that Biscuit's specification counts for its example")
  ;; Section "Steps in rule evaluation": three facts of a, two of b, c($x) <- a($x), b($x).
  (let ((model (evaluate (program (:- (c ?x) (a ?x) (b ?x)))
                         '((a 1) (a 2) (a 3) (b 1) (b 2)) :strategy :naive)))
    (expect-equal 18 (model-steps model))
    (expect-equal 2 (model-rounds model))))

(deftest steps-of-naive-evaluation
    (:suite evaluation :trials 100
     :claim "Naive evaluation takes a step for each fact of a relation, for each match of the atoms before")
  (with-factors ((rules *programs*) (facts *facts*))
    (let ((steps 0) (known (remove-duplicates facts :test #'equal)))
      (loop
        (dolist (rule rules)
          (loop with atoms = (remove :when (cddr rule) :key #'first)
                for i from 0 below (length atoms)
                for (name . arguments) = (nth i atoms)
                do (incf steps (* (length (all-matches (subseq atoms 0 i) known '()))
                                  (count-if (lambda (f) (and (equal (first f) name)
                                                             (= (length (rest f)) (length arguments))))
                                            known)))))
        (let ((more (remove-duplicates
                     (append (loop for r in rules append (consequences r known *comparisons*)) known)
                     :test #'equal)))
          (when (= (length more) (length known)) (return))
          (setf known more)))
      (expect-equal steps (model-steps (evaluate (program-of rules) facts :strategy :naive))))))

;;; What a model holds

(deftest facts-in-order
    (:suite evaluation :claim "MAP-FACTS gives the facts in the order found, as lists the caller may change")
  (let ((model (evaluate (program ("likes" "Ada" "tea") (:- (glad ?x) ("likes" ?x ?y)))
                         '((person "Ben") (raining) (person "Ada") (person "Ben")))))
    (let ((facts '((person "Ben") (raining) (person "Ada") ("likes" "Ada" "tea") (glad "Ada"))))
      (expect-equal facts (model-facts model))
      (map-facts (lambda (relation arguments tag) (declare (ignore relation tag))
                   (when arguments (setf (first arguments) :changed)))
                 model)
      (expect-equal facts (model-facts model))))
  (expect-equal nil (map-facts #'list (evaluate (program) '()))))

(deftest what-names-a-relation
    (:suite evaluation
     :claim "Relations with another name, a string or a symbol, or another number of arguments are others")
  (let ((facts '((p 1) (p 1 1) ("p" 1) ("P" 1) (p) (q 1))))
    (dolist (strategy *strategies*)
      (expect (same-set-p (append facts '((found 1)))
                          (model-facts (evaluate (program (:- (found ?x) ("p" ?x))) facts
                                                 :strategy strategy)))))))

(deftest what-a-constant-may-be
    (:suite evaluation :claim "Constants of every kind, and of a class of the caller, join by their keys")
  (dolist (strategy *strategies*)
    (dolist (description *descriptions*)
      (let ((facts (model-facts (evaluate (program (:- (both ?x) (a ?x) (b ?x)))
                                          (append (list (list 'a (fresh description)))
                                                  (loop for d in *descriptions*
                                                        collect (list 'b (fresh d))))
                                          :strategy strategy))))
        (expect-equal (list (term-key (fresh description)))
                      (loop for (relation argument) in facts
                            when (eq relation 'both) collect (term-key argument)))))))

(deftest evaluating-changes-nothing
    (:suite evaluation :claim "Evaluating a program again, or with other facts, gives what it gave alone")
  (let* ((program (cdr (first *paths*))) (facts (chain 4)) (copy (copy-tree facts))
         (first (model-facts (evaluate program facts))))
    (evaluate program (ring 5))
    (expect-equal copy facts)
    (expect-equal first (model-facts (evaluate program facts)))
    (expect-equal 2 (length (program-rules program)))))

(deftest models-tell-what-they-are
    (:suite evaluation :claim "A model gives its program, strategy, size, rounds and steps")
  (let* ((program (cdr (first *paths*))) (model (evaluate program (chain 3) :strategy :naive)))
    (expect (eq program (model-program model)))
    (expect-equal :naive (model-strategy model))
    (expect-equal :semi-naive (model-strategy (evaluate program '())))
    (expect-equal 9 (model-size model))
    (expect-equal 4 (model-rounds model))
    (expect-equal 0 (model-steps (evaluate program '())))
    (expect (search "9 facts" (princ-to-string model)))))

;;; Errors

(defun call-counting-guard (error-at)
  "A guard over ?x that signals a SIMPLE-ERROR the ERROR-AT-th time it is called."
  (let ((calls 0))
    (make-guard (lambda (x) (declare (ignore x))
                  (when (= (incf calls) error-at) (error "on purpose")) t)
                (list (make-logic-variable '?x)))))

(deftest errors-of-guards-come-through
    (:suite evaluation
     :claim "An error in a guard ends the evaluation as it is, and is never taken for no match")
  (dolist (strategy *strategies*)
    (loop for at from 1 to 3
          for program = (make-program (list (parse-rule (list :- '(q ?x) '(p ?x)
                                                              (call-counting-guard at)))))
          do (expect-signals simple-error
                             (evaluate program '((p 1) (p 2) (p 3)) :strategy strategy)))))

(deftest guards-see-complete-matches-alone
    (:suite evaluation
     :claim "A guard is called for matches of all the atoms alone, wherever it stands in the body")
  (dolist (strategy *strategies*)
    (let* ((seen '())
           (guard (make-guard (lambda (x) (push x seen) t) (list (make-logic-variable '?x)))))
      (evaluate (make-program (list (parse-rule (list :- '(r ?x) guard '(p ?x) '(q ?x)))))
                '((p 1) (p 2) (p 3) (q 3) (q 4)) :strategy strategy)
      (expect-equal '(3) (remove-duplicates seen)))))

(deftest guards-of-every-size
    (:suite evaluation :claim "A guard gets the values of its variables in order, for none up to four")
  (dolist (strategy *strategies*)
    (loop for count from 0 to 4
          for variables = (subseq '(?a ?b ?c ?d) 0 count)
          do (let* ((seen nil)
                    (guard (make-guard (lambda (&rest values) (setf seen values) t)
                                       (mapcar #'make-logic-variable (reverse variables)))))
               (evaluate (make-program (list (parse-rule (list :- '(r) '(p ?a ?b ?c ?d) guard))))
                         '((p 1 2 3 4)) :strategy strategy)
               (expect-equal (reverse (subseq '(1 2 3 4) 0 count)) seen)))))

(deftest rules-without-atoms
    (:suite evaluation :claim "A rule whose body has tests alone gives its head where they pass")
  (dolist (strategy *strategies*)
    (expect-equal '((yes 1)) (model-facts (evaluate (program (:- (yes 1) (:when t))
                                                             (:- (no 1) (:when nil)))
                                                    '() :strategy strategy)))))

(deftest arguments-of-evaluate
    (:suite evaluation :claim "EVALUATE refuses arguments of the wrong type, and facts that are none")
  (let ((program (program (p 1))))
    (expect-signals argument-error (evaluate '((p 1)) '()))
    (expect-signals argument-error (evaluate program 3))
    (expect-signals argument-error (evaluate program '() :strategy :fast))
    (expect-signals argument-error (evaluate program '() :max-steps -1))
    (expect-signals argument-error (evaluate program '() :max-facts 1.5))
    (expect-signals argument-error (evaluate program '() :max-rounds "3"))
    (expect-signals argument-error (evaluate program '() :max-seconds -1))
    (expect-signals argument-error (map-facts 'list (evaluate program '())))
    (expect-signals argument-error (map-facts #'list program))
    (expect-signals malformed-rule (evaluate program '((p ?x))))
    (expect-signals malformed-rule (evaluate program '(p)))
    (expect-signals malformed-rule
                    (evaluate program (list (make-atom 'p (list (make-logic-variable '?x))))))
    (expect-signals no-term-key (evaluate program (list (list 'p (vector 1)))))
    (expect-equal '((p 2) (p 1)) (model-facts (evaluate program (list (make-atom 'p '(2))))))))

;;; Limits

(defun exceeded (kind function)
  "The LIMIT-EXCEEDED for KIND that calling FUNCTION signals, or what else comes of it."
  (handler-case (progn (funcall function) :a-value)
    (limit-exceeded (condition)
      (if (eq kind (limit-exceeded-kind condition)) condition :another-kind))))

(deftest limits-hold-exactly
    (:suite evaluation :trials 200 :evidence (:max-failure-rate 1/60)
     :claim "A limit on steps, facts or rounds lets through what is needed and no less")
  (with-factors ((rules *programs*) (facts *facts*) (strategy *strategies*))
    (let* ((program (program-of rules)) (free (evaluate program facts :strategy strategy)))
      (loop for (kind key needed) in (list (list :steps :max-steps (model-steps free))
                                           (list :facts :max-facts (model-size free))
                                           (list :rounds :max-rounds (model-rounds free)))
            do (flet ((run (limit)
                        (evaluate program facts :strategy strategy key limit)))
                 (expect-equal (model-size free) (model-size (run needed)))
                 (when (plusp needed)
                   (let* ((limit (1- needed)) (condition (exceeded kind (lambda () (run limit)))))
                     (expect (typep condition 'limit-exceeded))
                     (when (typep condition 'limit-exceeded)
                       (expect-equal limit (limit-exceeded-limit condition))
                       (expect-equal needed (limit-exceeded-reached condition))
                       (expect (search "limit" (princ-to-string condition)))))))))))

(defun wait-a-moment (seconds)
  "Keep busy for SECONDS, and return true."
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        until (> (get-internal-real-time) end))
  t)

(deftest a-limit-on-time
    (:suite evaluation :claim "A limit on time stops an evaluation that takes longer, and no other")
  (dolist (strategy *strategies*)
    (let ((slow (program (:- (q ?x) (p ?x) (:when (wait-a-moment 1/20))))))
      (let ((condition (exceeded :seconds (lambda () (evaluate slow '((p 1)) :strategy strategy
                                                                             :max-seconds 1/100)))))
        (expect (typep condition 'limit-exceeded))
        (when (typep condition 'limit-exceeded) (expect (> (limit-exceeded-reached condition) 1/100))))
      (expect (typep (evaluate slow '((p 1)) :strategy strategy :max-seconds 1000) 'model)))
    ;; Many steps in one round.
    (let ((condition (exceeded :seconds
                               (lambda ()
                                 (evaluate (program (:- (r ?x) (p ?x) (:when (wait-a-moment 1/50)))
                                                    (:- (q) (p ?a) (p ?b) (:when nil)))
                                           (loop for i below 100 collect (list 'p i))
                                           :strategy strategy :max-seconds 1/100 :max-rounds 1)))))
      (expect (typep condition 'limit-exceeded)))))

(deftest no-limits
    (:suite evaluation :claim "With every limit NIL, an evaluation ends as it does with the usual ones")
  (dolist (strategy *strategies*)
    (expect-equal 55 (path-count (cdr (first *paths*)) (chain 10) strategy))
    (expect-equal 65 (model-size (evaluate (cdr (first *paths*)) (chain 10) :strategy strategy
                                           :max-steps nil :max-facts nil :max-rounds nil
                                           :max-seconds nil)))))
