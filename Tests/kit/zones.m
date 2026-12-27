/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/calendars.md §1: files of rules that are damaged. No oracle reads a file of a test's own. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../Sources/CoreFoundation/TqZone.h"

/* A version 2 file: no transition, one type, and the rule of New York after it. */
static size_t make(uint8_t *file, const char *rule) {
    static const uint8_t head[44] = {'T', 'Z', 'i', 'f', '2', [39] = 1, [43] = 4}, body[10] = {0xff, 0xff, 0xb9, 0xb0, 0, 0, 'E', 'S', 'T', 0};
    size_t at = 0;
    for (int i = 0; i < 2; i++) {
        memcpy(file + at, head, sizeof head);
        memcpy(file + at + sizeof head, body, sizeof body);
        at += sizeof head + sizeof body;
    }
    return at + (size_t)snprintf((char *)file + at, 256 - at, "\n%s\n", rule);
}

TEST(zone_with_a_rule, "+[NSTimeZone timeZoneWithName:]") {
    uint8_t file[256];
    TqZoneRules *rules = TqZoneParse(file, make(file, "EST5EDT,M3.2.0,M11.1.0"));
    REQUIRE(rules != NULL);
    EXPECT_INT(TqZoneAt(rules, 1719792000).offset, -14400);
    EXPECT_INT(TqZoneAt(rules, 1706745600).offset, -18000);
    int64_t next = 0;
    EXPECT(TqZoneNext(rules, 1706745600, &next));
    EXPECT_INT(next, 1710054000);
    TqZoneRulesEnd(rules);
}

TEST(zones_cut_short, "+[NSTimeZone timeZoneWithName:]") {
    uint8_t file[256];
    size_t length = make(file, "EST5EDT,M3.2.0,M11.1.0");
    for (size_t cut = 0; cut <= length; cut++) {
        uint8_t *part = malloc(cut ? cut : 1); /* of its own size, so that a tool sees a read beyond it */
        memcpy(part, file, cut);
        TqZoneRules *rules = TqZoneParse(part, cut);
        if (rules) {
            TqZoneAt(rules, 1719792000);
            TqZoneRulesEnd(rules);
        }
        free(part);
    }
    EXPECT_PTR(TqZoneParse(file, 43), NULL);
}

TEST(zones_with_wrong_bytes, "+[NSTimeZone timeZoneWithName:]") {
    uint8_t good[256], file[256];
    size_t length = make(good, "EST5EDT,M3.2.0,M11.1.0");
    for (size_t at = 0; at < length; at++)
        for (int value = 0; value < 256; value += 51) {
            memcpy(file, good, length);
            file[at] = (uint8_t)value;
            TqZoneRules *rules = TqZoneParse(file, length);
            if (rules) {
                int64_t next;
                TqZoneAt(rules, 1719792000);
                TqZoneNext(rules, 1719792000, &next);
                TqZoneRulesEnd(rules);
            }
        }
    static const char *const rules[] = {"", "EST", "EST5EDT", "EST5EDT,M13.2.0,M11.1.0", "EST5EDT,J0,J400", "<", "<+03>-3", "EST5EDT,M3.2.0/25,M11.1.0/-99999999999"};
    for (size_t i = 0; i < sizeof rules / sizeof *rules; i++) {
        TqZoneRules *made = TqZoneParse(file, make(file, rules[i]));
        if (made) {
            TqZoneAt(made, 1719792000);
            TqZoneRulesEnd(made);
        }
    }
    EXPECT(true);
}
