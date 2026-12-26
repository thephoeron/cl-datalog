;;;; src/rules.lisp

;;;; Copyright (c) 2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

;;;; Rules and programs as objects. Nothing here interns, reads, evaluates or compiles what
;;;; it is given.

(in-package #:cl-datalog)

(deftype %name ()
  "What a relation or a variable may be named by."
  '(and (or string symbol) (not null)))

(defun %check-name (name argument)
  "NAME, copied if it is a string, or an ARGUMENT-ERROR."
  (%own-copy (%check-argument name '%name argument)))

(defun %proper-list-p (object)
  "True if OBJECT is a list that ends, and ends in NIL."
  (loop with slow = object
        for fast = object then (cddr fast)
        do (cond ((null fast) (return t))
                 ((atom fast) (return nil))
                 ((null (cdr fast)) (return t))
                 ((atom (cdr fast)) (return nil)))
           (setf slow (cdr slow))
           (when (eq slow (cddr fast)) (return (null slow)))))

(defun %check-list (list argument)
  "A copy of LIST, or an ARGUMENT-ERROR if it isn't a proper list."
  (if (%proper-list-p list)
      (copy-list list)
      (error 'argument-error :datum list :expected-type 'list :argument argument)))

;;; Classes

(defclass logic-variable ()
  ((name :initarg :name :reader logic-variable-name
         :documentation "A string or a symbol. Variables of one rule with EQUAL names are the
same variable."))
  (:documentation "A variable of a rule."))

(defclass datalog-atom ()
  ((relation :initarg :relation :reader atom-relation
             :documentation "The name of the relation, a string or a symbol.")
   (arguments :initarg :arguments :reader atom-arguments
              :documentation "A list of constants and LOGIC-VARIABLEs."))
  (:documentation "A relation applied to arguments, as in (parent ?x \"Ben\")."))

(defclass guard ()
  ((function :initarg :function :reader guard-function
             :documentation "A function of the values of the variables, in order.")
   (variables :initarg :variables :reader guard-variables
              :documentation "A list of LOGIC-VARIABLEs.")
   (description :initarg :description :reader guard-description
                :documentation "Whatever the caller wants to know the guard by."))
  (:documentation "A test in the body of a rule: a Lisp function that must return true."))

(defclass negation ()
  ((atom :initarg :atom :reader negation-atom
         :documentation "The DATALOG-ATOM that must have no match."))
  (:documentation "In the body of a rule: that no fact matches an atom."))

(defclass computation ()
  ((variable :initarg :variable :reader computation-variable
             :documentation "The LOGIC-VARIABLE that gets the value.")
   (function :initarg :function :reader computation-function
             :documentation "A function of the values of the variables, in order.")
   (variables :initarg :variables :reader computation-variables
              :documentation "A list of LOGIC-VARIABLEs.")
   (description :initarg :description :reader computation-description
                :documentation "Whatever the caller wants to know the computation by."))
  (:documentation "In the body of a rule: that a variable has the value a Lisp function gives."))

(defclass aggregate ()
  ((operation :initarg :operation :reader aggregate-operation
              :documentation ":COUNT, :SUM, :MIN or :MAX.")
   (variable :initarg :variable :reader aggregate-variable
             :documentation "The LOGIC-VARIABLE that gets the result.")
   (term :initarg :term :reader aggregate-term
         :documentation "The LOGIC-VARIABLE whose values are added or compared, or NIL to count.")
   (body :initarg :body :reader aggregate-body
         :documentation "A list of what must match, like the body of a rule."))
  (:documentation "In the body of a rule: that a variable has the number, the sum, the least or
the greatest of the matches of another body."))

(deftype %element ()
  "What the body of a rule may hold."
  '(or datalog-atom guard negation computation aggregate))

(defclass rule ()
  ((head :initarg :head :reader rule-head
         :documentation "The DATALOG-ATOM that follows.")
   (body :initarg :body :reader rule-body
         :documentation "A list of what it follows from, in the order written.")
   (tag :initarg :tag :reader rule-tag
        :documentation "Where the rule comes from: any constant, or NIL.")
   (scope :initarg :scope :reader rule-scope
          :documentation "What the rule trusts: any object, or NIL."))
  (:documentation "What follows, and from what. A rule with no body is a fact."))

(defclass program ()
  ((rules :initarg :rules :reader program-rules
          :documentation "A list of RULEs, facts included, in the order written.")
   (lattices :initarg :lattices :reader program-lattices
             :documentation "A list of lists of the name of a relation, its number of arguments and
a LATTICE.")
   (strata :initarg :strata :reader %program-strata
           :documentation "The rules with a body, as a list of lists to be evaluated in turn, so
that a relation is complete before anything looks at what isn't in it."))
  (:documentation "Rules that belong together, checked."))

;;; Printing: as the lists that PARSE-RULE reads.

(defgeneric %form (object)
  (:documentation "OBJECT, a part of a rule, as a list like those that PARSE-RULE reads.")
  (:method ((object t)) object)
  (:method ((object logic-variable))
    (let ((name (logic-variable-name object)))
      (if (stringp name) (list :variable name) name)))
  (:method ((object datalog-atom))
    (cons (atom-relation object) (mapcar #'%form (atom-arguments object))))
  (:method ((object guard))
    (list :when (or (guard-description object)
                    (cons (guard-function object) (mapcar #'%form (guard-variables object))))))
  (:method ((object negation)) (list 'not (%form (negation-atom object))))
  (:method ((object computation))
    (list :let (%form (computation-variable object))
          (or (computation-description object)
              (cons (computation-function object)
                    (mapcar #'%form (computation-variables object))))))
  (:method ((object aggregate))
    (append (list (aggregate-operation object) (%form (aggregate-variable object)))
            (and (aggregate-term object) (list (%form (aggregate-term object))))
            (mapcar #'%form (aggregate-body object))))
  (:method ((object rule))
    (list* :- (%form (rule-head object)) (mapcar #'%form (rule-body object)))))

(macrolet ((print-as-form (class)
             `(defmethod print-object ((object ,class) stream)
                "As the list it could be read from, cut short if it is long."
                (print-unreadable-object (object stream :type t)
                  (write-string (%briefly (%form object)) stream)))))
  (print-as-form logic-variable)
  (print-as-form datalog-atom)
  (print-as-form guard)
  (print-as-form negation)
  (print-as-form computation)
  (print-as-form aggregate)
  (print-as-form rule))

(defmethod print-object ((object program) stream)
  "How many rules it has."
  (print-unreadable-object (object stream :type t :identity t)
    (format stream "~D rule~:P" (length (program-rules object)))))

;;; Constructors

(defun make-logic-variable (name)
  "A variable named NAME, a string or a symbol other than NIL."
  (make-instance 'logic-variable :name (%check-name name 'name)))

(defun make-atom (relation arguments)
  "The relation named RELATION, a string or a symbol other than NIL, applied to ARGUMENTS, a
list of constants and LOGIC-VARIABLEs. A symbol in it is a constant, whatever its name."
  (let ((arguments (%check-list arguments 'arguments)))
    (make-instance 'datalog-atom
                   :relation (%check-name relation 'relation)
                   :arguments (loop for argument in arguments
                                    unless (typep argument 'logic-variable)
                                      do (term-key argument)
                                    collect (%own-copy argument)))))

(defun %check-variables (variables)
  "A copy of VARIABLES, or an ARGUMENT-ERROR if it isn't a list of LOGIC-VARIABLEs."
  (let ((variables (%check-list variables 'variables)))
    (dolist (variable variables variables)
      (%check-argument variable 'logic-variable 'variables))))

(defun make-guard (function variables &key description)
  "A test that passes where FUNCTION, called with the values of VARIABLES in order, returns
true. VARIABLES is a list of LOGIC-VARIABLEs. DESCRIPTION is kept and never looked at."
  (make-instance 'guard :function (%check-argument function 'function 'function)
                        :variables (%check-variables variables)
                        :description description))

(defun make-negation (atom)
  "The condition that no fact matches ATOM, a DATALOG-ATOM."
  (make-instance 'negation :atom (%check-argument atom 'datalog-atom 'atom)))

(defun make-computation (variable function variables &key description)
  "The condition that VARIABLE, a LOGIC-VARIABLE, has the value that FUNCTION, called with the
values of VARIABLES in order, returns. DESCRIPTION is kept and never looked at."
  (make-instance 'computation :variable (%check-argument variable 'logic-variable 'variable)
                              :function (%check-argument function 'function 'function)
                              :variables (%check-variables variables)
                              :description description))

(defun %check-body (body)
  "A copy of BODY, or an ARGUMENT-ERROR if it isn't a list of parts of a body."
  (let ((body (%check-list body 'body)))
    (dolist (element body body) (%check-argument element '%element 'body))))

(defun make-aggregate (operation variable term body)
  "The condition that VARIABLE, a LOGIC-VARIABLE, has the result of OPERATION over the matches of
BODY, a list like the body of a rule, with no aggregate in it. OPERATION is :COUNT, and TERM
is NIL, or it is :SUM, :MIN or :MAX, of the values of the LOGIC-VARIABLE TERM."
  (%check-argument operation '(member :count :sum :min :max) 'operation)
  (%check-argument term (if (eq operation :count) 'null 'logic-variable) 'term)
  (let ((body (%check-body body)))
    (dolist (element body) (%check-argument element '(not aggregate) 'body))
    (make-instance 'aggregate :operation operation
                              :variable (%check-argument variable 'logic-variable 'variable)
                              :term term :body body)))

(defun %same-variable-p (a b)
  "True if A and B are the same variable of one rule."
  (equal (logic-variable-name a) (logic-variable-name b)))

(defun %atom-variables (atom)
  "The variables in the arguments of ATOM, each once, in order."
  (remove-duplicates (remove-if-not (lambda (a) (typep a 'logic-variable)) (atom-arguments atom))
                     :test #'%same-variable-p :from-end t))

;;; The order in which the parts of a body get their turn: first every atom, and then the rest
;;; as written, but that each waits until the variables it needs have values. A rule in which
;;; one waits for ever is unsafe.

(defgeneric %needed-variables (element given)
  (:documentation "The variables that must have values before it is the turn of ELEMENT. GIVEN is a
list of all those that the body it stands in gives a value.")
  (:method ((element datalog-atom) given) (declare (ignore given)) '())
  (:method ((element guard) given) (declare (ignore given)) (guard-variables element))
  (:method ((element negation) given)
    (declare (ignore given))
    (%atom-variables (negation-atom element)))
  (:method ((element computation) given)
    (declare (ignore given))
    (computation-variables element))
  (:method ((element aggregate) given)
    ;; The others in it are its own.
    (intersection (%variables-in (aggregate-body element)) given :test #'%same-variable-p)))

(defgeneric %given-variables (element)
  (:documentation "The variables that ELEMENT of a body gives a value.")
  (:method ((element datalog-atom)) (%atom-variables element))
  (:method ((element guard)) '())
  (:method ((element negation)) '())
  (:method ((element computation)) (list (computation-variable element)))
  (:method ((element aggregate)) (list (aggregate-variable element))))

(defun %variables-in (body)
  "Every variable in BODY that isn't an aggregate's own."
  (loop for element in body
        append (%given-variables element) append (%needed-variables element '())))

(defun %positive-atoms (body)
  "The atoms among the elements of BODY, but for those inside others."
  (remove-if-not (lambda (element) (typep element 'datalog-atom)) body))

(defun %missing (needed bound)
  "Those of the variables NEEDED that aren't among BOUND."
  (remove-if (lambda (v) (member v bound :test #'%same-variable-p)) needed))

(defclass %wanted (datalog-atom) ()
  (:documentation "An atom that says for which values somebody asks. Such a value isn't one that the
rule has found, so nothing that waits for it may go on because of this."))

(defun %turns (body bound)
  "The elements of BODY other than atoms, in the order in which each gets its turn, where the
variables BOUND have values from the start. As second value, the variables that are missing
if some never do, and as third, all that have values in the end."
  (let* ((given (append bound (mapcan (lambda (e) (copy-list (%given-variables e))) body)))
         (bound (append bound (loop for atom in (%positive-atoms body)
                                    unless (typep atom '%wanted)
                                      append (%atom-variables atom))))
         (waiting (remove-if (lambda (e) (typep e 'datalog-atom)) body))
         (turns '()))
    (loop
      (let ((next (find-if (lambda (e) (null (%missing (%needed-variables e given) bound)))
                           waiting)))
        (unless next
          (return (values (nreverse turns)
                          (%missing (mapcan (lambda (e) (copy-list (%needed-variables e given)))
                                            waiting)
                                    bound)
                          bound)))
        (push next turns)
        (setf waiting (remove next waiting :count 1)
              bound (append (%given-variables next) bound))))))

(defun %unbound-variables (body bound needed)
  "The variables that nothing gives a value, in BODY and among NEEDED after it, where BOUND have
values from the start."
  (multiple-value-bind (turns missing all) (%turns body bound)
    (append (%missing needed all)
            missing
            (loop for element in turns
                  when (typep element 'aggregate)
                    append (let ((inner (aggregate-body element)))
                             (%unbound-variables
                              inner
                              (%needed-variables element all)
                              (and (aggregate-term element) (list (aggregate-term element)))))))))

(defun %check-safety (rule)
  "RULE, if every variable that needs a value gets one. Otherwise signal UNSAFE-RULE."
  (let ((unbound (%unbound-variables (rule-body rule) '() (%atom-variables (rule-head rule)))))
    (when unbound
      (error 'unsafe-rule :rule rule
                          :variables (remove-duplicates unbound :test #'%same-variable-p
                                                                :from-end t)))
    rule))

(defun make-rule (head body &key tag scope)
  "The rule that HEAD, a DATALOG-ATOM, follows from BODY, a list of objects: DATALOG-ATOM, GUARD,
NEGATION, COMPUTATION or AGGREGATE. With an empty BODY it is a fact. UNSAFE-RULE is signaled
unless each variable that is used gets a value: from an atom, a computation or an aggregate
of BODY. TAG says where the rule comes from, and SCOPE what it trusts. They are for the
functions that EVALUATE is given to work with tags."
  (%check-safety (make-instance 'rule :head (%check-argument head 'datalog-atom 'head)
                                      :body (%check-body body)
                                      :tag (progn (term-key tag) (%own-copy tag))
                                      :scope scope)))

(defun make-program (rules &key lattices)
  "The program of RULES, a list of RULEs. LATTICES is a list of lists of the name of a relation, its
number of arguments and a LATTICE. Such a relation has one value, its last argument, for each
key, the others: the join of all that follow. UNSTRATIFIABLE-PROGRAM is signaled if a relation
depends on what isn't in itself, by way of a negation or an aggregate, or on a value of its
own that must be final."
  (let ((rules (%check-list rules 'rules)) (lattices (%check-lattices lattices)))
    (dolist (rule rules) (%check-safety (%check-argument rule 'rule 'rules)))
    (make-instance 'program :rules rules :lattices lattices
                            :strata (%strata (remove-if-not #'rule-body rules) lattices))))

(defun combine-programs (&rest programs)
  "The program of all the rules and lattices of PROGRAMS, in order."
  (dolist (program programs) (%check-argument program 'program 'programs))
  (make-program (loop for program in programs append (program-rules program))
                :lattices (loop for program in programs append (program-lattices program))))
