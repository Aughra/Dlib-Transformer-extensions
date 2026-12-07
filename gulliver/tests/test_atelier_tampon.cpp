// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
/*
    Les tampons de l'atelier (chantier X9, étape 2) : un tableau de flottants dont la mémoire vient du GPU et que le
    processeur lit et écrit sans copie.  Le test éprouve les deux chemins — celui du GPU et le repli en mémoire
    ordinaire — selon ATELIER_GPU, que le script de test met à 0 pour une seconde exécution : la variable n'est lue
    qu'une fois par programme.

    Le contrôle qui compte est le dernier : un produit de matrices calculé par le GPU dans la mémoire du tampon,
    comparé au même produit calculé par le processeur.  Les autres prouveraient seulement que le tampon est un
    tableau ; celui-là prouve qu'il est un opérande des noyaux Metal, ce qui est toute sa raison d'être.
*/
#define ACCELERATE_NEW_LAPACK
#include <Accelerate/Accelerate.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <random>
#include <utility>
#include <vector>

#include "../atelier/tampon.h"

using namespace gulliver;

namespace
{
    int echecs = 0;

    void verifier(bool ok, const char* quoi)
    {
        if (ok) return;
        std::printf("FAIL: %s\n", quoi);
        ++echecs;
    }

    void test_vide()
    {
        atelier::tampon<float> t;
        verifier(t.size() == 0, "an empty buffer has size zero");
        verifier(t.empty(), "an empty buffer is empty");
        verifier(t.data() == nullptr, "an empty buffer holds no pointer");
        verifier(t.begin() == t.end(), "an empty buffer's range is empty");
        verifier(!t.sur_gpu(), "an empty buffer is not on the gpu");
        verifier(t.vue().buffer == nullptr, "an empty buffer gives no view");
        t.assign(0, 1.0f);
        verifier(t.size() == 0 && t.data() == nullptr, "assigning zero elements leaves the buffer empty");
    }

    void test_valeurs()
    {
        atelier::tampon<float> t;
        const size_t n = 10007;   // non ronde exprès : une taille arrondie cacherait une erreur de bord
        t.assign(n, 0.0f);
        verifier(t.size() == n, "assign sets the size");
        verifier(t.data() != nullptr, "assign gives a pointer");
        bool zeros = true;
        for (size_t i = 0; i < n; ++i) zeros = zeros && t[i] == 0.0f;
        verifier(zeros, "assign(n, 0) gives n zeros");

        t.assign(n, 3.5f);
        bool pleins = true;
        for (float v : t) pleins = pleins && v == 3.5f;
        verifier(pleins, "assign(n, v) gives n copies of v");
        verifier(static_cast<size_t>(t.end() - t.begin()) == n, "the range covers the whole buffer");

        for (size_t i = 0; i < n; ++i) t[i] = static_cast<float>(i);
        bool relus = true;
        for (size_t i = 0; i < n; ++i) relus = relus && t.data()[i] == static_cast<float>(i);
        verifier(relus, "what operator[] writes, data() reads back");
    }

    // Le déplacement vole la mémoire sans la réallouer : les valeurs et la vue du GPU survivent, et la source est
    // vide.  C'est ce qui permet à charger() de renvoyer ses poids par valeur.
    void test_deplacement()
    {
        atelier::tampon<float> a;
        a.assign(1024, 0.0f);
        for (size_t i = 0; i < 1024; ++i) a[i] = static_cast<float>(i) * 0.25f;
        const float* avant = a.data();
        const bool gpu = a.sur_gpu();
        const metal_buffer* b_avant = a.vue().buffer;

        atelier::tampon<float> b(std::move(a));
        verifier(a.size() == 0 && a.data() == nullptr, "a moved-from buffer is empty");
        verifier(b.size() == 1024, "the moved buffer keeps its size");
        verifier(b.data() == avant, "the moved buffer keeps its memory");
        verifier(b[7] == 1.75f, "the moved buffer keeps its values");
        verifier(b.sur_gpu() == gpu, "the moved buffer keeps its origin");
        verifier(b.vue().buffer == b_avant, "the moved buffer keeps its view's address");

        atelier::tampon<float> c;
        c.assign(4, 1.0f);
        c = std::move(b);
        verifier(b.size() == 0, "a move-assigned-from buffer is empty");
        verifier(c.size() == 1024 && c[7] == 1.75f, "move assignment keeps size and values");
    }

    /*
        Le produit de matrices du GPU, lu et écrit dans la mémoire de trois tampons, comparé au BLAS du processeur.
        Dimensions non rondes, pas décalés mais alignés sur 16 octets (comme test_metal), et un décalage d'un bloc
        de lignes dans le tampon du résultat : vue(i) doit donner le bon endroit, et MPS n'accepte pas n'importe
        quel décalage.
    */
    void test_vue_gemm()
    {
        metal_device* gpu = atelier::gpu_atelier();
        if (!gpu)
        {
            std::printf("  (no gpu: the view test is skipped, the fallback path is what we are checking)\n");
            return;
        }
        const unsigned M = 37, N = 53, K = 91;
        const unsigned ka = (K + 4u) & ~3u, kb = (K + 4u) & ~3u, nc = (N + 4u) & ~3u;
        const unsigned saut = 4 * nc;   // le résultat commence quatre lignes plus loin dans son tampon
        atelier::tampon<float> A, B, C;
        A.assign(static_cast<size_t>(M) * ka, 0.0f);
        B.assign(static_cast<size_t>(N) * kb, 0.0f);
        C.assign(static_cast<size_t>(M + 4) * nc, 0.0f);
        verifier(A.sur_gpu() && B.sur_gpu() && C.sur_gpu(), "the gpu gives its memory to the buffers");
        if (!A.sur_gpu()) return;

        std::mt19937 rng(11);
        std::uniform_real_distribution<float> u(-0.5f, 0.5f);
        for (unsigned r = 0; r < M; ++r) for (unsigned k = 0; k < K; ++k) A[r * ka + k] = u(rng);
        for (unsigned n = 0; n < N; ++n) for (unsigned k = 0; k < K; ++k) B[n * kb + k] = u(rng);

        auto cmd = gpu->begin();
        cmd->gemm(A.vue(), M, K, ka, B.vue(), N, kb, C.vue(saut), nc, 1.0f, 0.0f);
        cmd->finish();

        std::vector<float> ref(static_cast<size_t>(M) * nc, 0.0f);
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, static_cast<int>(M), static_cast<int>(N),
                    static_cast<int>(K), 1.0f, A.data(), static_cast<int>(ka), B.data(), static_cast<int>(kb), 0.0f,
                    ref.data(), static_cast<int>(nc));
        double pire = 0, echelle = 0;
        for (unsigned r = 0; r < M; ++r)
            for (unsigned n = 0; n < N; ++n)
            {
                const double g = C[saut + r * nc + n], c = ref[r * nc + n];
                pire = std::max(pire, std::fabs(g - c));
                echelle = std::max(echelle, std::fabs(c));
            }
        const double ecart = echelle > 0 ? pire / echelle : 1.0;
        std::printf("  gpu gemm in buffer memory: relative error %.2e (scale %.3f)\n", ecart, echelle);
        verifier(echelle > 0.01, "the reference product is not zero");
        verifier(ecart <= 1e-5, "the gpu product read from buffer memory matches the cpu");
        // Les quatre lignes sautées ne doivent pas avoir été touchées.
        bool intactes = true;
        for (unsigned i = 0; i < saut; ++i) intactes = intactes && C[i] == 0.0f;
        verifier(intactes, "the product writes nothing before the view's offset");
    }
}

int main()
{
    const char* e = std::getenv("ATELIER_GPU");
    std::printf("atelier buffers: ATELIER_GPU=%s\n", e ? e : "(unset)");
    test_vide();
    test_valeurs();
    test_deplacement();
    test_vue_gemm();
    {
        atelier::tampon<float> t;
        t.assign(16, 0.0f);
        std::printf("a float buffer is %s\n", t.sur_gpu() ? "on the gpu" : "in plain memory");
        atelier::tampon<double> d;
        d.assign(16, 0.0);
        verifier(!d.sur_gpu(), "a double buffer never asks the gpu (metal has no double)");
    }
    if (echecs == 0) std::printf("all checks passed\n");
    else std::printf("%d check(s) failed\n", echecs);
    return echecs == 0 ? 0 : 1;
}
