;;;; src/relations.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Where the facts of a model are kept.
;;;;
;;;; A fact is a row: a simple vector of its place in the order in which all the facts of the
;;;; model were found, the number of its tag, and the numbers of its arguments. Every list of
;;;; rows here is in that order, so "the facts found before the last round" is the start of
;;;; each, and "the facts found in it" is the end.

(in-package #:cl-datalog)

(deftype %row ()
  "A fact: its place, the number of its tag, and the numbers of its arguments."
  'simple-vector)

(declaim (inline %row-place %row-tag))
(defun %row-place (row)
  "The place of ROW in the order in which facts were found."
  (declare (type %row row))
  (the fixnum (svref row 0)))
(defun %row-tag (row)
  "The number of the tag of ROW."
  (declare (type %row row))
  (the fixnum (svref row 1)))

(defconstant +first-argument+ 2
  "Where the arguments of a fact start in its row.")

;;; Rows that grow

(defstruct (%rows (:constructor %make-rows ()) (:copier nil) (:predicate nil))
  "Rows in order."
  (data (make-array 4) :type simple-vector)
  (count 0 :type fixnum))

(defun %push-row (row rows)
  "Put ROW at the end of ROWS."
  (declare (type %rows rows))
  (let ((data (%rows-data rows)) (count (%rows-count rows)))
    (when (= count (length data))
      (setf data (replace (make-array (* 2 count) :initial-element 0) data)
            (%rows-data rows) data))
    (setf (svref data count) row
          (%rows-count rows) (1+ count))))

(defun %first-from (place rows)
  "The index of the first of ROWS whose place is PLACE or later."
  (declare (type fixnum place) (type %rows rows))
  (let ((data (%rows-data rows)) (low 0) (high (%rows-count rows)))
    (declare (type fixnum low high))
    (loop while (< low high)
          do (let ((middle (floor (+ low high) 2)))
               (if (< (%row-place (svref data middle)) place)
                   (setf low (1+ middle))
                   (setf high middle))))
    low))

;;; Keys: several numbers packed into one integer, so that a table can use EQL.

(defconstant +key-bits+ 31
  "How many bits a number takes in a key. Two of them fit a fixnum of 64-bit Lisps.")

(declaim (inline %extend-key))
(defun %extend-key (key number)
  "KEY with NUMBER after it. A NUMBER of -1 makes a key that no fact has."
  (declare (type fixnum number))
  (+ (ash key +key-bits+) number))

(defun %key-of-row (row columns)
  "The key of the arguments of ROW in COLUMNS, a list of indices."
  (declare (type %row row))
  (let ((key 0))
    (dolist (column columns key)
      (setf key (%extend-key key (svref row (+ +first-argument+ (the fixnum column))))))))

(defun %key-of-registers (registers places)
  "The key of the numbers that REGISTERS holds at PLACES."
  (declare (type simple-vector registers places))
  (let ((key 0))
    (dotimes (i (length places) key)
      (setf key (%extend-key key (svref registers (svref places i)))))))

;;; Relations

(defstruct (%index (:constructor %make-index (columns)) (:copier nil) (:predicate nil))
  "The rows of a relation by the arguments in some columns."
  (columns '() :type list :read-only t)
  (table (make-hash-table) :type hash-table :read-only t))

(defstruct (%relation (:constructor %make-relation (name arity))
                      (:constructor %share-relation (name arity rows table indexes lattice))
                      (:copier nil) (:predicate nil))
  "The facts of one relation: a name with a number of arguments."
  (name nil :read-only t)
  (arity 0 :type fixnum :read-only t)
  (rows (%make-rows) :type %rows :read-only t)
  ;; From the key of a tag and all the arguments to the row.
  (table (make-hash-table) :type hash-table :read-only t)
  (indexes '() :type list)
  ;; For a relation with a lattice: its LATTICE, a table from the key of all the arguments but
  ;; the last to the row that has the value now, and one from the place of a row that took over
  ;; from another to a cons of that and the number of the value that was joined to its own.
  (lattice nil)
  (values (make-hash-table) :type hash-table :read-only t)
  (origins (make-hash-table) :type hash-table :read-only t))

;;; A row whose value has been raised stays where it is, with -1 for a tag.

(declaim (inline %replaced-p))
(defun %replaced-p (row)
  "True if another row has taken the place of ROW, of a relation with a lattice."
  (= -1 (%row-tag row)))

(defun %put-in-index (row index)
  "Add ROW to INDEX."
  (let ((key (%key-of-row row (%index-columns index))) (table (%index-table index)))
    (%push-row row (or (gethash key table)
                       (setf (gethash key table) (%make-rows))))))

(defun %fill-index (index relation)
  "INDEX, with every row of RELATION in it."
  (let* ((rows (%relation-rows relation)) (data (%rows-data rows)))
    (dotimes (i (%rows-count rows) index)
      (%put-in-index (svref data i) index))))

(defun %find-index (columns relation)
  "The index of RELATION on COLUMNS, or NIL if it has none."
  (find columns (%relation-indexes relation) :key #'%index-columns :test #'equal))

(defun %ensure-index (columns relation)
  "The index of RELATION on COLUMNS, made if it has none."
  (or (%find-index columns relation)
      (let ((index (%fill-index (%make-index columns) relation)))
        (push index (%relation-indexes relation))
        index)))

(defun %relation-for-reading (relation)
  "A relation with the rows of RELATION, which must not be added to. An index made for it isn't
put in RELATION."
  (%share-relation (%relation-name relation) (%relation-arity relation)
                   (%relation-rows relation) (%relation-table relation)
                   (%relation-indexes relation) (%relation-lattice relation)))

(defun %put-in-relation (row key relation)
  "Add ROW, whose key with its tag is KEY and isn't in RELATION yet."
  (setf (gethash key (%relation-table relation)) row)
  (%push-row row (%relation-rows relation))
  (dolist (index (%relation-indexes relation))
    (%put-in-index row index)))
