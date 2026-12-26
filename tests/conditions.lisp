;;;; tests/conditions.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-datalog-test)

(defsuite conditions :parent all :documentation "What is signaled, and what it says.")

(defun signaled (type function)
  "The condition of TYPE that calling FUNCTION signals, or NIL if it signals none."
  (handler-case (progn (funcall function) nil)
    (condition (condition) (and (typep condition type) condition))))

(deftest argument-errors
    (:suite conditions
     :claim "A value of the wrong type gives an ARGUMENT-ERROR with the value, the type and the name")
  (expect-equal 3 (cl-datalog::%check-argument 3 'integer 'size))
  (expect-equal nil (cl-datalog::%check-argument nil 'list 'facts))
  (let ((condition (signaled 'argument-error
                             (lambda () (cl-datalog::%check-argument "3" 'integer 'size)))))
    (expect (typep condition 'datalog-error))
    (expect (typep condition 'type-error))
    (expect-equal "3" (type-error-datum condition))
    (expect-equal 'integer (type-error-expected-type condition))
    (expect-equal 'size (argument-error-argument condition))
    (expect (search "SIZE must be of type" (princ-to-string condition)))))

(deftest reports-of-circular-values
    (:suite conditions :claim "A report of a circular or very long value is short, and ends")
  (let ((circle (list 1 2 3)))
    (setf (cdddr circle) circle)
    (dolist (value (list circle (make-list 100000 :initial-element 7)
                         (let ((wide (list 1)))
                           (dotimes (i 9 wide)
                             (setf wide (make-list 9 :initial-element wide))))))
      (let ((condition (signaled 'argument-error
                                 (lambda () (cl-datalog::%check-argument value 'string 'name)))))
        (expect (< (length (princ-to-string condition)) 400))))))
