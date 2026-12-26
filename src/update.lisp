;;;; src/update.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; A new model from an old one when some of the facts given have changed, by deleting too much
;;;; and finding again what still follows.
;;;;
;;;; 1. Beside the facts of the old model, find all that rested on a fact that is taken away, in
;;;;    whatever way it did. For each relation there is one of the facts that are to go.
;;;; 2. Copy the rest, in order. Whatever it rests on is copied too, and still before it.
;;;; 3. Add the new facts, and go through the strata. In the first round, a rule is tried where
;;;;    it gives a fact that went, and where it needs a new one. After that all is as usual.
;;;;
;;;; A rule that needs a relation complete is different, since it can lose and give facts
;;;; whenever that relation changes in any way. If it may have, all that the rule gave goes, and
;;;; in the first round it is tried everywhere. The same is done for rules that use or give the
;;;; values of a relation with a lattice, and all the values of such a relation go at once.

(in-package #:cl-datalog)

(defun %find-row (atom tag model)
  "The row of the fact of MODEL that ATOM, without variables, says, with TAG, or NIL."
  (let ((relation (%find-relation (atom-relation atom) (length (atom-arguments atom)) model))
        (key (%tag-number tag model t)))
    (when relation
      (dolist (argument (atom-arguments atom)
                        (values (gethash key (%relation-table relation))))
        (setf key (%extend-key key (or (%find-constant argument (%model-constants model)) -1)))))))

(defun %places-of (facts model)
  "A table with the places of those of FACTS, as for %FACT-ATOM, that MODEL has."
  (let ((places (make-hash-table)))
    (dolist (fact facts places)
      (multiple-value-bind (atom tag) (%fact-atom fact)
        (let ((row (%find-row atom tag model)))
          (when row (setf (gethash (%row-place row) places) t)))))))

(defun %changed-relations (facts rules)
  "A table with the keys of the relations of FACTS, as for %FACT-ATOM, and of all those that
depend on them by RULES."
  (let ((changed (make-hash-table :test 'equal)))
    (dolist (fact facts) (setf (gethash (%relation-key (%fact-atom fact)) changed) t))
    (loop
      (let ((before (hash-table-count changed)))
        (dolist (rule rules)
          (when (loop for element in (rule-body rule)
                        thereis (loop for atom in (%atoms-in element)
                                        thereis (gethash (%relation-key atom) changed)))
            (setf (gethash (%relation-key (rule-head rule)) changed) t)))
        (when (= before (hash-table-count changed)) (return changed))))))

(defun %whole-p (rule changed lattices)
  "True if RULE needs one of the relations CHANGED complete, or uses or gives values of one with
one of LATTICES."
  (flet ((changed-p (atom) (gethash (%relation-key atom) changed)))
    (or (some #'changed-p (%complete-atoms rule lattices))
        (loop for atom in (cons (rule-head rule) (%positive-atoms (rule-body rule)))
                thereis (and (%lattice-of atom lattices) (changed-p atom))))))

(defun %going-rules (rules changed lattices going)
  "Two values: rules that say which facts go because others do, for RULES with a head in CHANGED,
and rules that say that all go that a rule gave. GOING gives the atom that says that one goes.
Facts of relations with one of LATTICES don't come into this: if one may go, all do."
  (let ((by-others '()) (all '()))
    (dolist (rule rules (values by-others all))
      (when (and (gethash (%relation-key (rule-head rule)) changed)
                 (not (%lattice-of (rule-head rule) lattices)))
        (flet ((with-body (body)
                 (make-rule (funcall going (rule-head rule)) body
                            :tag (rule-tag rule) :scope (rule-scope rule))))
          (when (%whole-p rule changed lattices) (push (with-body (rule-body rule)) all))
          (loop for (element . after) on (rule-body rule)
                for before = '() then (append before (list last))
                for last = element
                do (when (and (typep element 'datalog-atom)
                              (gethash (%relation-key element) changed)
                              (not (%lattice-of element lattices)))
                     ;; One place at a time, also if an object stands in several.
                     (push (with-body (append before (list (funcall going element)) after))
                           by-others))))))))

(defun %model-beside (model)
  "A model with the facts of MODEL, to which others can be added, but none to a relation of
MODEL. Its constants and tags are its own."
  (let ((relations (make-hash-table :test 'equal)) (combined (make-hash-table)))
    (maphash (lambda (key relation)
               (setf (gethash key relations) (%relation-for-reading relation)))
             (%model-relations model))
    (maphash (lambda (key tag) (setf (gethash key combined) tag)) (%model-combined model))
    (make-instance 'model :program (model-program model) :strategy :semi-naive :max-facts nil
                          :visible (%model-visible model) :combine (%model-combine model)
                          :scope-tag (%model-scope-tag model)
                          :relations relations :end (%model-end model)
                          :constants (%copy-constants (%model-constants model))
                          :tags (%copy-constants (%model-tags model)) :combined combined)))

(defun %key-with-tag (row)
  "The key of the tag and the arguments of ROW."
  (let ((key (max 0 (%row-tag row))))
    (loop for i from +first-argument+ below (length (the simple-vector row))
          do (setf key (%extend-key key (svref row i))))
    key))

(defun %copy-row (row relation model copies)
  "Add to RELATION of MODEL the fact in ROW, which comes from another model. COPIES is a table from
the place of a row there to its copy, for relations with a lattice."
  (let ((copy (copy-seq (the simple-vector row))) (place (%model-end model)))
    (setf (svref copy 0) place (%model-end model) (1+ place))
    (%put-in-relation copy (%key-with-tag row) relation)
    (when (%relation-lattice relation)
      (setf (gethash (%row-place row) copies) copy)
      (if (%replaced-p row)
          (incf (%model-replaced model))
          (setf (gethash (floor (%key-with-tag row) (ash 1 +key-bits+)) (%relation-values relation))
                copy)))))

(defun %copy-origin (row from to copies)
  "If ROW of the relation FROM took over from another, note that for its copy in the relation TO.
COPIES is as for %COPY-ROW."
  (let ((origin (gethash (%row-place row) (%relation-origins from))))
    (when origin
      (setf (gethash (%row-place (gethash (%row-place row) copies)) (%relation-origins to))
            (cons (gethash (%row-place (car origin)) copies) (cdr origin))))))

(defun %going-facts (model rules changed removed max-rounds)
  "Two values: a model beside MODEL that also has the facts that go when those at the places
REMOVED do, and a function from the name of a relation and its number of arguments to the
relation there of those that go, or NIL."
  (let ((beside (%model-beside model)) (names (make-hash-table :test 'equal))
        (lattices (program-lattices (model-program model))))
    (flet ((going (atom)
             (let ((key (%relation-key atom)))
               (make-atom (or (gethash key names)
                              (setf (gethash key names)
                                    (make-symbol (string (atom-relation atom)))))
                          (atom-arguments atom)))))
      (multiple-value-bind (by-others all) (%going-rules rules changed lattices #'going)
        (let ((end (%model-end model)))
          (%map-rows (lambda (relation row)
                       (when (gethash (%row-place row) removed)
                         (let ((atom (make-atom (%relation-name relation)
                                                (%row-arguments row model))))
                           (%copy-row row (%relation-of (going atom) beside) beside nil))))
                     model)
          (%evaluate-from end (loop for rule in all collect (%compile-rule rule beside))
                          (%later-rules by-others beside :every t) beside max-rounds))))
    (values beside
            (lambda (name arity)
              (let ((symbol (gethash (list name arity) names)))
                (and symbol (%find-relation symbol arity beside)))))))

(defun %first-functions (rules changed going model)
  "The functions for the first round of RULES, those of a stratum: for one that %WHOLE-P is true
of, everywhere, and for the others, where they give a fact that GOING, as from %GOING-FACTS,
has."
  (loop with lattices = (program-lattices (model-program model))
        for rule in rules
        for head = (rule-head rule)
        for gone = (funcall going (atom-relation head) (length (atom-arguments head)))
        if (%whole-p rule changed lattices) collect (%compile-rule rule model)
          else if gone
            collect (%compile-rule rule model
                                   :candidates (make-instance '%candidates
                                                              :elsewhere gone
                                                              :relation (atom-relation head)
                                                              :arguments (atom-arguments head)))))

(defun %fact-key (atom)
  "What tells the fact that ATOM says from others."
  (cons (%relation-key atom) (mapcar #'term-key (atom-arguments atom))))

(defun %same-fact-p (a b)
  "True if the atoms A and B say the same fact."
  (equal (%fact-key a) (%fact-key b)))

(defun %copy-staying (model new changed going removed)
  "Copy to the model NEW the facts of MODEL that stay when those at the places REMOVED are taken
away. CHANGED has the relations that may change, and GOING is from %GOING-FACTS."
  (let ((copies (make-hash-table)) (given (%model-given new)))
    (%map-rows
     (lambda (relation row)
       (let* ((name (%relation-name relation)) (arity (%relation-arity relation))
              (gone (funcall going name arity))
              (stays (and (%given-p (%row-place row) model)
                          (not (gethash (%row-place row) removed)))))
         (unless (if (%relation-lattice relation)
                     (gethash (list name arity) changed)
                     (and gone (not stays) (gethash (%key-with-tag row) (%relation-table gone))))
           (when stays (setf (gethash (%model-end new) given) t))
           (let ((copy (%ensure-relation name arity new)))
             (%copy-row row copy new copies)
             (when (%relation-lattice relation) (%copy-origin row relation copy copies))))))
     model :replaced t)))

(defun %add-given (fact model)
  "Add FACT, as for %FACT-ATOM, to MODEL, and note that it was given."
  (let ((end (%model-end model)) (given (%model-given model)))
    (%add-fact-from fact model)
    (if (> (%model-end model) end)
        (setf (gethash end given) t)
        (multiple-value-bind (atom tag) (%fact-atom fact)
          (let ((row (%find-row atom tag model)))
            (when row (setf (gethash (%row-place row) given) t)))))))

(defun %updated-model (model add remove max-facts max-rounds counter)
  "The model for UPDATE."
  (let* ((start (%counter-steps counter)) (program (model-program model))
         (lattices (program-lattices program)) (own (remove-if #'rule-body (program-rules program)))
         (rules (remove-if-not #'rule-body (program-rules program))))
    (flet ((joined (facts)
             ;; What relations with a lattice were given is on a list, not in their rows.
             (if lattices
                 (remove-if-not (lambda (f) (%lattice-of f lattices)) (mapcar #'%fact-atom facts))
                 '()))
           (others (facts)
             (if lattices
                 (remove-if (lambda (f) (%lattice-of (%fact-atom f) lattices)) facts)
                 facts)))
      (let* ((staying (%places-of (append (others add) (others own)) model))
             (removed (%places-of (others remove) model))
             (joined (remove-if (lambda (f)
                                  (and (member f (joined remove) :test #'%same-fact-p)
                                       (not (member f (joined own) :test #'%same-fact-p))))
                                (%model-joined model)))
             (more (set-difference (joined add) joined :test #'%same-fact-p)))
        ;; Those of the program stay, and so do those that are added again.
        (maphash (lambda (place true)
                   (declare (ignore true))
                   (when (or (gethash place staying) (not (%given-p place model)))
                     (remhash place removed)))
                 removed)
        (let* ((new-facts (remove-if (lambda (f) (plusp (hash-table-count (%places-of (list f) model))))
                                     (others add)))
               (old-facts (loop for f in (others remove)
                                when (loop for place being the hash-keys of (%places-of (list f) model)
                                             thereis (gethash place removed))
                                  collect f))
               (changed (%changed-relations
                         (append new-facts old-facts more
                                 (set-difference (%model-joined model) joined))
                         rules)))
          (multiple-value-bind (beside going) (%going-facts model rules changed removed max-rounds)
            (let ((new (make-instance 'model
                                      :program program :strategy :semi-naive :max-facts max-facts
                                      :visible (%model-visible model) :combine (%model-combine model)
                                      :scope-tag (%model-scope-tag model)
                                      :constants (%model-constants beside)
                                      :tags (%model-tags beside) :combined (%model-combined beside)
                                      :rounds (model-rounds beside))))
              (setf (%model-given new) (make-hash-table))
              (%copy-staying model new changed going removed)
              (let ((old (%model-end new)))
                (dolist (atom (reverse joined))
                  (if (gethash (%relation-key atom) changed)
                      (%add-given atom new)
                      (push atom (%model-joined new))))
                (dolist (fact (append more (others add))) (%add-given fact new))
                (when (and max-facts (> (model-size new) max-facts))
                  (%limit-exceeded :facts max-facts (model-size new)))
                (dolist (rules (%program-strata program))
                  (%evaluate-from old (%first-functions rules changed going new)
                                  (%later-rules rules new :every t) new max-rounds)))
              (setf (model-steps new) (- (%counter-steps counter) start))
              new)))))))

(defun update (model &key add remove counter (max-steps 100000000 max-steps-p) (max-facts 1000000)
                       (max-rounds 1000000 max-rounds-p) max-seconds)
  "The model of the same program as MODEL and of the facts given for it, without those in REMOVE
and with those in ADD. MODEL stays as it is. ADD and REMOVE are lists of facts as for EVALUATE.
Removing what wasn't given does nothing, and neither does removing a fact of the program itself.
A fact in both is added. The other arguments are as for EVALUATE."
  (%check-argument model 'model 'model)
  (%check-lattice-limits (model-program model) (and max-steps-p max-steps)
                         (and max-rounds-p max-rounds) max-seconds)
  (%check-argument max-facts '(or null (integer 0)) 'max-facts)
  (%check-argument max-rounds '(or null (integer 0)) 'max-rounds)
  (%check-list add 'add)
  (%check-list remove 'remove)
  (unless (%model-visible model)
    (%untagged add)
    (%untagged remove))
  (%call-counting counter max-steps max-seconds
                  (lambda (counter)
                    (%updated-model model add remove max-facts max-rounds counter))))
