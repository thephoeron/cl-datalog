;;;; src/packages.lisp

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(in-package #:cl-user)

(defpackage #:cl-datalog
  (:use #:cl)
  (:export
   ;; Conditions
   #:datalog-error
   #:argument-error
   #:argument-error-argument
   #:no-term-key
   #:no-term-key-object
   #:malformed-rule
   #:malformed-rule-form
   #:malformed-rule-reason
   #:unsafe-rule
   #:unsafe-rule-rule
   #:unsafe-rule-variables
   #:unstratifiable-program
   #:unstratifiable-program-relations
   #:limit-exceeded
   #:limit-exceeded-kind
   #:limit-exceeded-limit
   #:limit-exceeded-reached
   ;; Values
   #:term-key
   ;; Rules
   #:logic-variable
   #:make-logic-variable
   #:logic-variable-name
   #:datalog-atom
   #:make-atom
   #:atom-relation
   #:atom-arguments
   #:guard
   #:make-guard
   #:guard-function
   #:guard-variables
   #:guard-description
   #:negation
   #:make-negation
   #:negation-atom
   #:computation
   #:make-computation
   #:computation-variable
   #:computation-function
   #:computation-variables
   #:computation-description
   #:aggregate
   #:make-aggregate
   #:aggregate-operation
   #:aggregate-variable
   #:aggregate-term
   #:aggregate-body
   #:rule
   #:make-rule
   #:rule-head
   #:rule-body
   #:rule-tag
   #:rule-scope
   #:parse-rule
   ;; Programs
   #:program
   #:make-program
   #:combine-programs
   #:program-rules
   #:program-lattices
   #:lattice
   #:make-lattice
   #:lattice-join
   #:lattice-finite-height-p
   ;; Models
   #:model
   #:evaluate
   #:model-program
   #:model-strategy
   #:model-size
   #:model-steps
   #:model-rounds
   #:map-facts
   ;; Questions
   #:answers
   #:map-matches
   #:ask
   #:explain
   #:update
   #:proof
   #:proof-fact
   #:proof-tag
   #:proof-rule
   #:proof-bindings
   #:proof-premises
   #:unexplained-fact
   #:unexplained-fact-fact
   #:unbounded-lattice
   #:unbounded-lattice-relation
   ;; Steps
   #:step-counter
   #:make-step-counter
   #:step-counter-steps
   #:add-steps)
  (:documentation "Datalog for Common Lisp: facts, rules, and all that follows from them."))
