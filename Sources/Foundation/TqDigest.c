/* SPDX-License-Identifier: BSD-2-Clause */
/* MD5 by RFC 1321 and SHA-256 by RFC 6234. */
#include "TqDigest.h"

#include <math.h>
#include <string.h>

typedef void Block(uint32_t *state, const uint8_t *block);

/* The blocks of the text, and then its end: a one bit, zeros, and the length in bits. */
static void digest(const uint8_t *bytes, size_t length, uint32_t *state, Block *add, bool big) {
    size_t whole = length / 64;
    for (size_t i = 0; i < whole; i++)
        add(state, bytes + 64 * i);
    uint8_t end[128] = {0};
    size_t rest = length % 64, size = rest < 56 ? 64 : 128;
    if (rest)
        memcpy(end, bytes + 64 * whole, rest);
    end[rest] = 0x80;
    for (int i = 0; i < 8; i++)
        end[big ? size - 1 - (size_t)i : size - 8 + (size_t)i] = (uint8_t)((uint64_t)length * 8 >> 8 * i);
    for (size_t at = 0; at < size; at += 64)
        add(state, end + at);
}

static uint32_t left(uint32_t x, int n) { return x << n | x >> (32 - n); }
static uint32_t right(uint32_t x, int n) { return x >> n | x << (32 - n); }

static void md5_block(uint32_t *state, const uint8_t *block) {
    static const uint8_t turns[4][4] = {{7, 12, 17, 22}, {5, 9, 14, 20}, {4, 11, 16, 23}, {6, 10, 15, 21}};
    uint32_t a = state[0], b = state[1], c = state[2], d = state[3];
    for (int i = 0; i < 64; i++) {
        uint32_t f;
        int g;
        if (i < 16)
            f = (b & c) | (~b & d), g = i;
        else if (i < 32)
            f = (d & b) | (~d & c), g = (5 * i + 1) & 15;
        else if (i < 48)
            f = b ^ c ^ d, g = (3 * i + 5) & 15;
        else
            f = c ^ (b | ~d), g = (7 * i) & 15;
        uint32_t word = (uint32_t)block[4 * g] | (uint32_t)block[4 * g + 1] << 8 | (uint32_t)block[4 * g + 2] << 16 | (uint32_t)block[4 * g + 3] << 24;
        uint32_t sine = (uint32_t)(int64_t)floor(fabs(sin(i + 1)) * 4294967296.0);
        uint32_t next = b + left(a + f + sine + word, turns[i / 16][i % 4]);
        a = d, d = c, c = b, b = next;
    }
    state[0] += a, state[1] += b, state[2] += c, state[3] += d;
}
void TqMD5(const void *bytes, size_t length, uint8_t result[16]) {
    uint32_t state[4] = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476};
    digest(bytes, length, state, md5_block, false);
    for (int i = 0; i < 16; i++)
        result[i] = (uint8_t)(state[i / 4] >> 8 * (i % 4));
}

static void sha256_block(uint32_t *state, const uint8_t *block) {
    static const uint32_t k[64] = {
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be,
        0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa,
        0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967, 0x27b70a85,
        0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3,
        0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f,
        0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
    uint32_t w[64], s[8];
    for (int i = 0; i < 16; i++)
        w[i] = (uint32_t)block[4 * i] << 24 | (uint32_t)block[4 * i + 1] << 16 | (uint32_t)block[4 * i + 2] << 8 | block[4 * i + 3];
    for (int i = 16; i < 64; i++)
        w[i] = w[i - 16] + w[i - 7] + (right(w[i - 15], 7) ^ right(w[i - 15], 18) ^ w[i - 15] >> 3) + (right(w[i - 2], 17) ^ right(w[i - 2], 19) ^ w[i - 2] >> 10);
    memcpy(s, state, sizeof s);
    for (int i = 0; i < 64; i++) {
        uint32_t one = s[7] + (right(s[4], 6) ^ right(s[4], 11) ^ right(s[4], 25)) + ((s[4] & s[5]) ^ (~s[4] & s[6])) + k[i] + w[i];
        uint32_t two = (right(s[0], 2) ^ right(s[0], 13) ^ right(s[0], 22)) + ((s[0] & s[1]) ^ (s[0] & s[2]) ^ (s[1] & s[2]));
        memmove(s + 1, s, 7 * sizeof *s);
        s[4] += one, s[0] = one + two;
    }
    for (int i = 0; i < 8; i++)
        state[i] += s[i];
}
void TqSHA256(const void *bytes, size_t length, uint8_t result[32]) {
    uint32_t state[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
    digest(bytes, length, state, sha256_block, true);
    for (int i = 0; i < 32; i++)
        result[i] = (uint8_t)(state[i / 4] >> (24 - 8 * (i % 4)));
}

/* ---- DER */

typedef struct {
    const uint8_t *at, *end;
} Range;

/* Takes the next value. Its contents, and the whole with its tag and length. */
static bool take(Range *from, uint8_t *tag, Range *contents, Range *whole) {
    const uint8_t *at = from->at;
    if (from->end - at < 2)
        return false;
    *tag = *at++;
    size_t length = *at++;
    if (length & 0x80) {
        int count = length & 0x7f;
        if (count < 1 || count > 4 || from->end - at < count)
            return false;
        for (length = 0; count--;)
            length = length << 8 | *at++;
    }
    if ((size_t)(from->end - at) < length)
        return false;
    *contents = (Range){at, at + length};
    *whole = (Range){from->at, at + length};
    from->at = at + length;
    return true;
}
bool TqCertificateKeyDigest(const uint8_t *bytes, size_t length, uint8_t result[32]) {
    enum { Sequence = 0x30, Integer = 0x02, Version = 0xa0 };
    Range all = {bytes, bytes + length}, certificate, signed_part, contents, whole;
    uint8_t tag;
    if (!take(&all, &tag, &certificate, &whole) || tag != Sequence || !take(&certificate, &tag, &signed_part, &whole) || tag != Sequence)
        return false;
    if (!take(&signed_part, &tag, &contents, &whole) || (tag == Version && !take(&signed_part, &tag, &contents, &whole)) || tag != Integer)
        return false;
    for (int i = 0; i < 5; i++) /* the signature's kind, who signed, the dates, whose it is, and the key */
        if (!take(&signed_part, &tag, &contents, &whole) || tag != Sequence)
            return false;
    TqSHA256(whole.at, (size_t)(whole.end - whole.at), result);
    return true;
}
