;;;; tests/rules.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite rules :parent all :documentation "Rules and programs as data.")

;;; Drawing a rule as a list

(defparameter *operators*
  (list (cons '< #'<) (cons "starts" (lambda (a b) (eql 0 (search a b)))) (cons 'and* #'list))
  "Operators for tests, by a symbol and by a string.")

(defun pick (list prng)
  "One element of LIST."
  (draw (one-of list) prng))

(defun draw-atom (variables prng)
  "An atom as a list, over VARIABLES and constants."
  (cons (pick '(edge "edge" path nil* "path") prng)
        (loop repeat (prng-below prng 4)
              collect (if (and variables (draw (booleans) prng))
                          (pick variables prng)
                          (pick (list 1 1.5d0 "a" #\a 'sym :key nil t) prng)))))

(defun draw-test (variables prng depth)
  "A test as a list, over VARIABLES, nested up to DEPTH."
  (if (or (zerop depth) (draw (booleans) prng))
      (if (and variables (draw (booleans) prng)) (pick variables prng) (pick '(1 "a" sym) prng))
      (list (pick '(< "starts" and*) prng)
            (draw-test variables prng (1- depth)) (draw-test variables prng (1- depth)))))

(defun draw-rule (prng)
  "A safe rule as a list."
  (let* ((atoms (loop repeat (1+ (prng-below prng 3)) collect (draw-atom '(?x ?y ?zeta) prng)))
         (bound (variables-in atoms))
         (body (loop for atom in atoms
                     collect atom
                     when (draw (booleans) prng)
                       collect (ecase (prng-below prng 5)
                                 ((0 1) (list :when (draw-test bound prng 3)))
                                 (2 (list 'not (draw-atom bound prng)))
                                 (3 (list :let '?new (draw-test bound prng 2)))
                                 (4 (list* (pick '(:sum :min :max) prng) '?result '?own
                                           (list 'path '?own)
                                           (list :when (draw-test '(?own) prng 2))
                                           (if (draw (booleans) prng)
                                               (list (list 'not (list 'edge '?own)))
                                               '())))))))
    (list* :- (draw-atom bound prng) body)))

(defparameter *rules* (make-generator #'draw-rule "safe rules, as lists"))

(defun part-as-list (part)
  "PART of a rule as the list it was read from, by the exported readers alone."
  (etypecase part
    (rule (list* :- (part-as-list (rule-head part)) (mapcar #'part-as-list (rule-body part))))
    (datalog-atom (cons (atom-relation part) (mapcar #'part-as-list (atom-arguments part))))
    (guard (list :when (guard-description part)))
    (negation (list 'not (part-as-list (negation-atom part))))
    (computation (list :let (part-as-list (computation-variable part))
                       (computation-description part)))
    (aggregate (append (list (aggregate-operation part) (part-as-list (aggregate-variable part)))
                       (and (aggregate-term part) (list (part-as-list (aggregate-term part))))
                       (mapcar #'part-as-list (aggregate-body part))))
    (logic-variable (logic-variable-name part))
    ((or number string character symbol) part)))

(deftest rules-read-back
    (:suite rules :trials 500
     :claim "A rule read by PARSE-RULE gives back, through its readers, the list it came from")
  (with-factors ((form *rules*))
    (let ((rule (parse-rule form :operators *operators*)))
      (expect-equal form (part-as-list rule))
      (expect (search "rule" (princ-to-string rule) :test #'char-equal)))))

(deftest objects-in-lists
    (:suite rules :claim "PARSE-RULE takes an atom or a guard, as an object, where it takes a list of one")
  (let* ((x (make-logic-variable '?x)) (head (make-atom 'p (list x))) (atom (make-atom 'q (list x)))
         (guard (make-guard #'evenp (list x))) (rule (parse-rule (list :- head atom guard '(r 1)))))
    (expect (eq head (rule-head rule)))
    (expect-equal (list atom guard) (subseq (rule-body rule) 0 2))
    (expect-equal '(r 1) (part-as-list (third (rule-body rule)))))
  (let* ((x (make-logic-variable '?x)) (y (make-logic-variable '?y)) (atom (make-atom 'q (list x)))
         (parts (list (make-negation (make-atom 'r (list x))) (make-computation y #'1+ (list x))
                      (make-aggregate :count y nil (list atom))))
         (rule (parse-rule (list* :- (list 'p y) atom (list :let y 3) (list :max y x atom)
                                  (list 'not atom) parts))))
    (expect-equal parts (nthcdr 4 (rule-body rule)))
    (expect (eq y (computation-variable (second (rule-body rule)))))
    (expect (eq atom (first (aggregate-body (third (rule-body rule))))))
    (expect (eq atom (negation-atom (fourth (rule-body rule)))))
    (expect-signals malformed-rule
                    (parse-rule (list :- '(p) (list :count y (third parts)))))))

(deftest tests-of-parsed-rules
    (:suite rules :trials 500
     :claim "The function of a parsed test gives what the test's operators give")
  (with-factors ((form (make-generator (lambda (prng) (draw-test '(?x ?y) prng 4))
                                       "tests over ?x and ?y"))
                 (x (integers 0 3)) (y (integers 0 3)))
    (let* ((operators (list (cons '< #'list) (cons "starts" #'list) (cons 'and* #'vector)))
           (guard (second (rule-body (parse-rule `(:- (p) (q ?x ?y) (:when ,form))
                                                 :operators operators))))
           (values (list (cons '?x x) (cons '?y y))))
      (labels ((value (form)
                 (cond ((assoc form values) (cdr (assoc form values)))
                       ((atom form) form)
                       (t (apply (cdr (assoc (first form) operators :test #'equal))
                                 (mapcar #'value (rest form)))))))
        (expect (equalp (value form)
                        (apply (guard-function guard)
                               (loop for v in (guard-variables guard)
                                     collect (cdr (assoc (logic-variable-name v) values))))))))))

(deftest constructors-read-back
    (:suite rules :claim "Objects made by the constructors hold what they were given")
  (let* ((x (make-logic-variable "x")) (function (lambda (x) x))
         (guard (make-guard function (list x) :description '(anything at all)))
         (atom (make-atom "right" (list x '?x "read")))
         (rule (make-rule (make-atom "ok" (list x)) (list atom guard))))
    (expect-equal "x" (logic-variable-name x))
    (expect-equal "right" (atom-relation atom))
    (expect (eq x (first (atom-arguments atom))))
    (expect-equal '(?x "read") (rest (atom-arguments atom)))
    (expect (eq function (guard-function guard)))
    (expect-equal (list x) (guard-variables guard))
    (expect-equal '(anything at all) (guard-description guard))
    (expect-equal nil (guard-description (make-guard function '())))
    (expect-equal (list atom guard) (rule-body rule))
    (expect-equal "ok" (atom-relation (rule-head rule))))
  (let* ((x (make-logic-variable "x")) (atom (make-atom "p" (list x))) (negation (make-negation atom))
         (variables (list x)) (body (list atom negation))
         (computation (make-computation x #'1+ variables :description "one more"))
         (aggregate (make-aggregate :sum x x body)))
    (setf (first variables) nil (first body) nil)
    (expect (eq atom (negation-atom negation)))
    (expect (eq x (computation-variable computation)))
    (expect (eq #'1+ (computation-function computation)))
    (expect-equal (list x) (computation-variables computation))
    (expect-equal "one more" (computation-description computation))
    (expect-equal (list :sum x x (list atom negation))
                  (list (aggregate-operation aggregate) (aggregate-variable aggregate)
                        (aggregate-term aggregate) (aggregate-body aggregate)))
    (expect-equal nil (aggregate-term (make-aggregate :count x nil (list atom))))))

(deftest objects-print
    (:suite rules :claim "Rules, their parts and programs print as what they are")
  (let* ((*package* (find-package '#:cl-datalog-test))
         (x (make-logic-variable "x")) (y (make-logic-variable '?y))
         (guard (make-guard #'evenp (list x)))
         (rule (make-rule (make-atom "ok" (list x)) (list (make-atom "is" (list x y)) guard))))
    (expect (search "(:VARIABLE \"x\")" (princ-to-string x)))
    (expect (search "?Y" (princ-to-string y)))
    (expect (search "EVENP" (princ-to-string guard)))
    (expect (search "(NOT (\"ok\" 1))" (princ-to-string (make-negation (make-atom "ok" '(1))))))
    (expect (search "(:LET ?Y (1+ 2))"
                    (princ-to-string (make-computation y #'1+ '() :description '(1+ 2)))))
    (expect (search "(:LET ?Y (" (princ-to-string (make-computation y #'1+ (list y)))))
    (expect (search "(:MAX ?Y ?Y (\"is\" ?Y))"
                    (princ-to-string (make-aggregate :max y y (list (make-atom "is" (list y)))))))
    (expect (search "(\"is\" (:VARIABLE \"x\") " (princ-to-string rule)))
    (expect (search "1 rule" (princ-to-string (make-program (list rule)))))
    (expect (search "0 rules" (princ-to-string (make-program '()))))))

(deftest changes-to-what-was-given
    (:suite rules :claim "Changing a list or a string after a rule was made of it leaves the rule alone")
  (let* ((name (copy-seq "right")) (value (copy-seq "read")) (arguments (list value 2))
         (atom (make-atom name arguments)) (body (list atom))
         (rule (make-rule (make-atom "ok" '()) body)) (rules (list rule))
         (program (make-program rules)))
    (setf (char name 0) #\l (char value 0) #\d (second arguments) 3 (first body) nil
          (first rules) nil)
    (expect-equal "right" (atom-relation atom))
    (expect-equal '("read" 2) (atom-arguments atom))
    (expect-equal (list atom) (rule-body rule))
    (expect-equal (list rule) (program-rules program))))

;;; What is refused

(defun circular (&rest items)
  "ITEMS as a list whose end is its start."
  (let ((list (copy-list items))) (setf (cdr (last list)) list) list))

(deftest malformed-rules
    (:suite rules :claim "A list that is no rule signals MALFORMED-RULE, with the form and the reason")
  (dolist (form (list 3 "p" nil :- '(:-) '(:- (p) . 3) '(p . 1) (circular 'p 1) (circular :- '(p))
                      (list :- (circular 'p 1)) '((p) 1) '(:p 1) '(?p 1) '(3 1) '(nil 1) '(not (p))
                      '(p ?) '(p (1 2)) '(:- 3 (p)) '(:- (p) 3) '(:- (p) q) '(:- (p) (not))
                      '(:- (p) (not (q) (r))) '(:- (p) (not q)) '(:- (p) (not (not (q))))
                      '(:- (p) (not (:when 1))) '(:- (p) (:let)) '(:- (p) (:let ?x))
                      '(:- (p) (:let 3 1)) '(:- (p) (:let ?x 1 2)) '(:- (p) (:let ? 1))
                      '(:- (p) (:let ?x (unknown))) '(:- (p) (:count)) '(:- (p) (:count ?n))
                      '(:- (p) (:count n (q))) '(:- (p) (:count ?n q)) '(:- (p) (:sum ?s ?x))
                      '(:- (p) (:sum ?s 1 (q ?x))) '(:- (p) (:max ?s (q ?x) (q ?x)))
                      '(:- (p) (:count ?n (:count ?m (q)))) '(:- (p) (:count . 3))
                      (list :- '(p) (list :count '?n (circular :min '?x)))
                      (let ((form '(q))) (dotimes (i 100000 (list :- '(p) form))
                                           (setf form (list :count '?n form))))
                      '(:- (p) (:unknown 1)) '(:- (p) (:when)) '(:- (p) (:when 1 2))
                      '(:- (p) (:when (unknown 1))) '(:- (p) (:when ("<" 1 2)))
                      '(:- (p) (:when (< 1 . 2))) '(:- (p) (:when ((< 1) 2)))
                      '(:- (p) (q ?x) (:when (< ? 1)))
                      (list :- '(p) (list :when (circular '< 1)))
                      (list :- '(p) (list :when (let ((x (list '< 1 1))) (setf (second x) x))))))
    (let ((condition (signaled 'malformed-rule
                               (lambda () (parse-rule form :operators *operators*)))))
      (expect condition (format nil "~S" (type-of form)))
      (when condition
        (expect (typep condition 'datalog-error))
        (expect (plusp (length (malformed-rule-reason condition))))
        (malformed-rule-form condition)
        (expect (< (length (princ-to-string condition)) 800))))))

(deftest depth-of-tests
    (:suite rules :claim "A test may be nested 100 calls deep, and no deeper")
  (flet ((nested (depth)
           (let ((form 1)) (dotimes (i depth form) (setf form (list 'and* form))))))
    (expect (parse-rule (list :- '(p) (list :when (nested 99))) :operators *operators*))
    (expect (signaled 'malformed-rule
                      (lambda () (parse-rule (list :- '(p) (list :when (nested 100)))
                                             :operators *operators*))))
    (expect (signaled 'malformed-rule
                      (lambda () (parse-rule (list :- '(p) (list :when (nested 100000)))
                                             :operators *operators*))))))

(deftest no-operators-by-default
    (:suite rules :claim "Without OPERATORS, no test with a call is accepted, not even one of Common Lisp")
  (expect-signals malformed-rule (parse-rule '(:- (p) (q ?x) (:when (< ?x 1)))))
  (expect-signals malformed-rule (parse-rule '(:- (p) (:when (delete-file "x"))))))

(deftest unsafe-rules
    (:suite rules :claim "A variable that no atom of the body holds signals UNSAFE-RULE, which names it")
  (flet ((unbound (form)
           (let ((condition (signaled 'unsafe-rule
                                      (lambda () (parse-rule form :operators *operators*)))))
             (and condition
                  (typep (unsafe-rule-rule condition) 'rule)
                  (search "nothing gives a value" (princ-to-string condition))
                  (mapcar #'logic-variable-name (unsafe-rule-variables condition))))))
    (expect-equal '(?x) (unbound '(p ?x)))
    (expect-equal '(?x) (unbound '(:- (p ?x))))
    (expect-equal '(?y) (unbound '(:- (p ?x ?y) (q ?x))))
    (expect-equal '(?y ?w) (unbound '(:- (p ?x ?y ?w ?y) (q ?x) (r ?z))))
    (expect-equal '(?y) (unbound '(:- (p ?x) (q ?x) (:when (< ?x ?y)))))
    (expect-equal nil (unbound '(:- (p ?x ?x) (:when (< ?x 2)) (q ?x))))
    ;; A negation gives no variable a value.
    (expect-equal '(?y) (unbound '(:- (p ?x) (q ?x) (not (r ?x ?y)))))
    (expect-equal '(?x) (unbound '(:- (p ?x) (not (q ?x)))))
    ;; A computation gives its variable one, once those that it needs have theirs.
    (expect-equal nil (unbound '(:- (p ?z) (:let ?z (and* ?y)) (:let ?y (and* ?x)) (q ?x))))
    (expect-equal '(?y ?z) (unbound '(:- (p) (:let ?z (and* ?y)) (:let ?y (and* ?z)))))
    (expect-equal '(?z) (unbound '(:- (p) (q ?x) (:let ?z (and* ?z)))))
    ;; The variables that only an aggregate has are its own.
    (expect-equal nil (unbound '(:- (p ?n) (:count ?n (q ?x)))))
    (expect-equal '(?x) (unbound '(:- (p ?n ?x) (:count ?n (q ?x)))))
    (expect-equal '(?y) (unbound '(:- (p ?n) (:sum ?n ?y (q ?x)))))
    (expect-equal '(?y) (unbound '(:- (p ?n) (:count ?n (q ?x) (not (r ?y))))))
    (expect-equal '(?y) (unbound '(:- (p ?n) (:count ?n (q ?x) (:when (< ?x ?y))))))
    (expect-equal nil (unbound '(:- (p ?n) (s ?y) (:count ?n (q ?x) (:when (< ?x ?y))))))
    (expect-equal '(?n) (unbound '(:- (p) (:count ?n (q ?n))))))
  (expect-signals unsafe-rule (make-rule (make-atom "p" (list (make-logic-variable "x")))
                                         (list (make-atom "q" (list "x"))))))

(deftest arguments-of-constructors
    (:suite rules :claim "The constructors refuse arguments of the wrong type")
  (expect-signals argument-error (make-logic-variable 3))
  (expect-signals argument-error (make-logic-variable nil))
  (expect-signals argument-error (make-atom 3 '()))
  (expect-signals argument-error (make-atom 'p 3))
  (expect-signals argument-error (make-atom 'p '(1 . 2)))
  (expect-signals argument-error (make-atom 'p (circular 1)))
  (expect-signals no-term-key (make-atom 'p (list (list 1))))
  (expect-signals argument-error (make-guard 'car '()))
  (expect-signals argument-error (make-guard #'car '(?x)))
  (let ((x (make-logic-variable '?x)) (atom (make-atom 'p '())))
    (expect-signals argument-error (make-negation '(p)))
    (expect-signals argument-error (make-negation (make-negation atom)))
    (expect-signals argument-error (make-computation '?x #'list '()))
    (expect-signals argument-error (make-computation x 'list '()))
    (expect-signals argument-error (make-computation x #'list '(?x)))
    (expect-signals argument-error (make-aggregate :average x x (list atom)))
    (expect-signals argument-error (make-aggregate :count x x (list atom)))
    (expect-signals argument-error (make-aggregate :sum x nil (list atom)))
    (expect-signals argument-error (make-aggregate :count '?x nil (list atom)))
    (expect-signals argument-error (make-aggregate :count x nil atom))
    (expect-signals argument-error (make-aggregate :count x nil '((p))))
    (expect-signals argument-error
                    (make-aggregate :count x nil (list (make-aggregate :count x nil (list atom))))))
  (expect-signals argument-error (make-rule '(p) '()))
  (expect-signals argument-error (make-rule (make-atom 'p '()) '((q))))
  (expect-signals argument-error (make-program '((p))))
  (expect-signals argument-error (combine-programs (make-program '()) '((p))))
  (expect-signals argument-error (parse-rule '(p) :operators '(<)))
  (expect-signals argument-error (parse-rule '(p) :operators '((< . <)))))

(deftest junk-as-rules
    (:suite rules :trials 1000 :evidence (:max-failure-rate 1/200)
     :claim "Whatever it is given, PARSE-RULE returns a rule or signals a DATALOG-ERROR")
  (with-factors ((form (make-generator
                        (lambda (prng)
                          (labels ((junk (depth)
                                     (if (or (zerop depth) (zerop (prng-below prng 3)))
                                         (pick (list :- :when :let :count :max 'not '? '?x 'p "p" 1 nil '< #\a)
                                               prng)
                                         (let ((list (loop repeat (prng-below prng 5)
                                                           collect (junk (1- depth)))))
                                           (if (zerop (prng-below prng 8)) (cons 'p 1) list)))))
                            (let ((form (junk 4)))
                              (if (draw (booleans) prng) (list :- '(p) form '(q ?x)) form))))
                        "junk")))
    (expect (typep (handler-case (parse-rule form :operators *operators*)
                     (datalog-error (condition) condition))
                   '(or rule datalog-error)))))

(defun symbols-in (package)
  "How many symbols PACKAGE has of its own."
  (let ((count 0))
    (do-symbols (symbol package count)
      (when (eq (symbol-package symbol) package) (incf count)))))

(deftest nothing-is-interned
    (:suite rules :claim "Making rules out of strings adds no symbol to any package")
  (let* ((packages (list-all-packages)) (before (mapcar #'symbols-in packages)))
    (loop for i below 50
          for name = (format nil "a-name-from-a-stranger-~D" i)
          do (make-program
              (list (make-rule (make-atom name (list (make-logic-variable name)))
                               (list (make-atom name (list (make-logic-variable name) name)))))))
    (expect-equal before (mapcar #'symbols-in packages))))

(deftest combined-programs
    (:suite rules :claim "COMBINE-PROGRAMS joins the rules of programs in order")
  (let ((a (make-program (list (parse-rule '(p 1)) (parse-rule '(p 2)))))
        (b (make-program (list (parse-rule '(p 3))))))
    (expect-equal (append (program-rules a) (program-rules b))
                  (program-rules (combine-programs a b)))
    (expect-equal (append (program-rules b) (program-rules a) (program-rules b))
                  (program-rules (combine-programs b a b)))
    (expect-equal '() (program-rules (combine-programs)))))

(deftest tests-with-shared-parts
    (:suite rules :claim "A test whose parts are shared is refused before it takes long")
  (let ((test 1))
    (loop repeat 60 do (setf test (list 'and* test test)))
    (expect-signals malformed-rule (parse-rule (list :- '(p) (list :when test))
                                               :operators *operators*))))

(deftest a-test-with-too-many-calls
    (:suite rules :claim "A test may have 10000 calls and no more")
  ;; None has more than 30 arguments, since a Lisp may allow as few as 50.
  (labels ((test-of (calls)
             (cons 'and* (loop with left = (1- calls)
                               for places from 30 downto 1
                               while (plusp left)
                               collect (let ((part (ceiling left places)))
                                         (decf left part)
                                         (test-of part)))))
           (parse (calls) (parse-rule (list :- '(p) (list :when (test-of calls)))
                                      :operators *operators*)))
    (expect (typep (parse 10000) 'rule))
    (expect-signals malformed-rule (parse 10001))
    (expect-signals malformed-rule
                    (parse-rule (list :- '(p) (list :when (circular 'and* 1)))
                                :operators *operators*))))

(deftest variables-as-objects-in-tests
    (:suite rules :claim "A variable that is an object is a variable in a test and in a computation too")
  (let* ((x (make-logic-variable "x")) (y (make-logic-variable "y"))
         (rule (parse-rule (list :- (list 'h x y) (list 'p x) (list :when (list '< x 3))
                                 (list :let y (list 'and* x x)))
                           :operators *operators*)))
    (expect-equal (list x) (guard-variables (second (rule-body rule))))
    (expect (funcall (guard-function (second (rule-body rule))) 2))
    (expect (not (funcall (guard-function (second (rule-body rule))) 3)))
    (expect-equal '(5 5) (funcall (computation-function (third (rule-body rule))) 5))))
