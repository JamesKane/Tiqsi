<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Keyed archives

Status: built

`NSCoder`, `NSKeyedArchiver`, `NSKeyedUnarchiver`, and `NSCoding` of the classes that are built ([storage §6](../designs/storage.md)). The files are `NSCoder.m`,
`NSKeyedArchiver.m`, `NSKeyedUnarchiver.m` and `TqCoding*.m`, in `Sources/Foundation/`.

## 1. The file

A property list, binary unless asked otherwise: `$version` 100000, `$archiver`, `$top` with the values that were encoded outside any object, and `$objects`. An
object is named by its place there, as a reference of [property-lists §2](property-lists.md). Place 0 is the string `$null`, which is `nil`.

| What is encoded | What stands there |
|---|---|
| A number of C, or bytes, by a key | The value itself, in the dictionary of the object that encodes it |
| A string, a number, data that does not change | Itself, in `$objects` |
| The string `$null` | An object, so that it is not taken for `nil` |
| Any other object | A dictionary: its keys, and `$class` |
| A class | A dictionary: `$classname`, `$classes` up to the root, and `$classhints` if it names others that may stand for it |

- A key that begins with `$` gets another `$`. What is encoded without a key gets `$0`, `$1` and so on.
- **One object is written once,** told by its address: two equal strings are two. The archiver holds every object that it has seen, so that no address is used again.
- An object has its place before what it holds has one. So a circle is a circle again.
- **A conditional object** gets a place that holds `$null` until something encodes it for good.

## 2. Which object, and which class

`replacementObjectForKeyedArchiver:` is asked first, which asks `replacementObjectForCoder:`, and then the delegate. What an object was replaced by is kept. The class that is
named is `classForKeyedArchiver`, which asks `classForCoder`: for a cluster it is the public class, also for a program's subclass. Then the names that were set
decide: the archiver's own, then those of the class.

Reading, a name is looked for among the unarchiver's own, those set for all, the classes of the process, and the hints; then the delegate is asked.
`classForKeyedUnarchiver` may give another. The object is allocated and has its place before `initWithCoder:` runs, `awakeAfterUsingCoder:` may replace it, and so may the delegate.
**A collection, string or other value of ours that is asked for while it is still being read is `nil`**: its object exists only when all is read. A Mac gives one there that raises when it is used.

**A few names are not public classes** and are Apple's in its archives: the kinds of expressions, the operators of predicates, results of regular expressions, query items. We read them all by a table,
and write them where no public name would be read by Apple's.

## 3. A file that lies

Every reference, type and count is checked before it is used.

- The value of a key has one type. A whole number is not read as a fraction or a truth value, nor the reverse. One too large for the C type is an error.
- An object without a class, a class without a name, a reference past the end: error 4864.
- **Depth is bounded by the stack that it uses,** 4 MB on the main thread and 384 KB on another, since a hostile file can hold objects in each other without end.
- What an object of ours reads is of the class that it expects, or that is an error, also without secure coding.

**An error stays.** With the policy *set the error*, the first is kept, and everything after it gives 0 or `nil`; with the policy *raise* it raises `NSInvalidUnarchiveOperationException`. An unarchiver made
by
`initForReadingFromData:error:` has the first and secure coding; one of the older initialisers has the second and none. An exception of a program's `initWithCoder:` passes through.

## 4. Secure coding

An object is made only if its class is in the set that was asked for, or below one that is.

- **Strings, numbers and data that stand there themselves are not looked at.** So an array of numbers can be read as an array alone, as on a Mac.
- The set holds while the object reads its own parts, for `decodeObjectForKey:` and for what a collection holds. An object that names a set for a part uses that one.
- Asking for a mutable string, data, array, dictionary, set, ordered set, index set or attributed string also accepts the one that does not change.
- The class must answer `supportsSecureCoding` with yes. **If it has its own `initWithCoder:`, the answer must be its own as well** and not one that it inherits.
- The methods for arrays and dictionaries of a class accept no array within an array. A dictionary's keys and values must be of the classes.

## 5. Without keys

`NSCoder`'s methods stand on `encodeValueOfObjCType:at:`, `encodeDataObject:` and their opposites, which a program's coder defines. The archiver has them too: an array of C is an
object `_NSKeyedCoderOldStyleArray`, and a structure is refused. Strings, numbers, data, dates, `NSNull` and the collections can be coded without keys; our other classes raise.

## 6. The keys

| Class | Keys |
|---|---|
| `NSString`, `NSMutableString` | `NS.string`; `NS.bytes` is read |
| `NSData`, `NSMutableData` | `NS.data` |
| `NSArray`, `NSSet` and theirs | `NS.objects`, an array of references. `NS.object.0` and so on are read |
| `NSDictionary` | `NS.keys`, `NS.objects` |
| `NSOrderedSet` | `NS.object.0` and so on |
| `NSCountedSet` | `NS.count`, `NS.object0`, `NS.count0` and so on |
| `NSDate` | `NS.time` |
| `NSValue` | `NS.special`: 1 a point, `NS.pointval`; 2 a size, `NS.sizeval`; 3 a rectangle, `NS.rectval`; 4 a range, `NS.rangeval.location` and `.length`; 12 insets, `NS.edgeval.top` and the rest. Another scalar has no keys |
| `NSURL` | `NS.base`, `NS.relative` |
| `NSUUID` | `NS.uuidbytes` |
| `NSIndexSet` | `NSRangeCount`; one range is `NSLocation` and `NSLength`, more are `NSRangeData` |
| `NSIndexPath` | `NSIndexPathLength`; one index is `NSIndexPathValue`, more are `NSIndexPathData` |
| `NSAttributedString` | `NSString`; one run is `NSAttributes`, more are an array there and `NSAttributeInfo` |
| `NSCharacterSet` | `NSBitmap`; `NSString`, `NSRange`, `NSBuiltinID` and `NSIsInverted` are read |
| `NSLocale`, `NSTimeZone` | `NS.identifier`; `NS.name`, `NS.data` |
| `NSCalendar` | `NS.identifier`, `NS.locale`, `NS.timezone`, `NS.firstwkdy`, `NS.mindays` |
| `NSDateComponents` | `NS.year`, `NS.month` and so on for those that are set; `NS.leapMonth` and `NS.repeatedDay` always |
| `NSError`, `NSException`, `NSNotification` | `NSDomain`, `NSCode`, `NSUserInfo`; `NS.name`, `NS.reason`, `NS.object`, `NS.userinfo` |
| `NSSortDescriptor` | `NSKey`, `NSAscending`, `NSSelector`. One with a block raises |
| `NSRegularExpression` | `NSPattern`, `NSOptions` |
| `NSHashTable`, `NSMapTable` | Without keys: the options, the objects, `nil` |
| `NSPredicate`, `NSExpression` | `NSCompoundPredicateType`, `NSSubpredicates`; `NSLeftExpression`, `NSRightExpression`, `NSPredicateOperator`; `NSExpressionType` and the parts of each |

`NSRangeData`, `NSIndexPathData` and `NSAttributeInfo` hold numbers of seven bits a byte, the lowest first, with the high bit set in all but the last. In the last of them a run is its length and the place
of its attributes.

**The classes of URL loading have keys by number,** in an order that is Apple's own. We write what we know of it, with an answer of nothing for the rest, and read what we know:

| Class | Its values |
|---|---|
| `NSURLRequest` | Version 9, the number of values, then URL, time limit, cache policy, main document, cookies, and so on; the part for HTTP follows with method, fields and body |
| `NSURLResponse` | Version, kind, number of values, then URL, time, status or type, fields or encoding, length |
| `NSURLCredential`, `NSURLProtectionSpace`, `NSHTTPCookie` | One dictionary, whose keys have names |

With secure coding the same values have names: `__nsurlrequest_proto_prop_obj_0` and so on for requests and responses, with `__nsurlrequest_proto_props` for
their properties, and `__nsurlcredential_proto_plist` and `__nsurlprotectionspace_proto_plist` for the dictionaries. Which keys are there tells the two forms
apart when reading.

**The formatters and units:**

| Class | Keys |
|---|---|
| `NSNumberFormatter` | `NS.attributes`, what was set by the names of the properties |
| `NSDateFormatter` | `NS.attributes`, `NS.format`, `NS.natural` |
| `NSISO8601DateFormatter` | `NS.formatOptions`, `NS.timeZone` |
| `NSMeasurementFormatter` | `NS.unitFormatter`, an `NSUnitFormatter` with `NS.locale` and `NS.unitOptions` |
| `NSUnit`, `NSDimension` | `NS.symbol`; and `NS.converter`, `NS.specifier`, the number of the unit in Apple's table, -1 for none |
| `NSUnitConverterLinear`, its opposite | `NS.coefficient`, `NS.constant`; `NS.reciprocalValue` |
| `NSMeasurement` | `NS.value`, `NS.unit` |
| `NSAffineTransform` | `NSTransformStruct` ([formatters §8](formatters.md)) |

**A predicate that was read from a secure archive is not evaluated** until `allowEvaluation`, since it can call methods by name.

## 7. Tests

`Tests/archives/`: a class of the test's own through every rule of §1 and §2; each class of §6 there and back; archives that Apple's wrote, in `Tests/Fixtures/archives/`, read in every configuration; the
tree of ours compared with Apple's by an expectation that `oracle` admits; the errors of §3 and §4. `Tests/kit/` reads each fixture with bytes changed, without an oracle.

`Tests/Fixtures/archives/things.h` has one of each class. `Tests/Fixtures/make/archives.m` writes them, once with Apple's library and once with ours, and `reading.m`
reads all four files; `oracle` thereby shows that Apple's reads ours.

## 8. Transformers

`NSUnarchiveFromDataTransformerName`, `NSKeyedUnarchiveFromDataTransformerName` and `NSSecureUnarchiveFromDataTransformer` all go both ways. The keyed one gives `nil`
for bad data, and the secure one raises `NSInvalidUnarchiveOperationException`, also for a class that is not in its list.

## 9. Differences

1. A key that begins with `$` is found again. A Mac writes it with another `$` and does not find it.
2. A class that was renamed with `setClassName:forClass:` has no `$classes`, as on a Mac, so `cannotDecodeObjectOfClassName:originalClasses:` gets `nil` for them.
3. `NSURLSessionConfiguration` has no coding, as on a Mac. The keys of `NSURLAuthenticationChallenge` are our own.
4. `NSArchiver` and `NSUnarchiver` are not built.
