/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/transport.md §4 and docs/lld/kit-interface.md §7. No oracle has these: the values are those of RFC 1321 and FIPS 180-4. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <Kit/TiqsiKit.h>
#include <stdlib.h>
#include <string.h>

#include "../../Sources/Foundation/TqDigest.c"

extern CFTypeRef TqServerTrustCreate(CFStringRef host, CFArrayRef certificates);

static NSString *hex(const uint8_t *bytes, int count) {
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < count; i++)
        [text appendFormat:@"%02x", bytes[i]];
    return text;
}
TEST(digests, "NSURLAuthenticationMethodHTTPDigest") {
    static const struct {
        const char *text, *md5, *sha256;
    } known[] = {
        {"", "d41d8cd98f00b204e9800998ecf8427e", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"},
        {"abc", "900150983cd24fb0d6963f7d28e17f72", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"},
        {"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "8215ef0796a20bcaaae116d3876c664a", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"},
    };
    uint8_t result[32];
    for (size_t i = 0; i < sizeof known / sizeof *known; i++) {
        TqMD5(known[i].text, strlen(known[i].text), result);
        EXPECT_CSTR([hex(result, 16) UTF8String], known[i].md5);
        TqSHA256(known[i].text, strlen(known[i].text), result);
        EXPECT_CSTR([hex(result, 32) UTF8String], known[i].sha256);
    }
}

/* The fields of a certificate up to its key, and nothing in most of them. */
static const uint8_t certificate[] = {0x30, 0x19, 0x30, 0x17, 0xa0, 0x03, 0x02, 0x01, 0x02, 0x02, 0x01, 0x07, 0x30, 0x00,
                                      0x30, 0x00, 0x30, 0x00, 0x30, 0x00, 0x30, 0x05, 'k',  'e',  'y',  '!',  '!'};

TEST(keys_of_certificates, "+[NSURLCredential credentialForTrust:]") {
    uint8_t found[32], wanted[32];
    EXPECT(TqCertificateKeyDigest(certificate, sizeof certificate, found));
    TqSHA256(certificate + 20, 7, wanted);
    EXPECT(!memcmp(found, wanted, 32));
    for (size_t length = 0; length < sizeof certificate; length++) {
        uint8_t *part = malloc(length + 1);
        memcpy(part, certificate, length);
        EXPECT(!TqCertificateKeyDigest(part, length, found));
        free(part);
    }
    for (size_t at = 0; at < sizeof certificate; at++)
        for (int value = 0; value < 256; value++) {
            uint8_t *wrong = malloc(sizeof certificate);
            memcpy(wrong, certificate, sizeof certificate);
            wrong[at] = (uint8_t)value;
            TqCertificateKeyDigest(wrong, sizeof certificate, found);
            free(wrong);
        }
}
TEST(what_a_server_showed, "-[NSURLProtectionSpace serverTrust]") {
    NSArray *shown = @[[NSData dataWithBytes:certificate length:sizeof certificate]];
    CFTypeRef trust = TqServerTrustCreate(CFSTR("h"), (CFArrayRef)shown);
    CFArrayRef certificates = TqServerTrustCopyCertificates(trust);
    CFStringRef host = TqServerTrustCopyHost(trust);
    EXPECT([(NSArray *)certificates isEqual:shown] && CFEqual(host, CFSTR("h")));
    CFRelease(certificates);
    CFRelease(host);
    CFRelease(trust);
}
