// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

// The C++ side of metal_dlib.h, compiled only when dlib is built with DLIB_USE_METAL: the map
// from a host pointer to its Metal buffer, the checks and the messages.  Metal itself is reached
// through metal_dlib.swift (2026-12-01; before, this file was the Objective-C++ metal_dlib.mm).

#ifndef DLIB_USE_METAL
#error "metal_dlib.cpp is compiled only in a build with DLIB_USE_METAL"
#endif

#include "metal_dlib_internal.h"

#include <cstdlib>
#include <limits>
#include <map>
#include <mutex>

namespace dlib
{
    namespace metal
    {
        namespace
        {
            struct buffer_entry
            {
                void* buffer;
                size_t bytes;
            };

            /*
                The reason Metal cannot be used, if any, and the buffers made by allocate(),
                indexed by the address of their contents so that a host pointer leads back to
                its buffer.  The device and its queue live in metal_dlib.swift.  Created on first
                use and never destroyed: tensors released during the static destruction of the
                program still find it.
            */
            struct context
            {
                std::string problem;

                std::mutex lock;
                std::map<const char*, buffer_entry> buffers;
            };

            context& get_context (
            )
            {
                static context* const ctx = []
                {
                    context* c = new context;
                    long size = 0;
                    c->problem = take_text(dlib_mtl_problem(&size), size);
                    return c;
                }();
                return *ctx;
            }

            context& ready_context (
            )
            {
                context& c = get_context();
                if (!c.problem.empty())
                    throw metal_error("Metal backend of dlib: " + c.problem + ".");
                return c;
            }

            void release_buffer (
                float* p
            )
            {
                context& c = get_context();
                std::lock_guard<std::mutex> guard(c.lock);
                // Erasing the entry drops the last strong reference to the MTLBuffer.
                auto i = c.buffers.find(reinterpret_cast<const char*>(p));
                if (i == c.buffers.end())
                    return;
                dlib_mtl_release_object(i->second.buffer);
                c.buffers.erase(i);
            }
        }

        std::string take_text (
            char* p,
            long size
        )
        {
            std::string s;
            if (p)
            {
                s.assign(p, static_cast<size_t>(size));
                std::free(p);
            }
            return s;
        }

        void check_ready (
        ) { ready_context(); }

    // ------------------------------------------------------------------------------------

        bool is_compiled_in (
        ) { return true; }

        bool is_available (
        ) { return get_context().problem.empty(); }

        std::string unavailable_reason (
        ) { return get_context().problem; }

        std::string device_name (
        )
        {
            long size = 0;
            return take_text(dlib_mtl_device_name(&size), size);
        }

        std::shared_ptr<float> allocate (
            size_t n
        )
        {
            context& c = ready_context();
            if (n == 0)
                throw metal_error("Metal backend of dlib: a buffer of 0 floats was asked for.");
            if (n > std::numeric_limits<size_t>::max()/sizeof(float))
                throw metal_error("Metal backend of dlib: a buffer of " + std::to_string(n) +
                    " floats does not fit in memory addresses.");
            const size_t bytes = n*sizeof(float);
            const size_t most = (size_t)dlib_mtl_number(0);
            if (bytes > most)
                throw metal_error("Metal backend of dlib: a buffer of " + std::to_string(bytes) +
                    " bytes exceeds the largest buffer of the device (" + std::to_string(most) + " bytes).");

            void* contents = nullptr;
            void* buffer = dlib_mtl_allocate((long)bytes, &contents);
            float* p = static_cast<float*>(contents);
            if (buffer == nullptr || p == nullptr)
            {
                if (buffer != nullptr)
                    dlib_mtl_release_object(buffer);
                throw metal_error("Metal backend of dlib: the device refused a shared buffer of " +
                    std::to_string(bytes) + " bytes.");
            }

            {
                std::lock_guard<std::mutex> guard(c.lock);
                c.buffers[reinterpret_cast<const char*>(p)] = buffer_entry{buffer, bytes};
            }
            return std::shared_ptr<float>(p, release_buffer);
        }

        void synchronize (
        )
        {
            ready_context();
            char* problem = nullptr;
            long size = 0;
            const long r = dlib_mtl_synchronize(&problem, &size);
            const std::string why = take_text(problem, size);
            if (r == 1)
                throw metal_error("Metal backend of dlib: the queue did not create a command buffer.");
            if (r != 0)
                throw metal_error("Metal backend of dlib: synchronize failed: " + why);
        }

        buffer_view find_buffer (
            const float* p,
            size_t n
        )
        {
            context& c = ready_context();
            const char* const begin = reinterpret_cast<const char*>(p);
            std::lock_guard<std::mutex> guard(c.lock);
            auto i = c.buffers.upper_bound(begin);
            if (i != c.buffers.begin())
            {
                --i;
                const size_t offset = begin - i->first;
                if (begin >= i->first && offset <= i->second.bytes &&
                    n <= (i->second.bytes - offset)/sizeof(float))
                {
                    buffer_view v;
                    v.buffer = i->second.buffer;
                    v.offset = offset;
                    return v;
                }
            }
            throw metal_error("Metal backend of dlib: " + std::to_string(n) +
                " floats at the given address are not inside a Metal buffer.");
        }

        void blit_copy (
            float* dest,
            const float* src,
            size_t n
        )
        {
            if (n == 0)
                return;
            ready_context();
            const buffer_view d = find_buffer(dest, n);
            const buffer_view s = find_buffer(src, n);
            const char* const db = reinterpret_cast<const char*>(dest);
            const char* const sb = reinterpret_cast<const char*>(src);
            const size_t bytes = n*sizeof(float);
            if (db < sb + bytes && sb < db + bytes)
                throw metal_error("Metal backend of dlib: blit_copy was given overlapping ranges.");

            char* problem = nullptr;
            long size = 0;
            const long r = dlib_mtl_blit(s.buffer, (long)s.offset, d.buffer, (long)d.offset, (long)bytes, &problem, &size);
            const std::string why = take_text(problem, size);
            if (r == 1)
                throw metal_error("Metal backend of dlib: the queue did not create a command buffer.");
            if (r == 2)
                throw metal_error("Metal backend of dlib: the command buffer did not create a blit encoder.");
            if (r != 0)
                throw metal_error("Metal backend of dlib: blit_copy failed: " + why);
        }

        size_t live_buffers (
        )
        {
            context& c = get_context();
            std::lock_guard<std::mutex> guard(c.lock);
            return c.buffers.size();
        }

        size_t live_bytes (
        )
        {
            context& c = get_context();
            std::lock_guard<std::mutex> guard(c.lock);
            size_t total = 0;
            for (const auto& b : c.buffers)
                total += b.second.bytes;
            return total;
        }

        size_t allocated_bytes (
        )
        {
            return (size_t)dlib_mtl_number(1);
        }
    }
}
