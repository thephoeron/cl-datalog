;;;; src/matching.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Finding the matches of a body. A body becomes a chain of closures, one for each element,
;;;; and each calls the next for every way in which it matches. The values of the variables are
;;;; in registers, a vector of numbers that the closures share, and so are the constants.

(in-package #:cl-datalog)

(defstruct (%search (:constructor %make-search (model counter scope &key question))
                    (:copier nil) (:predicate nil))
  "What the closures of one body share."
  (model nil :type model :read-only t)
  (counter nil :type %counter :read-only t)
  ;; What the body trusts, for the functions that work with tags.
  (scope nil :read-only t)
  ;; True if the model is finished, so that nothing may be added to it.
  (question nil :read-only t)
  ;; For each number of a tag, 1 if the body sees facts with it, 0 if not, or NIL if not known.
  (visible (make-array 8 :initial-element nil) :type simple-vector)
  ;; For each atom of the body, in the order written, the number of the tag of its fact.
  (tags (make-array 0) :type simple-vector)
  (registers (make-array 0) :type simple-vector)
  ;; An alist from the names of variables to their registers.
  (variables '() :type list)
  ;; The names of those variables that have a value at this point of the chain.
  (bound '() :type list)
  ;; An alist from the numbers of constants to their registers.
  (constants '() :type list)
  (count 0 :type fixnum)
  ;; The facts whose place is below OLD were known before the last round, and those below END
  ;; before this one.
  (old 0 :type fixnum)
  (end 0 :type fixnum))

(defun %new-register (search)
  "The number of a register of SEARCH that isn't in use."
  (prog1 (%search-count search) (incf (%search-count search))))

(defun %variable-register (variable search)
  "The register of SEARCH for VARIABLE."
  (let ((name (logic-variable-name variable)))
    (or (cdr (assoc name (%search-variables search) :test #'equal))
        (let ((register (%new-register search)))
          (push (cons name register) (%search-variables search))
          register))))

(defun %constant-register (object search)
  "The register of SEARCH that holds the number of the constant OBJECT, or -1, which matches
nothing, if the model hasn't got it."
  (let ((number (or (%find-constant object (%model-constants (%search-model search))) -1)))
    (or (cdr (assoc number (%search-constants search)))
        (let ((register (%new-register search)))
          (push (cons number register) (%search-constants search))
          register))))

(defun %argument-register (argument search)
  "The register of SEARCH for ARGUMENT, a variable or a constant."
  (if (typep argument 'logic-variable)
      (%variable-register argument search)
      (%constant-register argument search)))

(defun %bound-p (variable search)
  "True if VARIABLE has a value at this point of the chain."
  (member (logic-variable-name variable) (%search-bound search) :test #'equal))

(defun %bind (variables search)
  "Note that VARIABLES have a value from this point of the chain on."
  (dolist (variable variables)
    (pushnew (logic-variable-name variable) (%search-bound search) :test #'equal)))

(defun %finish-registers (search)
  "Make the registers of SEARCH, once all of them are known, and put the constants in."
  (let ((registers (make-array (%search-count search) :initial-element 0)))
    (loop for (number . register) in (%search-constants search)
          do (setf (svref registers register) number))
    (setf (%search-registers search) registers)))

;;; Tags

(defun %find-visible (tag search)
  "Ask the model's function whether the body of SEARCH sees facts with the tag numbered TAG, and
keep the answer."
  (let* ((model (%search-model search)) (visible (%search-visible search)))
    (when (>= tag (length visible))
      (setf visible (replace (make-array (* 2 (1+ tag)) :initial-element nil) visible)
            (%search-visible search) visible))
    (setf (svref visible tag)
          (if (funcall (the function (%model-visible model)) (%search-scope search)
                       (%constant tag (%model-tags model)))
              1
              0))))

(declaim (inline %visible-p))
(defun %visible-p (tag search)
  "True if the body of SEARCH sees facts with the tag numbered TAG."
  (declare (type fixnum tag))
  (let ((visible (%search-visible search)))
    (eql 1 (or (and (< tag (length visible)) (svref visible tag))
               (%find-visible tag search)))))

(defun %combined-tag (rule-tag search)
  "The number of the tag of what follows from the match that SEARCH is at, by a rule whose tag has
the number RULE-TAG."
  (let ((tags (%search-tags search)) (tag rule-tag))
    (dotimes (i (length tags) tag)
      (setf tag (%combine-tags tag (svref tags i) (%search-model search))))))

;;; An atom

(defun %relation-for (atom search)
  "The relation that ATOM is about. If the model is finished and has none, a new one, empty."
  (let ((model (%search-model search)))
    (if (%search-question search)
        (let ((name (atom-relation atom)) (arity (length (atom-arguments atom))))
          (or (%find-relation name arity model) (%make-relation name arity)))
        (%relation-of atom model))))

(defun %index-for (columns relation search)
  "The index of RELATION on COLUMNS, or NIL if every fact had better be compared. A finished
model isn't given a new one: SEARCH makes one for itself, if it is to be used more than once."
  (cond ((null columns) nil)
        ((%search-question search)
         (or (%find-index columns relation)
             (and (%search-bound search) (%fill-index (%make-index columns) relation))))
        (t (%ensure-index columns relation))))

(defun %split-arguments (atom search)
  "How to compare a row with ATOM. Four values: a list of columns whose value is known, a list
of the registers that hold it, a list of conses of a column and the register that takes its
value, and a list of conses of a column and a register that must agree after that."
  (let ((columns '()) (registers '()) (taken '()) (repeated '()) (here '()))
    (loop for argument in (atom-arguments atom)
          for column from 0
          for register = (%argument-register argument search)
          do (cond ((or (not (typep argument 'logic-variable)) (%bound-p argument search))
                    (push column columns) (push register registers))
                   ((member register here) (push (cons column register) repeated))
                   (t (push register here) (push (cons column register) taken))))
    (values (nreverse columns) (nreverse registers) (nreverse taken) (nreverse repeated))))

(defun %columns-and-registers (pairs)
  "Two vectors: the places in a row of the columns of PAIRS, and their registers."
  (values (map 'simple-vector (lambda (pair) (+ +first-argument+ (car pair))) pairs)
          (map 'simple-vector #'cdr pairs)))

(declaim (inline %agree-p))
(defun %agree-p (row places registers wanted)
  "True if ROW holds at each of PLACES what REGISTERS holds at the same one of WANTED."
  (declare (type simple-vector row places registers wanted))
  (dotimes (i (length places) t)
    (unless (= (the fixnum (svref row (svref places i)))
               (the fixnum (svref registers (svref wanted i))))
      (return nil))))

(defun %compile-atom (atom position range indexed search)
  "A function that takes the next closure of the chain and gives the closure that calls it for
each match of ATOM. It is to be called once the registers of SEARCH are made. POSITION is that
of ATOM among the atoms of the body. RANGE says which facts to look at: :ALL, :OLD for what was
known before the last round, or :NEW for what that round found. INDEXED says whether to look
known values up in an index or to compare every fact with them."
  (multiple-value-bind (columns known taken repeated) (%split-arguments atom search)
    (let* ((tagged (and (%model-visible (%search-model search)) t))
           (relation (%relation-for atom search))
           (counter (%search-counter search))
           (index (and indexed (%index-for columns relation search)))
           (keys (coerce known 'simple-vector)))
      (multiple-value-bind (tested wanted)
          (%columns-and-registers (if index '() (mapcar #'cons columns known)))
        (multiple-value-bind (sources targets) (%columns-and-registers taken)
          (multiple-value-bind (again same) (%columns-and-registers repeated)
            (lambda (next)
              (declare (type function next))
              (let ((registers (%search-registers search)))
                (declare (type simple-vector registers sources targets))
                (flet ((match (rows)
                         (declare (type %rows rows))
                         (let ((end (if (eq range :old) (%search-old search) (%search-end search))))
                           (declare (type fixnum end))
                           (loop for i of-type fixnum
                                   from (if (eq range :new)
                                            (%first-from (%search-old search) rows)
                                            0)
                                     below (%rows-count rows)
                                 for row = (svref (%rows-data rows) i)
                                 while (< (%row-place row) end)
                                 ;; What the body doesn't trust is passed over before
                                 ;; anything else is done with it.
                                 when (or (not tagged) (%visible-p (%row-tag row) search))
                                   do (%step counter)
                                      (when (%agree-p row tested registers wanted)
                                        (dotimes (j (length sources))
                                          (setf (svref registers (svref targets j))
                                                (svref row (svref sources j))))
                                        (when (%agree-p row again registers same)
                                          (when tagged
                                            (setf (svref (%search-tags search) position)
                                                  (%row-tag row)))
                                          (funcall next)))))))
                  (if index
                      (let ((table (%index-table index)))
                        (lambda ()
                          (let ((rows (gethash (%key-of-registers registers keys) table)))
                            (when rows (match rows)))))
                      (let ((rows (%relation-rows relation)))
                        (lambda () (match rows)))))))))))))

;;; A guard

(defun %compile-guard (guard search)
  "A function that takes the next closure of the chain and gives the closure that calls it where
GUARD passes."
  (let ((places (mapcar (lambda (v) (%variable-register v search)) (guard-variables guard)))
        (function (guard-function guard))
        (constants (%model-constants (%search-model search))))
    (declare (type function function))
    (lambda (next)
      (declare (type function next))
      (let ((registers (%search-registers search)))
        (flet ((value (place) (%constant (svref registers place) constants)))
          (declare (inline value))
          (case (length places)
            (1 (let ((a (first places)))
                 (lambda () (when (funcall function (value a)) (funcall next)))))
            (2 (let ((a (first places)) (b (second places)))
                 (lambda () (when (funcall function (value a) (value b)) (funcall next)))))
            (t (lambda ()
                 (when (apply function (loop for place in places collect (value place)))
                   (funcall next))))))))))

;;; A body

(defun %known-arguments (atom search)
  "How many arguments of ATOM have a value at this point of the chain."
  (count-if (lambda (argument)
              (or (not (typep argument 'logic-variable)) (%bound-p argument search)))
            (atom-arguments atom)))

(defun %best-atom (atoms search)
  "The one of ATOMS, a list of lists that start with an atom, to match next: one with every
argument known, or else the one with the most, and the first of those."
  (let ((best nil) (score -1))
    (dolist (item atoms best)
      (let* ((atom (first item)) (known (%known-arguments atom search))
             (value (if (= known (length (atom-arguments atom))) most-positive-fixnum known)))
        (when (> value score) (setf best item score value))))))

(defun %chain (makers last)
  "The closure that MAKERS, functions from the next closure to one before it, make of LAST."
  (reduce #'funcall makers :initial-value last :from-end t))

(defun %compile-body (body search &key new)
  "A list of functions, for %CHAIN, that match BODY. The strategy of the model says how. If NEW
is the position of an atom among those of BODY, that one is matched against the facts of the
last round alone, and those before it against older ones, so that no match is found twice."
  (let* ((atoms (loop for atom in (remove-if-not (lambda (e) (typep e 'datalog-atom)) body)
                      for i from 0
                      collect (list atom i (cond ((or (null new) (> i new)) :all)
                                               ((= i new) :new)
                                               (t :old)))))
         (naive (eq (model-strategy (%search-model search)) :naive))
         (first (and new (nth new atoms)))
         (makers '()))
    (when (%model-visible (%search-model search))
      (setf (%search-tags search) (make-array (length atoms) :initial-element 0)))
    (loop while atoms
          do (let ((item (or first (if naive (first atoms) (%best-atom atoms search)))))
               (destructuring-bind (atom position range) item
                 (push (%compile-atom atom position range (not naive) search) makers)
                 (%bind (%atom-variables atom) search))
               (setf atoms (remove item atoms) first nil)))
    (dolist (element body)
      (when (typep element 'guard) (push (%compile-guard element search) makers)))
    (nreverse makers)))
