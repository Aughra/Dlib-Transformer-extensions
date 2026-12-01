// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef PROBE_ENGINE_H_
#define PROBE_ENGINE_H_

/*
    Ce que la sonde Metal (probe.swift) prend au moteur de Gulliver (probe_engine.cpp) : le modèle projeté en mémoire
    et ses matrices Q4_K et Q6_K, rangées par couche ; le vecteur d'entrée et l'exactitude, tirés par le générateur du
    C++ (mt19937, graine 1), comme avant ; le processeur sur les mêmes produits.
*/

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct sonde_matrix
{
    int q4;                  // 1 : Q4_K, 0 : Q6_K
    long rows, cols;
    const uint8_t* data;
    size_t bytes;
    long layer;              // le numéro du bloc, 1000 hors des blocs
} sonde_matrix;

void* sonde_open(const char* path);
long sonde_count(void* h);
sonde_matrix sonde_get(void* h, long i);
// Le vecteur d'entrée, n valeurs de la loi normale.
void sonde_fill_x(void* h, float* x, long n);
// L'écart au produit en double sur 64 lignes par matrice ; ys[i] est la sortie du GPU pour la matrice i.
void sonde_check(void* h, const float* x, const float* const* ys, double* worst_gpu, double* worst_cpu);
// La médiane de 8 passes du processeur (ms), threads fils.
double sonde_cpu(void* h, const float* x, int threads);

#ifdef __cplusplus
}
#endif

#endif  // PROBE_ENGINE_H_
