// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    Les petits outils du moteur (phase 2 de la fusion, étape 2.1) comparés à ceux de dlib, sur des entrées tirées au
    hasard : SHA-256, HMAC, HKDF, PBKDF2 et AES (CommonCrypto), FF1 et le chiffrement des adresses IP (sur cet AES),
    CRC-32 (zlib de macOS), décodage base64 (réécrit).  Chaque résultat doit être identique, octet pour octet ;
    le juge (tools/juge_moteur) vérifie ensuite le moteur entier.

        test_outils_moteur [graine]
*/

#include <algorithm>
#include <array>
#include <cstdio>
#include <random>
#include <sstream>
#include <string>
#include <vector>

#define NO_MAKEFILE   // la classe base64 de dlib, avec son .cpp
#include <dlib/base64.h>
#include <dlib/crc32.h>
#include <dlib/crypto.h>

#include "../engine/base/base64.h"
#include "../engine/base/crc32.h"
#include "../engine/crypto.h"

namespace
{
    std::mt19937_64 rng;
    long comparisons = 0, failures = 0;

    void check(bool same, const char* what, long i)
    {
        ++comparisons;
        if (!same && failures++ < 20) std::fprintf(stderr, "DIFF %s (cas %ld)\n", what, i);
    }

    std::string bytes(std::size_t n)
    {
        std::string s(n, '\0');
        for (char& c : s) c = static_cast<char>(rng() & 0xFF);
        return s;
    }

    std::size_t below(std::size_t n) { return static_cast<std::size_t>(rng() % n); }

    template <typename A, typename B>
    bool same_array(const A& a, const B& b)
    {
        return a.size() == b.size() && std::equal(a.begin(), a.end(), b.begin());
    }

    // Le résultat d'un appel, ou le texte de son erreur.
    template <typename F>
    std::string outcome(F f)
    {
        try { return "ok:" + f(); }
        catch (std::exception& e) { return std::string("erreur:") + e.what(); }
    }

    std::string dlib_base64_decode(const std::string& text)
    {
        dlib::base64 coder;
        std::istringstream in(text);
        std::ostringstream out;
        coder.decode(in, out);
        return out.str();
    }

    std::string dlib_base64_encode(const std::string& data)
    {
        dlib::base64 coder;
        std::istringstream in(data);
        std::ostringstream out;
        coder.encode(in, out);
        return out.str();
    }
}

int main(int argc, char** argv)
{
    rng.seed(argc > 1 ? std::stoull(argv[1]) : 20261202);

    // SHA-256 : d'un coup, puis par morceaux, puis un gros texte.
    for (long i = 0; i < 3000; ++i)
    {
        const std::string m = bytes(below(i < 2900 ? 300 : 200000));
        check(same_array(psd::sha256_digest(m), dlib::sha256_digest(m)), "sha256", i);
        psd::sha256 a;
        dlib::sha256 b;
        for (std::size_t p = 0; p < m.size();)
        {
            const std::size_t n = std::min(m.size() - p, below(130));
            a.update(m.data() + p, n);
            b.update(m.data() + p, n);
            p += n;
        }
        check(same_array(a.finalize(), b.finalize()), "sha256 par morceaux", i);
        // Après finalize(), l'objet repart de zéro.
        a.update(m);
        b.update(m);
        check(same_array(a.finalize(), b.finalize()), "sha256 après finalize", i);
    }

    // HMAC : clés de 0 à 150 octets (au-delà de 64, la clé est d'abord hachée), plusieurs MAC par objet.
    for (long i = 0; i < 3000; ++i)
    {
        const std::string k = bytes(below(151)), m = bytes(below(400));
        check(same_array(psd::hmac_sha256_digest(k, m), dlib::hmac_sha256_digest(k, m)), "hmac", i);
        psd::hmac_sha256 a(k);
        dlib::hmac_sha256 b(k);
        for (int round = 0; round < 3; ++round)
        {
            const std::string part = bytes(below(100));
            a.update(part);
            b.update(part);
            check(same_array(a.finalize(), b.finalize()), "hmac répété", i);
        }
        psd::hmac_sha256 c = a;
        dlib::hmac_sha256 d = b;
        c.update(m);
        d.update(m);
        check(same_array(c.finalize(), d.finalize()), "hmac copié", i);
    }

    // HKDF, sel vide compris, longueurs jusqu'au refus.
    for (long i = 0; i < 2000; ++i)
    {
        const std::string ikm = bytes(below(80)), salt = i % 5 == 0 ? std::string() : bytes(below(60)),
            info = bytes(below(60));
        const std::size_t length = i == 0 ? 255 * 32 + 1 : 1 + below(300);
        check(outcome([&] { return psd::hkdf_sha256(ikm, salt, info, length); }) ==
            outcome([&] { return dlib::hkdf_sha256(ikm, salt, info, length); }), "hkdf", i);
    }

    // PBKDF2, refus compris (zéro tour, longueur nulle).
    for (long i = 0; i < 400; ++i)
    {
        const std::string password = bytes(below(100)), salt = bytes(below(40));
        const unsigned long iterations = i == 0 ? 0 : i == 1 ? 2000 : 1 + below(40);
        const std::size_t length = i == 2 ? 0 : 1 + below(100);
        check(outcome([&] { return psd::pbkdf2_hmac_sha256(password, salt, iterations, length); }) ==
            outcome([&] { return dlib::pbkdf2_hmac_sha256(password, salt, iterations, length); }), "pbkdf2", i);
    }

    // AES, clés de 16, 24 et 32 octets ; un bloc chiffré sur lui-même.
    for (long i = 0; i < 3000; ++i)
    {
        const std::string key = bytes(i % 3 == 0 ? 16 : i % 3 == 1 ? 24 : 32), block = bytes(16);
        const psd::aes_block_cipher a(key.data(), key.size());
        const dlib::aes_block_cipher b(key.data(), key.size());
        unsigned char x[16], y[16];
        a.encrypt_block(reinterpret_cast<const unsigned char*>(block.data()), x);
        b.encrypt_block(reinterpret_cast<const unsigned char*>(block.data()), y);
        check(std::equal(x, x + 16, y), "aes", i);
        a.encrypt_block(x, x);
        b.encrypt_block(y, y);
        check(std::equal(x, x + 16, y), "aes sur place", i);
    }

    // FF1 : les bases du pseudonymiseur (10, 16, 26, 36, 62) et d'autres, longueurs du minimum à 40.
    const std::uint32_t radices[] = { 10, 16, 26, 36, 62, 2, 7, 1000, 65536 };
    for (long i = 0; i < 3000; ++i)
    {
        const std::uint32_t radix = radices[below(sizeof(radices) / sizeof(radices[0]))];
        const std::string key = bytes(i % 2 ? 32 : 16), tweak = bytes(below(20));
        const psd::ff1_cipher a(key.data(), key.size(), radix);
        const dlib::ff1_cipher b(key.data(), key.size(), radix);
        check(a.min_length() == b.min_length(), "ff1 longueur minimale", i);
        const std::size_t n = a.min_length() + below(40);
        std::vector<std::uint32_t> x(n);
        for (auto& v : x) v = static_cast<std::uint32_t>(rng() % radix);
        const auto ya = a.encrypt(x, tweak), yb = b.encrypt(x, tweak);
        check(ya == yb, "ff1 chiffrement", i);
        check(a.decrypt(ya, tweak) == x && b.decrypt(yb, tweak) == x, "ff1 aller et retour", i);
        check(a.decrypt(x, tweak) == b.decrypt(x, tweak), "ff1 déchiffrement", i);
    }

    // Chiffrement des adresses IP qui garde les préfixes.
    for (long i = 0; i < 2000; ++i)
    {
        const std::string key = bytes(32);
        const psd::prefix_preserving_ip_cipher a(key.data(), key.size());
        const dlib::prefix_preserving_ip_cipher b(key.data(), key.size());
        const std::uint32_t v4 = static_cast<std::uint32_t>(rng());
        check(a.encrypt_ipv4(v4) == b.encrypt_ipv4(v4) && a.decrypt_ipv4(v4) == b.decrypt_ipv4(v4), "ip v4", i);
        std::array<unsigned char, 16> v6;
        for (auto& c : v6) c = static_cast<unsigned char>(rng());
        check(a.encrypt_ipv6(v6) == b.encrypt_ipv6(v6) && a.decrypt_ipv6(v6) == b.decrypt_ipv6(v6), "ip v6", i);
    }

    // CRC-32 : texte entier, octet par octet, vecteur.
    for (long i = 0; i < 3000; ++i)
    {
        const std::string m = bytes(below(i < 2990 ? 500 : 300000));
        check(psd::crc32(m).get_checksum() == dlib::crc32(m).get_checksum(), "crc32", i);
        psd::crc32 a;
        dlib::crc32 b;
        for (const char c : m.substr(0, 64))
        {
            a.add(static_cast<unsigned char>(c));
            b.add(static_cast<unsigned char>(c));
        }
        a.add(m);
        b.add(m);
        check(a.get_checksum() == b.get_checksum(), "crc32 par morceaux", i);
        const std::vector<char> v(m.begin(), m.end());
        check(psd::crc32(v).get_checksum() == dlib::crc32(v).get_checksum(), "crc32 vecteur", i);
    }

    // Base64 : ce qu'écrit dlib (lignes coupées), puis du désordre (caractères hors de l'alphabet, '=' partout,
    // groupes incomplets).  L'octet 0xFF est laissé de côté : dlib le lit hors de sa table.
    const std::string noise = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=== \r\n\t-_.!\x80\xfe";
    for (long i = 0; i < 6000; ++i)
    {
        std::string text;
        if (i % 2 == 0)
        {
            text = dlib_base64_encode(bytes(below(i < 5990 ? 400 : 500000)));
        }
        else
        {
            text.resize(below(60));
            for (char& c : text) c = noise[below(noise.size())];
        }
        check(outcome([&] { return psd::base64_decode(text); }) == outcome([&] { return dlib_base64_decode(text); }),
            "base64", i);
    }

    if (failures)
    {
        std::printf("test_outils_moteur: %ld comparaisons, %ld différences\n", comparisons, failures);
        return 1;
    }
    std::printf("test_outils_moteur: %ld comparaisons, 0 différence\n", comparisons);
    return 0;
}
