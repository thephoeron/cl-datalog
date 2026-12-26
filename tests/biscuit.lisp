;;;; tests/biscuit.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Ten of the sample tokens of Biscuit, written again by hand as cl-datalog programs. The
;;;; facts, the rules, the checks and the results are those of samples/current in
;;;; https://github.com/eclipse-biscuit/biscuit at commit b0f8521, by the Biscuit authors, under
;;;; the Apache License, version 2.0. Signatures and formats have no part in this.
;;;;
;;;; Block K of a token is source K + 1, and the authorizer is source 0. A rule trusts the
;;;; authorizer, its own block, and block 0 unless it says otherwise.

(in-package #:cl-datalog-test)

(defsuite biscuit :parent all :documentation "Samples of Biscuit, as a check of the tags.")

(defclass date ()
  ((seconds :initarg :seconds :reader date-seconds :documentation "Seconds since 1970."))
  (:documentation "A date, which is no integer."))

(defmethod term-key ((object date))
  "Dates are the same when their seconds are."
  (list 'date (date-seconds object)))

(defclass term-set ()
  ((elements :initarg :elements :reader set-elements :documentation "A list."))
  (:documentation "A set of terms."))

(defmethod term-key ((object term-set))
  "Sets are the same when they have the same elements, here listed in one order."
  (cons 'term-set (mapcar #'term-key (set-elements object))))

(defun source (block)
  "The source, as a set of one, of BLOCK, a number, or :AUTHORIZER."
  (if (eq block :authorizer) 1 (ash 1 (1+ block))))

(defun sources (&rest blocks)
  "The set of the sources of BLOCKS."
  (reduce #'logior blocks :key #'source))

(defun scope-of (block trusted)
  "What a rule of BLOCK trusts that names the blocks TRUSTED, or none."
  (apply #'sources :authorizer block (or trusted '(0))))

(defun counted (function)
  "FUNCTION as an operator that takes a step, as an operation of an expression does."
  (lambda (&rest arguments) (add-steps) (apply function arguments)))

(defparameter *operations*
  (list (cons 'before (counted (lambda (a b) (<= (date-seconds a) (date-seconds b)))))
        (cons 'contains (counted (lambda (set x) (and (member x (set-elements set) :test #'equal) t))))
        (cons 'equal (counted #'equal)) (cons 'not (counted #'not)))
  "The operations that the samples use.")

(defun block-rule (block form)
  "The rule FORM of BLOCK, which trusts what rules trust by themselves."
  (parse-rule form :operators *operations* :tag (source block) :scope (scope-of block '())))

(defun block-facts (block &rest facts)
  "The FACTS of BLOCK."
  (loop for fact in facts collect (parse-rule fact :tag (source block))))

(defun some-match-p (body model scope counter)
  "True if BODY has a match in MODEL."
  (map-matches (lambda () (return-from some-match-p t)) '() body model
               :scope scope :counter counter :operators *operations*)
  nil)

(defun every-match-p (body model scope counter)
  "True if the atoms of BODY have a match in MODEL, and each match passes its tests."
  (let* ((atoms (remove :when body :key #'first)) (variables (variables-in atoms)) (found nil)
         (tests (loop for element in (rest (rule-body (parse-rule (list* :- '(ok) (cons 'any variables) body)
                                                                  :operators *operations*)))
                      when (typep element 'guard) collect element)))
    (map-matches (lambda (&rest values)
                   (setf found t)
                   (dolist (test tests)
                     (unless (apply (guard-function test)
                                    (loop for v in (guard-variables test)
                                          collect (nth (position (logic-variable-name v) variables)
                                                       values)))
                       (return-from every-match-p nil))))
                 variables atoms model :scope scope :counter counter)
    found))

(defun check-passes-p (check model counter)
  "True if CHECK, a list of :IF or :ALL, a block, bodies, and the blocks it trusts, passes."
  (destructuring-bind (kind block bodies &rest trusted) check
    (let ((scope (scope-of block trusted)))
      (some (lambda (body)
              (funcall (ecase kind (:if #'some-match-p) (:all #'every-match-p))
                       body model scope counter))
            bodies))))

(defun sample-agrees (name facts rules checks &key derived steps passes)
  "Expect that the sample NAME gives the facts DERIVED, lists of a set of sources and a fact, takes
STEPS steps as Biscuit counts them, checks included, and that its CHECKS all pass or not."
  (let* ((counter (make-step-counter :limit 1000))
         (model (evaluate-tagged rules facts :strategy :naive :counter counter))
         (given (loop for f in facts
                      for head = (rule-head f)
                      collect (list* (rule-tag f) (atom-relation head) (atom-arguments head))))
         ;; Every check is made, whether one before it failed or not.
         (results (loop for check in checks collect (check-passes-p check model counter))))
    (flet ((comparable (facts)
             (loop for (tag relation . arguments) in facts
                   collect (list tag relation (mapcar #'term-key arguments)))))
      (expect (same-set-p (comparable (append given derived)) (comparable (tagged-facts model)))
              name)
      (expect (same-set-p (comparable (tagged-facts (evaluate-tagged rules facts)))
                          (comparable (tagged-facts model)))
              name))
    (expect-equal steps (step-counter-steps counter) :description name)
    (expect-equal passes (every #'identity results) :description name)))

(defparameter *may-read*
  '((resource ?0) (operation "read") (right ?0 "read"))
  "The body of a check of several samples.")

(deftest samples-of-scopes
    (:suite biscuit
     :claim "Samples 001, 007, 008, 010 and 012 give the facts, steps and results of the Rust implementation")
  (sample-agrees "001 basic"
                 (append (block-facts 0 '(right "file1" "read") '(right "file2" "read")
                                      '(right "file1" "write"))
                         (block-facts :authorizer '(resource "file1")))
                 '() (list (list :if 1 (list *may-read*)))
                 :steps 1 :passes nil)
  (sample-agrees "007 scoped rules"
                 (append (block-facts 0 '(user-id "alice") '(owner "alice" "file1"))
                         (block-facts 2 '(owner "alice" "file2"))
                         (block-facts :authorizer '(resource "file2") '(operation "read")))
                 (list (block-rule 1 '(:- (right ?0 "read") (resource ?0) (user-id ?1) (owner ?1 ?0))))
                 (list (list :if 1 (list *may-read*)))
                 :steps 5 :passes nil)
  (sample-agrees "008 scoped checks"
                 (append (block-facts 0 '(right "file1" "read")) (block-facts 2 '(right "file2" "read"))
                         (block-facts :authorizer '(resource "file2") '(operation "read")))
                 '() (list (list :if 1 (list *may-read*)))
                 :steps 3 :passes nil)
  (sample-agrees "010 authorizer scope"
                 (append (block-facts 0 '(right "file1" "read")) (block-facts 1 '(right "file2" "read"))
                         (block-facts :authorizer '(resource "file2") '(operation "read")))
                 '() '((:if :authorizer (((right ?0 ?1) (resource ?0) (operation ?1)))))
                 :steps 2 :passes nil)
  (loop for (file passes) in '(("file1" t) ("file2" nil))
        do (sample-agrees "012 authority checks"
                          (block-facts :authorizer (list 'resource file) '(operation "read"))
                          '() '((:if 0 (((resource "file1")))))
                          :steps 1 :passes passes)))

(deftest samples-of-rules
    (:suite biscuit
     :claim "Samples 013 and 019 give the facts, steps and results of the Rust implementation")
  (flet ((date (seconds) (make-instance 'date :seconds seconds)))
    (loop for (file steps passes) in '(("file1" 14 t) ("file2" 5 nil))
          do (sample-agrees
              "013 block rules"
              (append (block-facts 0 '(right "file1" "read") '(right "file2" "read"))
                      (block-facts :authorizer (list 'resource file) (list 'time (date 1608542592))))
              (list (block-rule 1 `(:- (valid-date "file1") (time ?0) (resource "file1")
                                       (:when (before ?0 ,(date 1925037599)))))
                    (block-rule 1 `(:- (valid-date ?1) (time ?0) (resource ?1)
                                       (:when (before ?0 ,(date 946731599)))
                                       (:when (not (equal ?1 "file1"))))))
              '((:if 1 (((valid-date ?0) (resource ?0)))))
              :derived (when passes (list (list (sources :authorizer 1) 'valid-date "file1")))
              :steps steps :passes passes)))
  (sample-agrees "019 a rule that makes an ambient fact"
                 (block-facts :authorizer '(operation "write"))
                 (list (block-rule 1 '(:- (operation "read") (operation ?any))))
                 '((:if 0 (((operation "read")))))
                 :derived (list (list (sources :authorizer 1) 'operation "read"))
                 :steps 4 :passes nil))

(deftest samples-of-trust-and-of-every-match
    (:suite biscuit
     :claim "Samples 023, 024 and 025 give the facts, steps and results of the Rust implementation")
  (sample-agrees "023 execution scope"
                 (append (block-facts 0 '(authority-fact 1)) (block-facts 1 '(block1-fact 1)))
                 '() '((:if 2 (((authority-fact ?v)))) (:if 2 (((block1-fact ?v)))))
                 :steps 1 :passes nil)
  ;; Block 1 is signed with the key that both checks name, so to trust the key is to trust it.
  (sample-agrees "024 third party"
                 (append (block-facts 0 '(right "read")) (block-facts 1 '(group "admin")))
                 '() '((:if 0 (((group "admin"))) 1) (:if 1 (((right "read"))) 0))
                 :steps 2 :passes t)
  (loop for (operations steps passes) in '((("A" "B") 6 t) (("A" "invalid") 6 nil) (() 0 nil))
        do (sample-agrees "025 check all"
                          (append (block-facts 0 (list 'allowed-operations
                                                       (make-instance 'term-set :elements '("A" "B"))))
                                  (apply #'block-facts :authorizer
                                         (loop for o in operations collect (list 'operation o))))
                          '() '((:all 0 (((operation ?op) (allowed-operations ?allowed)
                                          (:when (contains ?allowed ?op))))))
                          :steps steps :passes passes)))

(deftest the-chain-that-needs-naive-steps
    (:suite biscuit
     :claim "The paths of a chain of 8 edges take 1908 steps by Biscuit's count, over its usual limit of 1000")
  (let ((program (cdr (first *paths*))))
    (expect-equal 1908 (model-steps (evaluate program (chain 8) :strategy :naive)))
    (expect (< (model-steps (evaluate program (chain 8))) 1000))
    (expect-signals limit-exceeded (evaluate program (chain 8) :strategy :naive :max-steps 1000))))
