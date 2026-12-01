// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef NAX_DATA_H_
#define NAX_DATA_H_

// Les données au hasard de la sonde des accélérateurs (nax_probe.swift), tirées par les générateurs de la
// bibliothèque C++ (mt19937, lois normale et uniforme), pour garder les nombres d'avant à l'identique.
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// A (M x K) et B (N x K) en demi-précision : A suivant la loi normale, B 0,03 fois elle (graine 7).
void nax_fill(void* a, void* b, uint32_t m, uint32_t n, uint32_t k);
// Les count sorties à vérifier, (is[s], js[s]), tirées avec la graine 11.
void nax_picks(uint32_t m, uint32_t n, uint32_t* is, uint32_t* js, int count);

#ifdef __cplusplus
}
#endif

#endif  // NAX_DATA_H_
