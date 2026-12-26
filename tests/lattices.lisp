;;;; tests/lattices.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite lattices :parent all :documentation "Relations with one value for each key.")

;;; The second evaluator, with values that are joined. It takes the strata from the caller.

(defun join-facts (facts joins)
  "FACTS, each once, with one fact for each key of the relations in JOINS, a list of lists of a name,
a number of arguments and a function."
  (let ((values (make-hash-table :test 'equal)) (others '()))
    (dolist (fact facts)
      (let ((join (third (find (relation-of fact) joins :test #'equal
                                                        :key (lambda (j) (subseq j 0 2))))))
        (if join
            (let ((key (butlast fact)) (value (first (last fact))))
              (setf (gethash key values)
                    (if (nth-value 1 (gethash key values))
                        (funcall join (gethash key values) value)
                        value)))
            (push fact others))))
    (append (loop for key being the hash-keys of values using (hash-value value)
                  collect (append key (list value)))
            (remove-duplicates others :test #'equal))))

(defun all-by-joining (strata facts joins operators)
  "FACTS and all that follows from them by STRATA, lists of rules, in order."
  (dolist (rules strata facts)
    (loop for more = (join-facts (append facts (loop for rule in rules
                                                     append (consequences rule facts operators)))
                                 joins)
          until (same-set-p more (join-facts facts joins))
          do (setf facts more)
          finally (setf facts more))))

;;; Random programs. Each of these joins the numbers from 0 to 7, with a function that is
;;; monotone in both of its arguments, and a test that stays true when its first one is raised.

(defparameter *joins*
  (list (list #'min (lambda (a b) (min 7 (+ a b))) (lambda (a b) (<= a b)))
        (list #'max (lambda (a b) (min 7 (+ a b))) (lambda (a b) (>= a b)))
        (list #'logior #'logior (lambda (a b) (logtest a (1+ b))))
        (list #'logand #'logand (lambda (a b) (not (logtest a (1+ b))))))
  "Lists of a join, a function and a test.")

(defparameter *joined-rules*
  '((:- (d ?x ?w) (e ?x ?y ?w))
    (:- (d ?x ?v) (e ?x ?y ?w) (d ?y ?u) (:let ?v (f ?u ?w)))
    (:- (d ?y ?u) (e ?x ?y ?w) (d ?x ?u))
    (:- (ok ?x) (d ?x ?u) (:when (good ?u 3)))
    (:- (ok ?x) (e ?x ?y ?w) (ok ?y))
    (:- (d ?x ?w) (ok ?y) (e ?x ?y ?w))
    (:- (d ?x ?v) (:let ?v (f ?u ?t)) (d ?y ?u) (e ?x ?y ?w) (c ?x ?t))
    (:- (c ?x ?v) (d ?x ?u) (:let ?t (f ?u 1)) (e ?x ?y ?w) (:let ?v (f ?t ?w)))
    (:- (c ?x ?u) (d ?x ?u) (:when (good ?u 5)))
    (:- (whole ?u) (d ?x ?u))
    (:- (d 3 ?u) (d ?x ?u) (ok ?x))
    (d 0 2) (c 1 6))
  "Rules in which values are joined while rules use them. The relations d, c and whole have a
lattice.")

(defparameter *rules-of-final-values*
  '((:- (copy ?x ?u) (d ?x ?u))
    (:- (number ?n) (:count ?n (d ?x ?u)))
    (:- (least ?m) (:min ?m ?u (c ?x ?u)))
    (:- (not-ok ?x) (e ?x ?y ?w) (not (ok ?x)))
    (:- (absent ?x) (e ?x ?y ?w) (not (d ?x ?w)))
    (:- (same ?x ?y) (d ?x ?u) (c ?y ?u))
    (:- (three ?x) (d ?x 3))
    (:- (far ?x ?v) (d ?x ?u) (:let ?v (f ?u 1)))
    (:- (equal ?x) (d ?x ?u) (:let ?u (f 1 1)))
    (:- (key ?u ?x) (d ?x ?u))
    (:- (again ?x ?y) (d ?x ?u) (e ?u ?y ?w)))
  "Rules that need the values that are joined to be final. The relation key has a lattice.")

(defparameter *joined-programs*
  (make-generator
   (lambda (prng)
     (flet ((some-of (rules odds) (remove-if-not (lambda (r) (declare (ignore r))
                                                   (zerop (prng-below prng odds)))
                                                 rules)))
       (list (pick *joins* prng)
             (or (shuffle (some-of *joined-rules* 2) prng) (list '(d 0 1)))
             (some-of *rules-of-final-values* 3))))
   "lists of a join with its functions, rules that join and rules that need final values")
  "Random programs with lattices.")

(defparameter *joined-facts*
  (make-generator
   (lambda (prng)
     (flet ((node () (prng-below prng 4)) (value () (prng-below prng 8)))
       (loop repeat (prng-below prng 10)
             collect (case (prng-below prng 6)
                       (0 (list 'd (node) (value)))
                       (1 (if (draw (booleans) prng) (list 'ok (node)) (list 'c (node) (value))))
                       (t (list 'e (node) (node) (value)))))))
   "facts for programs with lattices")
  "Random facts.")

(defun operators-of (join)
  "The operators for a program with JOIN, one of *JOINS*."
  (list (cons 'f (second join)) (cons 'good (third join))))

(defun joined-relations (join)
  "The relations with a lattice in the random programs, each with the join of JOIN."
  (loop for (name arity) in '((d 2) (c 2) (whole 1) (key 2)) collect (list name arity (first join))))

(defun joined-program (parts)
  "The program of PARTS, drawn from *JOINED-PROGRAMS*."
  (destructuring-bind (join . strata) parts
    (make-program (loop for rule in (apply #'append strata)
                        collect (parse-rule rule :operators (operators-of join)))
                  :lattices (loop for (name arity function) in (joined-relations join)
                                  collect (list name arity (make-lattice function :finite-height t))))))

(deftest models-with-lattices
    (:suite lattices :trials 1000 :evidence (:max-failure-rate 1/250)
     :claim "With lattices, under both strategies, a model has one value for each key: the join of all")
  (with-factors ((parts *joined-programs*) (facts *joined-facts*) (strategy *strategies*))
    ;; Without a limit, a mistake that keeps the last value would never end.
    (let ((model (evaluate (joined-program parts) facts :strategy strategy :max-steps 20000))
          (expected (all-by-joining (rest parts) facts (joined-relations (first parts))
                                    (operators-of (first parts)))))
      (expect (same-set-p expected (model-facts model)))
      (expect-equal (length expected) (model-size model)))))

(deftest updates-with-lattices
    (:suite lattices :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "UPDATE agrees with evaluating again where there are lattices")
  (with-factors ((parts *joined-programs*) (facts *joined-facts*) (more *joined-facts*)
                 (places (list-of (integers 0 9) :min-length 0 :max-length 5)))
    (let ((program (joined-program parts)))
      (check-changes (lambda (facts) (evaluate program facts))
                     (lambda (model add remove) (update model :add add :remove remove))
                     facts (list (list more places) (list (reverse more) places) (list '() '(0 1)))
                     #'model-facts))))

(deftest questions-with-lattices
    (:suite lattices :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "ASK agrees with ANSWERS where there are lattices")
  (with-factors ((parts *joined-programs*) (facts *joined-facts*)
                 (pattern '((d 1 ?v) (d ?x ?v) (d ?x 3) (d 2 5) (c 0 ?v) (ok 1) (ok ?x) (whole ?v)
                            (copy 1 ?v) (number ?n) (not-ok 2) (same 1 ?y) (three ?x) (far 1 ?v)
                            (key ?u ?x) (key 3 ?x) (again 1 ?y) (e 1 ?y ?w))))
    (let ((program (joined-program parts)))
      (expect (same-set-p (answers (evaluate program facts) pattern) (asked program facts pattern))))))

(deftest proofs-with-lattices
    (:suite lattices :trials 500 :evidence (:max-failure-rate 1/120)
     :claim "Every fact has a proof where there are lattices, also after an update")
  (with-factors ((parts *joined-programs*) (facts *joined-facts*) (more *joined-facts*)
                 (updated (booleans)))
    (let* ((program (joined-program parts))
           (model (if updated
                      (update (evaluate program facts) :add more :remove facts)
                      (evaluate program (append facts more))))
           (given (append (if updated '() facts) more
                          (loop for rule in (program-rules program)
                                unless (rule-body rule) collect (rest (part-as-list rule)))))
           (all (model-facts model)))
      (flet ((untagged (facts) (mapcar (lambda (f) (cons nil f)) facts)))
        (loop for fact in all
              for proof = (explain model fact)
              do (expect-equal fact (proof-fact proof))
                 (expect-equal '() (proof-errors proof (untagged (mapcar #'list-of-rule given))
                                                 (untagged all) :rule-key #'no-tag
                                                 :operators (operators-of (first parts)))))))))

(defun list-of-rule (item)
  "The fact ITEM, a list, or a list of one."
  (if (consp (first item)) (first item) item))

;;; Known answers

(defun distances (edges)
  "The length of the shortest way between each two nodes of EDGES that has one, by the algorithm of
Floyd and Warshall, as facts."
  (let ((nodes (remove-duplicates (loop for (nil a b) in edges append (list a b))))
        (lengths (make-hash-table :test 'equal)))
    (flet ((shorten (a b length)
             (let ((old (gethash (list a b) lengths)))
               (when (or (null old) (< length old)) (setf (gethash (list a b) lengths) length)))))
      (loop for (nil a b length) in edges do (shorten a b length))
      (dolist (k nodes)
        (dolist (a nodes)
          (dolist (b nodes)
            (let ((first (gethash (list a k) lengths)) (second (gethash (list k b) lengths)))
              (when (and first second) (shorten a b (+ first second))))))))
    (loop for (a b) being the hash-keys of lengths using (hash-value length)
          collect (list 'distance a b length))))

(defparameter *distance*
  (program
    (:lattice (distance ?from ?to ?length) (make-lattice #'min :finite-height t))
    (:- (distance ?x ?y ?n) (edge ?x ?y ?n))
    (:- (distance ?x ?z ?n) (distance ?x ?y ?a) (edge ?y ?z ?b) (:let ?n (+ ?a ?b))))
  "The shortest way from one node to another.")

(deftest shortest-ways
    (:suite lattices :trials 300 :evidence (:max-failure-rate 1/90)
     :claim "The least of all lengths is what the algorithm of Floyd and Warshall finds")
  (with-factors ((edges (make-generator
                         (lambda (prng)
                           (loop repeat (prng-below prng 16)
                                 collect (list 'edge (prng-below prng 6) (prng-below prng 6)
                                               (1+ (prng-below prng 9)))))
                         "edges with a length"))
                 (strategy *strategies*))
    (let ((model (evaluate *distance* edges :strategy strategy :max-steps 20000)) (distances (distances edges)))
      (expect (same-set-p distances
                          (remove 'edge (model-facts model) :key #'first)))
      (expect (same-set-p (loop for (nil a b n) in distances when (eql a 2) collect (list a b n))
                          (asked *distance* edges '(distance 2 ?to ?n)))))))

(deftest two-elements-are-plain-reachability
    (:suite lattices :trials 200 :evidence (:max-failure-rate 1/60)
     :claim "With the lattice of two elements from hyperlattices, a relation is what it is without one")
  (with-factors ((facts *facts*))
    (let* ((two (cl-datalog/lattices:lattice-of (hyperlattices:chain-lattice 2)))
           (joined (program (:lattice (path ?x ?y ?true) two)
                            (:- (path ?x ?y 1) (e ?x ?y))
                            (:- (path ?x ?z ?t) (path ?x ?y ?t) (e ?y ?z))))
           (plain (program (:- (path ?x ?y) (e ?x ?y)) (:- (path ?x ?z) (path ?x ?y) (e ?y ?z)))))
      (expect (lattice-finite-height-p two))
      (expect (same-set-p (loop for a in (answers (evaluate plain facts) '(path ?x ?y))
                                collect (append a (list 1)))
                          (answers (evaluate joined facts) '(path ?x ?y ?t)))))))

(deftest lattices-from-hyperlattices
    (:suite lattices :claim "LATTICE-OF takes every lattice of hyperlattices, and no type whose join is a set")
  (flet ((height-known-p (structure) (lattice-finite-height-p (cl-datalog/lattices:lattice-of structure)))
         (joined (structure a b)
           (funcall (lattice-join (cl-datalog/lattices:lattice-of structure)) a b)))
    (expect-equal 5 (joined (hyperlattices:boolean-lattice 3) 1 4))
    (expect-equal :top (joined (hyperlattices:diamond-lattice) :a :b))
    (expect (height-known-p (hyperlattices:diamond-lattice)))
    ;; This one has infinitely many elements.
    (expect (height-known-p (hyperlattices:make-projection-lattice 2)))
    (expect-signals argument-error
                    (cl-datalog/lattices:lattice-of
                     (hyperlattices:upset-hyperlattice (hyperlattices:chain-lattice 3))))
    (expect-signals argument-error (cl-datalog/lattices:lattice-of #'max))
    ;; An element that isn't one of the lattice comes from a fact.
    (expect-signals hyperlattices:not-an-element
                    (let ((lattice (cl-datalog/lattices:lattice-of (hyperlattices:chain-lattice 3))))
                      (evaluate (program (:lattice (p ?x) lattice) (p 1)) '((p 7)))))))

;;; What is refused

(deftest values-that-must-be-final
    (:suite lattices
     :claim "A rule may use a value that can still be raised only to add to what it gives")
  (flet ((refused (&rest rules)
           (signaled 'unstratifiable-program
                     (lambda ()
                       (make-program (loop for rule in rules
                                           collect (parse-rule rule :operators (list (cons 'f #'+)
                                                                                     (cons 'ok #'<))))
                                     :lattices (list (list 'd 2 (make-lattice #'max))
                                                     (list 'c 2 (make-lattice #'max))))))))
    (let ((back '(:- (d ?x 1) (p ?x))))
      (expect (not (refused back '(:- (p ?x) (d ?x ?u)))))
      (expect (not (refused back '(:- (p ?x) (d ?x ?u) (:when (ok ?u 3))))))
      (expect (not (refused back '(:- (p ?x) (d ?x ?u) (:let ?v (f ?u 1)) (:when (ok ?v 3))))))
      (expect (not (refused '(:- (d ?x ?v) (d ?x ?u) (d ?y ?w) (:let ?v (f ?u ?w))))))
      (expect (not (refused '(:- (d ?x ?u) (c ?x ?u)) '(:- (c ?y ?u) (d ?x ?u) (e ?x ?y)))))
      ;; As an argument of a relation without a lattice, or as a key.
      (expect (refused '(:- (d ?x 1) (q ?x ?y)) '(:- (q ?x ?u) (d ?x ?u))))
      (expect (refused '(:- (d ?u ?x) (d ?x ?u))))
      (expect (refused '(:- (d ?u ?u) (d ?x ?u))))
      (expect (refused '(:- (d ?v ?x) (d ?x ?u) (:let ?v (f ?u 1)))))
      ;; Compared with something.
      (expect (refused back '(:- (p ?x) (d ?x 3))))
      (expect (refused back '(:- (p ?x) (d ?x ?x))))
      (expect (refused back '(:- (p ?x) (d ?x ?u) (d ?y ?u) (e ?x ?y))))
      (expect (refused back '(:- (p ?x) (d ?x ?u) (e ?x ?u))))
      (expect (refused back '(:- (p ?x) (e ?x ?w) (d ?x ?u) (:let ?w (f ?u 1)))))
      (expect (refused back '(:- (p ?x) (d ?x ?u) (:let ?u (f 1 1)))))
      ;; Looked for among what isn't there.
      (expect (refused back '(:- (p ?x) (d ?x ?u) (not (e ?x ?u)))))
      (expect (refused back '(:- (p ?x) (e ?x ?u) (not (d ?x ?u)))))
      (expect (refused back '(:- (p ?x) (d ?x ?u) (:count ?n (e ?u ?y)))))
      (expect (refused back '(:- (p ?x) (d ?x ?u) (:count ?u (e ?x ?y)))))
      (expect (refused back '(:- (p ?x) (e ?x ?y) (:max ?m ?u (d ?x ?u))))))))

(deftest lattices-of-programs
    (:suite lattices :claim "A program keeps its lattices, and has one at most for each relation")
  (let* ((lattice (make-lattice #'max)) (other (make-lattice #'max :finite-height 1))
         (a (make-program '() :lattices (list (list 'p 1 lattice) (list "p" 2 other))))
         (b (make-program '() :lattices (list (list 'p 1 lattice)))))
    (expect-equal (list (list 'p 1 lattice) (list "p" 2 other)) (program-lattices a))
    (expect-equal (list (list 'p 1 lattice) (list "p" 2 other) (list 'p 1 lattice))
                  (program-lattices (combine-programs a b)))
    (expect-equal (list #'max nil t) (list (lattice-join lattice) (lattice-finite-height-p lattice)
                                           (lattice-finite-height-p other)))
    (expect-signals argument-error
                    (combine-programs a (make-program '() :lattices (list (list 'p 1 other)))))
    (dolist (wrong (list 3 (list lattice) (list (list 'p lattice)) (list (list 'p 0 lattice))
                         (list (list 'p 1 #'max)) (list (list 3 1 lattice))))
      (expect-signals argument-error (make-program '() :lattices wrong)))
    (expect-signals argument-error (make-lattice 'max))
    (let ((lattices (program-lattices *distance*)))
      (expect-equal '((distance 3)) (mapcar #'butlast lattices))
      (expect (lattice-finite-height-p (third (first lattices)))))
    (flet ((refused-with (form) (type-of (signaled 'datalog-error (lambda () (macroexpand-1 form))))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice (p ?x) . 3))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice (p ?x)))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice (p ?x) 1 2))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice (p) (make-lattice #'max)))))
      (expect-equal 'malformed-rule (refused-with '(program (:lattice p (make-lattice #'max)))))
      (expect-equal 'unstratifiable-program
                    (refused-with '(program (:lattice (p ?x ?y) (make-lattice #'max))
                                    (:- (p ?y ?x) (p ?x ?y))))))))

(deftest lattices-without-tags
    (:suite lattices :claim "A program with a lattice can't be evaluated with tags")
  (expect-signals argument-error
                  (evaluate *distance* '() :tag-visible-p (constantly t) :combine-tags #'logior)))

(deftest values-that-rise-for-ever
    (:suite lattices
     :claim "Without a word that the height is finite, a limit must be given, and it stops the rise")
  (let ((program (program (:lattice (n ?x) (make-lattice #'max)) (n 0)
                          (:- (n ?y) (n ?x) (:let ?y (1+ ?x))))))
    (flet ((refused (function)
             (let ((condition (signaled 'unbounded-lattice function)))
               (when condition
                 (expect-equal 'n (unbounded-lattice-relation condition))
                 (expect (search "raised for ever" (princ-to-string condition))))
               condition)))
      ;; If the first isn't refused, the second would never end.
      (expect (when (refused (lambda () (evaluate program '())))
                (refused (lambda () (evaluate program '() :max-facts 10 :max-rounds nil)))))
      (expect (refused (lambda () (ask program '() '(n ?x)))))
      (let ((model (evaluate (program (:lattice (n ?x) (make-lattice #'max))) '() :max-steps 1)))
        (expect (refused (lambda () (update model))))
        (expect (typep (update model :max-rounds 5) 'model))))
    (loop for (kind key limit) in '((:rounds :max-rounds 20) (:steps :max-steps 20)
                                    (:seconds :max-seconds 1/20))
          do (expect (typep (exceeded kind (lambda () (evaluate program '() key limit)))
                            'limit-exceeded))
             (expect (typep (exceeded kind (lambda () (ask program '() '(n ?x) key limit)))
                            'limit-exceeded)))))

(deftest sizes-with-lattices
    (:suite lattices :claim "A value that replaces another adds no fact, and the limit on facts knows that")
  (let ((facts '((edge 0 1 9) (edge 0 2 1) (edge 2 1 1))))
    (dolist (strategy *strategies*)
      (let ((model (evaluate *distance* facts :strategy strategy :max-facts 6)))
        (expect-equal 6 (model-size model))
        (expect-equal '((0 1 2)) (answers model '(distance 0 1 ?n)))
        (expect-equal '() (answers model '(distance 0 1 9)))
        (expect-equal nil (explain model '(distance 0 1 9)))
        (expect (typep (exceeded :facts (lambda () (evaluate *distance* facts :strategy strategy
                                                                              :max-facts 5)))
                       'limit-exceeded))))))

(deftest a-value-joined-in-steps
    (:suite lattices :claim "The proof of a value that no rule gives alone joins the values of two proofs")
  (let* ((lattice (make-lattice #'logior :finite-height t))
         (model (evaluate (program (:lattice (from ?x ?set) lattice)
                                   (:- (from ?y ?set) (from ?x ?set) (edge ?x ?y)))
                          '((from 1 1) (from 2 2) (edge 1 3) (edge 2 3))))
         (proof (explain model '(from 3 3))))
    (expect (eq lattice (proof-rule proof)))
    (expect-equal '() (proof-bindings proof))
    (expect (same-set-p '((from 3 1) (from 3 2)) (mapcar #'proof-fact (proof-premises proof))))
    (dolist (premise (proof-premises proof)) (expect (typep (proof-rule premise) 'rule)))))

(deftest proofs-of-values-after-an-update
    (:suite lattices :claim "A value that an update leaves alone keeps the steps in which it was joined")
  (let* ((lattice (make-lattice #'logior :finite-height t))
         (model (update (evaluate (program (:lattice (from ?x ?set) lattice)
                                           (:- (from ?y ?set) (from ?x ?set) (edge ?x ?y)))
                                  '((from 1 1) (from 2 2) (edge 1 3) (edge 2 3) (other 1)))
                        :add '((other 2)) :remove '((other 1))))
         (proof (explain model '(from 3 3))))
    (expect (eq lattice (proof-rule proof)))
    (expect-equal 6 (model-size model))
    (expect (null (proof-rule (explain model '(other 2)))))))
