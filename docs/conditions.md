# Conditions

Every condition that the library signals itself is a `datalog-error`, so one
`handler-case` clause catches them all. An error in a function of yours that the
library calls comes through as it is.

### datalog-error

**Kind:** condition type. **Precedence:** `datalog-error`, `error`,
`serious-condition`, `condition`, `t`.

The parent of the others.

### argument-error, argument-error-argument

**Kind:** condition type and its reader. **Precedence:** `argument-error`,
`datalog-error`, `type-error`, `error`, `serious-condition`, `condition`, `t`.

An argument of a function has the wrong type. `argument-error-argument` gives the
name of the argument, a symbol. As for any `type-error`, `type-error-datum` gives
the value and `type-error-expected-type` the type.

### malformed-rule, malformed-rule-form, malformed-rule-reason

**Kind:** condition type and its readers. **Precedence:** `malformed-rule`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

A list doesn't have the form of a rule. The readers give the rule or the part of it that is
wrong, and a string that says why.

### unsafe-rule, unsafe-rule-rule, unsafe-rule-variables

**Kind:** condition type and its readers. **Precedence:** `unsafe-rule`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

A variable that a rule uses gets no value from its body. The readers give the rule and a list
of those variables.

### unstratifiable-program, unstratifiable-program-relations

**Kind:** condition type and its reader. **Precedence:** `unstratifiable-program`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

In a program, a relation depends on what isn't in itself, by way of a negation or an aggregate,
so the rules have no [strata](rules.md#negation). The reader gives the names of the relations
of one such loop, where each depends on the next, and the last on the first.

### no-term-key, no-term-key-object

**Kind:** condition type and its reader. **Precedence:** `no-term-key`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

An object was used as a constant, and [`term-key`](rules.md#term-key) has no method for it.
The reader gives the object.

### limit-exceeded, limit-exceeded-kind, limit-exceeded-limit, limit-exceeded-reached

**Kind:** condition type and its readers. **Precedence:** `limit-exceeded`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

An evaluation took more than was allowed. The readers give what there was too much of
(`:steps`, `:facts`, `:rounds` or `:seconds`), the limit, and how far it got.

### unexplained-fact, unexplained-fact-fact

**Kind:** condition type and its reader. **Precedence:** `unexplained-fact`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

[`explain`](asking.md#explain) found no rule that gives a fact of a model now, so a function that
a rule calls gave something else when the model was made. The reader gives the fact, as a list.

### unbounded-lattice, unbounded-lattice-relation

**Kind:** condition type and its reader. **Precedence:** `unbounded-lattice`,
`datalog-error`, `error`, `serious-condition`, `condition`, `t`.

A program has a relation whose [lattice](lattices.md) isn't said to have finite height, and no
limit on steps, rounds or seconds was given. The reader gives the name of the relation.
