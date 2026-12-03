// Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef ANONYMISATION_COMMON_VERSION_H_
#define ANONYMISATION_COMMON_VERSION_H_

/*
    L'anonymisation de Gulliver (ex-Pseudalis, dont le fork numérotait les versions à part jusqu'à 4.1.1) porte la
    version de Gulliver depuis 8.0.0 : une seule application, un seul numéro.
*/
#include "../../common/version.h"

#define ANONYMISATION_VERSION GULLIVER_VERSION
#define ANONYMISATION_PRODUCT_NAME "Anonymisation"
#define ANONYMISATION_FULL_NAME "Anonymisation de Gulliver"
#define ANONYMISATION_EDITION GULLIVER_EDITION
#define ANONYMISATION_COPYRIGHT GULLIVER_COPYRIGHT
#define ANONYMISATION_AUTHOR_NAME GULLIVER_AUTHOR_NAME

#endif // ANONYMISATION_COMMON_VERSION_H_
