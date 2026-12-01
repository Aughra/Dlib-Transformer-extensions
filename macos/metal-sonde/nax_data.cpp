// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
// Les données au hasard de la sonde des accélérateurs (voir nax_data.h), tirées comme nax_probe.mm les tirait.
#include "nax_data.h"

#include <cstddef>
#include <random>

extern "C" void nax_fill(void* a, void* b, uint32_t m, uint32_t n, uint32_t k)
{
    std::mt19937 rng(7);
    std::normal_distribution<float> g(0.0f, 1.0f);
    __fp16* A = static_cast<__fp16*>(a);
    __fp16* B = static_cast<__fp16*>(b);
    for (size_t i = 0; i < size_t(m) * k; ++i) A[i] = (__fp16)g(rng);
    for (size_t i = 0; i < size_t(n) * k; ++i) B[i] = (__fp16)(0.03f * g(rng));
}

extern "C" void nax_picks(uint32_t m, uint32_t n, uint32_t* is, uint32_t* js, int count)
{
    std::uniform_int_distribution<uint32_t> um(0, m - 1), un(0, n - 1);
    std::mt19937 pick(11);
    for (int s = 0; s < count; ++s)
    {
        is[s] = um(pick);
        js[s] = un(pick);
    }
}
