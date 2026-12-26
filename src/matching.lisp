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
  ;; True if atoms also match the values that a relation with a lattice had before.
  (history nil)
  ;; The numbers below this one stand for constants of the model. In a question, computed values
  ;; that the model hasn't got have the numbers from there on, in a table of their own.
  (known most-positive-fixnum :type fixnum)
  (others nil :type (or null %constants))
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

(defun %rule-tag-numbers (rule search)
  "Two values: the number in the model of SEARCH of the tag of RULE, and that of the tag for all
that it sees, or NIL if that has no part in what follows from it."
  (let ((model (%search-model search)) (finished (%search-question search)))
    (values (%tag-number (rule-tag rule) model finished)
            (and (%model-visible model) (some #'%looks-at-absence-p (rule-body rule))
                 (%tag-number (funcall (the function (%model-scope-tag model)) (rule-scope rule))
                              model finished)))))

(defun %start-question (search)
  "SEARCH, ready for a question to its model, which is finished."
  (let ((model (%search-model search)))
    (setf (%search-known search) (%constants-count (%model-constants model))
          (%search-others search) (%make-constants)
          (%search-end search) (%model-end model)))
  search)

(defun %number-for (object search)
  "The number that stands for OBJECT, a computed value, in SEARCH."
  (let ((constants (%model-constants (%search-model search))))
    (if (%search-question search)
        (or (%find-constant object constants)
            (+ (%search-known search) (%intern-constant object (%search-others search))))
        (%intern-constant object constants))))

(declaim (inline %value))
(defun %value (register search)
  "The constant whose number is in REGISTER of SEARCH."
  (declare (type fixnum register))
  (let ((number (svref (%search-registers search) register)) (known (%search-known search)))
    (declare (type fixnum number))
    (if (< number known)
        (%constant number (%model-constants (%search-model search)))
        (%constant (- number known) (%search-others search)))))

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

(defun %combined-tag (rule-tag scope-tag search)
  "The number of the tag of what follows from the match that SEARCH is at, by a rule whose tag has
the number RULE-TAG. SCOPE-TAG is NIL, or the number of a tag to add at the end."
  (let ((tags (%search-tags search)) (tag rule-tag) (model (%search-model search))
        (finished (%search-question search)))
    (dotimes (i (length tags))
      (setf tag (%combine-tags tag (svref tags i) model finished)))
    (if scope-tag (%combine-tags tag scope-tag model finished) tag)))

;;; An atom

(defclass %candidates (datalog-atom)
  ((elsewhere :initarg :elsewhere :reader %candidates-relation
              :documentation "The relation in which to look, which isn't one of the model."))
  (:documentation "An atom that matches the facts of a relation from elsewhere, whatever their
place and their tag."))

(defun %relation-for (atom search)
  "The relation that ATOM is about. If the model is finished and has none, a new one, empty."
  (let ((model (%search-model search)))
    (cond ((typep atom '%candidates) (%candidates-relation atom))
          ((not (%search-question search)) (%relation-of atom model))
          (t (let ((name (atom-relation atom)) (arity (length (atom-arguments atom))))
               (or (%find-relation name arity model) (%make-relation name arity)))))))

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
of ATOM among the atoms of the body, or NIL inside an aggregate. RANGE says which facts to look
at: :ALL, :OLD for what was known before the last round, :NEW for what that round found, or
:ELSEWHERE for %CANDIDATES. INDEXED says whether to look known values up in an index or to compare every fact with them."
  (multiple-value-bind (columns known taken repeated) (%split-arguments atom search)
    (let* ((tagged (and (%model-visible (%search-model search)) (not (eq range :elsewhere))))
           (relation (%relation-for atom search))
           (counter (%search-counter search))
           (lattice (and (%relation-lattice relation)
                         (not (and position (%search-history search)))))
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
                         (let ((end (case range
                                      (:old (%search-old search))
                                      (:elsewhere most-positive-fixnum)
                                      (t (%search-end search)))))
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
                                 if (or (and tagged (not (%visible-p (%row-tag row) search)))
                                        (and lattice (%replaced-p row)))
                                   do (%pass-over counter)
                                 else
                                   do (%step counter)
                                      (when (%agree-p row tested registers wanted)
                                        (dotimes (j (length sources))
                                          (setf (svref registers (svref targets j))
                                                (svref row (svref sources j))))
                                        (when (%agree-p row again registers same)
                                          (when (and tagged position)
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

;;; The other elements

(defgeneric %compile-element (element search)
  (:documentation "A function that takes the next closure of the chain and gives the closure that
calls it where ELEMENT, which isn't an atom, holds. It is to be called once the registers of
SEARCH are made."))

(defun %caller (function variables search)
  "A function of no arguments that calls FUNCTION on the values of VARIABLES in SEARCH."
  (declare (type function function))
  (let ((places (loop for v in variables collect (%variable-register v search))))
    (case (length places)
      (1 (let ((a (first places)))
           (lambda () (funcall function (%value a search)))))
      (2 (let ((a (first places)) (b (second places)))
           (lambda () (funcall function (%value a search) (%value b search)))))
      (t (lambda ()
           (apply function (loop for place in places collect (%value place search))))))))

(defmethod %compile-element ((guard guard) search)
  "Go on where the function of GUARD returns true."
  (let ((caller (%caller (guard-function guard) (guard-variables guard) search)))
    (declare (type function caller))
    (lambda (next)
      (declare (type function next))
      (lambda () (when (funcall caller) (funcall next))))))

(defun %setter (variable search)
  "A function of an object that gives VARIABLE its number, or, if VARIABLE has a value at this
point of the chain, compares the two. It returns true unless they differ."
  (let ((bound (%bound-p variable search)) (register (%variable-register variable search)))
    (lambda (object)
      (let ((number (%number-for object search)) (registers (%search-registers search)))
        (if bound
            (= (the fixnum number) (the fixnum (svref registers register)))
            (progn (setf (svref registers register) number) t))))))

(defmethod %compile-element ((computation computation) search)
  "Give the variable of COMPUTATION its value, or compare it with the one it has."
  (let ((caller (%caller (computation-function computation) (computation-variables computation)
                         search))
        (setter (%setter (computation-variable computation) search)))
    (declare (type function caller setter))
    (lambda (next)
      (declare (type function next))
      (lambda () (when (funcall setter (funcall caller)) (funcall next))))))

(defmethod %compile-element ((negation negation) search)
  "Go on where no fact that the body sees matches the atom of NEGATION, whose arguments all have
values."
  (multiple-value-bind (columns known) (%split-arguments (negation-atom negation) search)
    (let* ((model (%search-model search)) (tagged (and (%model-visible model) t))
           (naive (eq (model-strategy model) :naive)) (counter (%search-counter search))
           (relation (%relation-for (negation-atom negation) search))
           (index (and tagged (not naive) (%index-for columns relation search)))
           (keys (coerce known 'simple-vector)))
      (multiple-value-bind (tested wanted) (%columns-and-registers (mapcar #'cons columns known))
        (flet ((key () (%key-of-registers (%search-registers search) keys))
               (match-in-p (rows)
                 (loop for i of-type fixnum from 0 below (%rows-count rows)
                       for row = (svref (%rows-data rows) i)
                         thereis (cond ((or (and tagged (not (%visible-p (%row-tag row) search)))
                                            (%replaced-p row))
                                        (%pass-over counter)
                                        nil)
                                       (t (%step counter)
                                          (%agree-p row tested (%search-registers search)
                                                    wanted))))))
          (lambda (next)
            (declare (type function next))
            (cond (index
                   (lambda ()
                     (let ((rows (gethash (key) (%index-table index))))
                       (unless (and rows (match-in-p rows)) (funcall next)))))
                  ((or tagged naive)
                   (lambda ()
                     (unless (match-in-p (%relation-rows relation)) (funcall next))))
                  ;; Without tags, the key of the arguments is that of the fact.
                  (t (lambda ()
                       (let ((row (gethash (key) (%relation-table relation))))
                         (if (and row (not (%replaced-p row)))
                             (%step counter)
                             (funcall next))))))))))))

;;; Aggregates

(defun %rank (number)
  "What decides between numbers that are = and not the same, so that the order in which they come
doesn't: rationals first, then the shorter floats, and -0.0 before 0.0."
  (etypecase number
    (rational 0)
    (float (+ (* 2 (float-digits number)) (if (minusp (float-sign number)) 0 1)))))

(defun %less-p (a b)
  "True if the real number A comes before B."
  (or (< a b) (and (= a b) (< (%rank a) (%rank b)))))

(defun %accumulator (operation)
  "Three functions for OPERATION: one that starts anew, one that takes a value, and one that gives
the result, or NIL if there is none."
  (let ((result nil))
    (flet ((best (better-p)
             (values (lambda () (setf result nil))
                     (lambda (value)
                       (%check-argument value 'real operation)
                       (when (or (null result) (funcall better-p value result))
                         (setf result value)))
                     (lambda () result))))
      (ecase operation
        (:count (values (lambda () (setf result 0))
                        (lambda (value) (declare (ignore value)) (incf result))
                        (lambda () result)))
        (:sum (let ((real 0) (imaginary 0) (widest nil) (complex nil))
                (values (lambda () (setf real 0 imaginary 0 widest nil complex nil))
                        (lambda (value)
                          (%check-argument value 'number operation)
                          (when (complexp value) (setf complex t))
                          (dolist (part (list (realpart value) (imagpart value)))
                            (when (and (floatp part)
                                       (or (null widest) (> (float-digits part) (float-digits widest))))
                              (setf widest part)))
                          ;; Exactly, so that the order makes no difference.
                          (incf real (rational (realpart value)))
                          (incf imaginary (rational (imagpart value))))
                        (lambda ()
                          (flet ((rounded (part) (if widest (float part widest) part)))
                            (if complex
                                (complex (rounded real) (rounded imaginary))
                                (rounded real)))))))
        (:min (best #'%less-p))
        (:max (best (lambda (a b) (%less-p b a))))))))

(defun %own-registers (variables search)
  "The registers of VARIABLES in SEARCH, as a vector."
  (map 'simple-vector (lambda (v) (%variable-register v search))
       (remove-duplicates variables :test #'%same-variable-p)))

(defmethod %compile-element ((aggregate aggregate) search)
  "Give the variable of AGGREGATE the result over all the matches of its body, or compare it with
the value it has. Go on unless there is no result."
  (let* ((outer (%search-bound search)) (term (aggregate-term aggregate))
         (body (aggregate-body aggregate))
         (makers (%compile-elements body search
                                    (loop for atom in (%positive-atoms body)
                                          collect (list atom nil :all))
                                    outer))
         (own (%own-registers (%variables-in body) search))
         (register (and term (%variable-register term search)))
         ;; With tags, two facts can make the same match, which counts once.
         (tagged (%model-visible (%search-model search))))
    (setf (%search-bound search) outer)
    (let ((setter (%setter (aggregate-variable aggregate) search)))
      (declare (type function setter))
      (multiple-value-bind (start take result) (%accumulator (aggregate-operation aggregate))
        (declare (type function start take result))
        (lambda (next)
          (declare (type function next))
          (let* ((seen nil)
                 (chain (%chain makers
                                (lambda ()
                                  (let ((key (and seen (%key-of-registers
                                                        (%search-registers search) own))))
                                    (unless (and seen (gethash key seen))
                                      (when seen (setf (gethash key seen) t))
                                      (funcall take (and register (%value register search)))))))))
            (declare (type function chain))
            (lambda ()
              (funcall start)
              (setf seen (and tagged (make-hash-table)))
              (funcall chain)
              (let ((value (funcall result)))
                (when (and value (funcall setter value)) (funcall next))))))))))

;;; A body

(defun %known-p (argument bound)
  "True if ARGUMENT is a constant, or a variable whose name is in the list BOUND."
  (or (not (typep argument 'logic-variable))
      (member (logic-variable-name argument) bound :test #'equal)))

(defun %best-atom (atoms bound &optional (size (constantly 0)))
  "The one of ATOMS, a list of lists that start with an atom, to match next, when the variables
whose names are in BOUND have values: one with every argument known, or else the one with the
most, and of those the one for which SIZE gives the least, and the first."
  (declare (type function size))
  (let ((best nil) (score -1) (least 0))
    (dolist (item atoms best)
      (let* ((atom (first item)) (size (funcall size atom))
             (known (count-if (lambda (a) (%known-p a bound)) (atom-arguments atom)))
             (value (if (= known (length (atom-arguments atom))) most-positive-fixnum known)))
        (when (or (> value score) (and (= value score) (< size least)))
          (setf best item score value least size))))))

(defun %chain (makers last)
  "The closure that MAKERS, functions from the next closure to one before it, make of LAST."
  (reduce #'funcall makers :initial-value last :from-end t))

(defun %compile-elements (body search atoms outside)
  "A list of functions, for %CHAIN, that match BODY. ATOMS is a list of its atoms, each a list of
an atom, its position or NIL, and a range. If one has a fourth element that is true, it is to
be matched first. OUTSIDE is a list of the names of the variables that something outside of
BODY gives values. Others may have values too, if a fact is asked about, but a rule wouldn't
have found them yet, so nothing that waits for them goes on because of that."
  (let ((naive (eq (model-strategy (%search-model search)) :naive))
        (first (find-if #'fourth atoms)) (makers '())
        ;; When facts that went are looked for again, the relations are about as big as they
        ;; will be. Otherwise most are still empty.
        (size (if (find :elsewhere atoms :key #'third)
                  (lambda (atom) (%rows-count (%relation-rows (%relation-for atom search))))
                  (constantly 0))))
    (loop while atoms
          do (let ((item (or first (if naive (first atoms) (%best-atom atoms (%search-bound search) size)))))
               (destructuring-bind (atom position range &optional first) item
                 (declare (ignore first))
                 (push (%compile-atom atom position range (not naive) search) makers)
                 (%bind (%atom-variables atom) search))
               (setf atoms (remove item atoms) first nil)))
    (dolist (element (%turns body (mapcar #'make-logic-variable outside)))
      (push (%compile-element element search) makers)
      (%bind (%given-variables element) search))
    (nreverse makers)))

(defun %compile-body (body search &key new candidates)
  "A list of functions, for %CHAIN, that match BODY. The strategy of the model says how. If NEW
is the position of an atom among those of BODY, that one is matched against the facts of the
last round alone, and those before it against older ones, so that no match is found twice.
CANDIDATES is NIL, or a %CANDIDATES to match before anything else."
  (let ((atoms (loop for atom in (%positive-atoms body)
                     for i from 0
                     collect (cond ((or (null new) (> i new)) (list atom i :all))
                                   ((= i new) (list atom i :new t))
                                   (t (list atom i :old))))))
    (when (%model-visible (%search-model search))
      (setf (%search-tags search) (make-array (length atoms) :initial-element 0)))
    (%compile-elements body search
                       (if candidates (cons (list candidates nil :elsewhere t) atoms) atoms)
                       '())))
