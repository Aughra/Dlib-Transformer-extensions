// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
#ifndef DLIB_METAL_DLIB_INTERNAL_H_
#define DLIB_METAL_DLIB_INTERNAL_H_

// Shared by the files of the Metal backend only; not part of the interface.  Metal itself is
// reached through the C functions of metal_dlib.swift (2026-12-01, which replaced the
// Objective-C++ of metal_dlib.mm and metal_kernels.mm).

#include "metal_dlib.h"

#include <cstddef>
#include <cstdint>
#include <string>

extern "C"
{
    // Every text these functions give back is malloc'ed, with its length in size.
    char* dlib_mtl_problem(long* size);
    char* dlib_mtl_device_name(long* size);
    uint64_t dlib_mtl_number(long which);
    void* dlib_mtl_allocate(long bytes, void** contents);
    void dlib_mtl_release_object(void* object);
    long dlib_mtl_synchronize(char** problem, long* size);
    long dlib_mtl_blit(void* source, long source_offset, void* dest, long dest_offset, long bytes, char** problem,
        long* size);
    void* dlib_mtl_pipeline(const char* source, const char* name, long* group_most, long* code, char** problem,
        long* size);
    long dlib_mtl_run(void* pipeline, void* const* buffers, const long* offsets, long count, const void* params,
        long params_size, long threads, long group_width, char** problem, long* size);
    long dlib_mtl_gemm(bool trans_lhs, bool trans_rhs, long dest_rows, long dest_cols, long inner, float alpha,
        float beta, long lhs_rows, long lhs_cols, long rhs_rows, long rhs_cols, long count, void* const* lhs,
        const long* lhs_offsets, void* const* rhs, const long* rhs_offsets, void* const* dest,
        const long* dest_offsets, char** problem, long* size);
}

namespace dlib
{
    namespace metal
    {
        struct buffer_view
        {
            void* buffer = nullptr;   // the MTLBuffer, held by metal_dlib.swift
            size_t offset = 0;        // in bytes, from the start of the buffer
        };

        buffer_view find_buffer (
            const float* p,
            size_t n
        );
        /*!
            ensures
                - returns the Metal buffer holding the n floats that start at p, and the
                  offset of p in it.  The buffer stays alive as long as the tensor that
                  owns p does.
            throws
                - metal_error when the range is not inside a buffer made by allocate().
        !*/

        void check_ready (
        );
        /*!
            throws
                - metal_error when no Metal device is available.
        !*/

        std::string take_text (
            char* p,
            long size
        );
        /*!
            ensures
                - returns the text given back by metal_dlib.swift and frees it.
        !*/
    }
}

#endif // DLIB_METAL_DLIB_INTERNAL_H_
