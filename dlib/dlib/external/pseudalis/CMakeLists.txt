# Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
# License: Boost Software License   See LICENSE.txt for the full license.
#
# Pseudalis : la protection des données personnelles des documents, bâtie sur dlib/privacy, pour
# macOS sur Apple Silicon seulement.
#
#   cmake -S dlib/dlib/external/pseudalis -B build/macos-pseudalis -G Ninja -DCMAKE_BUILD_TYPE=Release
#
# Depuis Pseudalis 4.0.0, le service est celui de Gulliver, qui ouvre Pseudalis et sert sa page (web/) : cette
# construction bâtit son moteur, <build>/bin/lib/libpseudalis-engine.dylib, que Gulliver charge, ses tests et ses
# outils.  Construire Pseudalis avant Gulliver.

cmake_minimum_required(VERSION 3.16)
project(pseudalis VERSION 4.0.7 LANGUAGES C CXX)

option(PSEUDALIS_TESTS "Build the test programs" ON)

if (NOT APPLE OR NOT CMAKE_SYSTEM_PROCESSOR MATCHES "^(arm64|ARM64)$")
   message(FATAL_ERROR "Pseudalis builds for macOS on Apple Silicon only (arm64).")
endif()

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
if (NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
   set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

get_filename_component(PSEUDALIS_DLIB_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
get_filename_component(PSEUDALIS_INCLUDE_DIR "${PSEUDALIS_DLIB_DIR}/.." ABSOLUTE)

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)

set(PSEUDALIS_WARNINGS -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers)

# dlib : sa cible HTTPS (cpp-httplib et Mbed TLS) pour les programmes ; le moteur compile lui-même
# ses sources.
set(DLIB_NO_GUI_SUPPORT ON CACHE BOOL "" FORCE)
set(DLIB_USE_CUDA OFF CACHE BOOL "" FORCE)
set(DLIB_USE_NPU OFF CACHE BOOL "" FORCE)
set(DLIB_USE_BLAS OFF CACHE BOOL "" FORCE)
set(DLIB_USE_LAPACK OFF CACHE BOOL "" FORCE)
set(DLIB_JPEG_SUPPORT OFF CACHE BOOL "" FORCE)
set(DLIB_PNG_SUPPORT OFF CACHE BOOL "" FORCE)
set(DLIB_GIF_SUPPORT OFF CACHE BOOL "" FORCE)
set(DLIB_WEBP_SUPPORT OFF CACHE BOOL "" FORCE)
set(DLIB_JXL_SUPPORT OFF CACHE BOOL "" FORCE)
set(DLIB_LINK_WITH_SQLITE3 OFF CACHE BOOL "" FORCE)
set(DLIB_USE_FFMPEG OFF CACHE BOOL "" FORCE)
set(DLIB_USE_MKL_FFT OFF CACHE BOOL "" FORCE)
add_subdirectory(${PSEUDALIS_DLIB_DIR} dlib_build EXCLUDE_FROM_ALL)
find_package(Threads REQUIRED)

# Les modèles du détecteur : l'en-tête qu'embarque l'exemple slm_document_anonymizer_ex.
set(PSEUDALIS_MODELS_HEADER "${PSEUDALIS_INCLUDE_DIR}/examples/slm_document_anonymizer_ex.h" CACHE FILEPATH
   "Header of the models compiled into the engines (slm_document_anonymizer_ex embed)")
if (NOT EXISTS "${PSEUDALIS_MODELS_HEADER}")
   message(FATAL_ERROR "No models header at ${PSEUDALIS_MODELS_HEADER}: set PSEUDALIS_MODELS_HEADER")
endif()

# Le build du moteur, nouveau à chaque configuration de l'arbre de build : psd_build() le donne avec la version,
# et Gulliver l'écrit dans le journal de Pseudalis au démarrage (le chargeur vérifie la version de l'interface).
string(TIMESTAMP PSEUDALIS_BUILD_TIME "%Y%m%d%H%M%S" UTC)
string(RANDOM LENGTH 8 ALPHABET "0123456789abcdef" PSEUDALIS_BUILD_RANDOM)
set(PSEUDALIS_BUILD_STAMP "${PSEUDALIS_BUILD_TIME}-${PSEUDALIS_BUILD_RANDOM}")
configure_file(cmake/build_stamp.h.in ${CMAKE_BINARY_DIR}/generated/build_stamp.h @ONLY)

# ---------------------------------------------------------------------------------------------
# Les sources du moteur : la bibliothèque et test_engine.

# Depuis 4.0.6 (phase 2 de la fusion, étape 2.7), le moteur ne compile plus une ligne de dlib : ni dlib/all/source.cpp,
# ni le dossier de dlib dans ses chemins d'inclusion.  Seuls les tests qui le comparent à dlib (test_outils_moteur,
# test_modeles_moteur) lisent encore dlib.
set(PSEUDALIS_ENGINE_SOURCES engine/engine.cpp engine/archives.cpp engine/engine_api.cpp)
# Les sources de dlib (pour les tests de comparaison) gardent les avertissements de leur propre build.
set_source_files_properties(${PSEUDALIS_DLIB_DIR}/all/source.cpp PROPERTIES COMPILE_OPTIONS "-w")
set(PSEUDALIS_ENGINE_DEFINITIONS PSEUDALIS_ENGINE_BUILD "PSEUDALIS_MODELS_HEADER=\"${PSEUDALIS_MODELS_HEADER}\"")

# ---------------------------------------------------------------------------------------------
# Les programmes.

add_library(pseudalis_sqlite STATIC ${PSEUDALIS_DLIB_DIR}/external/sqlite/sqlite3.c)
target_include_directories(pseudalis_sqlite PUBLIC ${PSEUDALIS_DLIB_DIR}/external/sqlite)
target_compile_definitions(pseudalis_sqlite PRIVATE SQLITE_THREADSAFE=1 SQLITE_DQS=0 SQLITE_DEFAULT_MEMSTATUS=0
   SQLITE_DEFAULT_WAL_SYNCHRONOUS=1 SQLITE_LIKE_DOESNT_MATCH_BLOBS SQLITE_TEMP_STORE=2 SQLITE_SECURE_DELETE
   SQLITE_ENABLE_API_ARMOR SQLITE_OMIT_LOAD_EXTENSION)
target_link_libraries(pseudalis_sqlite PUBLIC ${CMAKE_DL_LIBS} m)

# Code partagé par les tests.
add_library(pseudalis_common STATIC common/log.cpp common/platform.cpp)
target_include_directories(pseudalis_common PUBLIC ${PSEUDALIS_INCLUDE_DIR})
target_compile_options(pseudalis_common PRIVATE ${PSEUDALIS_WARNINGS})
target_link_libraries(pseudalis_common PUBLIC Threads::Threads ${CMAKE_DL_LIBS})

# Le moteur, en bibliothèque à part (3.7.0) : lib/libpseudalis-engine.dylib.  Ses symboles restent cachés, sauf les
# fonctions psd_* de engine_api.h.  Gulliver la charge au démarrage.  Sans dlib depuis 4.0.6.
add_library(pseudalis-engine SHARED ${PSEUDALIS_ENGINE_SOURCES})
target_include_directories(pseudalis-engine PRIVATE ${CMAKE_BINARY_DIR}/generated)
target_compile_definitions(pseudalis-engine PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS})
target_compile_options(pseudalis-engine PRIVATE ${PSEUDALIS_WARNINGS})
target_link_libraries(pseudalis-engine PRIVATE Threads::Threads z)
set_target_properties(pseudalis-engine PROPERTIES CXX_VISIBILITY_PRESET hidden C_VISIBILITY_PRESET hidden
   VISIBILITY_INLINES_HIDDEN ON LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin/lib)


# La version de Pseudalis aux endroits qui la portent (3.4.0, à la place de tools/bump_version.py).
add_executable(bump_version tools/bump_version.cpp)
target_compile_definitions(bump_version PRIVATE PSEUDALIS_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
target_compile_options(bump_version PRIVATE ${PSEUDALIS_WARNINGS})
set_target_properties(bump_version PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)

# ---------------------------------------------------------------------------------------------
# Les tests.

if (PSEUDALIS_TESTS)
   add_executable(test_engine tests/test_engine.cpp ${PSEUDALIS_ENGINE_SOURCES})
   target_include_directories(test_engine PRIVATE ${CMAKE_BINARY_DIR}/generated)
   target_compile_definitions(test_engine PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS})
   target_compile_options(test_engine PRIVATE ${PSEUDALIS_WARNINGS})
   target_link_libraries(test_engine PRIVATE Threads::Threads z)
   add_executable(test_host tests/test_host.cpp host/vault.cpp host/keys.cpp host/store.cpp host/crypto.cpp
      host/settings.cpp)
   target_include_directories(test_host PRIVATE ${CMAKE_BINARY_DIR}/generated)
   target_link_libraries(test_host PRIVATE pseudalis_common pseudalis_sqlite dlib::httplib "-framework Security")
   # Les primitives de chiffrement venues de macOS comparées à celles de dlib (3.5.0).
   add_executable(test_crypto tests/test_crypto.cpp host/keys.cpp host/crypto.cpp)
   target_link_libraries(test_crypto PRIVATE pseudalis_common dlib::httplib "-framework Security")
   target_compile_options(test_crypto PRIVATE ${PSEUDALIS_WARNINGS})
   # Les outils de texte copiés de dlib/privacy comparés à l'original (3.6.0).
   add_executable(test_unicode tests/test_unicode.cpp)
   target_include_directories(test_unicode PRIVATE ${PSEUDALIS_INCLUDE_DIR})
   target_compile_options(test_unicode PRIVATE ${PSEUDALIS_WARNINGS})
   target_compile_options(test_host PRIVATE ${PSEUDALIS_WARNINGS})
   # Les petits outils du moteur (CommonCrypto, zlib, base64 réécrit) comparés à ceux de dlib (4.0.3, phase 2).
   add_executable(test_outils_moteur tests/test_outils_moteur.cpp)
   target_include_directories(test_outils_moteur PRIVATE ${PSEUDALIS_INCLUDE_DIR})
   target_compile_definitions(test_outils_moteur PRIVATE DLIB_NO_GUI_SUPPORT)
   target_link_libraries(test_outils_moteur PRIVATE z)
   target_compile_options(test_outils_moteur PRIVATE ${PSEUDALIS_WARNINGS})
   # Les deux modèles appris du moteur (marqueur de séquences, modèle des passages) comparés à ceux de dlib, sur les
   # mêmes octets (4.0.5, phase 2) : mêmes passages, même confiance au bit près.
   add_executable(test_modeles_moteur tests/test_modeles_moteur.cpp ${PSEUDALIS_DLIB_DIR}/all/source.cpp)
   target_include_directories(test_modeles_moteur PRIVATE ${PSEUDALIS_INCLUDE_DIR})
   target_compile_definitions(test_modeles_moteur PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS} DLIB_NO_GUI_SUPPORT
      DLIB_DISABLE_ASSERTS)
   target_link_libraries(test_modeles_moteur PRIVATE Threads::Threads z)
   # Les petits travaux de tools/test_macos.sh (3.4.0, à la place de ses commandes Python) : JSON, adresses,
   # archives ZIP écrites et lues avec la zlib de macOS, sans le code de Pseudalis qu'il vérifie.
   add_executable(essai tools/essai.cpp)
   target_link_libraries(essai PRIVATE z)
   target_compile_options(essai PRIVATE ${PSEUDALIS_WARNINGS})
   set_target_properties(essai PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)

   # Le juge de la phase 2 de la fusion (moteur sans dlib) : il fait passer les mêmes documents, avec la même clé, par
   # deux moteurs et compare leurs résultats octet pour octet.  Son moteur à lui (pseudalis-engine-juge, construit à la
   # demande, jamais livré) tire son hasard d'une suite figée, pour que deux versions donnent les mêmes octets.
   add_library(pseudalis-engine-juge SHARED EXCLUDE_FROM_ALL ${PSEUDALIS_ENGINE_SOURCES})
   target_include_directories(pseudalis-engine-juge PRIVATE ${CMAKE_BINARY_DIR}/generated)
   target_compile_definitions(pseudalis-engine-juge PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS} PSEUDALIS_JUDGE_BUILD)
   target_link_libraries(pseudalis-engine-juge PRIVATE Threads::Threads z)
   set_target_properties(pseudalis-engine-juge PROPERTIES CXX_VISIBILITY_PRESET hidden C_VISIBILITY_PRESET hidden
      VISIBILITY_INLINES_HIDDEN ON LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin/lib/juge OUTPUT_NAME pseudalis-engine)
   add_executable(juge_moteur tools/juge_moteur.cpp common/engine_loader.cpp)
   target_include_directories(juge_moteur PRIVATE ${CMAKE_BINARY_DIR}/generated)
   target_link_libraries(juge_moteur PRIVATE pseudalis_common)
   target_compile_options(juge_moteur PRIVATE ${PSEUDALIS_WARNINGS})
   set_target_properties(juge_moteur PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)
endif()
