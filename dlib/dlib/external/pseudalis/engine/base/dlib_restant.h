// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef PSD_DLIB_RESTANT_H_
#define PSD_DLIB_RESTANT_H_

/*
    Ce que le moteur de Pseudalis prend encore à dlib (phase 2 de la fusion, docs/pseudalis/fusion-plan.md).

    Les fichiers du moteur repris de dlib (base/, crypto/, zip/, documents/, privacy/) vivent dans l'espace de noms
    psd ; ce qu'ils empruntent encore à dlib passe par ici, et nulle part ailleurs.  Chaque étape de la phase 2
    retire des lignes de cette liste ; à la fin (étape 2.7), le fichier disparaît, et le moteur se construit sans
    dlib/all/source.cpp.
*/

#include "error.h"

#include <dlib/algs.h>
#include <dlib/assert.h>
#include <dlib/numeric_constants.h>
#include <dlib/serialize.h>
#include <dlib/dnn.h>
#include <dlib/svm/sequence_labeler.h>
#include <dlib/svm/structural_sequence_labeling_trainer.h>

namespace psd
{
    // Les noms de dlib restent visibles dans psd ; ceux de psd passent devant (psd::error, déclarée avant tout
    // fichier repris, remplace dlib::error dans tout le moteur).
    using namespace dlib;
    using dlib::serialize;
    using dlib::deserialize;
}

#endif // PSD_DLIB_RESTANT_H_
