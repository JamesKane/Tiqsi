/* SPDX-License-Identifier: BSD-2-Clause */
/* The digests that HTTP asks for, and the one of a server's key. */
#ifndef TQ_DIGEST_H
#define TQ_DIGEST_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

void TqMD5(const void *bytes, size_t length, uint8_t result[16]);
void TqSHA256(const void *bytes, size_t length, uint8_t result[32]);

/* The SHA-256 of the public key (SubjectPublicKeyInfo) in a certificate in DER. False if it cannot be read. */
bool TqCertificateKeyDigest(const uint8_t *bytes, size_t length, uint8_t result[32]);

#endif
