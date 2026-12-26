;;;; tests/values.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite values-of-terms :parent all :documentation "When two constants are the same.")

(defclass day ()
  ((number :initarg :number :reader day-number :documentation "Days since some first day."))
  (:documentation "A class of a caller's own, to use as a constant."))

(defmethod term-key ((object day))
  "Days are the same when their numbers are."
  (list 'day (day-number object)))

(defun bytes (&rest numbers)
  "A vector of the bytes NUMBERS."
  (make-array (length numbers) :element-type '(unsigned-byte 8) :initial-contents numbers))

(defun fresh (description)
  "A new object for DESCRIPTION, a list of a kind and a value."
  (destructuring-bind (kind value) description
    (ecase kind
      ((:integer :ratio :single :double :complex :character :symbol) value)
      (:string (copy-seq value))
      (:adjustable (make-array (length value) :element-type 'character :adjustable t
                                              :fill-pointer t :initial-contents value))
      (:bytes (apply #'bytes value))
      (:day (make-instance 'day :number value)))))

(defun same-by-hand-p (a b)
  "True if the descriptions A and B stand for the same constant."
  (flet ((kind (description)
           (if (eq (first description) :adjustable) :string (first description))))
    (and (eq (kind a) (kind b))
         (if (eq (kind a) :string)
             (string= (second a) (second b))
             (equal (second a) (second b))))))

(defparameter *descriptions*
  '((:integer 1) (:single 1f0) (:double 1d0) (:day 1) (:string "1") (:character #\1)
    (:bytes (1)) (:bytes (49)) (:integer 49) (:complex #c(1 2)) (:ratio 1/2) (:double 0.5d0)
    (:integer 0) (:string "") (:bytes ()) (:symbol nil) (:symbol t) (:symbol :a) (:symbol a)
    (:string "a") (:string "A") (:character #\a) (:character #\A) (:adjustable "a")
    (:adjustable "") (:bytes (0)) (:bytes (0 0)) (:bytes (1 2 3 4 5 6)) (:bytes (1 2 3 4 5 7))
    (:integer 123456789012345678901234567890) (:integer -1) (:string "day") (:symbol day)
    (:day 49) (:bytes (255)))
  "Constants that could be mistaken for one another.")

(deftest keys-tell-constants-apart
    (:suite values-of-terms
     :claim "Two constants have EQUAL keys exactly when they have the same type and value")
  (dolist (a *descriptions*)
    (dolist (b *descriptions*)
      (expect-equal (same-by-hand-p a b)
                    (equal (term-key (fresh a)) (term-key (fresh b)))
                    :description (format nil "~S and ~S" a b)))))

(deftest numbers-of-constants
    (:suite values-of-terms :trials 200
     :claim "A table of constants gives equal constants one number and others another, from 0 up")
  (with-factors ((picks (list-of (one-of *descriptions*) :max-length 40))
                 (strings (list-of (string-of :max-length 3) :min-length 0 :max-length 150)))
    (let ((constants (cl-datalog::%make-constants)) (seen '()))
      (dolist (description (append picks (mapcar (lambda (s) (list :string s)) strings)))
        (let ((known (assoc description seen :test #'same-by-hand-p))
              (found (cl-datalog::%find-constant (fresh description) constants))
              (number (cl-datalog::%intern-constant (fresh description) constants)))
          (expect-equal (cdr known) found)
          (expect-equal (if known (cdr known) (length seen)) number)
          (unless known (push (cons description number) seen))
          (expect-equal (term-key (fresh description))
                        (term-key (cl-datalog::%constant number constants))))))))

(deftest constants-are-kept-from-changes
    (:suite values-of-terms
     :claim "Changing a string or a vector of bytes after it was put in a table changes nothing there")
  (let* ((constants (cl-datalog::%make-constants))
         (string (copy-seq "read")) (vector (bytes 1 2 3))
         (first (cl-datalog::%intern-constant string constants))
         (second (cl-datalog::%intern-constant vector constants)))
    (setf (char string 0) #\d (aref vector 0) 9)
    (expect-equal "read" (cl-datalog::%constant first constants))
    (expect (equalp (bytes 1 2 3) (cl-datalog::%constant second constants)))
    (expect-equal first (cl-datalog::%find-constant "read" constants))
    (expect-equal second (cl-datalog::%find-constant (bytes 1 2 3) constants))
    (expect-equal nil (cl-datalog::%find-constant string constants))))

(deftest objects-without-a-key
    (:suite values-of-terms
     :claim "A list, a general vector or an unknown object signals NO-TERM-KEY, which holds it")
  (dolist (object (list (list 1 2) (vector 1 2) (make-hash-table) (make-array '(2 2)) #'car))
    (let ((condition (signaled 'no-term-key (lambda () (term-key object)))))
      (expect condition)
      (expect (typep condition 'datalog-error))
      (expect (and condition (eq object (no-term-key-object condition))))
      (expect (search "TERM-KEY" (princ-to-string condition))))))
