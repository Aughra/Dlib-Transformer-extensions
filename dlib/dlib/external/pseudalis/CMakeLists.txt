# Copyright (C) 2026 Cydral Technology (cydraltechnology@gmail.com)
# License: Boost Software License   See LICENSE.txt for the full license.
#
# Pseudalis : la protection des données personnelles des documents, bâtie sur dlib/privacy, pour
# macOS sur Apple Silicon seulement.
#
#   cmake -S dlib/dlib/external/pseudalis -B build/macos-pseudalis -G Ninja -DCMAKE_BUILD_TYPE=Release
#
# Chaque programme arrive dans <build>/bin : le service, son moteur dans <build>/bin/lib
# (libpseudalis-engine.dylib), ses lecteurs sous forme de dossiers du dossier de données, et
# l'application web.

cmake_minimum_required(VERSION 3.16)
project(pseudalis VERSION 3.10.0 LANGUAGES C CXX)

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

# Le build des programmes et des moteurs, nouveau à chaque configuration de l'arbre de build : le
# service ne charge qu'un moteur de son propre build, jamais un moteur qu'une autre installation ou
# un autre build aurait laissé à côté (common/engine_loader.cpp).
string(TIMESTAMP PSEUDALIS_BUILD_TIME "%Y%m%d%H%M%S" UTC)
string(RANDOM LENGTH 8 ALPHABET "0123456789abcdef" PSEUDALIS_BUILD_RANDOM)
set(PSEUDALIS_BUILD_STAMP "${PSEUDALIS_BUILD_TIME}-${PSEUDALIS_BUILD_RANDOM}")
configure_file(cmake/build_stamp.h.in ${CMAKE_BINARY_DIR}/generated/build_stamp.h @ONLY)

# ---------------------------------------------------------------------------------------------
# Le moteur, compilé dans le service et dans test_engine.

set(PSEUDALIS_ENGINE_SOURCES engine/engine.cpp engine/archives.cpp engine/engine_api.cpp
   ${PSEUDALIS_DLIB_DIR}/all/source.cpp)
# Les sources de dlib gardent les avertissements de leur propre build.
set_source_files_properties(${PSEUDALIS_DLIB_DIR}/all/source.cpp PROPERTIES COMPILE_OPTIONS "-w")
set(PSEUDALIS_ENGINE_DEFINITIONS PSEUDALIS_ENGINE_BUILD DLIB_NO_GUI_SUPPORT DLIB_DISABLE_ASSERTS
   "PSEUDALIS_MODELS_HEADER=\"${PSEUDALIS_MODELS_HEADER}\"")

# ---------------------------------------------------------------------------------------------
# Les programmes.

add_library(pseudalis_sqlite STATIC ${PSEUDALIS_DLIB_DIR}/external/sqlite/sqlite3.c)
target_include_directories(pseudalis_sqlite PUBLIC ${PSEUDALIS_DLIB_DIR}/external/sqlite)
target_compile_definitions(pseudalis_sqlite PRIVATE SQLITE_THREADSAFE=1 SQLITE_DQS=0 SQLITE_DEFAULT_MEMSTATUS=0
   SQLITE_DEFAULT_WAL_SYNCHRONOUS=1 SQLITE_LIKE_DOESNT_MATCH_BLOBS SQLITE_TEMP_STORE=2 SQLITE_SECURE_DELETE
   SQLITE_ENABLE_API_ARMOR SQLITE_OMIT_LOAD_EXTENSION)
target_link_libraries(pseudalis_sqlite PUBLIC ${CMAKE_DL_LIBS} m)

# Code partagé par le service et les outils.
add_library(pseudalis_common STATIC common/log.cpp common/platform.cpp)
target_include_directories(pseudalis_common PUBLIC ${PSEUDALIS_INCLUDE_DIR})
target_compile_options(pseudalis_common PRIVATE ${PSEUDALIS_WARNINGS})
target_link_libraries(pseudalis_common PUBLIC Threads::Threads ${CMAKE_DL_LIBS})

# Le moteur, en bibliothèque à part (3.7.0) : lib/libpseudalis-engine.dylib à côté des programmes.  Il porte
# dlib ; ses symboles restent cachés, sauf les fonctions psd_* de engine_api.h.  Le service la charge au
# démarrage, et Gulliver la chargera de la même façon, sans compiler une ligne de dlib.
add_library(pseudalis-engine SHARED ${PSEUDALIS_ENGINE_SOURCES})
target_include_directories(pseudalis-engine PRIVATE ${PSEUDALIS_INCLUDE_DIR} ${CMAKE_BINARY_DIR}/generated)
target_compile_definitions(pseudalis-engine PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS})
target_link_libraries(pseudalis-engine PRIVATE Threads::Threads)
set_target_properties(pseudalis-engine PROPERTIES CXX_VISIBILITY_PRESET hidden C_VISIBILITY_PRESET hidden
   VISIBILITY_INLINES_HIDDEN ON LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin/lib)

# Le service, qui charge le moteur.
set(PSEUDALIS_SERVICE_SOURCES common/engine_loader.cpp host/main.cpp host/service.cpp host/server.cpp
   host/settings.cpp host/store.cpp host/vault.cpp host/keys.cpp host/gulliver_client.cpp
   host/http_fetch.cpp host/proxy.cpp host/crypto.cpp host/certificates.cpp host/standalone.cpp
   # Les lecteurs : deux dossiers du dossier de données, surveillés par le service.
   host/drive_folders.cpp)
add_executable(pseudalis-service ${PSEUDALIS_SERVICE_SOURCES})
target_include_directories(pseudalis-service PRIVATE ${CMAKE_BINARY_DIR}/generated ${PSEUDALIS_DLIB_DIR}/external/httplib)
target_link_libraries(pseudalis-service PRIVATE pseudalis_common pseudalis_sqlite dlib::httplib "-framework Security")
target_compile_options(pseudalis-service PRIVATE ${PSEUDALIS_WARNINGS})
add_dependencies(pseudalis-service pseudalis-engine)

# L'application web et la documentation de l'interface, à côté du service.  Swagger UI, la feuille de
# style, le thème et la traduction de la documentation sont dans web/docs, copie propre à Pseudalis
# (reprise de Gulliver le 2026-11-20) : le build ne lit plus rien dans le dossier de Gulliver.
add_custom_target(pseudalis-web ALL
   COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/web ${CMAKE_BINARY_DIR}/bin/web
   COMMENT "Copying the web application")
add_dependencies(pseudalis-service pseudalis-web)

# La version de Pseudalis aux endroits qui la portent (3.4.0, à la place de tools/bump_version.py).
add_executable(bump_version tools/bump_version.cpp)
target_compile_definitions(bump_version PRIVATE PSEUDALIS_SOURCE_DIR="${CMAKE_CURRENT_SOURCE_DIR}")
target_compile_options(bump_version PRIVATE ${PSEUDALIS_WARNINGS})
set_target_properties(bump_version PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)

# ---------------------------------------------------------------------------------------------
# Les tests.

if (PSEUDALIS_TESTS)
   add_executable(test_engine tests/test_engine.cpp ${PSEUDALIS_ENGINE_SOURCES})
   target_include_directories(test_engine PRIVATE ${PSEUDALIS_INCLUDE_DIR} ${CMAKE_BINARY_DIR}/generated)
   target_compile_definitions(test_engine PRIVATE ${PSEUDALIS_ENGINE_DEFINITIONS})
   target_link_libraries(test_engine PRIVATE Threads::Threads)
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
   # Les petits travaux de tools/test_macos.sh (3.4.0, à la place de ses commandes Python) : JSON, adresses,
   # archives ZIP écrites et lues avec la zlib de macOS, sans le code de Pseudalis qu'il vérifie.
   add_executable(essai tools/essai.cpp)
   target_link_libraries(essai PRIVATE z)
   target_compile_options(essai PRIVATE ${PSEUDALIS_WARNINGS})
   set_target_properties(essai PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)
endif()
