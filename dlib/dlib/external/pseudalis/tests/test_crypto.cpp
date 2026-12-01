// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les primitives de chiffrement de Pseudalis venues de macOS (host/keys.cpp, Pseudalis 3.5.0) comparées à celles de
    dlib qu'elles remplacent : AES-256-CTR, HMAC-SHA-256, HKDF-SHA-256, sur des entrées au hasard de toutes tailles ;
    et l'encodage base64 de host/crypto.cpp (3.6.0) comparé à celui de Mbed TLS qu'il remplace.
    Les octets doivent être identiques : la clé maîtresse, le coffre et les pseudonymes déjà donnés en dépendent.

        test_crypto [dossier des clés]   avec un dossier, compare aussi la dérivation de sa clé maîtresse, sans
                                         rien afficher d'elle
*/

#include <cstdio>
#include <random>
#include <string>

#include <dlib/crypto/aes.h>
#include <dlib/crypto/sha256.h>
#include <mbedtls/base64.h>

#include "../host/crypto.h"
#include "../host/keys.h"

using namespace pseudalis;

namespace
{
    std::string old_ctr(const std::string& key, const std::string& iv, const std::string& data)
    {
        const dlib::aes_block_cipher aes(key.data(), key.size());
        std::string out(data.size(), '\0');
        unsigned char counter[16], stream[16];
        for (int k = 0; k < 16; ++k) counter[k] = static_cast<unsigned char>(iv[k]);
        for (size_t at = 0; at < data.size(); at += 16)
        {
            aes.encrypt_block(counter, stream);
            for (size_t k = 0; k < 16 && at + k < data.size(); ++k)
                out[at + k] = static_cast<char>(static_cast<unsigned char>(data[at + k]) ^ stream[k]);
            for (int k = 15; k >= 0 && ++counter[k] == 0; --k) {}
        }
        return out;
    }

    std::string old_hmac(const std::string& key, const std::string& data)
    {
        const auto d = dlib::hmac_sha256_digest(key, data);
        return std::string(reinterpret_cast<const char*>(d.data()), d.size());
    }

    std::string old_base64(const std::string& data)
    {
        size_t n = 0;
        mbedtls_base64_encode(nullptr, 0, &n, reinterpret_cast<const unsigned char*>(data.data()), data.size());
        std::string out(n, '\0');
        if (mbedtls_base64_encode(reinterpret_cast<unsigned char*>(out.data()), out.size(), &n,
                reinterpret_cast<const unsigned char*>(data.data()), data.size()) != 0)
            return "error";
        out.resize(n);
        return out;
    }
}

int main(int argc, char** argv)
{
    std::mt19937_64 rng(20261201);
    const auto bytes = [&](size_t n) {
        std::string s(n, '\0');
        for (char& c : s) c = static_cast<char>(rng());
        return s;
    };
    int failures = 0, cases = 0;
    for (int i = 0; i < 3000; ++i)
    {
        const std::string key = bytes(32), data = bytes(rng() % 300);
        std::string iv = bytes(16);
        // Des compteurs proches de leur retenue, pour que l'incrément traverse plusieurs octets.
        if (i % 7 == 0) for (int k = 8; k < 16; ++k) iv[k] = '\xff';
        failures += aes256_ctr(key, iv, data) != old_ctr(key, iv, data);
        const std::string mac_key = bytes(rng() % 100);
        failures += hmac_sha256(mac_key, data) != old_hmac(mac_key, data);
        const std::string salt = i % 5 == 0 ? std::string() : bytes(rng() % 40), info = bytes(rng() % 30);
        const size_t length = 1 + rng() % 100;
        failures += hkdf_sha256(data, salt, info, length) != dlib::hkdf_sha256(data, salt, info, length);
        failures += base64_encode(data) != old_base64(data);
        cases += 4;
    }
    std::printf("%d comparisons, %d differences\n", cases, failures);
    if (argc > 1)
    {
        std::string master, error;
        bool created = false;
        if (!load_master_key(argv[1], master, created, error) || created)
        {
            std::printf("FAIL the master key of the folder cannot be read\n");
            return 1;
        }
        const key_set now = derive_keys(master);
        const char* const salt = "Pseudalis key derivation 1";
        const bool same = now.pseudonymization == dlib::hkdf_sha256(master, salt, "pseudonymization", 32)
            && now.vault_encryption == dlib::hkdf_sha256(master, salt, "vault encryption", 32)
            && now.vault_authentication == dlib::hkdf_sha256(master, salt, "vault authentication", 32);
        wipe(master);
        std::printf("%s the keys derived from the real master key\n", same ? "ok  " : "FAIL");
        failures += !same;
    }
    if (failures) return 1;
    std::printf("all checks passed\n");
    return 0;
}
