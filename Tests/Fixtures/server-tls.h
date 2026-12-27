/* SPDX-License-Identifier: BSD-2-Clause */
/* server.h with TLS, by OpenSSL. The certificate is made when the server starts, for "localhost" and 127.0.0.1, and nobody
   vouches for it. */
#ifndef TQ_SERVER_TLS_H
#define TQ_SERVER_TLS_H

#include "server.h"
#include <openssl/evp.h>
#include <openssl/ssl.h>
#include <openssl/x509v3.h>

static SSL_CTX *tls_context;

static void *tls_accepts(int socket) {
    SSL *tls = SSL_new(tls_context);
    SSL_set_fd(tls, socket);
    if (SSL_accept(tls) == 1)
        return tls;
    SSL_free(tls);
    return NULL;
}
static ssize_t tls_reads(void *tls, void *bytes, size_t length) { return SSL_read(tls, bytes, (int)length); }
static ssize_t tls_writes(void *tls, const void *bytes, size_t length) { return SSL_write(tls, bytes, (int)length); }
static void tls_ends(void *tls) {
    SSL_shutdown(tls);
    SSL_free(tls);
}

static int serve_here_with_tls(void) {
    if (server_port)
        return server_port;
    EVP_PKEY *key = EVP_EC_gen("P-256");
    X509 *certificate = X509_new();
    X509_set_version(certificate, 2);
    ASN1_INTEGER_set(X509_get_serialNumber(certificate), 7);
    X509_gmtime_adj(X509_getm_notBefore(certificate), -3600);
    X509_gmtime_adj(X509_getm_notAfter(certificate), 86400);
    X509_set_pubkey(certificate, key);
    X509_NAME *name = X509_NAME_new();
    X509_NAME_add_entry_by_txt(name, "CN", MBSTRING_ASC, (const unsigned char *)"localhost", -1, -1, 0);
    X509_set_subject_name(certificate, name);
    X509_set_issuer_name(certificate, name);
    X509_NAME_free(name);
    X509_EXTENSION *names = X509V3_EXT_conf_nid(NULL, NULL, NID_subject_alt_name, "DNS:localhost,IP:127.0.0.1");
    X509_add_ext(certificate, names, -1);
    X509_EXTENSION_free(names);
    X509_sign(certificate, key, EVP_sha256());
    tls_context = SSL_CTX_new(TLS_server_method());
    SSL_CTX_use_certificate(tls_context, certificate);
    SSL_CTX_use_PrivateKey(tls_context, key);
    X509_free(certificate);
    EVP_PKEY_free(key);
    server_accepts = tls_accepts;
    server_reads = tls_reads;
    server_writes = tls_writes;
    server_ends = tls_ends;
    return serve_here();
}

#endif
