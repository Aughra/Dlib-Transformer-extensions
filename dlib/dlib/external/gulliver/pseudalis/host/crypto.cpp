// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.

#include "crypto.h"

#include <algorithm>
#include <fstream>
#include <vector>

#include <CommonCrypto/CommonDigest.h>

#include "../common/platform.h"

namespace pseudalis
{

    // L'empreinte SHA-256 passe par CommonCrypto, qui se sert des instructions SHA de la puce Apple :
    // 2,1 Go/s contre 0,29 pour mbedtls en logiciel sur le M2 (même empreinte au bit près).
    struct sha256_stream::impl
    {
        CC_SHA256_CTX ctx;
    };

    sha256_stream::sha256_stream() : p_(new impl())
    {
        CC_SHA256_Init(&p_->ctx);
    }

    sha256_stream::~sha256_stream()
    {
    }

    void sha256_stream::update(const void* data, size_t n)
    {
        // CC_SHA256_Update prend une longueur sur 32 bits : les grands blocs passent par morceaux.
        const unsigned char* p = static_cast<const unsigned char*>(data);
        while (n > 0)
        {
            const CC_LONG part = static_cast<CC_LONG>(std::min<size_t>(n, 1u << 30));
            CC_SHA256_Update(&p_->ctx, p, part);
            p += part;
            n -= part;
        }
    }

    std::string sha256_stream::hex()
    {
        unsigned char h[32];
        CC_SHA256_Final(h, &p_->ctx);
        static const char* digits = "0123456789abcdef";
        std::string out;
        for (unsigned char b : h)
        {
            out += digits[b >> 4];
            out += digits[b & 15];
        }
        return out;
    }

    std::string sha256_hex(const std::string& data)
    {
        sha256_stream s;
        s.update(data.data(), data.size());
        return s.hex();
    }

    std::string sha256_file(const std::string& path, const std::function<void(uint64_t)>& progress,
        const std::atomic<bool>* cancel)
    {
        std::ifstream in(path, std::ios::binary);
        if (!in) return std::string();
        sha256_stream s;
        std::vector<char> buf(1 << 20);
        uint64_t total = 0;
        while (in)
        {
            if (cancel && cancel->load()) return std::string();
            in.read(buf.data(), static_cast<std::streamsize>(buf.size()));
            const std::streamsize n = in.gcount();
            if (n <= 0) break;
            s.update(buf.data(), static_cast<size_t>(n));
            total += static_cast<uint64_t>(n);
            if (progress) progress(total);
        }
        return s.hex();
    }

    std::string sha256_open_file(link_free_file& f, const std::atomic<bool>* cancel)
    {
        if (!f.seek(0)) return std::string();
        sha256_stream s;
        std::vector<char> buf(1 << 20);
        uint64_t done = 0;
        while (done < f.size())
        {
            if (cancel && cancel->load()) return std::string();
            const long long n = f.read(buf.data(),
                static_cast<size_t>(std::min<uint64_t>(buf.size(), f.size() - done)));
            if (n <= 0) return std::string();
            s.update(buf.data(), static_cast<size_t>(n));
            done += static_cast<uint64_t>(n);
        }
        return s.hex();
    }

    std::string base64_encode(const std::string& data)
    {
        // L'alphabet standard avec ses '=' de fin, sans retour à la ligne : les mêmes octets que
        // mbedtls_base64_encode, qui servait avant Pseudalis 3.6.0 (tests/test_pseudalis_crypto les compare).
        static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        std::string out;
        out.reserve((data.size() + 2) / 3 * 4);
        const unsigned char* p = reinterpret_cast<const unsigned char*>(data.data());
        size_t i = 0;
        for (; i + 3 <= data.size(); i += 3)
        {
            const uint32_t v = (uint32_t(p[i]) << 16) | (uint32_t(p[i + 1]) << 8) | p[i + 2];
            out += digits[v >> 18];
            out += digits[(v >> 12) & 63];
            out += digits[(v >> 6) & 63];
            out += digits[v & 63];
        }
        if (i < data.size())
        {
            const bool two = i + 1 < data.size();
            const uint32_t v = (uint32_t(p[i]) << 16) | (two ? uint32_t(p[i + 1]) << 8 : 0);
            out += digits[v >> 18];
            out += digits[(v >> 12) & 63];
            out += two ? digits[(v >> 6) & 63] : '=';
            out += '=';
        }
        return out;
    }

}
