#!/usr/bin/env python3
"""Fails if a binary contains the constant tables of common ciphers, that is, cryptography besides the system's."""
import sys

TABLES = {
    "AES": ["637c777bf26b6fc53001672bfed7ab76", "52096ad53036a538bf40a39e81f3d7fb"],
    "Blowfish": ["886a3f24d308a385", "243f6a8885a308d3"],
    "Twofish": ["a967b3e804fda376"],
    "Camellia": ["70822cec b327c0e5".replace(" ", "")],
    "ChaCha20": [b"expand 32-byte k".hex()],
}
NAMES = [b"gcry_cipher", b"mbedtls_", b"libssh2_", b"OpenSSL ", b"gnutls_"]

found = []
for path in sys.argv[1:]:
    data = open(path, "rb").read()
    found += [f"{path}: {name}" for name, tables in TABLES.items() if any(bytes.fromhex(t) in data for t in tables)]
    found += [f"{path}: {name.decode()}" for name in NAMES if name in data]
print("\n".join(found) or "No cryptography besides the system's found")
sys.exit(1 if found else 0)
