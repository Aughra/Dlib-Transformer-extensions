// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.

/*
    The Swift side of the Metal backend of dlib tensors (see metal_dlib.h), compiled only when
    dlib is built with DLIB_USE_METAL.  It replaces the Objective-C++ files metal_dlib.mm and
    metal_kernels.mm (2026-12-01): everything that talks to Metal is here, the device and its
    queue, the shared buffers, the compiled kernels, a kernel run, a copy and the matrix products
    of Metal Performance Shaders; metal_dlib.cpp and metal_kernels.cpp keep the rest (the map
    from a host pointer to its buffer, the checks, the kernel cache and every error message) and
    call these functions through their C names.

    Buffers and pipelines go to C++ as retained opaque pointers (Unmanaged), released by
    dlib_mtl_release_object.  A text given back to C++ is a malloc'ed buffer with its length.
*/

import Foundation
import Metal
import MetalPerformanceShaders

private final class DlibMetal {
    let device: MTLDevice?
    let queue: MTLCommandQueue?
    let problem: String

    init() {
        device = MTLCreateSystemDefaultDevice()
        if device == nil {
            queue = nil
            problem = "no Metal device was found on this system"
        } else {
            queue = device!.makeCommandQueue()
            problem = queue == nil ? "the Metal device did not create a command queue" : ""
        }
    }
}

// The one Metal device of the process and its queue, made on first use and never destroyed.
private let context = DlibMetal()

private final class Box {
    let object: AnyObject

    init(_ object: AnyObject) {
        self.object = object
    }
}

private func give(_ s: String, _ size: UnsafeMutablePointer<Int>) -> UnsafeMutablePointer<CChar>? {
    let bytes = Array(s.utf8)
    guard let p = malloc(max(bytes.count, 1))?.assumingMemoryBound(to: CChar.self) else {
        size.pointee = 0
        return nil
    }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { memcpy(p, base, bytes.count) } }
    size.pointee = bytes.count
    return p
}

@inline(__always) private func object(_ p: UnsafeMutableRawPointer) -> AnyObject {
    Unmanaged<Box>.fromOpaque(p).takeUnretainedValue().object
}

@inline(__always) private func buffer(_ p: UnsafeMutableRawPointer) -> MTLBuffer {
    object(p) as! MTLBuffer
}

// The error of a command buffer that did not complete, in words.
private func commandProblem(_ cmd: MTLCommandBuffer) -> String {
    guard let e = cmd.error else { return "status \(cmd.status.rawValue)" }
    return (e as NSError).localizedDescription
}

// Why Metal cannot be used, or nothing.
@_cdecl("dlib_mtl_problem")
public func dlibMtlProblem(_ size: UnsafeMutablePointer<Int>) -> UnsafeMutablePointer<CChar>? {
    give(context.problem, size)
}

@_cdecl("dlib_mtl_device_name")
public func dlibMtlDeviceName(_ size: UnsafeMutablePointer<Int>) -> UnsafeMutablePointer<CChar>? {
    autoreleasepool { give(context.device?.name ?? "", size) }
}

// The largest buffer of the device (0), the bytes it has allocated (1).
@_cdecl("dlib_mtl_number")
public func dlibMtlNumber(_ which: Int) -> UInt64 {
    guard let d = context.device else { return 0 }
    return which == 0 ? UInt64(d.maxBufferLength) : UInt64(d.currentAllocatedSize)
}

/*
    A shared buffer of bytes bytes, and its contents.  Both calls stay inside the pool: contents
    leaves an autoreleased reference to the buffer, which, without a pool to drain it, would keep
    the buffer and its memory alive after the tensor has released it.
*/
@_cdecl("dlib_mtl_allocate")
public func dlibMtlAllocate(_ bytes: Int, _ contents: UnsafeMutablePointer<UnsafeMutableRawPointer?>)
    -> UnsafeMutableRawPointer?
{
    autoreleasepool {
        guard let b = context.device?.makeBuffer(length: bytes, options: .storageModeShared) else { return nil }
        contents.pointee = b.contents()
        return Unmanaged.passRetained(Box(b)).toOpaque()
    }
}

// Drops the reference C++ held to a buffer or a pipeline.
@_cdecl("dlib_mtl_release_object")
public func dlibMtlReleaseObject(_ p: UnsafeMutableRawPointer) {
    autoreleasepool { Unmanaged<Box>.fromOpaque(p).release() }
}

/*
    Waits for the work already sent: 0 done, 1 no command buffer, 2 failed (the reason in
    problem).
*/
@_cdecl("dlib_mtl_synchronize")
public func dlibMtlSynchronize(_ problem: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>,
    _ size: UnsafeMutablePointer<Int>) -> Int
{
    autoreleasepool {
        problem.pointee = nil
        size.pointee = 0
        guard let cmd = context.queue?.makeCommandBuffer() else { return 1 }
        cmd.commit()
        cmd.waitUntilCompleted()
        if cmd.status != .completed {
            problem.pointee = give(commandProblem(cmd), size)
            return 2
        }
        return 0
    }
}

/*
    Copies bytes bytes from one buffer to another: 0 done, 1 no command buffer, 2 no blit encoder,
    3 failed (the reason in problem).
*/
@_cdecl("dlib_mtl_blit")
public func dlibMtlBlit(_ source: UnsafeMutableRawPointer, _ sourceOffset: Int, _ dest: UnsafeMutableRawPointer,
    _ destOffset: Int, _ bytes: Int, _ problem: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>,
    _ size: UnsafeMutablePointer<Int>) -> Int
{
    autoreleasepool {
        problem.pointee = nil
        size.pointee = 0
        guard let cmd = context.queue?.makeCommandBuffer() else { return 1 }
        guard let blit = cmd.makeBlitCommandEncoder() else { return 2 }
        blit.copy(from: buffer(source), sourceOffset: sourceOffset, to: buffer(dest), destinationOffset: destOffset,
            size: bytes)
        blit.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if cmd.status != .completed {
            problem.pointee = give(commandProblem(cmd), size)
            return 3
        }
        return 0
    }
}

/*
    The pipeline of the kernel name of source (the library is compiled from it once, with the
    precise math functions and without the reassociations of fast math): its handle, or nothing
    with the reason in problem and in code 1 (the library does not compile), 2 (no kernel is so
    named) or 3 (the pipeline cannot be made).  groupMost receives its largest threadgroup.
*/
nonisolated(unsafe) private var library: MTLLibrary?

@_cdecl("dlib_mtl_pipeline")
public func dlibMtlPipeline(_ source: UnsafePointer<CChar>, _ name: UnsafePointer<CChar>,
    _ groupMost: UnsafeMutablePointer<Int>, _ code: UnsafeMutablePointer<Int>,
    _ problem: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, _ size: UnsafeMutablePointer<Int>)
    -> UnsafeMutableRawPointer?
{
    autoreleasepool {
        problem.pointee = nil
        size.pointee = 0
        code.pointee = 0
        guard let device = context.device else { return nil }
        if library == nil {
            let options = MTLCompileOptions()
            options.mathMode = .safe
            options.mathFloatingPointFunctions = .precise
            do {
                library = try device.makeLibrary(source: String(cString: source), options: options)
            } catch {
                code.pointee = 1
                problem.pointee = give((error as NSError).localizedDescription, size)
                return nil
            }
        }
        guard let f = library!.makeFunction(name: String(cString: name)) else {
            code.pointee = 2
            return nil
        }
        do {
            let p = try device.makeComputePipelineState(function: f)
            groupMost.pointee = p.maxTotalThreadsPerThreadgroup
            return Unmanaged.passRetained(Box(p)).toOpaque()
        } catch {
            code.pointee = 3
            problem.pointee = give((error as NSError).localizedDescription, size)
            return nil
        }
    }
}

/*
    Runs the pipeline over threads threads (or threadgroups of groupWidth threads when groupWidth
    > 0), the buffers bound to the indexes 0, 1, ... in order and params to the next one, and waits
    for it: 0 done, 1 no command buffer, 2 no compute encoder, 3 failed (the reason in problem).
*/
@_cdecl("dlib_mtl_run")
public func dlibMtlRun(_ pipeline: UnsafeMutableRawPointer, _ buffers: UnsafePointer<UnsafeMutableRawPointer?>,
    _ offsets: UnsafePointer<Int>, _ count: Int, _ params: UnsafeRawPointer, _ paramsSize: Int, _ threads: Int,
    _ groupWidth: Int, _ problem: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>,
    _ size: UnsafeMutablePointer<Int>) -> Int
{
    autoreleasepool {
        problem.pointee = nil
        size.pointee = 0
        let p = object(pipeline) as! MTLComputePipelineState
        guard let cmd = context.queue?.makeCommandBuffer() else { return 1 }
        guard let enc = cmd.makeComputeCommandEncoder() else { return 2 }
        enc.setComputePipelineState(p)
        for i in 0..<count {
            enc.setBuffer(buffer(buffers[i]!), offset: offsets[i], index: i)
        }
        enc.setBytes(params, length: paramsSize, index: count)
        if groupWidth > 0 {
            enc.dispatchThreadgroups(MTLSize(width: threads, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: groupWidth, height: 1, depth: 1))
        } else {
            let width = min(p.maxTotalThreadsPerThreadgroup, 256)
            enc.dispatchThreads(MTLSize(width: threads, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: min(width, threads), height: 1, depth: 1))
        }
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        if cmd.status != .completed {
            problem.pointee = give(commandProblem(cmd), size)
            return 3
        }
        return 0
    }
}

/*
    The matrix products dest = alpha op(lhs) op(rhs) + beta dest of Metal Performance Shaders, one
    per entry of the lists (buffer and offset in bytes of each operand), in one command buffer:
    0 done, 1 no command buffer, 2 no MPSMatrixMultiplication, 3 failed (the reason in problem).
*/
@_cdecl("dlib_mtl_gemm")
public func dlibMtlGemm(_ transLhs: Bool, _ transRhs: Bool, _ destRows: Int, _ destCols: Int, _ inner: Int,
    _ alpha: Float, _ beta: Float, _ lhsRows: Int, _ lhsCols: Int, _ rhsRows: Int, _ rhsCols: Int, _ count: Int,
    _ lhs: UnsafePointer<UnsafeMutableRawPointer?>, _ lhsOffsets: UnsafePointer<Int>,
    _ rhs: UnsafePointer<UnsafeMutableRawPointer?>, _ rhsOffsets: UnsafePointer<Int>,
    _ dest: UnsafePointer<UnsafeMutableRawPointer?>, _ destOffsets: UnsafePointer<Int>,
    _ problem: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, _ size: UnsafeMutablePointer<Int>) -> Int
{
    autoreleasepool {
        problem.pointee = nil
        size.pointee = 0
        guard let device = context.device, let cmd = context.queue?.makeCommandBuffer() else { return 1 }
        let mm = MPSMatrixMultiplication(device: device, transposeLeft: transLhs, transposeRight: transRhs,
            resultRows: destRows, resultColumns: destCols, interiorColumns: inner, alpha: Double(alpha),
            beta: Double(beta))
        func view(_ b: UnsafeMutableRawPointer, _ offset: Int, _ rows: Int, _ cols: Int) -> MPSMatrix {
            MPSMatrix(buffer: buffer(b), offset: offset, descriptor: MPSMatrixDescriptor(rows: rows, columns: cols,
                rowBytes: cols * MemoryLayout<Float>.size, dataType: .float32))
        }
        for i in 0..<count {
            mm.encode(commandBuffer: cmd, leftMatrix: view(lhs[i]!, lhsOffsets[i], lhsRows, lhsCols),
                rightMatrix: view(rhs[i]!, rhsOffsets[i], rhsRows, rhsCols),
                resultMatrix: view(dest[i]!, destOffsets[i], destRows, destCols))
        }
        cmd.commit()
        cmd.waitUntilCompleted()
        if cmd.status != .completed {
            problem.pointee = give(commandProblem(cmd), size)
            return 3
        }
        return 0
    }
}
