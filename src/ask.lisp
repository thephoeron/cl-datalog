;;;; src/ask.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Answering one question without finding all that follows, by magic sets. A program is made
;;;; for the question. In it, a relation with rules has a version for each way in which it is
;;;; asked about, by which of its arguments are known. Beside each version is a relation of
;;;; what is wanted: the known arguments for which somebody asks. A rule of a version starts
;;;; with that, so that nothing else is found, and for each atom of its body, another rule
;;;; says what is then wanted of that.
;;;;
;;;; What a negation or an aggregate looks at must be complete, so that and all that it
;;;; depends on is evaluated in full, with its own rules. So no version ever has to be
;;;; complete, and the new program has strata if the old one had.

(in-package #:cl-datalog)

(defun %rules-by-relation (program)
  "A table from the key of a relation to the rules of PROGRAM with a body for it, in order."
  (let ((table (make-hash-table :test 'equal)))
    (dolist (rule (reverse (program-rules program)) table)
      (when (rule-body rule) (push rule (gethash (%relation-key (rule-head rule)) table))))))

(defun %reach (keys table)
  "A table whose keys are KEYS, those of relations, and those of all that they depend on by the
rules in TABLE."
  (let ((reached (make-hash-table :test 'equal)) (left keys))
    (loop while left
          do (let ((key (pop left)))
               (unless (gethash key reached)
                 (setf (gethash key reached) t)
                 (dolist (rule (gethash key table))
                   (dolist (element (rule-body rule))
                     (dolist (atom (%atoms-in element)) (push (%relation-key atom) left)))))))
    reached))

(defun %wanted-in-full (reached table)
  "The keys of the relations, among those that depend on each other in REACHED, that must be
complete, as a table. The rules are in TABLE."
  (%reach (loop for key being the hash-keys of reached
                append (loop for rule in (gethash key table)
                             append (loop for element in (rule-body rule)
                                          when (%looks-at-absence-p element)
                                            append (mapcar #'%relation-key (%atoms-in element)))))
          table))

(defun %known-flags (atom bound)
  "A list with true for each argument of ATOM that is a constant or in BOUND, a list of names."
  (loop for argument in (atom-arguments atom) collect (and (%known-p argument bound) t)))

(defun %version (atom flags versions)
  "Two atoms for ATOM: one about the version of its relation for FLAGS, and one that says that it
is wanted. Third, true if that version is new in the table VERSIONS."
  (let* ((key (cons (%relation-key atom) flags)) (names (gethash key versions)) (new (null names)))
    (when new
      ;; Symbols in no package. The names are for whoever looks at them in a debugger.
      (setf names (cons (make-symbol (string (atom-relation atom)))
                        (make-symbol (format nil "wanted-~A" (atom-relation atom))))
            (gethash key versions) names))
    (values (make-atom (car names) (atom-arguments atom))
            (make-atom (cdr names) (loop for argument in (atom-arguments atom) for flag in flags
                                         when flag collect argument))
            new)))

(defun %names-in (atom)
  "The names of the variables in ATOM."
  (mapcar #'logic-variable-name (%atom-variables atom)))

(defun %direct-rule (rule flags direct)
  "The rules that take the place of RULE for the version of its relation for FLAGS. DIRECT is a
function of an atom and the names of the variables with values, that returns the atom to match
in its place, and the atom that says that it is wanted, or NIL."
  (multiple-value-bind (head wanted) (funcall direct (rule-head rule) flags)
    (let ((bound (%names-in wanted)) (matched (list wanted)) (rules '())
          (left (mapcar #'list (%positive-atoms (rule-body rule)))))
      (loop while left
            do (let* ((item (%best-atom left bound)) (atom (first item)))
                 (multiple-value-bind (instead wanted)
                     (funcall direct atom (%known-flags atom bound))
                   (when wanted (push (make-rule wanted (reverse matched)) rules))
                   (push instead matched)
                   (setf bound (append (%names-in atom) bound)
                         left (remove item left)))))
      (cons (make-rule head (append (reverse matched)
                                    (remove-if (lambda (e) (typep e 'datalog-atom))
                                               (rule-body rule))))
            rules))))

(defun %directed-program (program goal)
  "Three values: the rules of a program that finds only what the atom GOAL needs of PROGRAM, an
atom to ask about in its place, and a list of the facts that say what is wanted. Fourth, a
table with the keys of the relations whose given facts matter."
  (let* ((table (%rules-by-relation program))
         (reached (%reach (list (%relation-key goal)) table))
         (full (%wanted-in-full reached table))
         (versions (make-hash-table :test 'equal)) (waiting '())
         (rules (loop for key being the hash-keys of full append (gethash key table))))
    (flet ((direct (atom flags)
             (let ((key (%relation-key atom)))
               (if (or (gethash key full) (null (gethash key table)))
                   atom
                   (multiple-value-bind (instead wanted new) (%version atom flags versions)
                     (when new (push (list atom flags) waiting))
                     (values instead wanted))))))
      (multiple-value-bind (instead wanted) (direct goal (%known-flags goal '()))
        (loop while waiting
              do (destructuring-bind (atom flags) (pop waiting)
                   ;; What was given.
                   (let ((given (make-atom (atom-relation atom)
                                           (loop for i below (length flags)
                                                 collect (make-logic-variable
                                                          (format nil "~D" i))))))
                     (multiple-value-bind (instead wanted) (direct given flags)
                       (push (make-rule instead (list wanted given)) rules)))
                   (dolist (rule (gethash (%relation-key atom) table))
                     (setf rules (append (%direct-rule rule flags #'direct) rules)))))
        (values rules instead (and wanted (list wanted)) reached)))))

(defun %untagged (facts)
  "FACTS, or an ARGUMENT-ERROR if one of them is a rule with a tag or a scope."
  (dolist (fact facts facts)
    (when (typep fact 'rule)
      (%check-argument (rule-tag fact) 'null 'tag)
      (%check-argument (rule-scope fact) 'null 'scope))))

(defun %directed-model (program facts goal max-facts max-rounds counter)
  "Two values: a model with all that the atom GOAL needs of PROGRAM and FACTS, and an atom to ask
it about. COUNTER counts the steps."
  (multiple-value-bind (rules atom wanted relevant) (%directed-program program goal)
    (flet ((keep (facts)
             (remove-if-not (lambda (atom) (gethash (%relation-key atom) relevant)) facts)))
      (values (%fill-model
               (make-instance 'model :program (make-program rules) :strategy :semi-naive
                                     :max-facts max-facts)
               (append wanted
                       (keep (mapcar #'%fact-atom facts))
                       (keep (loop for rule in (program-rules program)
                                   unless (rule-body rule) collect (rule-head rule))))
               max-rounds counter)
              atom))))

(defun ask (program facts pattern &key counter (max-steps 100000000) (max-facts 1000000)
                                    (max-rounds 1000000) max-seconds)
  "What ANSWERS would give for PATTERN and the model of PROGRAM and FACTS, in any order, found
without the parts of the model that have nothing to do with it. No rule or fact may have a tag
or a scope. The other arguments are as for EVALUATE, and stop the whole call."
  (%check-argument program 'program 'program)
  (%check-argument max-facts '(or null (integer 0)) 'max-facts)
  (%check-argument max-rounds '(or null (integer 0)) 'max-rounds)
  (%untagged (program-rules program))
  (%untagged (%check-list facts 'facts))
  (let ((goal (%parse-atom pattern)))
    (%call-counting
     counter max-steps max-seconds
     (lambda (counter)
       (multiple-value-bind (model atom)
           (%directed-model program facts goal max-facts max-rounds counter)
         (%answers atom model nil counter))))))
