;;;; src/lattice.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Relations that keep one value for each key: the join of all that follow, in a lattice. The
;;;; value is the last argument.
;;;;
;;;; While rules fire, a value may still grow. A rule may use one that isn't final only so that
;;;; a greater one can but add to what the rule gives: to compute the value of a head that is
;;;; joined too, or in a test. For any other use, the relation must be complete.

(in-package #:cl-datalog)

(defclass lattice ()
  ((join :initarg :join :reader lattice-join
         :documentation "A function of two values that gives the least one above both.")
   (finite-height :initarg :finite-height :reader lattice-finite-height-p
                  :documentation "True if no value can be raised again and again for ever."))
  (:documentation "How two values become one."))

(defun make-lattice (join &key finite-height)
  "The lattice in which JOIN, a function of two values, gives the least value above both. It must
be associative and commutative, and give its argument for two that are the same. FINITE-HEIGHT
is your word that no value can be raised for ever."
  (make-instance 'lattice :join (%check-argument join 'function 'join)
                          :finite-height (and finite-height t)))

(defun %check-lattices (lattices)
  "A copy of LATTICES, or an ARGUMENT-ERROR if it isn't a list of lists of the name of a relation, a
number of arguments and a LATTICE, with one lattice for each relation."
  (loop for (item . rest) on (%check-list lattices 'lattices)
        do (%check-argument item '(cons %name (cons (integer 1) (cons lattice null))) 'lattices)
           (let ((other (find item rest :test (lambda (a b) (and (equal (first a) (first b))
                                                                 (eql (second a) (second b)))))))
             (when other (%check-argument (third other) `(eql ,(third item)) 'lattices)))
        collect (copy-list item)))

(defun %lattice-of (atom lattices)
  "The LATTICE in LATTICES for the relation of ATOM, or NIL."
  (let ((key (%relation-key atom)))
    (third (find-if (lambda (item) (and (equal (first item) (first key))
                                        (eql (second item) (second key))))
                    lattices))))

(defun %value-argument (atom)
  "The last argument of ATOM."
  (first (last (atom-arguments atom))))

(defun %count-uses (variable atoms)
  "How many arguments of ATOMS are VARIABLE."
  (loop for atom in atoms
        sum (count-if (lambda (a) (and (typep a 'logic-variable) (%same-variable-p a variable)))
                      (atom-arguments atom))))

(defun %growing-variables (atoms rule)
  "The variables of RULE that hold the values of ATOMS, or something computed from them."
  (let ((growing (remove-if-not (lambda (a) (typep a 'logic-variable))
                                (mapcar #'%value-argument atoms))))
    (loop
      (let ((more (loop for element in (rule-body rule)
                        when (and (typep element 'computation)
                                  (intersection (computation-variables element) growing
                                                :test #'%same-variable-p)
                                  (not (member (computation-variable element) growing
                                               :test #'%same-variable-p)))
                          collect (computation-variable element))))
        (unless more (return growing))
        (setf growing (append more growing))))))

(defun %adds-only-p (rule atoms lattices)
  "True if RULE can use values of ATOMS, those of its body with a lattice, that aren't final."
  (let* ((head (rule-head rule)) (body (rule-body rule))
         (positive (%positive-atoms body))
         ;; Where a value may be: once in an atom of the body or in a computation, and as the
         ;; value of the head.
         (head-atoms (if (%lattice-of head lattices)
                         (list (make-atom (atom-relation head) (butlast (atom-arguments head))))
                         (list head))))
    (and (every (lambda (atom) (typep (%value-argument atom) 'logic-variable)) atoms)
         (every (lambda (variable)
                  (and (= 1 (+ (%count-uses variable positive)
                               (count-if (lambda (e)
                                           (and (typep e 'computation)
                                                (%same-variable-p variable (computation-variable e))))
                                         body)))
                       (zerop (%count-uses variable head-atoms))
                       (notany (lambda (e)
                                 (typecase e
                                   (negation (plusp (%count-uses variable (list (negation-atom e)))))
                                   (aggregate (member variable (cons (aggregate-variable e)
                                                                     (%variables-in (aggregate-body e)))
                                                      :test #'%same-variable-p))))
                               body)))
                (%growing-variables atoms rule)))))

(defun %complete-atoms (rule lattices)
  "The atoms of the body of RULE whose relations must be complete before it is applied."
  (let ((atoms (remove-if-not (lambda (atom) (%lattice-of atom lattices))
                              (%positive-atoms (rule-body rule)))))
    (append (loop for element in (rule-body rule)
                  when (%looks-at-absence-p element) append (%atoms-in element))
            (and atoms (not (%adds-only-p rule atoms lattices)) atoms))))
