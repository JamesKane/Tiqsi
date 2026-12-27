<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Predicates

Status: built

`NSPredicate`, `NSComparisonPredicate`, `NSCompoundPredicate`, `NSExpression`, and filtering collections. Completes
[dynamic §6](../designs/dynamic.md). Written, not adapted. `NSExpression.m`, `NSPredicate.m` and `TqPredicateFormat.m` in `Sources/Foundation/`.

## 1. The grammar

A reader by recursive descent over UTF-16, loosest first:

```
predicate   = and { (OR | "||") and }
and         = not { (AND | "&&") not }
not         = (NOT | "!") not | "(" predicate ")" | TRUEPREDICATE | FALSEPREDICATE | comparison
comparison  = [ANY | SOME | ALL | NONE] expression operator [ "[" c d n l "]" ] expression
expression  = bits { + | - bits }        bits = term { "&" | "|" | "^" | "<<" | ">>" term }
term        = power { * | / power }      power = unary [ "**" power ]
unary       = - unary | ~ unary | postfix
postfix     = primary { "." key | "[" index | FIRST | LAST | SIZE "]" }
primary     = number | text | "(" expression ")" | "{" list "}" | $name | key | #key | @key
            | name "(" list ")" | FUNCTION(…) | TERNARY(…) | CAST(…) | SUBQUERY(…) | SELF | NIL | NULL | TRUE | YES | FALSE | NO | %…
```

- Words are recognized in any case. A name that is one of them is written `#name`.
- **A parenthesis may open a predicate or an expression.** The predicate is tried first, and if that fails the reader goes back and reads an
  expression. The arguments go back with it.
- `NONE x` is `NOT ANY x`, `SOME` is `ANY`, `<>` is `!=`, `=<` is `<=`.
- `%@` is an object as a constant, `%K` one as a key path, and the numbers are those of `printf`. Within quotes they are plain text.
- Several of one operator make one compound: `a AND b AND c` has three parts.
- Any fault raises `NSInvalidArgumentException`: `Unable to parse the format string "…"`. A missing argument raises
  `NSInternalInconsistencyException`.
- Nesting is limited to 200, so that a hostile format cannot use up the stack.

## 2. The format of a predicate

`predicateFormat` reads back to an equal predicate. Its rules are Apple's: a compound within another is in parentheses, an operation within an
operation too, `NOT` binds without them to a comparison, functions are written with their colons, and a date is `CAST(seconds, "NSDate")`.

## 3. Comparing

| Operator | Left and right |
|---|---|
| `==`, `!=` | `isEqual:`, or a comparison of strings if options are given. Two `nil` are equal |
| `<`, `<=`, `>`, `>=` | `compare:`, or with options. With a `nil` on either side the answer is no |
| `BETWEEN` | The right is an array of two |
| `BEGINSWITH`, `ENDSWITH`, `CONTAINS`, `IN` | Strings; `CONTAINS` and `IN` also a collection. Otherwise `NSInvalidArgumentException` |
| `LIKE` | `*` and `?`; made into a regular expression, so that it has its rules for characters |
| `MATCHES` | A regular expression of ICU's that matches the whole string |

- A `nil` on either side makes the operators of text answer no.
- `ANY` and `ALL` need an array, set or ordered set on the left. With `nil` they answer no.
- `[n]` compares unit by unit, and `[l]` by the current locale.

## 4. Expressions

- A constant, a key path, a variable, `SELF`, a function, an aggregate, a subquery, a block, a condition: one class with a type.
- **Arithmetic is on `double`, except that whole numbers stay whole:** `7/2` is 3. Division of whole numbers by 0 is 0.
- A function is a name in one table: how many arguments, and what computes it. `FUNCTION(object, 'selector', …)` sends a message to
  the object. The name of a function outside the table raises when the format is read.
- **`FUNCTION` in a format can call any method of an object,** as on a Mac. A program must not make a format from text it does not trust.
- `median`, `mode` and `stddev` are over the arguments' numbers. `distanceToLocation:fromLocation:` raises without the framework it needs.

## 5. Tests

`Tests/predicates/`: a list of formats, each with its format read back and its answer on one object.

## 6. Where it differs from a Mac

- `0b11` and `0o17` in a format are 3 and 15, as the documentation says. A Mac reads both as 0.
- An unknown function raises when the format is read, also for a name that a Mac's reader refuses as grammar (`first(…)`).
- The texts of exceptions name our classes.
