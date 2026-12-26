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
