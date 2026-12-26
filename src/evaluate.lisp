;;;; src/evaluate.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Finding all that follows, one stratum of rules after another, each in rounds. In a round the
;;;; rules see the facts that were known when it began. A stratum ends with a round that finds
;;;; nothing new.

(in-package #:cl-datalog)

(defun %intern-constants (rule model)
  "Give every constant of RULE a number in MODEL."
  (flet ((intern-in (atom)
           (dolist (argument (atom-arguments atom))
             (unless (typep argument 'logic-variable)
               (%intern-constant argument (%model-constants model))))))
    (intern-in (rule-head rule))
    (dolist (element (rule-body rule))
      (mapc #'intern-in (%atoms-in element)))))

(defun %compile-rule (rule model &key new candidates)
  "A function of the places OLD and END that applies RULE to the facts of MODEL, and adds what
follows. NEW and CANDIDATES are as for %COMPILE-BODY."
  (let* ((search (%make-search model *counter* (rule-scope rule)))
         (makers (%compile-body (rule-body rule) search :new new :candidates candidates))
         (head (rule-head rule))
         (relation (%relation-of head model))
         (places (map 'simple-vector (lambda (a) (%argument-register a search))
                      (atom-arguments head)))
         (registers (%finish-registers search)))
    (multiple-value-bind (tag scope-tag) (%rule-tag-numbers rule search)
      (let* ((tagged (%model-visible model))
             (chain (%chain makers
                            (lambda ()
                              (%add-fact (if tagged (%combined-tag tag scope-tag search) 0)
                                         registers places relation model)))))
        (declare (type function chain))
        (lambda (old end)
          (setf (%search-old search) old (%search-end search) end)
          (funcall chain))))))

(defun %start-round (model)
  "Count a round of MODEL, and check the limits that a round without steps could pass."
  (incf (model-rounds model))
  (%check-counter *counter*))

(defun %check-rounds (model limit)
  "Signal LIMIT-EXCEEDED if MODEL needs more rounds than LIMIT."
  (when (and limit (>= (model-rounds model) limit))
    (%limit-exceeded :rounds limit (1+ (model-rounds model)))))

(defun %evaluate-naively (rules model max-rounds)
  "Add to MODEL all that follows by RULES, those of one stratum. Apply every one
of them to all the facts of MODEL in each round. This is slow and plain, and the reference for
the other strategy."
  (let ((functions (mapcar (lambda (rule) (%compile-rule rule model)) rules)))
    (loop for end = (%model-end model)
          do (%check-rounds model max-rounds)
             (%start-round model)
             (dolist (function functions) (funcall (the function function) 0 end))
          until (= end (%model-end model)))))

(defstruct (%later-rule (:constructor %make-later-rule (rule position relation))
                        (:copier nil) (:predicate nil))
  "A rule applied to what the last round found for one atom of its body."
  (rule nil :read-only t)
  (position 0 :type fixnum :read-only t)
  (relation nil :type %relation :read-only t)
  ;; Compiled when first needed.
  (function nil :type (or null function)))

(defun %later-rules (rules model &key every)
  "A list of a %LATER-RULE for each atom of each of RULES about a relation that RULES add to, or
for EVERY atom."
  (let ((growing (mapcar (lambda (rule) (%relation-of (rule-head rule) model)) rules)))
    (loop for rule in rules
          append (loop for atom in (%positive-atoms (rule-body rule))
                       for position from 0
                       for relation = (%relation-of atom model)
                       when (or every (member relation growing))
                         collect (%make-later-rule rule position relation)))))

(defun %apply-later-rule (later model old end)
  "Apply LATER to the facts of MODEL from the place OLD, if its relation has any, and older ones."
  (let ((rows (%relation-rows (%later-rule-relation later))))
    (when (and (plusp (%rows-count rows))
               (>= (%row-place (svref (%rows-data rows) (1- (%rows-count rows)))) old))
      (funcall (or (%later-rule-function later)
                   (setf (%later-rule-function later)
                         (%compile-rule (%later-rule-rule later) model
                                        :new (%later-rule-position later))))
               old end))))

(defun %evaluate-from (old functions later model max-rounds)
  "Add to MODEL what FUNCTIONS, made by %COMPILE-RULE, find in one round, and what LATER, a list
of %LATER-RULEs, finds in that and the following rounds. The facts from the place OLD on count
as new in the first."
  (loop for end = (%model-end model)
        do (%check-rounds model max-rounds)
           (%start-round model)
           (dolist (function functions) (funcall (the function function) old end))
           (dolist (rule later) (%apply-later-rule rule model old end))
           (setf old end functions '())
        while (< end (%model-end model))))

(defun %evaluate-semi-naively (rules model max-rounds)
  "Add to MODEL all that follows by RULES, those of one stratum. Apply them to all the facts of
MODEL once, and from then on only to matches that have a fact of the last round in them."
  (%evaluate-from (%model-end model)
                  (loop for rule in rules collect (%compile-rule rule model))
                  (%later-rules rules model) model max-rounds))

(defun %fact-atom (fact)
  "Two values: the atom that FACT, a list, a DATALOG-ATOM or a RULE without a body, says, and its
tag."
  (multiple-value-bind (atom tag)
      (cond ((not (typep fact 'rule)) (values (%parse-atom fact) nil))
            ((rule-body fact) (%malformed (%form fact) "a fact has no body"))
            (t (values (rule-head fact) (rule-tag fact))))
    (when (%atom-variables atom) (%malformed (%form fact) "a fact has no variables"))
    (values atom tag)))

(defun %add-fact-from (fact model)
  "Add to MODEL what FACT, as for %FACT-ATOM, says."
  (multiple-value-bind (atom tag) (%fact-atom fact)
    (when (%lattice-of atom (program-lattices (model-program model)))
      (push atom (%model-joined model)))
    (%add-given-fact tag (atom-relation atom) (atom-arguments atom) model)))

(defun %check-lattice-limits (program &rest limits)
  "Signal UNBOUNDED-LATTICE if PROGRAM has a lattice whose values might be raised for ever and
none of LIMITS, those that the caller gave, is a limit."
  (when (every #'null limits)
    (loop for (relation nil lattice) in (program-lattices program)
          do (unless (lattice-finite-height-p lattice)
               (error 'unbounded-lattice :relation relation)))))

(defun %check-tags (rules lattices visible combine scope-tag)
  "Signal an ARGUMENT-ERROR unless VISIBLE and COMBINE are both functions and there are no
LATTICES, or both are NIL and none of RULES has a tag or a scope, which would mean nothing.
SCOPE-TAG must be a function too if there are tags and one of RULES has a negation or an
aggregate."
  (when (or visible combine scope-tag
            (some (lambda (r) (and (typep r 'rule) (or (rule-tag r) (rule-scope r)))) rules))
    ;; What one value for each key would mean where not every rule sees every fact isn't clear.
    (%check-argument lattices 'null 'lattices)
    (%check-argument visible 'function 'tag-visible-p)
    (%check-argument combine 'function 'combine-tags)
    (when (or scope-tag
              (some (lambda (r) (and (typep r 'rule) (some #'%looks-at-absence-p (rule-body r))))
                    rules))
      (%check-argument scope-tag 'function 'scope-tag))))

(defun %fill-model (model facts max-rounds counter)
  "Add FACTS to MODEL, those of its program, and all that follows. COUNTER counts the steps."
  (let ((start (%counter-steps counter)) (program (model-program model)))
    (dolist (fact facts) (%add-fact-from fact model))
    (dolist (rule (program-rules program))
      (if (rule-body rule) (%intern-constants rule model) (%add-fact-from rule model)))
    (setf (%model-given model) (%model-end model))
    (dolist (rules (%program-strata program))
      (if (eq (model-strategy model) :naive)
          (%evaluate-naively rules model max-rounds)
          (%evaluate-semi-naively rules model max-rounds)))
    (setf (model-steps model) (- (%counter-steps counter) start))
    model))

(defun evaluate (program facts &key (strategy :semi-naive) tag-visible-p combine-tags scope-tag
                                 counter (max-steps 100000000 max-steps-p)
                                 (max-facts 1000000) (max-rounds 1000000 max-rounds-p)
                                 max-seconds)
  "The MODEL of PROGRAM and FACTS: all that follows from them. FACTS is a list of lists of a
relation and constants, of DATALOG-ATOMs without variables, or of RULEs without a body, which
may have a tag. STRATEGY is :SEMI-NAIVE, or :NAIVE, which finds the same facts and takes more
steps. With TAG-VISIBLE-P and COMBINE-TAGS, facts have tags: a rule sees those facts alone for
which the first, called with the scope of the rule and the tag of the fact, returns true, and
what follows has the tag that the second makes of two tags, first that of the rule and that of
the fact for its first atom, and then the result and that of the next. If a rule has a negation
or an aggregate, SCOPE-TAG must be a function that gives, for the scope of a rule, a tag for all
that it sees, and that is combined at the end. COUNTER is a STEP-COUNTER or NIL. Each limit is a
number or NIL for none, and LIMIT-EXCEEDED is signaled when one is passed. If PROGRAM has a
lattice that isn't said to have finite height, one on steps, rounds or seconds must be given."
  (%check-argument program 'program 'program)
  (%check-lattice-limits program (and max-steps-p max-steps) (and max-rounds-p max-rounds)
                         max-seconds)
  (%check-argument strategy '(member :semi-naive :naive) 'strategy)
  (%check-argument max-facts '(or null (integer 0)) 'max-facts)
  (%check-argument max-rounds '(or null (integer 0)) 'max-rounds)
  (%check-tags (append (program-rules program) (%check-list facts 'facts))
               (program-lattices program) tag-visible-p combine-tags scope-tag)
  (let ((model (make-instance 'model :program program :strategy strategy :max-facts max-facts
                                     :visible tag-visible-p :combine combine-tags
                                     :scope-tag scope-tag)))
    (%call-counting counter max-steps max-seconds
                    (lambda (counter) (%fill-model model facts max-rounds counter)))))
