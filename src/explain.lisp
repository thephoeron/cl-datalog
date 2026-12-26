;;;; src/explain.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Why a fact is in a model. Nothing is noted down during an evaluation. A fact that follows
;;;; was found from facts that were there before, so looking for a match of a rule among those
;;;; alone finds one, and no proof made this way goes in a circle.

(in-package #:cl-datalog)

(define-condition unexplained-fact (datalog-error)
  ((fact :initarg :fact :reader unexplained-fact-fact :documentation "The fact, as a list."))
  (:report (lambda (condition stream)
             (format stream "No rule gives ~A any more, so a function that a rule calls gave ~
                             something else before."
                     (%briefly (unexplained-fact-fact condition)))))
  (:documentation "A model holds a fact that no rule gives now. That can't happen if the
functions that rules call always give the same for the same arguments."))

(defclass proof ()
  ((fact :initarg :fact :reader proof-fact :documentation "The fact, as a list.")
   (tag :initarg :tag :reader proof-tag :documentation "Its tag, or NIL.")
   (rule :initarg :rule :reader proof-rule
         :documentation "The RULE that it follows by, or NIL if it was given.")
   (bindings :initarg :bindings :reader proof-bindings
             :documentation "The values of the variables of the rule that aren't an aggregate's
own, as an alist from their names.")
   (premises :initarg :premises :reader proof-premises
             :documentation "A PROOF for each atom of the body of the rule, in order."))
  (:documentation "Why a fact is in a model."))

(defmethod print-object ((object proof) stream)
  "The fact, cut short if it is long."
  (print-unreadable-object (object stream :type t)
    (write-string (%briefly (proof-fact object)) stream)))

(defun %premise-finder (atoms search)
  "A function that gives the rows that the match SEARCH is at has for ATOMS, those of its body."
  (let ((places (loop for atom in atoms
                      collect (map 'simple-vector (lambda (a) (%argument-register a search))
                                   (atom-arguments atom))))
        (tables (loop for atom in atoms
                      collect (%relation-table (%relation-for atom search)))))
    (lambda ()
      (let ((registers (%search-registers search)) (tags (%search-tags search)))
        (loop for places in places for table in tables for i from 0
              collect (let ((key (if (plusp (length tags)) (svref tags i) 0)))
                        (loop for place across places
                              do (setf key (%extend-key key (svref registers place))))
                        (values (gethash key table))))))))

(defun %head-matcher (head search)
  "A function of a row that puts its arguments in the registers of SEARCH for the variables of
HEAD, and returns true if they agree with HEAD."
  (let ((seen '()) (items '()))
    (loop for argument in (atom-arguments head)
          for place from +first-argument+
          for register = (%argument-register argument search)
          do (push (list place register (or (not (typep argument 'logic-variable))
                                            (member register seen)))
                   items)
             (push register seen))
    (setf items (nreverse items))
    (lambda (row)
      (loop with registers = (%search-registers search)
            for (place register compare) in items
            for number = (svref row place)
            always (or (not compare) (= number (svref registers register)))
            do (setf (svref registers register) number)))))

(defun %compile-reason (rule model counter)
  "A function of a row that looks for a match of RULE that gives it, among the facts before it. It
returns true if there is one, the rows of the facts that match, and the bindings."
  (let* ((search (%start-question (%make-search model counter (rule-scope rule) :question t)))
         (head (rule-head rule)) (head-matches-p (%head-matcher head search)))
    (declare (type function head-matches-p))
    (%bind (%atom-variables head) search)
    (let* ((makers (%compile-body (rule-body rule) search))
           (premises (%premise-finder (%positive-atoms (rule-body rule)) search))
           (names (reverse (%search-bound search)))
           (places (loop for name in names
                         collect (cdr (assoc name (%search-variables search) :test #'equal)))))
      (declare (type function premises))
      (%finish-registers search)
      (multiple-value-bind (tag scope-tag) (%rule-tag-numbers rule search)
        (let ((row nil))
          (flet ((try ()
                   (when (or (not (%model-visible model))
                             (= (%row-tag row) (%combined-tag tag scope-tag search)))
                     (throw search
                       (values t (funcall premises)
                               (mapcar #'cons names (%values-at places search)))))))
            (let ((chain (%chain makers #'try)))
              (declare (type function chain))
              (lambda (new-row)
                (setf row new-row (%search-end search) (%row-place row))
                (when (funcall head-matches-p row)
                  (catch search (funcall chain) nil))))))))))

(defun %first-row (atom model scope counter)
  "The row of the first fact of MODEL that says what ATOM does and that SCOPE sees, or NIL."
  (let ((search (%start-question (%make-search model counter scope :question t))) (first nil))
    (multiple-value-bind (columns registers) (%split-arguments atom search)
      (declare (ignore columns))
      (let ((relation (%relation-for atom search)) (places (coerce registers 'simple-vector)))
        (%finish-registers search)
        (dotimes (tag (if (%model-visible model) (%constants-count (%model-tags model)) 1) first)
          (let ((key tag))
            (loop for place across places
                  do (setf key (%extend-key key (svref (%search-registers search) place))))
            (let ((row (gethash key (%relation-table relation))))
              (when (and row (or (not (%model-visible model)) (%visible-p tag search))
                         (or (null first) (< (%row-place row) (%row-place first))))
                (setf first row)))))))))

(defun %reasons (row name model counter)
  "The reasons for the fact in ROW, of the relation named NAME, and for all that it rests on: a
list of lists of a row, a name, a rule, bindings and rows, the first facts first."
  (let ((rules (%rules-by-relation (model-program model))) (compiled (make-hash-table))
        (known (make-hash-table)) (left (list (cons row name))) (reasons '()))
    (flet ((reason (row name)
             (dolist (rule (gethash (list name (- (length row) +first-argument+)) rules)
                           (error 'unexplained-fact :fact (cons name (%row-arguments row model))))
               (multiple-value-bind (found rows bindings)
                   (funcall (the function
                                 (or (gethash rule compiled)
                                     (setf (gethash rule compiled)
                                           (%compile-reason rule model counter))))
                            row)
                 (when found (return (list row name rule bindings rows)))))))
      (loop while left
            do (destructuring-bind (row . name) (pop left)
                 (unless (gethash (%row-place row) known)
                   (setf (gethash (%row-place row) known) t)
                   (if (< (%row-place row) (%model-given model))
                       (push (list row name nil '() '()) reasons)
                       (let ((reason (reason row name)))
                         (push reason reasons)
                         (loop for atom in (%positive-atoms (rule-body (third reason)))
                               for premise in (fifth reason)
                               do (push (cons premise (atom-relation atom)) left))))))))
    (sort reasons #'< :key (lambda (reason) (%row-place (first reason))))))

(defun explain (model fact &key scope counter (max-steps 100000000) max-seconds)
  "A PROOF of FACT, an atom without variables as an object or a list, in MODEL, or NIL if MODEL
hasn't got it. If MODEL has tags, that is the first such fact that a rule with SCOPE would see.
The functions in rules are called again. COUNTER, MAX-STEPS and MAX-SECONDS are as for
EVALUATE."
  (%check-argument model 'model 'model)
  (let ((atom (%fact-atom fact)) (proofs (make-hash-table)) (proof nil))
    (%call-counting
     counter max-steps max-seconds
     (lambda (counter)
       (let ((row (%first-row atom model scope counter)))
         ;; The first facts first, so that the premises of each are there, and are shared.
         (when row
           (loop for (row name rule bindings rows) in (%reasons row (atom-relation atom) model
                                                                counter)
                 do (setf proof (make-instance
                                 'proof
                                 :fact (cons name (%row-arguments row model))
                                 :tag (and (%model-visible model)
                                           (%constant (%row-tag row) (%model-tags model)))
                                 :rule rule :bindings bindings
                                 :premises (loop for r in rows
                                                 collect (gethash (%row-place r) proofs)))
                          (gethash (%row-place row) proofs) proof)))
         proof)))))
