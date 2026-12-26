;;;; tests/asking.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite asking :parent all :documentation "Questions to a finished model.")

(defun matches-of (variables body model &rest options)
  "A list of the values of VARIABLES for each match of BODY in MODEL."
  (let ((matches '()))
    (apply #'map-matches (lambda (&rest values) (push values matches)) variables body model
           :operators *comparisons* options)
    (nreverse matches)))

(defun sorted (lists)
  "LISTS in an order of their own, to compare as bags."
  (sort (copy-list lists) #'string< :key #'prin1-to-string))

(defparameter *bodies*
  (make-generator (lambda (prng) (cddr (draw-program-rule prng))) "bodies, as lists")
  "Random bodies.")

(deftest matches-agree-with-the-checker
    (:suite asking :trials 500 :evidence (:max-failure-rate 1/150)
     :claim "MAP-MATCHES calls its function on each match of a body, as the checker finds them")
  (with-factors ((facts *facts*) (rules *programs*) (body *bodies*) (strategy *strategies*))
    (let* ((model (evaluate (program-of rules) facts :strategy strategy))
           (variables (variables-in body)) (size (model-size model)) (steps (model-steps model))
           (expected (loop for bindings in (all-matches body (model-facts model) *comparisons*)
                           collect (loop for v in variables collect (cdr (assoc v bindings))))))
      (expect-equal (sorted expected) (sorted (matches-of variables body model)))
      ;; Asking changes nothing.
      (expect-equal (sorted expected) (sorted (matches-of variables body model)))
      (expect-equal size (model-size model))
      (expect-equal steps (model-steps model)))))

(deftest some-every-and-none
    (:suite asking :trials 300
     :claim "Whether some match passes a test, every one does, or none, agrees with the checker")
  (with-factors ((facts *facts*) (body *bodies*) (strategy *strategies*))
    (let* ((atoms (remove :when body :key #'first)) (variable (first (variables-in atoms)))
           (model (evaluate (program) facts :strategy strategy))
           (values (loop for b in (all-matches atoms (model-facts model) '())
                         collect (cdr (assoc variable b)))))
      (when variable
        (flet ((some-match-p (test)
                 (map-matches (lambda (x) (when (funcall test x) (return-from some-match-p t)))
                              (list variable) atoms model)
                 nil))
          (expect-equal (and (some #'numberp values) t) (some-match-p #'numberp))
          (expect-equal (every #'numberp values) (not (some-match-p (complement #'numberp))))
          (expect-equal (null values) (not (some-match-p (constantly t)))))))))

(deftest answers-agree-with-the-checker
    (:suite asking :trials 500 :evidence (:max-failure-rate 1/150)
     :claim "ANSWERS gives the arguments of each fact that matches a pattern, once, in order")
  (with-factors ((facts *facts*) (rules *programs*) (strategy *strategies*)
                 (pattern (make-generator (lambda (prng) (draw-pattern prng '(?x ?y) *relations*))
                                          "patterns")))
    (let ((model (evaluate (program-of rules) facts :strategy strategy)))
      (expect-equal (loop for fact in (model-facts model)
                          unless (eq :no (extend '() pattern fact)) collect (rest fact))
                    (answers model pattern)))))

(deftest answers-to-objects
    (:suite asking :claim "A pattern or a variable may be an object, with a string for a name")
  (let* ((x (make-logic-variable "x"))
         (model (evaluate (program ("p" 1 1) ("p" 1 2) ("p" 2 2)) '())))
    (expect-equal '((1 1) (2 2)) (answers model (make-atom "p" (list x x))))
    (expect-equal '((1) (2) (2))
                  (matches-of (list x) (list (make-atom "p" (list '?x x))) model)
                  :test (lambda (a b) (declare (ignore a)) (null b))
                  :description "a symbol in an object is a constant")
    (expect-equal '((2)) (matches-of (list x) (list (make-atom "p" (list x x))
                                                    (make-guard #'evenp (list x)))
                                     model))
    (expect-equal '((2 2)) (matches-of '(?y ?y) '(("p" ?y ?y) (:when (same ?y 2))) model))))

(deftest questions-about-what-isnt-there
    (:suite asking :claim "A relation or a constant that the model hasn't got gives no answer, and no error")
  (let ((model (evaluate (program (p 1)) '())))
    (expect-equal '() (answers model '(q ?x)))
    (expect-equal '() (answers model '(p ?x ?y)))
    (expect-equal '() (answers model '(p 2)))
    (expect-equal '((1)) (answers model '(p 1)))
    (expect-equal '() (matches-of '(?x) '((p ?x) (q ?x)) model))
    (expect-equal '() (answers model '(q ?x)))))

(deftest questions-leave-the-model-alone
    (:suite asking :claim "A question adds no relation and no index to a model")
  (let ((model (evaluate (cdr (first *paths*)) (chain 5))))
    (flet ((shape ()
             (loop for relation being the hash-values of (cl-datalog::%model-relations model)
                   collect (cons relation (copy-list (cl-datalog::%relation-indexes relation))))))
      (let ((before (shape)))
        (answers model '(other ?x))
        (map-matches #'list '(?x) '((edge ?x ?y) (path 3 ?y) (path ?y ?z) (other ?z)) model)
        (expect-equal before (shape))))))

(deftest stopping-early
    (:suite asking :claim "Leaving MAP-MATCHES at the first match takes no more steps than it needs")
  (dolist (strategy *strategies*)
    (let ((model (evaluate (program) (loop for i below 50 collect (list 'p i)) :strategy strategy))
          (counter (make-step-counter)))
      (expect-equal 3 (block nil
                        (map-matches (lambda (x) (when (= x 3) (return x))) '(?x) '((p ?x)) model
                                     :counter counter)))
      (expect-equal 4 (step-counter-steps counter))
      (expect-equal nil (map-matches #'list '(?x) '((p ?x)) model :counter counter))
      (expect-equal 54 (step-counter-steps counter)))))

(deftest arguments-of-questions
    (:suite asking :claim "ANSWERS and MAP-MATCHES refuse arguments of the wrong type")
  (let ((model (evaluate (program (p 1)) '())))
    (expect-signals argument-error (answers '((p 1)) '(p ?x)))
    (expect-signals malformed-rule (answers model 'p))
    (expect-signals argument-error (map-matches 'list '() '((p ?x)) model))
    (expect-signals argument-error (map-matches #'list '() '((p ?x)) '((p 1))))
    (expect-signals argument-error (map-matches #'list '(x) '((p ?x)) model))
    (expect-signals argument-error (map-matches #'list '?x '((p ?x)) model))
    (expect-signals argument-error (map-matches #'list '(?x) 'p model))
    (expect-signals unsafe-rule (map-matches #'list '(?y) '((p ?x)) model))
    (expect-signals malformed-rule (map-matches #'list '() '((p ?x) (:when (evenp ?x))) model))
    (expect-signals argument-error (answers model '(p ?x) :counter 3))
    (expect-signals argument-error (answers model '(p ?x) :max-steps -1))
    (expect-signals argument-error (answers model '(p ?x) :max-seconds "1"))))

;;; Counting steps over several calls

(defsuite counting :parent all :documentation "Steps that several calls count together.")

(deftest a-shared-counter
    (:suite counting :claim "Calls with one counter add up, and a model has its own steps alone")
  (let* ((counter (make-step-counter)) (facts (loop for i below 10 collect (list 'p i)))
         (program (program (:- (q ?x) (p ?x)))) (alone (model-steps (evaluate program facts)))
         (model (evaluate program facts :counter counter)))
    (expect-equal alone (model-steps model))
    (expect-equal alone (step-counter-steps counter))
    (expect-equal alone (model-steps (evaluate program facts :counter counter)))
    (expect-equal (* 2 alone) (step-counter-steps counter))
    (answers model '(q ?x) :counter counter)
    (expect-equal (+ 10 (* 2 alone)) (step-counter-steps counter))
    (answers model '(q ?x))
    (expect-equal (+ 10 (* 2 alone)) (step-counter-steps counter))))

(deftest limits-of-a-shared-counter
    (:suite counting :trials 200
     :claim "A counter with a limit stops the call that passes it, and one of its own stops a call")
  (with-factors ((sizes (list-of (integers 0 12) :min-length 1 :max-length 5)) (limit (integers 0 40))
                 (call-limit (integers 0 15)))
    (let ((counter (make-step-counter :limit limit)) (total 0))
      (dolist (size sizes)
        (let* ((model (evaluate (program) (loop for i below size collect (list 'p i))))
               (condition (exceeded :steps (lambda () (answers model '(p ?x) :counter counter
                                                                             :max-steps call-limit)))))
          (cond ((> (+ total (min size (1+ call-limit))) limit)
                 (expect (typep condition 'limit-exceeded))
                 (when (typep condition 'limit-exceeded)
                   (expect-equal limit (limit-exceeded-limit condition))
                   (expect-equal (1+ limit) (limit-exceeded-reached condition)))
                 (return))
                ((> size call-limit)
                 (expect (typep condition 'limit-exceeded))
                 (when (typep condition 'limit-exceeded)
                   (expect-equal call-limit (limit-exceeded-limit condition))
                   (expect-equal (1+ call-limit) (limit-exceeded-reached condition)))
                 (incf total (1+ call-limit)))
                (t (expect-equal :a-value condition) (incf total size)))
          (expect-equal total (step-counter-steps counter)))))))

(deftest steps-of-guards
    (:suite counting :claim "Steps that a guard adds count in the call it is part of, and in no other")
  (dolist (strategy *strategies*)
    (let* ((rule (parse-rule '(:- (q ?x) (p ?x) (:when (cost ?x)))
                             :operators (list (cons 'cost (lambda (x) (add-steps x) (add-steps) t)))))
           (program (make-program (list rule))) (facts '((p 0) (p 5) (p 7)))
           (plain (model-steps (evaluate (program (:- (q ?x) (p ?x))) facts :strategy strategy)))
           (rounds (if (eq strategy :naive) 2 1)) (steps (+ plain (* rounds 15))))
      (expect-equal steps (model-steps (evaluate program facts :strategy strategy)))
      (expect-equal steps (model-steps (evaluate program facts :strategy strategy :max-steps steps)))
      (expect-signals limit-exceeded
                      (evaluate program facts :strategy strategy :max-steps (1- steps)))))
  (expect-equal nil (add-steps 1000))
  (expect-signals argument-error (add-steps -1))
  (expect-signals argument-error (make-step-counter :limit 1.5))
  (expect-signals argument-error (step-counter-steps 3)))

(deftest a-huge-step
    (:suite counting :claim "A guard that adds more steps than any counter holds passes every limit")
  (let ((program (program (:- (q) (p ?x) (:when (progn (add-steps (expt 10 30)) t))))))
    (expect (typep (exceeded :steps (lambda () (evaluate program '((p 1))))) 'limit-exceeded))))

(deftest calls-inside-calls
    (:suite counting :claim "A question asked inside another with the same counter counts for both")
  (let ((model (evaluate (program) (loop for i below 5 collect (list 'p i))))
        (counter (make-step-counter)))
    (flet ((nested (outer inner)
             (map-matches (lambda (x) (declare (ignore x))
                            (map-matches #'identity '(?x) '((p ?x)) model
                                         :counter counter :max-steps inner))
                          '(?x) '((p ?x)) model :counter counter :max-steps outer)))
      (nested 30 5)
      (expect-equal 30 (step-counter-steps counter))
      (expect (typep (exceeded :steps (lambda () (nested 30 4))) 'limit-exceeded))
      (let ((condition (exceeded :steps (lambda () (nested 29 5)))))
        (expect (typep condition 'limit-exceeded))
        (when (typep condition 'limit-exceeded)
          (expect-equal 29 (limit-exceeded-limit condition)))))))

(deftest strings-given-out-are-copies
    (:suite asking :claim "Changing a string that a model gave out changes nothing in the model")
  (let ((model (evaluate (program (:- (q ?x) (p ?x))) (list (list 'p (copy-seq "abc"))))))
    (flet ((spoil (string) (fill string #\z)))
      (spoil (first (first (answers model '(p ?x)))))
      (map-matches #'spoil '(?x) '((q ?x)) model)
      (map-facts (lambda (relation arguments tag) (declare (ignore relation tag))
                   (spoil (first arguments)))
                 model)
      (let ((proof (explain model '(q "abc"))))
        (spoil (second (proof-fact proof)))
        (spoil (cdr (first (proof-bindings proof))))))
    (expect-equal '((p "abc") (q "abc")) (model-facts model))
    (expect-equal '(("abc")) (answers model '(q "abc")))))

(deftest huge-steps-without-a-limit
    (:suite counting :claim "Without a limit, a guard may add any number of steps, again and again")
  (let ((model (evaluate (program (:- (h ?x) (p ?x) (:when (progn (add-steps (expt 2 70)) t))))
                         '((p 1) (p 2) (p 3)) :max-steps nil)))
    (expect-equal 6 (model-size model))))
