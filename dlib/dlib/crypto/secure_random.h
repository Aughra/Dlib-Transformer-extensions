// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef DLIB_SECURE_RANDOM_H_
#define DLIB_SECURE_RANDOM_H_

#include "secure_random_abstract.h"

#include <cstddef>
#include <string>
#include "crypto_utils.h"

// macOS fork: the bytes of arc4random_buf, which the system draws from its own generator.
#include <stdlib.h>

namespace dlib
{

// ----------------------------------------------------------------------------------------

    inline void generate_secure_random_bytes(
        void* buffer,
        std::size_t size
    )
    {
        if (size == 0)
            return;
#ifdef DLIB_DETERMINISTIC_RANDOM_FOR_TESTS
        /*
            macOS fork, 2026-12-01: a fixed stream (splitmix64 from a constant seed), for the
            build of a comparison tool only, which runs two versions of a program on the same
            inputs and needs the same bytes from both.  Never defined in a real build: these
            bytes are not random at all.
        */
        static unsigned long long state = 0x9E3779B97F4A7C15ull;
        unsigned char* out = static_cast<unsigned char*>(buffer);
        for (std::size_t i = 0; i < size; ++i)
        {
            unsigned long long z = (state += 0x9E3779B97F4A7C15ull);
            z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
            z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
            out[i] = static_cast<unsigned char>(z ^ (z >> 31));
        }
#else
        arc4random_buf(buffer, size);
#endif
    }

    inline std::string generate_secure_random_bytes(
        std::size_t size
    )
    {
        std::string out(size, '\0');
        if (size > 0)
            generate_secure_random_bytes(&out[0], size);
        return out;
    }

// ----------------------------------------------------------------------------------------

}

#endif // DLIB_SECURE_RANDOM_H_
