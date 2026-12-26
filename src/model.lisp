;;;; src/model.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; A model: every fact that follows, and what it took to find them. And the limits on that.

(in-package #:cl-datalog)

;;; Steps and time

(defconstant +steps-between-clocks+ 4096
  "How many steps are taken between two looks at the clock.")

(defconstant +never+ (1- (ash 1 62))
  "A count of steps that nothing reaches.")

(defconstant +many+ (ash 1 61)
  "The most steps that adding a number of them makes.")

(defclass step-counter ()
  ((counter :initarg :counter :reader %inner-counter :documentation "The %COUNTER inside."))
  (:documentation "A count of steps that several calls share."))

(defstruct (%counter (:constructor %make-counter (limit)) (:copier nil) (:predicate nil))
  "The steps taken, and what stops them."
  (steps 0 :type (unsigned-byte 62))
  ;; Facts that were passed over because the body doesn't see them. They are no steps, but they
  ;; take time.
  (passed 0 :type (unsigned-byte 62))
  ;; The count at which to look at the limits again.
  (stop 0 :type (unsigned-byte 62))
  ;; The most steps in all, or NIL.
  (limit nil :type (or null (integer 0)))
  ;; For the call that is counting now: the most steps, or NIL, and the count when it began.
  (call-limit nil :type (or null (integer 0)))
  (call-start 0 :type (unsigned-byte 62))
  ;; The most seconds, or NIL, and the time when it began.
  (seconds nil :type (or null (real 0)))
  (started 0 :type (integer 0)))

(defvar *counter* nil
  "The %COUNTER of the evaluation or the question that is going on in this thread, or NIL.")

(defun %limit-exceeded (kind limit reached)
  "Signal that REACHED is more than the LIMIT on KIND."
  (error 'limit-exceeded :kind kind :limit limit :reached reached))

(defun %check-counter (counter)
  "Signal LIMIT-EXCEEDED if COUNTER has passed a limit, and otherwise say when to look next."
  (let* ((steps (%counter-steps counter)) (limit (%counter-limit counter))
         (start (%counter-call-start counter)) (call-limit (%counter-call-limit counter))
         (seconds (%counter-seconds counter)))
    (when (and limit (> steps limit)) (%limit-exceeded :steps limit steps))
    (when (and call-limit (> (- steps start) call-limit))
      (%limit-exceeded :steps call-limit (- steps start)))
    (when seconds
      (let ((spent (/ (- (get-internal-real-time) (%counter-started counter))
                      internal-time-units-per-second)))
        (when (> spent seconds) (%limit-exceeded :seconds seconds (float spent 1d0)))))
    (setf (%counter-stop counter)
          (min +never+
               (or limit +never+)
               (if call-limit (+ start call-limit) +never+)
               (if seconds (+ steps +steps-between-clocks+) +never+)))))

(declaim (inline %step))
(defun %step (counter)
  "Count one step."
  (declare (type %counter counter))
  (when (> (incf (%counter-steps counter)) (%counter-stop counter))
    (%check-counter counter)))

(defun %pass-over (counter)
  "Note that a fact was passed over without a step, and look at the clock now and then."
  (when (zerop (mod (incf (%counter-passed counter)) +steps-between-clocks+))
    (%check-counter counter)))

(defun make-step-counter (&key limit)
  "A counter for EVALUATE, ANSWERS and MAP-MATCHES, to count the steps of several calls together.
LIMIT is the most steps that they may take in all, or NIL for no limit."
  (make-instance 'step-counter
                 :counter (%make-counter (%check-argument limit '(or null (integer 0)) 'limit))))

(defun step-counter-steps (step-counter)
  "How many steps STEP-COUNTER has counted."
  (%counter-steps (%inner-counter (%check-argument step-counter 'step-counter 'step-counter))))

(defun add-steps (&optional (count 1))
  "Count COUNT steps more in the evaluation or the question that is going on, and signal
LIMIT-EXCEEDED if that is too many. For a guard, or a function called by MAP-MATCHES, whose
work should count too. Elsewhere it does nothing. Return NIL."
  (%check-argument count '(integer 0) 'count)
  (when *counter*
    ;; There is room for more steps after the most that this can make of them.
    (setf (%counter-steps *counter*) (min +many+ (+ (%counter-steps *counter*) count)))
    (when (> (%counter-steps *counter*) (%counter-stop *counter*)) (%check-counter *counter*)))
  nil)

(defun %call-counting (step-counter max-steps max-seconds function)
  "Call FUNCTION with a %COUNTER, that of STEP-COUNTER or a new one, that stops it after
MAX-STEPS or MAX-SECONDS. What the counter was told before holds again afterwards."
  (%check-argument max-steps '(or null (integer 0)) 'max-steps)
  (%check-argument max-seconds '(or null (real 0)) 'max-seconds)
  (%check-argument step-counter '(or null step-counter) 'counter)
  (let* ((counter (if step-counter (%inner-counter step-counter) (%make-counter nil)))
         (call-limit (%counter-call-limit counter)) (call-start (%counter-call-start counter))
         (seconds (%counter-seconds counter)) (started (%counter-started counter)))
    (setf (%counter-call-limit counter) max-steps
          (%counter-call-start counter) (%counter-steps counter)
          (%counter-seconds counter) max-seconds
          (%counter-started counter) (get-internal-real-time))
    (multiple-value-prog1
        (unwind-protect (let ((*counter* counter))
                          (%check-counter counter)
                          (funcall function counter))
          (setf (%counter-call-limit counter) call-limit
                (%counter-call-start counter) call-start
                (%counter-seconds counter) seconds
                (%counter-started counter) started
                (%counter-stop counter) 0))
      ;; A call around this one, with the same counter, may have passed its own limit now.
      (%check-counter counter))))

;;; Models

(defclass model ()
  ((program :initarg :program :reader model-program :documentation "The PROGRAM evaluated.")
   (strategy :initarg :strategy :reader model-strategy
             :documentation "How it was evaluated: :SEMI-NAIVE or :NAIVE.")
   (relations :initform (make-hash-table :test 'equal) :initarg :relations :reader %model-relations
              :documentation "From a list of a name and an arity to a relation.")
   (constants :initform (%make-constants) :initarg :constants :reader %model-constants
              :documentation "The constants, each with its number.")
   (end :initform 0 :initarg :end :accessor %model-end
        :documentation "The place of the next fact.")
   (replaced :initform 0 :initarg :replaced :accessor %model-replaced
             :documentation "How many rows have been replaced by one with a greater value.")
   (joined :initform '() :accessor %model-joined
           :documentation "The facts given for relations with a lattice, as atoms.")
   (given :initform 0 :accessor %model-given
          :documentation "How many facts were given, if they are the first ones, or a table whose
keys are their places.")
   (rounds :initform 0 :initarg :rounds :accessor model-rounds
           :documentation "How many rounds it took, the last one, which found nothing, included.")
   (steps :initform 0 :accessor model-steps
          :documentation "How many steps it took. A step is one fact compared with one atom.")
   (tags :initform (%make-constants) :initarg :tags :reader %model-tags
         :documentation "The tags, each with its number.")
   (visible :initform nil :initarg :visible :reader %model-visible
            :documentation "The function of a scope and a tag that says whether a rule with that
scope sees a fact with that tag, or NIL if there are no tags.")
   (combine :initform nil :initarg :combine :reader %model-combine
            :documentation "The function of two tags that gives the tag of what follows from both,
or NIL if there are no tags.")
   (scope-tag :initform nil :initarg :scope-tag :reader %model-scope-tag
              :documentation "The function of a scope that gives a tag for all that a rule with it
sees, or NIL if no rule needs it.")
   (combined :initform (make-hash-table) :initarg :combined :reader %model-combined
             :documentation "What COMBINE gave, from a key of two numbers to a number.")
   (max-facts :initarg :max-facts :reader %model-max-facts
              :documentation "The limit on facts, or NIL."))
  (:documentation "All that follows from a program and some facts. A finished one never
changes, so any number of threads may read it."))

(defun model-size (model)
  "How many facts MODEL has, those given included."
  (%check-argument model 'model 'model)
  (- (%model-end model) (%model-replaced model)))

(defmethod print-object ((object model) stream)
  "How many facts it has."
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~D fact~:P" (model-size object))))

(defun %find-relation (name arity model)
  "The relation of MODEL named NAME with ARITY arguments, or NIL."
  (values (gethash (list name arity) (%model-relations model))))

(defun %ensure-relation (name arity model)
  "The relation of MODEL named NAME with ARITY arguments, made if there is none."
  (or (%find-relation name arity model)
      (let ((relation (%make-relation name arity)))
        (setf (%relation-lattice relation)
              (third (find-if (lambda (item) (and (equal name (first item)) (eql arity (second item))))
                              (program-lattices (model-program model))))
              (gethash (list name arity) (%model-relations model)) relation))))

(defun %relation-of (atom model)
  "The relation of MODEL that ATOM is about, made if there is none."
  (%ensure-relation (atom-relation atom) (length (atom-arguments atom)) model))

(defun %check-max-facts (model)
  "Signal LIMIT-EXCEEDED if MODEL can't have one fact more."
  (let ((limit (%model-max-facts model)))
    (when limit
      (let ((size (- (the fixnum (%model-end model)) (the fixnum (%model-replaced model)))))
        (when (>= size limit) (%limit-exceeded :facts limit (1+ size)))))))

(defun %make-row (tag registers places model)
  "The next row of MODEL, with the number TAG for a tag and the numbers that REGISTERS holds at
PLACES as arguments."
  (declare (type simple-vector registers places))
  (let ((row (make-array (+ +first-argument+ (length places)))) (place (%model-end model)))
    (declare (type fixnum place))
    (setf (svref row 0) place (svref row 1) tag (%model-end model) (1+ place))
    (dotimes (i (length places) row)
      (setf (svref row (+ +first-argument+ i)) (svref registers (svref places i))))))

(defun %add-fact (tag registers places relation model)
  "Add to RELATION the fact with the number TAG for a tag and the numbers that REGISTERS holds
at PLACES as arguments. Return true if it is new."
  (declare (type simple-vector registers places) (type fixnum tag))
  (if (%relation-lattice relation)
      (%join-fact registers places relation model)
      (let ((key tag))
        (dotimes (i (length places))
          (setf key (%extend-key key (svref registers (svref places i)))))
        (unless (gethash key (%relation-table relation))
          (%check-max-facts model)
          (%put-in-relation (%make-row tag registers places model) key relation)
          t))))

(defun %join-fact (registers places relation model)
  "Join the value of the fact with the numbers that REGISTERS holds at PLACES as arguments to the
one that RELATION, which has a lattice, has for the same key. Return true if that changes it."
  (declare (type simple-vector registers places))
  (let* ((last (1- (length places))) (constants (%model-constants model)) (key 0)
         (value (svref registers (svref places last))))
    (declare (type fixnum last value))
    (dotimes (i last) (setf key (%extend-key key (svref registers (svref places i)))))
    (let* ((old (gethash key (%relation-values relation)))
           (joined (cond ((null old) value)
                         ((= value (the fixnum (svref old (+ +first-argument+ last)))) value)
                         (t (%intern-constant
                             (funcall (the function (lattice-join (%relation-lattice relation)))
                                      (%constant (svref old (+ +first-argument+ last)) constants)
                                      (%constant value constants))
                             constants))))
           (whole (%extend-key key joined)))
      (declare (type fixnum joined))
      ;; A value that was there before can't be greater, unless the join isn't one.
      (unless (gethash whole (%relation-table relation))
        (unless old (%check-max-facts model))
        (let ((row (%make-row 0 registers places model)))
          (setf (svref row (+ +first-argument+ last)) joined)
          (when old
            (setf (svref old 1) -1
                  (gethash (%row-place row) (%relation-origins relation)) (cons old value))
            (incf (%model-replaced model)))
          (setf (gethash key (%relation-values relation)) row)
          (%put-in-relation row whole relation)
          t)))))

(defun %counting-vector (count)
  "The vector of the numbers from 0 below COUNT."
  (let ((vector (make-array count)))
    (dotimes (i count vector) (setf (svref vector i) i))))

(defun %combine-tags (first second model finished)
  "The number in MODEL of the tag of what follows from facts with the tags numbered FIRST and
SECOND. If MODEL is FINISHED, nothing is added to it, and -1 stands for what it hasn't got."
  (let ((key (%extend-key first second)) (tags (%model-tags model)) (table (%model-combined model)))
    (cond ((gethash key table))
          (finished -1)
          (t (setf (gethash key table)
                   (%intern-constant (funcall (the function (%model-combine model))
                                              (%constant first tags) (%constant second tags))
                                     tags))))))

(defun %tag-number (tag model &optional finished)
  "The number of TAG in MODEL. If MODEL is FINISHED and hasn't got it, that is -1."
  (cond ((not (%model-visible model)) 0)
        (finished (or (%find-constant tag (%model-tags model)) -1))
        (t (%intern-constant tag (%model-tags model)))))

(defun %add-given-fact (tag relation arguments model)
  "Add to MODEL the fact with TAG that the relation named RELATION holds of the constants
ARGUMENTS."
  (let ((numbers (map 'simple-vector
                      (lambda (argument) (%intern-constant argument (%model-constants model)))
                      arguments)))
    (%add-fact (%tag-number tag model) numbers (%counting-vector (length numbers))
               (%ensure-relation relation (length numbers) model) model)))

(defun %row-arguments (row model)
  "The arguments of the fact in ROW, as a list of constants."
  (loop for i from +first-argument+ below (length (the simple-vector row))
        collect (%own-copy (%constant (svref row i) (%model-constants model)))))

(defun %given-p (place model)
  "True if the fact of MODEL at PLACE was given."
  (let ((given (%model-given model)))
    (if (integerp given) (< place given) (values (gethash place given)))))

(defun %map-rows (function model &key replaced)
  "Call FUNCTION on the relation and the row of each fact of MODEL, in the order found, and with
REPLACED also on the rows that others have taken the place of."
  (let ((all (make-array (%model-end model))))
    (loop for relation being the hash-values of (%model-relations model)
          for rows = (%relation-rows relation)
          do (dotimes (i (%rows-count rows))
               (let ((row (svref (%rows-data rows) i)))
                 (setf (svref all (%row-place row)) (cons relation row)))))
    (loop for (relation . row) across all
          do (when (or replaced (not (%replaced-p row)))
               (funcall (the function function) relation row)))))

(defun map-facts (function model)
  "Call FUNCTION on each fact of MODEL: on the name of its relation, a fresh list of its
arguments, and its tag, which is NIL if the model has no tags. The order is that in which they
were found. Return NIL."
  (%check-argument function 'function 'function)
  (%check-argument model 'model 'model)
  (%map-rows (lambda (relation row)
               (funcall function (%relation-name relation) (%row-arguments row model)
                        (and (%model-visible model)
                             (%constant (%row-tag row) (%model-tags model)))))
             model))
