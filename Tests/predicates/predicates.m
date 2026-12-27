/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/predicates.md. */
#include "../Fixtures/story.h"

#include <math.h>

static NSDictionary *subject(void) {
    return @{@"name": @"Bob", @"age": @42, @"f": @1.5, @"tags": @[@"red", @"Blue"], @"nums": @[@1, @2, @3], @"sub": @{@"x": @7, @"list": @[@{@"v": @1}, @{@"v": @5}]},
             @"date": [NSDate dateWithTimeIntervalSinceReferenceDate:0], @"empty": @"", @"zero": @0, @"none": [NSNull null], @"set": [NSSet setWithObjects:@1, @2, nil]};
}
/* What raises is told by its name: the reasons have names of classes in them. */
static NSString *result(NSPredicate *predicate, id object) {
    @try {
        return [predicate evaluateWithObject:object] ? @"yes" : @"no";
    } @catch (NSException *raised) {
        return [raised name];
    }
}
static void tell(NSString *format, NSArray *arguments) {
    @try {
        NSPredicate *predicate = [NSPredicate predicateWithFormat:format argumentArray:arguments];
        say(@"%@  =  %@  :  %@", format, [predicate predicateFormat], result(predicate, subject()));
    } @catch (NSException *raised) {
        say(@"%@  !  %@", format, [raised name]);
    }
}
#define TELL(texts)                                                                                 \
    for (size_t i = 0; i < sizeof texts / sizeof *texts; i++)                                       \
    tell([NSString stringWithUTF8String:texts[i]], nil)

static const char *const comparisons[] = {
    "name == 'Bob'", "name = \"Bob\"", "name == 'bob'", "name ==[c] 'bob'", "name != 'Bob'", "name <> 'x'", "age > 41", "age >= 42", "age => 42",
    "age < 42", "age =< 42", "age <= 41", "age BETWEEN {40, 50}", "age BETWEEN {43, 50}", "name LIKE 'B*'", "name LIKE 'B?b'", "name LIKE[c] 'b*'",
    "name LIKE 'B'", "name MATCHES 'B.b'", "name MATCHES 'B'", "name MATCHES[c] 'b.B'", "name BEGINSWITH 'B'", "name beginswith[cd] 'b'",
    "name ENDSWITH 'ob'", "name CONTAINS 'o'", "name contains 'O'", "name CONTAINS[c] 'O'", "tags CONTAINS 'red'", "'red' IN tags",
    "name IN {'Bob', 'Al'}", "name IN 'xBobx'", "age IN set", "1 IN set", "ANY tags == 'red'", "ALL tags == 'red'", "NONE tags == 'x'",
    "SOME nums > 2", "ANY nums IN {3}", "ALL nums > 0", "NOT ANY nums > 5", "ANY age > 3", "ANY missing > 3", "name == nil", "missing == nil",
    "missing == NULL", "missing != nil", "none == nil", "missing > 1", "missing < 1", "age == '42'", "name == 42",
};
TEST(comparisons_, "+[NSPredicate predicateWithFormat:]") {
    TELL(comparisons);
    SAYS("name == 'Bob'  =  name == \"Bob\"  :  yes\nname = \"Bob\"  =  name == \"Bob\"  :  yes\nname == 'bob'  =  name == \"bob\"  :  no\nname ==[c] 'bob'  =  name ==[c] \"bob\"  :  yes\nname != 'Bob'  =  name != \"Bob\"  :  no\nname <> 'x'  =  name != \"x\"  :  yes\nage > 41  =  age > 41  :  yes\nage >= 42  =  age >= 42  :  yes\nage => 42  =  age >= 42  :  yes\nage < 42  =  age < 42  :  no\nage =< 42  =  age <= 42  :  yes\nage <= 41  =  age <= 41  :  no\nage BETWEEN {40, 50}  =  age BETWEEN {40, 50}  :  yes\nage BETWEEN {43, 50}  =  age BETWEEN {43, 50}  :  no\nname LIKE 'B*'  =  name LIKE \"B*\"  :  yes\nname LIKE 'B?b'  =  name LIKE \"B?b\"  :  yes\nname LIKE[c] 'b*'  =  name LIKE[c] \"b*\"  :  yes\nname LIKE 'B'  =  name LIKE \"B\"  :  no\nname MATCHES 'B.b'  =  name MATCHES \"B.b\"  :  yes\nname MATCHES 'B'  =  name MATCHES \"B\"  :  no\nname MATCHES[c] 'b.B'  =  name MATCHES[c] \"b.B\"  :  yes\nname BEGINSWITH 'B'  =  name BEGINSWITH \"B\"  :  yes\nname beginswith[cd] 'b'  =  name BEGINSWITH[cd] \"b\"  :  yes\nname ENDSWITH 'ob'  =  name ENDSWITH \"ob\"  :  yes\nname CONTAINS 'o'  =  name CONTAINS \"o\"  :  yes\nname contains 'O'  =  name CONTAINS \"O\"  :  no\nname CONTAINS[c] 'O'  =  name CONTAINS[c] \"O\"  :  yes\ntags CONTAINS 'red'  =  tags CONTAINS \"red\"  :  yes\n'red' IN tags  =  \"red\" IN tags  :  yes\nname IN {'Bob', 'Al'}  =  name IN {\"Bob\", \"Al\"}  :  yes\nname IN 'xBobx'  =  name IN \"xBobx\"  :  yes\nage IN set  =  age IN set  :  no\n1 IN set  =  1 IN set  :  yes\nANY tags == 'red'  =  ANY tags == \"red\"  :  yes\nALL tags == 'red'  =  ALL tags == \"red\"  :  no\nNONE tags == 'x'  =  NOT ANY tags == \"x\"  :  yes\nSOME nums > 2  =  ANY nums > 2  :  yes\nANY nums IN {3}  =  ANY nums IN {3}  :  yes\nALL nums > 0  =  ALL nums > 0  :  yes\nNOT ANY nums > 5  =  NOT ANY nums > 5  :  yes\nANY age > 3  =  ANY age > 3  :  NSInvalidArgumentException\nANY missing > 3  =  ANY missing > 3  :  no\nname == nil  =  name == nil  :  no\nmissing == nil  =  missing == nil  :  yes\nmissing == NULL  =  missing == nil  :  yes\nmissing != nil  =  missing != nil  :  no\nnone == nil  !  NSInvalidArgumentException\nmissing > 1  =  missing > 1  :  no\nmissing < 1  =  missing < 1  :  no\nage == '42'  =  age == \"42\"  :  no\nname == 42  =  name == 42  :  no", told());
}

static const char *const compounds[] = {
    "TRUEPREDICATE", "FALSEPREDICATE", "truepredicate", "name == 'Bob' AND age == 42", "name == 'x' OR age == 42",
    "name == 'x' || age == 42 && f == 1.5", "(name == 'x' OR age == 42) AND f == 2", "NOT name == 'Bob'", "!(name == 'Bob')",
    "NOT (name == 'Bob' AND age == 1)", "a == 1 AND b == 2 OR c == 3 AND d == 4", "sub.x == 7", "sub.list.v == {1,5}", "ANY sub.list.v > 4",
    "sub.list.@sum.v == 6", "nums.@count == 3", "nums[0] == 1", "nums[FIRST] == 1", "nums[LAST] == 3", "nums[SIZE] == 3", "sub['x'] == 7",
    "SUBQUERY(sub.list, $v, $v.v > 1).@count == 1", "SELF.name == 'Bob'", "SELF != nil", "age + 1 == 43", "age * 2 - 4 > 70", "age == 6 * 7",
    "#and == 1", "name == \"a\\\"b\"", "name == 'a\\'b'", "name == \"\\x41\\u0042\\n\"", "name == ''", "empty == ''", "zero == NO", "zero == FALSE",
    "zero == false", "f == 1.5", "f > 1", "-1 < f", "age == 4.2e1", "length(name) == 3", "name.length == 3", "name ==[n] 'Bob'", "name ==[l] 'Bob'",
    "name ==[x] 'Bob'", "name < 'Carl'", "name >[c] 'BOA'", "date < now()", "date == CAST(0, 'NSDate')", "tags == {'red', 'Blue'}",
};
TEST(compounds_and_paths, "+[NSPredicate predicateWithFormat:] ") {
    TELL(compounds);
    SAYS("TRUEPREDICATE  =  TRUEPREDICATE  :  yes\nFALSEPREDICATE  =  FALSEPREDICATE  :  no\ntruepredicate  =  TRUEPREDICATE  :  yes\nname == 'Bob' AND age == 42  =  name == \"Bob\" AND age == 42  :  yes\nname == 'x' OR age == 42  =  name == \"x\" OR age == 42  :  yes\nname == 'x' || age == 42 && f == 1.5  =  name == \"x\" OR (age == 42 AND f == 1.5)  :  yes\n(name == 'x' OR age == 42) AND f == 2  =  (name == \"x\" OR age == 42) AND f == 2  :  no\nNOT name == 'Bob'  =  NOT name == \"Bob\"  :  no\n!(name == 'Bob')  =  NOT name == \"Bob\"  :  no\nNOT (name == 'Bob' AND age == 1)  =  NOT (name == \"Bob\" AND age == 1)  :  yes\na == 1 AND b == 2 OR c == 3 AND d == 4  =  (a == 1 AND b == 2) OR (c == 3 AND d == 4)  :  no\nsub.x == 7  =  sub.x == 7  :  yes\nsub.list.v == {1,5}  =  sub.list.v == {1, 5}  :  yes\nANY sub.list.v > 4  =  ANY sub.list.v > 4  :  yes\nsub.list.@sum.v == 6  =  sub.list.@sum.v == 6  :  yes\nnums.@count == 3  =  nums.@count == 3  :  yes\nnums[0] == 1  =  nums[0] == 1  :  yes\nnums[FIRST] == 1  =  nums[FIRST] == 1  :  yes\nnums[LAST] == 3  =  nums[LAST] == 3  :  yes\nnums[SIZE] == 3  =  nums[SIZE] == 3  :  yes\nsub['x'] == 7  =  sub[\"x\"] == 7  :  yes\nSUBQUERY(sub.list, $v, $v.v > 1).@count == 1  =  SUBQUERY(sub.list, $v, $v.v > 1).@count == 1  :  yes\nSELF.name == 'Bob'  =  name == \"Bob\"  :  yes\nSELF != nil  =  SELF != nil  :  yes\nage + 1 == 43  =  age + 1 == 43  :  yes\nage * 2 - 4 > 70  =  (age * 2) - 4 > 70  :  yes\nage == 6 * 7  =  age == 6 * 7  :  yes\n#and == 1  =  #and == 1  :  no\nname == \"a\\\"b\"  =  name == \"a\\\"b\"  :  no\nname == 'a\\'b'  =  name == \"a'b\"  :  no\nname == \"\\x41\\u0042\\n\"  =  name == \"AB \"  :  no\nname == ''  =  name == \"\"  :  no\nempty == ''  =  empty == \"\"  :  yes\nzero == NO  =  zero == 0  :  yes\nzero == FALSE  =  zero == 0  :  yes\nzero == false  =  zero == 0  :  yes\nf == 1.5  =  f == 1.5  :  yes\nf > 1  =  f > 1  :  yes\n-1 < f  =  -1 < f  :  yes\nage == 4.2e1  =  age == 42  :  yes\nlength(name) == 3  =  length:(name) == 3  :  yes\nname.length == 3  =  name.length == 3  :  yes\nname ==[n] 'Bob'  =  name ==[n] \"Bob\"  :  yes\nname ==[l] 'Bob'  =  name ==[l] \"Bob\"  :  yes\nname ==[x] 'Bob'  =  name == \"Bob\"  :  yes\nname < 'Carl'  =  name < \"Carl\"  :  yes\nname >[c] 'BOA'  =  name >[c] \"BOA\"  :  yes\ndate < now()  =  date < now()  :  yes\ndate == CAST(0, 'NSDate')  =  date == CAST(0.000000, \"NSDate\")  :  yes\ntags == {'red', 'Blue'}  =  tags == {\"red\", \"Blue\"}  :  yes", told());
}

static const char *const odd[] = {
    "name ==", "== 'x'", "name == 'x", "(name == 'x'", "name 'x'", "name == 'x' AND", "name == 'x' name", "name LIKES 'x'", "name === 'x'", "foo bar",
    "1 = 1", "'a' == 'a'", "$x == 1", "name CONTAINS nil", "nil CONTAINS 'x'", "missing CONTAINS 'x'", "missing BEGINSWITH 'x'", "missing IN {1}",
    "name BETWEEN {'A','C'}", "age BETWEEN 5", "ANY tags LIKE 'r*'", "ANY tags BEGINSWITH[c] 'b'", "name UTI-EQUALS 'x'",
};
TEST(faults_and_nil, "+[NSPredicate predicateWithFormat:]  ") {
    TELL(odd);
    SAYS("name ==  !  NSInvalidArgumentException\n== 'x'  !  NSInvalidArgumentException\nname == 'x  !  NSInvalidArgumentException\n(name == 'x'  !  NSInvalidArgumentException\nname 'x'  !  NSInvalidArgumentException\nname == 'x' AND  !  NSInvalidArgumentException\nname == 'x' name  !  NSInvalidArgumentException\nname LIKES 'x'  !  NSInvalidArgumentException\nname === 'x'  !  NSInvalidArgumentException\nfoo bar  !  NSInvalidArgumentException\n1 = 1  =  1 == 1  :  yes\n'a' == 'a'  =  \"a\" == \"a\"  :  yes\n$x == 1  =  $x == 1  :  NSInvalidArgumentException\nname CONTAINS nil  =  name CONTAINS nil  :  no\nnil CONTAINS 'x'  =  nil CONTAINS \"x\"  :  no\nmissing CONTAINS 'x'  =  missing CONTAINS \"x\"  :  no\nmissing BEGINSWITH 'x'  =  missing BEGINSWITH \"x\"  :  no\nmissing IN {1}  =  missing IN {1}  :  no\nname BETWEEN {'A','C'}  =  name BETWEEN {\"A\", \"C\"}  :  yes\nage BETWEEN 5  =  age BETWEEN 5  :  NSInvalidArgumentException\nANY tags LIKE 'r*'  =  ANY tags LIKE \"r*\"  :  yes\nANY tags BEGINSWITH[c] 'b'  =  ANY tags BEGINSWITH[c] \"b\"  :  yes\nname UTI-EQUALS 'x'  =  name UTI-EQUALS \"x\"  :  no", told());
}

TEST(arguments, "+[NSPredicate predicateWithFormat:argumentArray:]") {
    tell(@"name == %@", @[@"Bob"]);
    tell(@"%K == %@", @[@"age", @42]);
    tell(@"%K.x == %d", @[@"sub", @7]);
    tell(@"name == '%@'", @[]);
    tell(@"date == %@", @[[NSDate dateWithTimeIntervalSinceReferenceDate:0]]);
    tell(@"%K IN %@", @[@"age", @[@1, @42]]);
    tell(@"name == %@", @[]);
    tell(@"$name == %@", @[@"Bob"]);
    tell(@"SELF.%K == 1", @[@"zero"]);
    tell(@"%K CONTAINS[cd] %@", @[@"name", @"B\u00d6"]);
    say(@"%@", [NSPredicate predicateWithFormat:@"a == %d AND b == %f AND c == %ld AND d == %lu AND e == %s AND g == %u AND h == %lld", 1, 2.5, 3L, 4UL, "str", 7u, 8LL]);
    say(@"%@", [NSPredicate predicateWithFormat:@"a == %@ && b == nil", (id)nil]);
    SAYS("name == %@  =  name == \"Bob\"  :  yes\n%K == %@  =  age == 42  :  yes\n%K.x == %d  =  sub.x == 7  :  yes\nname == '%@'  =  name == \"%@\"  :  no\ndate == %@  =  date == CAST(0.000000, \"NSDate\")  :  yes\n%K IN %@  =  age IN {1, 42}  :  yes\nname == %@  !  NSInternalInconsistencyException\n$name == %@  =  $name == \"Bob\"  :  NSInvalidArgumentException\nSELF.%K == 1  =  zero == 1  :  no\n%K CONTAINS[cd] %@  =  name CONTAINS[cd] \"BÖ\"  :  yes\na == 1 AND b == 2.5 AND c == 3 AND d == 4 AND e == \"str\" AND g == 7 AND h == 8\na == nil AND b == nil", told());
}

TEST(variables, "-[NSPredicate predicateWithSubstitutionVariables:]") {
    NSPredicate *p = [NSPredicate predicateWithFormat:@"name == $N AND age > $A"];
    NSDictionary *both = @{@"N": @"Bob", @"A": @1};
    say(@"%@ / %@ / %@", p, [p predicateWithSubstitutionVariables:both], [p predicateWithSubstitutionVariables:@{@"N": @"Bob"}]);
    say(@"%d %@", [p evaluateWithObject:subject() substitutionVariables:both], result(p, subject()));
    say(@"%@", result([p predicateWithSubstitutionVariables:both], subject()));
    say(@"%@ %@", [NSPredicate predicateWithValue:YES], [NSPredicate predicateWithValue:NO]);
    p = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) { return [[bindings objectForKey:@"x"] isEqual:object]; }];
    say(@"%d %d", [p evaluateWithObject:@1 substitutionVariables:@{@"x": @1}], [p evaluateWithObject:@1]);
    SAYS("name == $N AND age > $A / name == \"Bob\" AND age > 1 / name == \"Bob\" AND age > $A\n1 NSInvalidArgumentException\nyes\nTRUEPREDICATE FALSEPREDICATE\n1 0", told());
}

TEST(parts, "NSComparisonPredicate") {
    NSComparisonPredicate *c = (id)[NSPredicate predicateWithFormat:@"ANY tags ==[cd] 'RED'"];
    say(@"%lu %lu %lu %@/%lu %@/%lu", (unsigned long)[c comparisonPredicateModifier], (unsigned long)[c predicateOperatorType], (unsigned long)[c options], [c leftExpression],
        (unsigned long)[[c leftExpression] expressionType], [c rightExpression], (unsigned long)[[c rightExpression] expressionType]);
    say(@"%@ %@", [[c rightExpression] constantValue], [[c leftExpression] keyPath]);
    say(@"%@", [(NSException *)CAUGHT([[c leftExpression] constantValue]) name]);
    NSCompoundPredicate *q = (id)[NSPredicate predicateWithFormat:@"a==1 AND b==2 AND NOT c==3 OR d==4"];
    say(@"%lu %@", (unsigned long)[q compoundPredicateType], [[q subpredicates] componentsJoinedByString:@" / "]);
    NSCompoundPredicate *none = [NSCompoundPredicate andPredicateWithSubpredicates:@[]];
    say(@"%@ %@ %@", none, [NSCompoundPredicate orPredicateWithSubpredicates:@[]], [NSCompoundPredicate notPredicateWithSubpredicate:c]);
    say(@"%@", [NSCompoundPredicate andPredicateWithSubpredicates:@[q, c]]);
    NSComparisonPredicate *custom = [NSComparisonPredicate predicateWithLeftExpression:[NSExpression expressionForKeyPath:@"name"]
                                                                       rightExpression:[NSExpression expressionForConstantValue:@"B"] customSelector:@selector(hasPrefix:)];
    say(@"%@ %@", custom, result(custom, subject()));
    say(@"%d", [[NSPredicate predicateWithFormat:@"a==1"] isEqual:[NSPredicate predicateWithFormat:@"a = 1"]]);
    SAYS("2 4 3 tags/3 \"RED\"/0\nRED tags\nNSInvalidArgumentException\n2 a == 1 AND b == 2 AND (NOT c == 3) / d == 4\nTRUEPREDICATE FALSEPREDICATE NOT ANY tags ==[cd] \"RED\"\n((a == 1 AND b == 2 AND (NOT c == 3)) OR d == 4) AND ANY tags ==[cd] \"RED\"\nname hasPrefix: \"B\" yes\n1", told());
}

static const char *const expressions[] = {
    "1+2*3", "(1+2)*3", "2**3", "7/2", "7.0/2", "-5", "- 5 + 3", "10-3-2", "1/0", "sum({1,2,3})", "average({1,2,3})", "max({1,5,2})", "min({3,1})",
    "count({1,2})", "sqrt(9)", "uppercase('abc')", "lowercase('ABC')", "abs(-3)", "median({1,2,9})", "mode({1,1,2})", "floor(1.7)", "ceiling(1.2)",
    "trunc(-1.7)", "ln(1)", "log(100)", "exp(0)", "raise:toPower:(2,3)", "FUNCTION('abc','uppercaseString')",
    "FUNCTION('abc','stringByAppendingString:','d')", "bitwiseAnd:with:(6,3)", "TERNARY(1==1,'y','n')", "CAST('5','NSNumber')", "CAST(5,'NSString')",
    "nope(1)", "add:to:(1,2)", "noindex:(5)", "length('abc')", "6 & 3", "6|3", "1<<3", "~5", "0x1F", "1e3", ".5", "TRUE", "NIL", "{}", "{1,'a',nil}",
};
TEST(expression_values, "-[NSExpression expressionValueWithObject:context:]") {
    for (size_t i = 0; i < sizeof expressions / sizeof *expressions; i++)
        @try {
            NSExpression *e = [NSExpression expressionWithFormat:[NSString stringWithUTF8String:expressions[i]] argumentArray:@[]];
            say(@"%s  =  %@  :  %lu %@", expressions[i], e, (unsigned long)[e expressionType], [e expressionValueWithObject:nil context:nil]);
        } @catch (NSException *raised) {
            say(@"%s  !  %@", expressions[i], [raised name]);
        }
    SAYS("1+2*3  =  1 + (2 * 3)  :  4 7\n(1+2)*3  =  (1 + 2) * 3  :  4 9\n2**3  =  2 ** 3  :  4 8\n7/2  =  7 / 2  :  4 3\n7.0/2  =  7 / 2  :  4 3.5\n-5  =  -5  :  0 -5\n- 5 + 3  =  -5 + 3  :  4 -2\n10-3-2  =  (10 - 3) - 2  :  4 5\n1/0  =  1 / 0  :  4 0\nsum({1,2,3})  =  sum:({1, 2, 3})  :  4 6\naverage({1,2,3})  =  average:({1, 2, 3})  :  4 2\nmax({1,5,2})  =  max:({1, 5, 2})  :  4 5\nmin({3,1})  =  min:({3, 1})  :  4 1\ncount({1,2})  =  count:({1, 2})  :  4 2\nsqrt(9)  =  sqrt:(9)  :  4 3\nuppercase('abc')  =  uppercase:(\"abc\")  :  4 ABC\nlowercase('ABC')  =  lowercase:(\"ABC\")  :  4 abc\nabs(-3)  =  abs:(-3)  :  4 3\nmedian({1,2,9})  =  median:({1, 2, 9})  :  4 2\nmode({1,1,2})  =  mode:({1, 1, 2})  :  4 ( 1 )\nfloor(1.7)  =  floor:(1.7)  :  4 1\nceiling(1.2)  =  ceiling:(1.2)  :  4 2\ntrunc(-1.7)  =  trunc:(-1.7)  :  4 -1\nln(1)  =  ln:(1)  :  4 0\nlog(100)  =  log:(100)  :  4 2\nexp(0)  =  exp:(0)  :  4 1\nraise:toPower:(2,3)  =  2 ** 3  :  4 8\nFUNCTION('abc','uppercaseString')  =  FUNCTION(\"abc\", \"uppercaseString\")  :  4 ABC\nFUNCTION('abc','stringByAppendingString:','d')  =  FUNCTION(\"abc\", \"stringByAppendingString:\" , \"d\")  :  4 abcd\nbitwiseAnd:with:(6,3)  =  6 & 3  :  4 2\nTERNARY(1==1,'y','n')  =  TERNARY(1 == 1, \"y\", \"n\")  :  20 y\nCAST('5','NSNumber')  =  5  :  0 5\nCAST(5,'NSString')  =  \"5\"  :  0 5\nnope(1)  !  NSInvalidArgumentException\nadd:to:(1,2)  =  1 + 2  :  4 3\nnoindex:(5)  =  noindex:(5)  :  4 5\nlength('abc')  =  length:(\"abc\")  :  4 3\n6 & 3  =  6 & 3  :  4 2\n6|3  =  6 | 3  :  4 7\n1<<3  =  1 << 3  :  4 8\n~5  =  ~5  :  4 -6\n0x1F  =  31  :  0 31\n1e3  =  1000  :  0 1000\n.5  =  0.5  :  0 0.5\nTRUE  =  1  :  0 1\nNIL  =  nil  :  0 (null)\n{}  =  {}  :  14 ( )\n{1,'a',nil}  =  {1, \"a\", nil}  :  14 ( 1, a, \"<null>\" )", told());
}
TEST(expressions_made, "NSExpression") {
    NSExpression *one = [NSExpression expressionForConstantValue:@1], *path = [NSExpression expressionForKeyPath:@"a.b"];
    say(@"%@ %@ %@ %@", [NSExpression expressionForConstantValue:nil], [NSExpression expressionForConstantValue:@YES], [NSExpression expressionForConstantValue:@[@1, @"x"]], path);
    say(@"%@ %@ %@", [NSExpression expressionForEvaluatedObject], [NSExpression expressionForVariable:@"v"], [NSExpression expressionForKeyPath:@"and"]);
    say(@"%@", [NSExpression expressionForAggregate:@[one, path]]);
    NSExpression *a = [NSExpression expressionForConstantValue:[NSSet setWithObjects:@1, @2, nil]], *b = [NSExpression expressionForConstantValue:@[@2, @3]];
    NSArray *made = @[[NSExpression expressionForUnionSet:a with:b], [NSExpression expressionForIntersectSet:a with:b], [NSExpression expressionForMinusSet:a with:b]];
    for (NSExpression *each in made)
        say(@"%@", [[[each expressionValueWithObject:nil context:nil] allObjects] sortedArrayUsingSelector:@selector(compare:)]);
    NSExpression *block = [NSExpression expressionForBlock:^id(id object, NSArray *arguments, NSMutableDictionary *context) {
        (void)context;
        return [object stringByAppendingFormat:@"%lu", (unsigned long)[arguments count]];
    } arguments:@[one]];
    say(@"%@", [block expressionValueWithObject:@"o" context:nil]);
    SAYS("nil 1 {1, \"x\"} a.b\nSELF $v #and\n{1, a.b}\n( 1, 2, 3 )\n( 2 )\n( 1 )\no1", told());
}

TEST(filtering, "-[NSArray filteredArrayUsingPredicate:]") {
    NSArray *all = @[@3, @1, @2];
    NSPredicate *p = [NSPredicate predicateWithFormat:@"SELF > 1"];
    NSPredicate *absent = nil;
    NSMutableArray *list = [[all mutableCopy] autorelease];
    [list filterUsingPredicate:p];
    NSMutableSet *set = [NSMutableSet setWithArray:all];
    [set filterUsingPredicate:p];
    NSMutableOrderedSet *ordered = [NSMutableOrderedSet orderedSetWithArray:all];
    [ordered filterUsingPredicate:p];
    say(@"%@ %@ %lu %@", [all filteredArrayUsingPredicate:p], list, (unsigned long)[set count], [ordered array]);
    say(@"%lu %@", (unsigned long)[[[NSSet setWithArray:all] filteredSetUsingPredicate:p] count], [[[NSOrderedSet orderedSetWithArray:all] filteredOrderedSetUsingPredicate:p] array]);
    say(@"%@", [(NSException *)CAUGHT([all filteredArrayUsingPredicate:absent]) name]);
    SAYS("( 3, 2 ) ( 3, 2 ) 2 ( 3, 2 )\n2 ( 3, 2 )\nNSInvalidArgumentException", told());
}
