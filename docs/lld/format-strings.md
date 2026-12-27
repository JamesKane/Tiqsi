<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Formats

Status: built

The one engine behind `stringWithFormat:`, `CFStringCreateWithFormat`, `NSLog`, `+[NSException raise:format:]` and
later `NSPredicate`. Details [text §4](../designs/text.md). Built in M3. The answers are observed on a Mac.

**All of it is written.**

## 1. Three steps

1. **Read** the format, by the reader of [string-storage §4](string-storage.md), into a list of pieces: text, or a
   conversion with its flags, width, precision, length and the numbers of its arguments.
2. **Fetch** the arguments, in their order, into an array.
3. **Write** each piece to a mutable string.

The second step is why there are three: an argument can be fetched only after all before it, and a format may name
them in any order. **So no assembly and no knowledge of a calling convention is needed:** `va_arg` with the type that
the first step found is right in both. A list and an array of 16 are on the stack, and longer ones are allocated, and
freed by `cleanup` if a description raises.

`TqFormat(CFMutableStringRef result, CFStringRef format, CFTypeRef locale, va_list arguments)` is the function.
`TqRaise` keeps its own way, since it must work when memory is short.

## 2. Arguments

- Each `*` and each conversion takes the next argument. **A conversion with `%n$` does not move that count:**
  `%@ %1$@ %@` writes the first, the first and the second, and `%2$@ %@` the second and the first.
- An argument that no conversion names is fetched as an `int`. Its true type cannot be known.
- If two conversions name one argument, the first decides the type.
- At most 1,024 arguments. More, and the rest of the format is written as text.

## 3. Conversions

| Conversion | Argument | Writes |
|---|---|---|
| `d i u x X o` and `D U O` | An integer by its length: `hh h l ll q z t j`. `D`, `U`, `O` are `d`, `u`, `o`, and not `long` | As C |
| `f F e E g G a A` | `double`, or `long double` with `L` | As C, in the C locale (§5) |
| `@` | An object | `descriptionWithLocale:` if the object has it, also with no locale, and otherwise `description`. **The functions of CoreFoundation always take `description`.** `nil` gives `(null)`. **Width, precision and flags are ignored** |
| `s` | Bytes with a closing zero, **in the system's encoding** (§4). `NULL` gives `(null)` | Precision counts bytes, width characters |
| `ls` | As `s`: the bytes are not taken as wide characters | |
| `S` | Units with a closing zero, not `wchar_t` | The same |
| `c` | An `int`, whose low byte is one Latin 1 character. **0 writes nothing** but the spaces before it. `lc` writes only ASCII | |
| `C` | An `int`, as one unit | |
| `p` | A pointer | `0x` and hexadecimal, `0x0` for `NULL`, whatever the C library says |
| `%` | | `%` |

- **A conversion that is not known writes what follows the per cent sign,** without it, and takes no argument: `%y`
  gives `y`, and `%5%` gives `5%`. The flag `'` is not known, and neither are `%m` and `%0$d`.
- **`%n` takes its argument and writes nothing,** neither to the result nor through the pointer.
- A per cent sign at the end writes nothing.
- `0` before an infinity fills with spaces. A negative width from `*` is the flag `-`, and a negative precision is
  none.
- A `nil` format raises `NSInvalidArgumentException`.

## 4. `%s`

The system's encoding is Mac Roman ([encodings §6](encodings.md)). So the two bytes of `é` in UTF-8 are written as
`√©`, on a Mac and by ours. A program that has UTF-8 uses `%@` with `stringWithUTF8String:`.

## 5. Real numbers

**The C library writes them,** by `snprintf` with the conversion put together again from its parts, so that all digits
are right for any precision. It must not see the process's locale: `snprintf_l` with a C locale of our own where there
is one (a Mac, FreeBSD), and `uselocale` around the call elsewhere. This is behind the platform seam.

The buffer is of 512 bytes, and a longer result is written again into one of the size that `snprintf` answers.

`long double` has 64 bits on arm64 on a Mac, 80 on amd64 and 128 on aarch64 elsewhere. No test prints more digits than
a `double` has.

## 6. Descriptions

The descriptions that M3 adds:

| Object | `description` |
|---|---|
| `NSObject` | `<Class: 0x…>`; a class gives its name |
| `NSString` | Itself |
| `NSNumber`, integer | Its digits |
| `NSNumber`, `double` and `float` | `%.16g` and `%.7g`: `0.1`, `1e+16`, `-0`, `nan`, `inf`; `1.234568e+08` for a `float` |
| `NSNull` | `<null>` |
| `NSException` | Its reason, or its name if there is none |
| `NSValue` | `NSRange: {1, 2}` for a range; for a type without a form of its own `{length = 4, bytes = 0x05000000}` |

**`%.16g` does not give every `double` back.** It is what a Mac prints.

A description that raises lets the exception pass, and the result so far is released.

## 7. `NSLog`

`2026-01-31 12:00:00.000 name[pid:thread] text`, in UTF-8 and with a line feed, to standard error. The time is local.
**It is one `write`,** so that lines of two threads do not mix. A text that ends in a line feed gets no second one,
and **an empty text writes nothing at all.** A test runs it in a child process, and reads the line without its time
and numbers.

## 8. Tests

In `Tests/formats/`: each row of §3 with every flag, width, precision and length that C allows for it; the rules of
§2; a comparison of the real numbers with the C library for a list of values at the edges (zero, both infinities, the
smallest, the largest, halves that round to even); a description that raises; twenty arguments of alternating kinds,
by position and backwards; §6 and §7.

## 9. Open items

1. The thread's number that `NSLog` writes on FreeBSD: the system's own, or one of ours.

## 10. Words that follow a number

An entry of a `.stringsdict` ([bundles §4](bundles.md)) is a string with rules: the text of `NSStringLocalizedFormatKey`, and the entry's dictionary as an
associated object. A copy of it is the same string. The text alone, made anew, has no rules, and neither has a mutable copy, which on a Mac has them.

- **`%#@name@`, or `%1$#@name@`, is a variable** if the name is of letters, digits and `_`. Without rules, or if they do not have the name, it stays in the
  text and takes no argument. This holds for every format: `#` with `@` is never an object's description.
- The variable takes one argument, of the type that `NSStringFormatValueTypeKey` names; `@` wants an `NSNumber`. The word is that of `zero` for 0
  if there is one, else that of the plural rule of the locale (of the current one if none was given), else `other`.
- **The words are a format in which the variable's argument is the first without a number,** and the next follow it. After the variable, the format
  goes on with the argument behind the variable's own. Words may have variables.
- All kinds of arguments are known before one is fetched, so every word of every variable that can be reached is read first.
- Without a word, a type or the right argument the whole text is `(null)`. So it is at 16 variables within each other, or 1000 in all: rules may
  name themselves without end, at which a Mac's program ends.
