;;;; tests/tools/timings.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Times both strategies on chains, trees and random graphs, on any Lisp. From the root of
;;;; the repository, for SBCL:
;;;;   sbcl --non-interactive --no-userinit --load tests/tools/timings.lisp
;;;; It prints a table in Markdown. Each time is the mean over as many runs as fill a tenth of
;;;; a second, in milliseconds, garbage collection included. A case is skipped once a smaller
;;;; one of its kind took more than three seconds.

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(push (uiop:getcwd) asdf:*central-registry*)
(asdf:load-system "cl-datalog")

(defpackage #:cl-datalog-timings (:use #:cl #:cl-datalog))
(in-package #:cl-datalog-timings)

(defparameter *paths*
  (program (:- (path ?x ?y) (edge ?x ?y))
           (:- (path ?x ?z) (path ?x ?y) (edge ?y ?z)))
  "What a path is.")

(defun chain (n)
  "N edges in a row."
  (loop for i below n collect (list 'edge i (1+ i))))

(defun tree (depth)
  "A full binary tree with DEPTH levels of edges."
  (loop for i from 1 below (expt 2 depth)
        append (list (list 'edge i (* 2 i)) (list 'edge i (1+ (* 2 i))))))

(defun random-graph (n)
  "N nodes and 2N edges, from a linear congruential generator, so the same on every Lisp."
  (let ((state 20261226))
    (flet ((next () (setf state (mod (+ (* 1103515245 state) 12345) (expt 2 31)))
             (mod (floor state 65536) n)))
      (loop repeat (* 2 n) collect (list 'edge (next) (next))))))

(defparameter *cases*
  (list (list "chain" #'chain '(10 20 40 100 300 1000) 40)
        (list "tree" #'tree '(4 6 8 10 14) 8)
        (list "random graph" #'random-graph '(10 20 40 100 300) 40))
  "Kinds of graph: a name, a function of a size, sizes, and the largest for the naive one.")

(defun milliseconds (function)
  "The mean time that FUNCTION takes, over a tenth of a second or more, and what it returns."
  (loop with start = (get-internal-real-time)
        for runs from 1
        for value = (funcall function)
        for time = (/ (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)
        until (>= time 100)
        finally (return (values (/ time runs) value))))

(format t "~&| Graph | Size | Facts found | Semi-naive: ms | steps | Naive: ms | steps |~%~
           | --- | --- | --- | --- | --- | --- | --- |~%")
(loop for (name graph sizes largest) in *cases*
      do (loop for size in sizes
               for edges = (funcall graph size)
               for time = (multiple-value-bind (time model)
                              (milliseconds (lambda () (evaluate *paths* edges)))
                            (format t "~&| ~A | ~D | ~D | ~,2F | ~D |" name size (model-size model)
                                    time (model-steps model))
                            (if (<= size largest)
                                (multiple-value-bind (time model)
                                    (milliseconds (lambda () (evaluate *paths* edges
                                                                       :strategy :naive)))
                                  (format t " ~,2F | ~D |~%" time (model-steps model)))
                                (format t " | |~%"))
                            (finish-output)
                            time)
               until (> time 3000)))
(uiop:quit 0)
