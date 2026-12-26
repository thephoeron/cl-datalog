;;;; src/values.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; When two constants are the same, and the numbers that stand for them.

(in-package #:cl-datalog)

(defgeneric term-key (object)
  (:documentation "The key of OBJECT as a constant of a rule or a fact. Two constants are the
same exactly when their keys are EQUAL. A method for a class of yours should give a list that
starts with the name of the class, so that no other constant has that key, and the key must
not change while a program or a model holds the object."))

(defmethod term-key ((object number))
  "A number is the same as itself in value and type: 1 is not 1.0."
  object)

(defmethod term-key ((object character))
  "A character is the same as itself, letter case included."
  object)

(defmethod term-key ((object symbol))
  "A symbol is the same as itself."
  object)

(defmethod term-key ((object string))
  "Strings are the same when they have the same characters, letter case included."
  ;; A simple string, because ABCL gives EQUAL strings of other kinds other hash codes.
  (coerce object 'simple-string))

(defun %byte-vector-p (object)
  "True if OBJECT is a vector made to hold bytes."
  (and (vectorp object)
       (equal (array-element-type object) (upgraded-array-element-type '(unsigned-byte 8)))
       (every (lambda (element) (typep element '(unsigned-byte 8))) object)))

(defmethod term-key ((object vector))
  "Vectors of bytes are the same when they have the same bytes. Other vectors have no key."
  (if (%byte-vector-p object)
      ;; A string, because SXHASH may look at only the first few elements of a list.
      (cons :bytes (map 'string #'code-char object))
      (call-next-method)))

(defmethod term-key ((object t))
  "Anything else needs a method of its own."
  (error 'no-term-key :object object))

(defun %own-copy (object)
  "OBJECT, or a copy of it if it is a string or a vector of bytes, which the caller could
change later."
  (if (or (stringp object) (%byte-vector-p object)) (copy-seq object) object))

;;; A table that gives each constant a number, from 0. The engine works with the numbers.

(defstruct (%constants (:constructor %make-constants (&optional numbers objects count))
                       (:copier nil) (:predicate nil))
  "The constants of one model, each with its number."
  (numbers (make-hash-table :test 'equal) :type hash-table)
  (objects (make-array 64) :type simple-vector)
  (count 0 :type fixnum))

(defun %copy-constants (constants)
  "CONSTANTS in a table of their own, with the same numbers."
  (let ((numbers (make-hash-table :test 'equal
                                  :size (max 64 (* 2 (%constants-count constants))))))
    (maphash (lambda (key number) (setf (gethash key numbers) number))
             (%constants-numbers constants))
    (%make-constants numbers (copy-seq (%constants-objects constants))
                     (%constants-count constants))))

(defun %find-constant (object constants)
  "The number of OBJECT in CONSTANTS, or NIL if it isn't there."
  (values (gethash (term-key object) (%constants-numbers constants))))

(defun %intern-constant (object constants)
  "The number of OBJECT in CONSTANTS, where it is put if it isn't there."
  (let ((key (term-key object)) (numbers (%constants-numbers constants)))
    (or (gethash key numbers)
        (let ((number (%constants-count constants)) (objects (%constants-objects constants)))
          (when (= number (length objects))
            (setf objects (replace (make-array (* 2 number)) objects)
                  (%constants-objects constants) objects))
          (setf (svref objects number) (%own-copy object)
                (%constants-count constants) (1+ number)
                (gethash (if (stringp key) (copy-seq key) key) numbers) number)))))

(declaim (inline %constant))
(defun %constant (number constants)
  "The constant that NUMBER stands for in CONSTANTS."
  (svref (%constants-objects constants) number))
