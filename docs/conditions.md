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

A variable in the head of a rule or in a test is in no atom of the body, so nothing gives it
a value. The readers give the rule and a list of those variables.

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
