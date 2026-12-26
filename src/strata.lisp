;;;; src/strata.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; In which order rules are evaluated. A negation or an aggregate looks at what isn't in a
;;;; relation, so the relation must be complete by then. Rules are put in strata, one after
;;;; another, so that it always is. If a relation depends on what isn't in itself, there is no
;;;; such order, and the program is refused.

(in-package #:cl-datalog)

(defun %relation-key (atom)
  "What tells the relation of ATOM from others: its name and its number of arguments."
  (list (atom-relation atom) (length (atom-arguments atom))))

(defgeneric %atoms-in (element)
  (:documentation "Every atom in ELEMENT of a body.")
  (:method ((element datalog-atom)) (list element))
  (:method ((element guard)) '())
  (:method ((element computation)) '())
  (:method ((element negation)) (list (negation-atom element)))
  (:method ((element aggregate)) (mapcan #'%atoms-in (copy-list (aggregate-body element)))))

(defun %looks-at-absence-p (element)
  "True if ELEMENT of a body depends on what isn't in a relation too."
  (typep element '(or negation aggregate)))

(defun %dependencies (rules lattices)
  "A table from the key of each relation that RULES add to, to a list of conses: the key of another
such relation that it depends on, and whether that must be complete. LATTICES is as for
MAKE-PROGRAM."
  (let ((table (make-hash-table :test 'equal)))
    (dolist (rule rules) (setf (gethash (%relation-key (rule-head rule)) table) '()))
    (dolist (rule rules table)
      (let ((head (%relation-key (rule-head rule))) (complete (%complete-atoms rule lattices)))
        (dolist (element (rule-body rule))
          (dolist (atom (%atoms-in element))
            (let ((key (%relation-key atom)))
              (when (nth-value 1 (gethash key table))
                (push (cons key (and (member atom complete) t)) (gethash head table))))))))))

(defun %components (dependencies)
  "The keys of DEPENDENCIES as a list of lists: together are those that depend on each other, and
each list comes after those that it depends on. This is Tarjan's algorithm, with the way to
where it is in a list, so that a long chain of relations doesn't fill the stack."
  (let ((numbers (make-hash-table :test 'equal)) (lows (make-hash-table :test 'equal))
        (open (make-hash-table :test 'equal)) (stack '()) (way '()) (components '()))
    (flet ((enter (key)
             (setf (gethash key numbers) (hash-table-count numbers)
                   (gethash key lows) (gethash key numbers)
                   (gethash key open) t)
             (push key stack)
             (push (cons key (gethash key dependencies)) way))
           (lower (key low)
             (setf (gethash key lows) (min low (gethash key lows))))
           (take-component (key)
             (loop for member = (pop stack)
                   do (setf (gethash member open) nil)
                   collect member
                   until (equal member key))))
      (loop for start being the hash-keys of dependencies
            unless (gethash start numbers)
              do (enter start)
                 (loop while way
                       do (destructuring-bind (key . left) (first way)
                            (let ((next (first (pop (cdr (first way))))))
                              (cond ((null left)
                                     (pop way)
                                     (when way (lower (first (first way)) (gethash key lows)))
                                     (when (= (gethash key numbers) (gethash key lows))
                                       (push (take-component key) components)))
                                    ((not (gethash next numbers)) (enter next))
                                    ((gethash next open)
                                     (lower key (gethash next numbers)))))))))
    (nreverse components)))

(defun %loop-through (from to dependencies)
  "The keys on a shortest way from FROM to TO in DEPENDENCIES, both included."
  (let ((before (make-hash-table :test 'equal))
        (queue (make-array 16 :adjustable t :fill-pointer 0)))
    (setf (gethash from before) :start)
    (vector-push-extend from queue)
    (loop for i from 0
          for key = (aref queue i)
          until (equal key to)
          do (loop for (next) in (gethash key dependencies)
                   unless (gethash next before)
                     do (setf (gethash next before) key)
                        (vector-push-extend next queue)))
    (loop for key = to then (gethash key before)
          until (eq key :start) collect key into way
          finally (return (reverse way)))))

(defun %levels (dependencies)
  "A table from each key of DEPENDENCIES to the number of its stratum, from 0. A relation is in a
later one than those that it needs complete, and in no earlier one than the others."
  (let ((levels (make-hash-table :test 'equal)))
    (dolist (component (%components dependencies) levels)
      (let ((level 0))
        (dolist (key component)
          (loop for (other . absent) in (gethash key dependencies)
                for other-level = (gethash other levels)
                do (cond (other-level
                          (setf level (max level (+ other-level (if absent 1 0)))))
                         ;; Only those of COMPONENT itself have no level yet.
                         (absent
                          (error 'unstratifiable-program
                                 :relations (mapcar #'first (%loop-through other key
                                                                           dependencies)))))))
        (dolist (key component) (setf (gethash key levels) level))))))

(defun %strata (rules lattices)
  "RULES, all with a body, as a list of lists to evaluate one after another. LATTICES is as for
MAKE-PROGRAM."
  (if (notany (lambda (rule) (%complete-atoms rule lattices)) rules)
      (list rules)
      (let* ((levels (%levels (%dependencies rules lattices)))
             (strata (make-array (1+ (loop for level being the hash-values of levels
                                           maximize level))
                                 :initial-element '())))
        (dolist (rule (reverse rules))
          (push rule (aref strata (gethash (%relation-key (rule-head rule)) levels))))
        (coerce strata 'list))))
