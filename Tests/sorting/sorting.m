/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/designs/dynamic.md §5. */
#include "../Fixtures/story.h"

@interface Person : NSObject
@property (copy) NSString *name;
@property int age;
@end
@implementation Person
- (void)dealloc {
    [_name release];
    [super dealloc];
}
- (NSString *)description { return [NSString stringWithFormat:@"%@%d", _name, _age]; }
@end
static Person *person(NSString *name, int age) {
    Person *made = [[[Person alloc] init] autorelease];
    made.name = name;
    made.age = age;
    return made;
}
static void show(id<NSFastEnumeration> list) {
    NSMutableString *all = [NSMutableString string];
    for (id each in list)
        [all appendFormat:@"%@ ", each];
    say(@"%@", all);
}

TEST(orders, "-[NSArray sortedArrayUsingDescriptors:]") {
    NSArray *people = @[ person(@"b", 1), person(@"a", 2), person(@"b", 0), person(nil, 5), person(@"C", 3) ];
    NSSortDescriptor *name = [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES], *age = [NSSortDescriptor sortDescriptorWithKey:@"age" ascending:NO];
    NSSortDescriptor *loose = [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES selector:@selector(caseInsensitiveCompare:)];
    NSSortDescriptor *block = [NSSortDescriptor sortDescriptorWithKey:@"name" ascending:YES comparator:^NSComparisonResult(id a, id b) { return [b compare:a]; }];
    show([people sortedArrayUsingDescriptors:@[ name ]]);
    show([people sortedArrayUsingDescriptors:@[ [name reversedSortDescriptor], age ]]);
    show([people sortedArrayUsingDescriptors:@[ loose, age ]]);
    show([people sortedArrayUsingDescriptors:@[ block ]]);
    show([people sortedArrayUsingDescriptors:@[]]);
    show([[NSSet setWithArray:people] sortedArrayUsingDescriptors:@[ age ]]);
    show([[NSOrderedSet orderedSetWithArray:people] sortedArrayUsingDescriptors:@[ age ]]);
    NSMutableArray *list = [[people mutableCopy] autorelease];
    [list sortUsingDescriptors:@[ age ]];
    show(list);
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSetWithArray:people];
    [set sortUsingDescriptors:@[ age ]];
    show(set);
    show([@[ @3, @1, @2 ] sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:nil ascending:YES] ]]);
    show([@[ @3, @1, @2 ] sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"self" ascending:NO] ]]);
    TRY([people sortedArrayUsingDescriptors:@[ [NSSortDescriptor sortDescriptorWithKey:@"none" ascending:YES] ]]);
    SAYS("(null)5 C3 a2 b1 b0 \nb1 b0 a2 C3 (null)5 \n(null)5 a2 b1 b0 C3 \n(null)5 b1 b0 a2 C3 \nb1 a2 b0 (null)5 C3 \n(null)5 C3 a2 b1 b0 \n(null)5 C3 a2 b1 b0 \n(null)5 C3 a2 b1 b0 \n(null)5 C3 a2 b1 b0 \n1 2 3 \n3 2 1 \nNSUnknownKeyException: [<Person PTR> valueForUndefinedKey:]: this class is not key value coding-compliant for the key none.", told());
}

TEST(descriptors, "NSSortDescriptor") {
    NSSortDescriptor *name = [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES];
    NSSortDescriptor *block = [NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES comparator:^NSComparisonResult(id a, id b) { return [b compare:a]; }];
    say(@"%@ %@ %@ %@", name, [name reversedSortDescriptor], block, [block reversedSortDescriptor]);
    say(@"%@ %d %@ %d", [name key], [name ascending], NSStringFromSelector([name selector]), [name comparator] != nil);
    say(@"%d %d %@", [block selector] == NULL, [block comparator] != nil, [NSSortDescriptor sortDescriptorWithKey:nil ascending:NO]);
    say(@"%d %d %d", [name isEqual:[NSSortDescriptor sortDescriptorWithKey:@"n" ascending:YES]], [name isEqual:[name reversedSortDescriptor]],
        [name isEqual:[NSSortDescriptor sortDescriptorWithKey:@"m" ascending:YES]]);
    EXPECT_PTR([[name copy] autorelease], name);
    say(@"%ld %ld %ld", (long)[name compareObject:@{@"n" : @1} toObject:@{@"n" : @2}], (long)[name compareObject:@{@"n" : @1} toObject:@{}],
        (long)[name compareObject:@{} toObject:@{}]);
    SAYS("(n, ascending, NO, compare:) (n, descending, NO, compare:) (n, ascending, NO, BLOCK(PTR)) (n, descending, NO, BLOCK(PTR))\nn 1 compare: 0\n1 1 (, descending, NO, compare:)\n1 0 0\n-1 1 0", told());
}

@interface Capitals : NSValueTransformer
@end
@implementation Capitals
+ (Class)transformedValueClass { return [NSString class]; }
+ (BOOL)allowsReverseTransformation { return NO; }
- (id)transformedValue:(id)value { return [value uppercaseString]; }
@end
@interface Plain : NSValueTransformer
@end
@implementation Plain
@end

TEST(transformers, "NSValueTransformer") {
    NSArray *names = @[ NSNegateBooleanTransformerName, NSIsNilTransformerName, NSIsNotNilTransformerName ];
    for (NSString *name in names) {
        NSValueTransformer *each = [NSValueTransformer valueTransformerForName:name];
        say(@"%@ %@ %d %@ %@ %@ %@ %@", name, each, [[each class] allowsReverseTransformation], [[each class] transformedValueClass], [each transformedValue:nil],
            [each transformedValue:@0], [each transformedValue:@5], [each reverseTransformedValue:@1]);
    }
    say(@"%@ %@", [NSValueTransformer valueTransformerForName:@"none such"], [NSValueTransformer valueTransformerForName:@"NSObject"]);
    say(@"%@", [[NSValueTransformer valueTransformerForName:@"Capitals"] transformedValue:@"abc"]);
    Capitals *own = [[[Capitals alloc] init] autorelease];
    [NSValueTransformer setValueTransformer:own forName:@"own"];
    EXPECT_PTR([NSValueTransformer valueTransformerForName:@"own"], own);
    show([[NSValueTransformer valueTransformerNames] sortedArrayUsingSelector:@selector(compare:)]);
    [NSValueTransformer setValueTransformer:nil forName:@"own"];
    EXPECT_PTR([NSValueTransformer valueTransformerForName:@"own"], NULL);
    Plain *plain = [[[Plain alloc] init] autorelease];
    say(@"%@ %d %@ %@", [Plain transformedValueClass], [Plain allowsReverseTransformation], [plain transformedValue:@"v"], [plain reverseTransformedValue:@"v"]);
    SAYS("NSNegateBoolean <shared NSNegateBoolean transformer> 1 NSNumber 1 1 0 0\nNSIsNil <shared NSIsNil transformer> 1 NSNumber 1 0 0 0\nNSIsNotNil <shared NSIsNotNil transformer> 1 NSNumber 0 1 1 1\n(null) (null)\nABC\nCapitals NSIsNil NSIsNotNil NSKeyedUnarchiveFromData NSNegateBoolean NSSecureUnarchiveFromData NSUnarchiveFromData own \n(null) 1 v v", told());
}
