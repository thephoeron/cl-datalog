;;;; tests/strata.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite strata :parent all :documentation "Negations, computed values and aggregates.")

;;; Random programs with every kind of element

(defun draw-aggregate (prng bound)
  "An aggregate as a list, that may use the variables BOUND."
  (let* ((atoms (loop repeat (1+ (prng-below prng 2))
                      collect (draw-pattern prng (append '(?own ?other) bound) *relations*)))
         (inner (append (variables-in atoms) bound)) (variable (pick '(?n ?m) prng))
         (more (cond ((null inner) '())
                     ((zerop (prng-below prng 3)) (list (list 'not (draw-pattern prng inner *relations*))))
                     (t (draw-tests prng inner)))))
    (cond ((or (null (variables-in atoms)) (zerop (prng-below prng 3)))
           (list* :count variable (append more atoms)))
          ((zerop (prng-below prng 6))
           ;; Of a variable that may have a value that is no number.
           (list* (pick '(:sum :min :max) prng) variable (pick (variables-in atoms) prng) atoms))
          (t (list* (pick '(:sum :min :max) prng) variable '?size
                    (list :let '?size (list 'size (pick (variables-in atoms) prng)))
                    (append atoms more))))))

(defun draw-full-rule (prng)
  "A safe rule as a list, with every kind of element, in any order."
  (let* ((atoms (loop repeat (prng-below prng 3)
                      collect (draw-pattern prng '(?x ?y ?z) *relations*)))
         (bound (variables-in atoms))
         (others (loop repeat (1+ (prng-below prng 2))
                       collect (let ((element
                                       (case (prng-below prng 4)
                                         (0 (list 'not (draw-pattern prng bound *relations*)))
                                         (1 (list :let (pick '(?u ?x) prng)
                                                  (if bound
                                                      (list (pick '(size next) prng) (pick bound prng))
                                                      1)))
                                         (2 (draw-aggregate prng bound))
                                         (t (or (first (draw-tests prng bound)) '(:when t))))))
                                 (setf bound (union bound (given-by element)))
                                 element))))
    (list* :- (draw-pattern prng bound (subseq *relations* 3))
           (shuffle (append atoms others) prng))))

(defun safe-p (rule)
  "True if PARSE-RULE takes RULE, a list."
  (handler-case (parse-rule rule :operators *comparisons*) (unsafe-rule () nil)))

(defun draw-safe-rules (prng)
  "Up to four safe rules, as lists, that may have no strata."
  (loop repeat (1+ (prng-below prng 4))
        collect (loop for rule = (draw-full-rule prng) when (safe-p rule) return rule)))

(defun draw-full-program (prng)
  "A program as a list of rules, with strata."
  (loop for rules = (draw-safe-rules prng) unless (eq :none (levels-of rules)) return rules))

(defparameter *full-programs*
  (make-generator #'draw-full-program "programs with every kind of element, as lists of rules")
  "Random programs with strata.")

(defun or-type-error (function)
  "What calling FUNCTION returns, or :TYPE-ERROR if it signals one."
  (handler-case (funcall function) (type-error () :type-error)))

(deftest models-with-every-element
    (:suite strata :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "With every kind of element, under both strategies, a model is all that follows")
  (with-factors ((rules *full-programs*) (facts *facts*) (strategy *strategies*))
    (let ((expected (or-type-error (lambda () (all-that-follows rules facts *comparisons*))))
          (found (or-type-error (lambda () (model-facts (evaluate (program-of rules) facts
                                                                  :strategy strategy))))))
      (observe 'derived (and (listp expected)
                             (> (length expected) (length (remove-duplicates facts :test #'equal)))))
      (expect (if (eq expected :type-error)
                  (eq found :type-error)
                  (and (listp found) (same-set-p expected found)))))))

(deftest order-changes-nothing-in-full-programs
    (:suite strata :trials 300 :evidence (:max-failure-rate 1/90)
     :claim "The order of rules, facts and elements changes no model, but may bring an error first")
  (with-factors ((rules *full-programs*) (facts *facts*) (strategy *strategies*)
                 (seed (integers 0 1000000)))
    (let* ((prng (make-prng seed))
           (others (shuffle (loop for rule in rules
                                  collect (list* :- (second rule) (shuffle (cddr rule) prng)))
                            prng))
           (models (loop for (r f) in (list (list rules facts) (list others (shuffle facts prng)))
                         collect (or-type-error
                                  (lambda () (model-facts (evaluate (program-of r) f
                                                                    :strategy strategy)))))))
      (unless (member :type-error models)
        (expect (same-set-p (first models) (second models)))))))

(deftest questions-with-every-element
    (:suite strata :trials 400 :evidence (:max-failure-rate 1/100)
     :claim "MAP-MATCHES finds the matches of a body with every kind of element, and changes no model")
  (with-factors ((rule (make-generator (lambda (prng)
                                         (loop for rule = (draw-full-rule prng)
                                               when (safe-p rule) return rule))
                                       "rules with every kind of element"))
                 (facts *facts*) (strategy *strategies*))
    (let* ((body (cddr rule)) (variables (variables-in (second rule)))
           (model (evaluate (program) facts :strategy strategy))
           (constants (cl-datalog::%constants-count (cl-datalog::%model-constants model)))
           (expected (or-type-error
                      (lambda ()
                        (loop for b in (all-matches body (model-facts model) *comparisons*)
                              collect (loop for v in variables collect (cdr (assoc v b))))))) 
           (found '()))
      (when (eq :type-error
                (or-type-error (lambda () (map-matches (lambda (&rest values) (push values found))
                                                       variables body model
                                                       :operators *comparisons*))))
        (setf found :type-error))
      (expect-equal constants (cl-datalog::%constants-count (cl-datalog::%model-constants model)))
      (expect (if (or (eq expected :type-error) (eq found :type-error))
                  (eq expected found)
                  (and (= (length expected) (length found))
                       (same-set-p (remove-duplicates expected :test #'equal)
                                   (remove-duplicates found :test #'equal))))))))

;;; Strata

(deftest programs-without-strata
    (:suite strata :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "A program is refused exactly when a relation depends on what isn't in itself")
  (with-factors ((rules (make-generator #'draw-safe-rules "safe rules with every kind of element")))
    (let ((condition (signaled 'unstratifiable-program (lambda () (program-of rules)))))
      (observe 'refused (and condition t))
      (expect-equal (eq :none (levels-of rules)) (and condition t))
      (when condition
        ;; Each relation named depends on the next one, and the last on the first.
        (let ((names (unstratifiable-program-relations condition)))
          (expect names)
          (loop for (name next) on (append names (list (first names))) while next
                do (expect (some (lambda (rule)
                                   (and (equal name (first (second rule)))
                                        (member next (looked-at (cddr rule))
                                                :key #'caar :test #'equal)))
                                 rules))))))))

(defun draw-dependent-rules (prng)
  "Rules as lists over eight relations without arguments, each with one or two of them in its body."
  (flet ((draw-relation () (list (pick '(a b c d e f g h) prng))))
    (loop repeat (+ 4 (prng-below prng 8))
          collect (list* :- (draw-relation)
                         (loop repeat (1+ (prng-below prng 2))
                               collect (if (zerop (prng-below prng 5))
                                           (list 'not (draw-relation))
                                           (draw-relation)))))))

(deftest strata-of-long-loops
    (:suite strata :trials 600 :evidence (:max-failure-rate 1/150)
     :claim "The same holds for longer loops, and strata give the facts that follow")
  (with-factors ((rules (make-generator #'draw-dependent-rules "rules that depend on each other")))
    (let ((condition (signaled 'unstratifiable-program (lambda () (program-of rules)))))
      (expect-equal (eq :none (levels-of rules)) (and condition t))
      (unless condition
        (expect (same-set-p (all-that-follows rules '((h)) '())
                            (model-facts (evaluate (program-of rules) '((h))))))))))

(deftest loops-by-name
    (:suite strata :claim "UNSTRATIFIABLE-PROGRAM names the relations of a shortest loop")
  (flet ((relations (&rest rules)
           (let ((condition (signaled 'unstratifiable-program (lambda () (program-of rules)))))
             (and condition
                  (search "What isn't in a relation" (princ-to-string condition))
                  (unstratifiable-program-relations condition)))))
    (expect-equal '(win) (relations '(:- (win ?x) (move ?x ?y) (not (win ?y)))))
    (expect-equal '(p "q") (sort (relations '(:- (p) (not ("q"))) '(:- ("q") (p)))
                                 (lambda (a b) (declare (ignore b)) (symbolp a))))
    (expect-equal '(n) (relations '(:- (n ?n) (:count ?n (n ?x)))))
    (expect-equal nil (relations '(:- (n ?n) (:count ?n (n)))))
    (expect-equal 3 (length (relations '(:- (a) (b)) '(:- (b) (c) (d)) '(:- (c) (not (a)))
                                       '(:- (d) (b)))))
    (expect-equal 3 (length (relations '(:- (a) (not (b))) '(:- (b) (c)) '(:- (c) (a)))))
    (expect-equal nil (relations '(:- (a) (b)) '(:- (b) (a)) '(:- (c) (not (a)))))))

(deftest a-long-chain-of-relations
    (:suite strata :claim "Twenty thousand relations, each of what isn't in the next, are no trouble")
  (let* ((count 20000)
         (rules (loop for i below count
                      collect (make-rule (make-atom (format nil "r~D" i) '())
                                         (list (make-negation (make-atom (format nil "r~D" (1+ i))
                                                                         '())))))))
    (expect-equal (/ count 2) (model-size (evaluate (make-program rules) '())))
    (expect-signals unstratifiable-program
                    (make-program (cons (make-rule (make-atom (format nil "r~D" count) '())
                                                   (list (make-atom "r0" '())))
                                        rules)))))

;;; Known answers

(defun found (program facts pattern)
  "The answers to PATTERN in PROGRAM and FACTS, which must be the same for both strategies."
  (destructuring-bind (a b)
      (loop for strategy in *strategies*
            collect (answers (evaluate program facts :strategy strategy) pattern))
    (expect (same-set-p a b))
    a))

(deftest what-cannot-be-reached
    (:suite strata :claim "Negation finds the nodes that can't be reached")
  (let ((program (program (:- (reached 0))
                          (:- (reached ?y) (reached ?x) (edge ?x ?y))
                          (:- (node ?x) (edge ?x ?y))
                          (:- (node ?y) (edge ?x ?y))
                          (:- (cut-off ?x) (node ?x) (not (reached ?x))))))
    (expect (same-set-p '((7) (8) (9))
                        (found program (append (chain 5) '((edge 7 8) (edge 8 9) (edge 9 2)))
                               '(cut-off ?x))))
    (expect-equal '() (found program (ring 6) '(cut-off ?x)))))

(defparameter *staff*
  '((dept "ink") (dept "paper") (dept "glue") (works "Ada" "ink" 10) (works "Ben" "ink" 10)
    (works "Cy" "paper" 7) (works "Di" "ink" 25))
  "Who works where, for how much.")

(deftest totals-by-group
    (:suite strata
     :claim "An aggregate has a result for each group, and that of an empty one is 0, or none")
  (let ((program (program
                   (:- (total ?d ?s) (dept ?d) (:sum ?s ?pay (works ?who ?d ?pay)))
                   (:- (staff ?d ?n) (dept ?d) (:count ?n (works ?who ?d ?pay)))
                   (:- (lowest ?d ?m) (dept ?d) (:min ?m ?pay (works ?who ?d ?pay)))
                   (:- (highest ?d ?m) (dept ?d) (:max ?m ?pay (works ?who ?d ?pay)))
                   (:- (all ?n ?s) (:count ?n (works ?who ?d ?p)) (:sum ?s ?p (works ?w ?d ?p)))
                   (:- (pair ?d) (dept ?d) (:let ?n 1) (:count ?n (works ?who ?d ?pay)))
                   (:- (average ?d ?a) (total ?d ?s) (staff ?d ?n) (:when (plusp ?n))
                       (:let ?a (/ ?s ?n))))))
    (flet ((check (expected pattern) (expect (same-set-p expected (found program *staff* pattern)))))
      ;; Two who get the same are two.
      (check '(("ink" 45) ("paper" 7) ("glue" 0)) '(total ?d ?s))
      (check '(("ink" 3) ("paper" 1) ("glue" 0)) '(staff ?d ?n))
      (check '(("ink" 10) ("paper" 7)) '(lowest ?d ?m))
      (check '(("ink" 25) ("paper" 7)) '(highest ?d ?m))
      (check '((4 52)) '(all ?n ?s))
      (check '(("paper")) '(pair ?d))
      (check '(("ink" 15) ("paper" 7)) '(average ?d ?a)))))

(deftest computed-values
    (:suite strata :claim "A computed value joins like any other, and one of a variable that has one is compared")
  (let ((program (program (:- (fib 0 1)) (:- (fib 1 1))
                          (:- (fib ?k ?c) (fib ?i ?a) (:let ?j (1+ ?i)) (:let ?k (1+ ?j))
                              (:when (<= ?k 20)) (fib ?l ?b) (:let ?l (1+ ?i)) (:let ?c (+ ?a ?b)))
                          (:- (word ?w) (:let ?w (concatenate 'string "a" "b")))
                          (:- (same ?w) (word ?w) (given ?w)))))
    (expect-equal '((20 10946)) (found program '() '(fib 20 ?x)))
    (expect-equal 21 (length (found program '() '(fib ?k ?x))))
    (expect-equal '(("ab")) (found program '((given "ab")) '(same ?w)))))

(deftest counting-for-ever
    (:suite strata :claim "A program that never ends is stopped by the limits, those by default included")
  (let ((program (program (n 0) (:- (n ?y) (n ?x) (:let ?y (1+ ?x))))))
    (expect (typep (exceeded :facts (lambda () (evaluate program '() :max-facts 1000)))
                   'limit-exceeded))
    (expect (typep (exceeded :rounds (lambda () (evaluate program '() :max-rounds 50)))
                   'limit-exceeded))
    (expect (typep (exceeded :steps (lambda () (evaluate program '() :max-steps 50)))
                   'limit-exceeded))
    (expect-signals limit-exceeded (evaluate program '() :max-rounds nil :max-steps nil
                                                         :max-seconds 1/10))
    (expect-signals limit-exceeded (evaluate program '()))))

(deftest numbers-that-are-equal
    (:suite strata :claim "Of numbers that are equal, the least and the greatest don't depend on the order")
  (let ((program (program (:- (least ?m) (:min ?m ?x (p ?x))) (:- (greatest ?m) (:max ?m ?x (p ?x)))))
        (values (list 1 1.0f0 1.0d0)))
    (dotimes (i 3)
      (setf values (append (rest values) (list (first values))))
      (dolist (values (list values (reverse values)))
        (let ((facts (loop for v in values collect (list 'p v))))
          (expect-equal '((1)) (found program facts '(least ?m)))
          (expect-equal '((1.0d0)) (found program facts '(greatest ?m))))))
    ;; Two zeros, where there are two.
    (dolist (facts '(((p 0.0f0) (p -0.0f0)) ((p -0.0f0) (p 0.0f0))))
      (expect-equal '((-0.0f0)) (found program facts '(least ?m)))
      (expect-equal '((0.0f0)) (found program facts '(greatest ?m))))))

(deftest what-is-no-number
    (:suite strata :claim "A sum, a least or a greatest of something that is no number is an ARGUMENT-ERROR")
  (dolist (operation '(:sum :min :max))
    (let ((program (program-of (list (list :- '(r ?m) (list operation '?m '?x '(p ?x)))))))
      (dolist (strategy *strategies*)
        (let ((condition (signaled 'argument-error
                                   (lambda () (evaluate program '((p 1) (p "2")) :strategy strategy)))))
          (expect condition)
          (when condition
            (expect-equal operation (argument-error-argument condition))
            (expect-equal "2" (type-error-datum condition)))))))
  (expect-equal '((#c(1 2))) (found (program (:- (r ?s) (:sum ?s ?x (p ?x)))) '((p #c(0 2)) (p 1))
                                    '(r ?s)))
  (expect-signals argument-error (evaluate (program (:- (r ?s) (:min ?s ?x (p ?x)))) '((p #c(0 2))))))

(deftest errors-of-computations-come-through
    (:suite strata :claim "An error in a computation comes through, and a value without a key is a NO-TERM-KEY")
  (dolist (strategy *strategies*)
    (expect-signals division-by-zero
                    (evaluate (program (:- (q ?y) (p ?x) (:let ?y (/ 1 ?x)))) '((p 0))
                              :strategy strategy))
    (expect-signals no-term-key
                    (evaluate (program (:- (q ?y) (p ?x) (:let ?y (list ?x)))) '((p 0))
                              :strategy strategy))))

(deftest steps-of-negations
    (:suite strata :claim "A negation takes a step for each fact it looks at")
  (let ((program (program (:- (r ?x) (p ?x) (not (q ?x))))))
    (flet ((steps (strategy q)
             (model-steps (evaluate program (append '((p 1) (p 2)) q) :strategy strategy))))
      (expect-equal 2 (steps :semi-naive '()))
      (expect-equal 3 (steps :semi-naive '((q 0) (q 2))))
      ;; Two rounds: 2 for p, 1 to find that 1 is not in q, none for 2, and so on.
      (expect-equal 4 (steps :naive '()))
      (expect-equal 12 (steps :naive '((q 0) (q 3))))
      (expect-equal 10 (steps :naive '((q 2) (q 0)))))))

(deftest questions-about-new-values
    (:suite strata :claim "A question may compute values that the model hasn't got, and tell them apart")
  (let ((model (evaluate (program) '((p 1) (p 2) (p 3)))) (found '()))
    (map-matches (lambda (x y z) (push (list x y z) found)) '(?x ?y ?z)
                 '((p ?x) (:let ?y (+ ?x 1)) (:let ?z (+ ?y 1)) (not (p ?z)) (not (p 77)))
                 model :operators (list (cons '+ #'+)))
    (expect (same-set-p '((2 3 4) (3 4 5)) found))
    (let ((counts '()))
      (map-matches (lambda (n) (push n counts)) '(?n) '((:count ?n (p ?x) (p ?y))) model)
      (map-matches (lambda (n) (push n counts)) '(?n) '((:count ?n (q ?x))) model)
      (expect-equal '(0 9) counts))
    (expect-equal 3 (model-size model))))

(deftest sums-in-any-order
    (:suite strata :trials 200 :evidence (:max-failure-rate 1/60)
     :claim "A sum is the float nearest to the exact one, whatever the order")
  (with-factors ((values (list-of (one-of '(1 1/3 1f0 0.1f0 1d0 0.1d0 1d16 -1d16 -0.1d0 #c(1 2) #c(0.1d0 -2)))
                                  :min-length 1 :max-length 6))
                 (seed (integers 0 1000000)))
    (let* ((program (program (:- (s ?s) (:sum ?s ?x (p ?i ?x)))))
           (facts (loop for v in values for i from 0 collect (list 'p i v)))
           (sum (first (first (found program facts '(s ?s)))))
           (exact (reduce #'+ (mapcar (lambda (v) (complex (rational (realpart v)) (rational (imagpart v))))
                                      values)))
           (floats (remove-if-not #'floatp (append (mapcar #'realpart values) (mapcar #'imagpart values)))))
      (expect-equal (list (list sum)) (found program (shuffle facts (make-prng seed)) '(s ?s)))
      (if floats
          (let ((widest (first (sort floats #'> :key #'float-digits))))
            (expect-equal (float (realpart exact) widest) (realpart sum))
            (expect-equal (float (imagpart exact) widest) (if (complexp sum) (imagpart sum) (float 0 widest))))
          (expect-equal exact sum)))))
