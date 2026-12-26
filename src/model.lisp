;;;; src/model.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; A model: every fact that follows, and what it took to find them. And the limits on that.

(in-package #:cl-datalog)

;;; Steps and time

(defconstant +steps-between-clocks+ 4096
  "How many steps are taken between two looks at the clock.")

(defstruct (%counter (:constructor %make-counter (limit)) (:copier nil) (:predicate nil))
  "The steps taken, and what stops them."
  (steps 0 :type (unsigned-byte 62))
  ;; NIL for none
  (limit nil :type (or null (integer 0)))
  ;; The count at which to look at the limits again
  (stop 0 :type (unsigned-byte 62))
  (started 0 :type (integer 0))
  (seconds nil :type (or null (real 0))))

(defun %limit-exceeded (kind limit reached)
  "Signal that REACHED is more than the LIMIT on KIND."
  (error 'limit-exceeded :kind kind :limit limit :reached reached))

(defun %check-counter (counter)
  "Signal LIMIT-EXCEEDED if COUNTER has passed a limit, and otherwise say when to look next."
  (let ((steps (%counter-steps counter)) (limit (%counter-limit counter))
        (seconds (%counter-seconds counter)))
    (when (and limit (> steps limit)) (%limit-exceeded :steps limit steps))
    (when seconds
      (let ((spent (/ (- (get-internal-real-time) (%counter-started counter))
                      internal-time-units-per-second)))
        (when (> spent seconds) (%limit-exceeded :seconds seconds (float spent 1d0)))))
    (let ((next (if seconds (+ steps +steps-between-clocks+) (1- (ash 1 62)))))
      (setf (%counter-stop counter) (if limit (min limit next) next)))))

(declaim (inline %step))
(defun %step (counter)
  "Count one step."
  (declare (type %counter counter))
  (when (> (incf (%counter-steps counter)) (%counter-stop counter))
    (%check-counter counter)))

;;; Models

(defclass model ()
  ((program :initarg :program :reader model-program :documentation "The PROGRAM evaluated.")
   (strategy :initarg :strategy :reader model-strategy
             :documentation "How it was evaluated: :SEMI-NAIVE or :NAIVE.")
   (relations :initform (make-hash-table :test 'equal) :reader %model-relations
              :documentation "From a list of a name and an arity to a relation.")
   (constants :initform (%make-constants) :reader %model-constants
              :documentation "The constants, each with its number.")
   (size :initform 0 :accessor model-size
         :documentation "How many facts there are, those given included.")
   (rounds :initform 0 :accessor model-rounds
           :documentation "How many rounds it took, the last one, which found nothing, included.")
   (counter :initarg :counter :reader %model-counter :documentation "The steps it took.")
   (max-facts :initarg :max-facts :reader %model-max-facts
              :documentation "The limit on facts, or NIL."))
  (:documentation "All that follows from a program and some facts. A finished one never
changes, so any number of threads may read it."))

(defun model-steps (model)
  "How many steps it took to find the facts of MODEL. A step is one fact compared with one
atom."
  (%counter-steps (%model-counter model)))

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
      (setf (gethash (list name arity) (%model-relations model)) (%make-relation name arity))))

(defun %relation-of (atom model)
  "The relation of MODEL that ATOM is about, made if there is none."
  (%ensure-relation (atom-relation atom) (length (atom-arguments atom)) model))

(defun %add-fact (tag registers places relation model)
  "Add to RELATION the fact with the number TAG for a tag and the numbers that REGISTERS holds
at PLACES as arguments. Return true if it is new."
  (declare (type simple-vector registers places) (type fixnum tag))
  (let ((key tag) (count (length places)))
    (dotimes (i count) (setf key (%extend-key key (svref registers (svref places i)))))
    (unless (gethash key (%relation-table relation))
      (let ((row (make-array (+ +first-argument+ count))) (place (model-size model))
            (limit (%model-max-facts model)))
        (declare (type fixnum place))
        (when (and limit (>= place limit)) (%limit-exceeded :facts limit (1+ place)))
        (setf (svref row 0) place (svref row 1) tag)
        (dotimes (i count)
          (setf (svref row (+ +first-argument+ i)) (svref registers (svref places i))))
        (%put-in-relation row key relation)
        (setf (model-size model) (1+ place))
        t))))

(defun %counting-vector (count)
  "The vector of the numbers from 0 below COUNT."
  (let ((vector (make-array count)))
    (dotimes (i count vector) (setf (svref vector i) i))))

(defun %add-given-fact (relation arguments model)
  "Add to MODEL the fact that the relation named RELATION holds of the constants ARGUMENTS."
  (let ((numbers (map 'simple-vector
                      (lambda (argument) (%intern-constant argument (%model-constants model)))
                      arguments)))
    (%add-fact 0 numbers (%counting-vector (length numbers))
               (%ensure-relation relation (length numbers) model) model)))

(defun %row-arguments (row model)
  "The arguments of the fact in ROW, as a list of constants."
  (loop for i from +first-argument+ below (length (the simple-vector row))
        collect (%constant (svref row i) (%model-constants model))))

(defun map-facts (function model)
  "Call FUNCTION on each fact of MODEL: on the name of its relation, and a fresh list of its
arguments. The order is that in which they were found. Return NIL."
  (%check-argument function 'function 'function)
  (let ((all (make-array (model-size (%check-argument model 'model 'model)))))
    (loop for relation being the hash-values of (%model-relations model)
          for rows = (%relation-rows relation)
          do (dotimes (i (%rows-count rows))
               (let ((row (svref (%rows-data rows) i)))
                 (setf (svref all (%row-place row)) (cons relation row)))))
    (loop for (relation . row) across all
          do (funcall function (%relation-name relation) (%row-arguments row model)))))
