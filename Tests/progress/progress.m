/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/operations.md §4. */
#include "../Fixtures/story.h"

@interface TqtSees : NSObject
@end
@implementation TqtSees
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)change, (void)context;
    say(@"%@ is %@", path, [object valueForKey:path]);
}
@end
static NSString *state(NSProgress *p) {
    return [NSString stringWithFormat:@"%lld of %lld, %.3f, done %d, open %d, cancelled %d, paused %d", (long long)[p completedUnitCount], (long long)[p totalUnitCount], [p fractionCompleted],
                                      [p isFinished], [p isIndeterminate], [p isCancelled], [p isPaused]];
}

TEST(counts, "NSProgress") {
    NSProgress *p = [NSProgress progressWithTotalUnitCount:4];
    say(@"%@", state(p));
    [p setCompletedUnitCount:1];
    say(@"%@", state(p));
    [p setCompletedUnitCount:4];
    say(@"%@", state(p));
    [p setCompletedUnitCount:6];
    say(@"%@", state(p));
    for (int i = 0; i < 4; i++) {
        const long long totals[] = {0, -1, 0, 5}, counts[] = {0, 3, 2, -2};
        p = [NSProgress discreteProgressWithTotalUnitCount:totals[i]];
        [p setCompletedUnitCount:counts[i]];
        say(@"%@", state(p));
    }
    SAYS("0 of 4, 0.000, done 0, open 0, cancelled 0, paused 0\n1 of 4, 0.250, done 0, open 0, cancelled 0, paused 0\n4 of 4, 1.000, done 1, open 0, cancelled 0, paused 0\n6 of 4, 1.500, done 1, open 0, cancelled 0, paused 0\n0 of 0, 0.000, done 0, open 1, cancelled 0, paused 0\n3 of -1, 0.000, done 0, open 1, cancelled 0, paused 0\n2 of 0, 1.000, done 1, open 0, cancelled 0, paused 0\n-2 of 5, 0.000, done 0, open 1, cancelled 0, paused 0", told());
}

TEST(children, "-[NSProgress addChild:withPendingUnitCount:]") {
    NSProgress *parent = [NSProgress discreteProgressWithTotalUnitCount:10], *child = [NSProgress discreteProgressWithTotalUnitCount:4];
    [parent addChild:child withPendingUnitCount:5];
    [child setCompletedUnitCount:2];
    say(@"%@", state(parent));
    [child setCompletedUnitCount:4];
    say(@"%@", state(parent));
    [parent becomeCurrentWithPendingUnitCount:5];
    say(@"current %d", [NSProgress currentProgress] == parent);
    NSProgress *implicit = [NSProgress progressWithTotalUnitCount:2];
    [parent resignCurrent];
    say(@"current %d", [NSProgress currentProgress] != nil);
    [implicit setCompletedUnitCount:1];
    say(@"%@", state(parent));
    [implicit setCompletedUnitCount:2];
    say(@"%@", state(parent));
    SAYS("0 of 10, 0.250, done 0, open 0, cancelled 0, paused 0\n5 of 10, 0.500, done 0, open 0, cancelled 0, paused 0\ncurrent 1\ncurrent 0\n5 of 10, 0.750, done 0, open 0, cancelled 0, paused 0\n10 of 10, 1.000, done 1, open 0, cancelled 0, paused 0", told());
}

TEST(cancelling_reaches_children, "-[NSProgress cancel]") {
    NSProgress *parent = [NSProgress discreteProgressWithTotalUnitCount:2], *child = [NSProgress discreteProgressWithTotalUnitCount:2];
    [parent addChild:child withPendingUnitCount:1];
    [parent pause];
    say(@"%@ / %@", state(parent), state(child));
    [parent resume];
    [parent cancel];
    say(@"%@ / %@", state(parent), state(child));
    NSProgress *late = [NSProgress discreteProgressWithTotalUnitCount:2];
    [parent addChild:late withPendingUnitCount:1];
    say(@"%@", state(late));
    SAYS("0 of 2, 0.000, done 0, open 0, cancelled 0, paused 1 / 0 of 2, 0.000, done 0, open 0, cancelled 0, paused 1\n0 of 2, 0.000, done 0, open 0, cancelled 1, paused 0 / 0 of 2, 0.000, done 0, open 0, cancelled 1, paused 0\n0 of 2, 0.000, done 0, open 0, cancelled 1, paused 0", told());
}

TEST(observed, "-[NSProgress fractionCompleted]") {
    TqtSees *sees = [[[TqtSees alloc] init] autorelease];
    NSProgress *p = [NSProgress discreteProgressWithTotalUnitCount:2];
    [p addObserver:sees forKeyPath:@"fractionCompleted" options:0 context:NULL];
    [p setCompletedUnitCount:1];
    [p setCompletedUnitCount:2];
    [p removeObserver:sees forKeyPath:@"fractionCompleted"];
    SAYS("fractionCompleted is 0.5\nfractionCompleted is 1", told());
}
TEST(user_info, "-[NSProgress setUserInfoObject:forKey:]") {
    NSProgress *p = [NSProgress discreteProgressWithTotalUnitCount:2];
    [p setUserInfoObject:@"v" forKey:@"k"];
    say(@"%@", [p userInfo]);
    [p setKind:NSProgressKindFile];
    [p setFileTotalCount:@3];
    say(@"%@ %@ %@", [p kind], [p fileTotalCount], [p throughput]);
    [p setUserInfoObject:nil forKey:@"k"];
    say(@"%lu", (unsigned long)[[p userInfo] count]);
    SAYS("{ k = v; }\nNSProgressKindFile 3 (null)\n1", told());
}
