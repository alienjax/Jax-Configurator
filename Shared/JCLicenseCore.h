// Jax Configurator — the arithmetic of a registration code, in plain C so it can be tested on its own.
//
// A code is "JAX-" and 16 characters: the first 80 bits of HMAC-SHA256(secret, "jax-configurator-v1|full|" + email),
// written 5 bits a character with an alphabet that has no I, L, O or U. The email address is trimmed and lowercased
// first. It's the same arithmetic as Jax Cadence's codes (JaxLicense.makeKey in the JAX License Generator); the secret
// and the message are different, so a code made for one never works in the other.

#ifndef JCLICENSECORE_H
#define JCLICENSECORE_H

#include <CommonCrypto/CommonHMAC.h>
#include <stdlib.h>
#include <string.h>

#define JCLicenseKeyPrefix "JAX-"
#define JCLicenseBodyLength 16
#define JCLicenseMessagePrefix "jax-configurator-v1|full|"

static const char JCLicenseAlphabet[] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

// Writes the 16 characters that follow "JAX-", and a closing 0, for an email address that's already trimmed and
// lowercased (UTF-8). Returns 0 only if there was no memory for the message.
static inline int JCLicenseMakeBody(const unsigned char *secret, size_t secretLength, const char *email, char body[JCLicenseBodyLength + 1]) {
	size_t prefixLength = strlen(JCLicenseMessagePrefix);
	size_t emailLength = strlen(email);
	char *message = (char *)malloc(prefixLength + emailLength + 1);
	if (!message) return 0;
	memcpy(message, JCLicenseMessagePrefix, prefixLength);
	memcpy(message + prefixLength, email, emailLength);
	unsigned char code[CC_SHA256_DIGEST_LENGTH];
	CCHmac(kCCHmacAlgSHA256, secret, secretLength, message, prefixLength + emailLength, code);
	free(message);

	// The first 80 bits of the code, 5 bits a character.
	unsigned int bits = 0;
	int bitCount = 0;
	int length = 0;
	for (int i = 0; i < CC_SHA256_DIGEST_LENGTH && length < JCLicenseBodyLength; i++) {
		bits = (bits << 8) | code[i];
		bitCount += 8;
		while (bitCount >= 5 && length < JCLicenseBodyLength) {
			bitCount -= 5;
			body[length++] = JCLicenseAlphabet[(bits >> bitCount) & 31];
		}
		bits &= (1u << bitCount) - 1;
	}
	body[length] = 0;
	return 1;
}

// Compares every character, so the time it takes doesn't tell how much of a code was right.
static inline int JCLicenseSameKey(const char *a, const char *b) {
	size_t length = strlen(a);
	if (length != strlen(b)) return 0;
	unsigned char difference = 0;
	for (size_t i = 0; i < length; i++) difference |= (unsigned char)(a[i] ^ b[i]);
	return difference == 0;
}

#endif
