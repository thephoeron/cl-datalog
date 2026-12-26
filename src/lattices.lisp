;;;; src/lattices.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Lattices from hyperlattices, for relations with a lattice. This is a system of its own, so
;;;; that the engine depends on no other library.

(defpackage #:cl-datalog/lattices
  (:documentation "Lattices from the library hyperlattices, for relations of cl-datalog.")
  (:use #:common-lisp)
  (:export #:lattice-of))

(in-package #:cl-datalog/lattices)

(defun lattice-of (structure)
  "The CL-DATALOG:LATTICE whose join is that of STRUCTURE, a lattice of hyperlattices. It has finite
height if STRUCTURE has finitely many elements, or is the lattice of the projections on a space,
where each step up adds a dimension. A structure whose join may be a set, like most
hyperlattices, is refused, because nothing says what a relation should do with it."
  (unless (typep structure 'hyperlattices:lattice)
    (error 'cl-datalog:argument-error :datum structure :argument 'structure
                                      :expected-type 'hyperlattices:lattice))
  (cl-datalog:make-lattice
   (lambda (a b) (hyperlattices:join structure a b))
   :finite-height (typep structure '(or hyperlattices:finite-hyperstructure
                                     hyperlattices:projection-lattice))))
