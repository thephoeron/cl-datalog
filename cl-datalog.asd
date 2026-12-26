;;;; cl-datalog.asd

;;;; Copyright (c) 2015--2026, the cl-datalog Authors.
;;;; Released under the MIT License. See cl-datalog/LICENSE for more information.

(defsystem "cl-datalog"
  :description "A Common Lisp DSL for Datalog: the declarative logic programming language."
  :author "Claude (Anthropic)"
  :maintainer "\"the Phoeron\" Colin J.E. Lupton <thephoeron@protonmail.com>"
  :license "MIT"
  :version (:read-file-form "VERSION")
  :homepage "https://github.com/thephoeron/cl-datalog"
  :source-control (:git "https://github.com/thephoeron/cl-datalog.git")
  :bug-tracker "https://github.com/thephoeron/cl-datalog/issues"
  :depends-on ()
  :serial t
  :pathname "src/"
  :components ((:file "packages")
               (:file "conditions")
               (:file "values")
               (:file "rules")
               (:file "lattice")
               (:file "strata")
               (:file "parse")
               (:file "relations")
               (:file "model")
               (:file "matching")
               (:file "evaluate")
               (:file "answers")
               (:file "ask")
               (:file "explain")
               (:file "update")
               (:file "cl-datalog"))
  :in-order-to ((test-op (test-op "cl-datalog/test"))))

;;; The system in Quicklisp may be older than 2.0.0. If so, clone
;;; https://github.com/thephoeron/hyperlattices where ASDF looks.
(defsystem "cl-datalog/lattices"
  :description "Lattices from the library hyperlattices, for relations of cl-datalog."
  :author "Claude (Anthropic)"
  :maintainer "\"the Phoeron\" Colin J.E. Lupton <thephoeron@protonmail.com>"
  :license "MIT"
  :version (:read-file-form "VERSION")
  :depends-on ("cl-datalog" (:version "hyperlattices" "2.0.0"))
  :pathname "src/"
  :components ((:file "lattices")))

;;; cl-falsify is not in Quicklisp: clone https://github.com/thephoeron/cl-falsify
;;; into ~/quicklisp/local-projects/, or anywhere else that ASDF looks, first.
(defsystem "cl-datalog/test"
  :description "The cl-falsify tests of CL-DATALOG."
  :author "Claude (Anthropic)"
  :maintainer "\"the Phoeron\" Colin J.E. Lupton <thephoeron@protonmail.com>"
  :license "MIT"
  :version (:read-file-form "VERSION")
  :depends-on ("cl-datalog" "cl-datalog/lattices" "cl-falsify")
  :serial t
  :pathname "tests/"
  :components ((:file "packages")
               (:file "conditions")
               (:file "values")
               (:file "checker")
               (:file "rules")
               (:file "cl-datalog")
               (:file "evaluation")
               (:file "strata")
               (:file "asking")
               (:file "tags")
               (:file "ask")
               (:file "explain")
               (:file "update")
               (:file "lattices")
               (:file "biscuit"))
  :perform (test-op (op c)
             (uiop:symbol-call '#:cl-falsify '#:test-system "CL-DATALOG-TEST:ALL"
                               :seed 20261226)))
