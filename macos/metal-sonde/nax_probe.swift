// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
//
// Sonde des accélérateurs neuronaux du M5 (fork pour macOS, 2026-11-21 ; en Swift depuis le 2026-12-01, avant :
// nax_probe.mm).
//
//   clang++ -std=c++23 -O2 -c -o build/nax_data.o macos/metal-sonde/nax_data.cpp
//   swiftc -O -import-objc-header macos/metal-sonde/nax_data.h -o build/nax-sonde \
//     macos/metal-sonde/nax_probe.swift build/nax_data.o -lc++
//   build/nax-sonde macos/metal-sonde/nax_kernels.metal [M=512] [N=9728] [K=2560] [essais=20]
//
// Le même produit C (M x N, floats) = A (M x K) . B^T (B : N x K), en demi-précision, par trois chemins :
// MPSMatrixMultiplication (ce que Gulliver utilise pour les produits des prompts), un noyau simdgroup_matrix et un
// noyau sur les accélérateurs du M5 (MetalPerformancePrimitives).  Pour chacun : l'écart à un produit en double
// précision sur 256 sorties tirées au hasard, puis le temps moyen de « essais » produits enchaînés dans une commande,
// en mesures alternées (MPS, sg, NAX, puis de nouveau), et le débit en milliers de milliards d'opérations par seconde.
// Les données viennent des générateurs du C++ (nax_data.cpp), pour garder les nombres d'avant.

import Foundation
import Metal
import MetalPerformanceShaders

struct Dims {
    var M: UInt32, N: UInt32, K: UInt32
}

// Le nom, complété d'espaces jusqu'à 28 octets comme le « %-28s » de printf.
func padded(_ s: String) -> String {
    s + String(repeating: " ", count: max(0, 28 - s.utf8.count))
}

let args = CommandLine.arguments
if args.count < 2 {
    print("usage: nax-sonde nax_kernels.metal [M] [N] [K] [essais]")
    exit(2)
}
let M = args.count > 2 ? UInt32(atoi(args[2])) : 512
let N = args.count > 3 ? UInt32(atoi(args[3])) : 9728
let K = args.count > 4 ? UInt32(atoi(args[4])) : 2560
let rounds = args.count > 5 ? Int(atoi(args[5])) : 20
if M % 64 != 0 || N % 128 != 0 || K % 16 != 0 {
    print("M multiple de 64, N de 128, K de 16")
    exit(2)
}
guard let dev = MTLCreateSystemDefaultDevice() else { exit(1) }
print("GPU : \(dev.name)")

let src: String
do {
    src = try String(contentsOfFile: args[1], encoding: .utf8)
} catch {
    print("lecture des noyaux : \((error as NSError).description)")
    exit(1)
}
let opt = MTLCompileOptions()
opt.languageVersion = .version4_0
let lib: MTLLibrary
do {
    lib = try dev.makeLibrary(source: src, options: opt)
} catch {
    print("compilation : \((error as NSError).description)")
    exit(1)
}
func pipe(_ name: String) -> MTLComputePipelineState? {
    do {
        guard let f = lib.makeFunction(name: name) else { throw NSError(domain: "nax", code: 1) }
        return try dev.makeComputePipelineState(function: f)
    } catch {
        print("\(name) : \((error as NSError).description)")
        return nil
    }
}
guard let pSG = pipe("gemm_sg"), let pNAX = pipe("gemm_nax") else { exit(1) }

// Données au hasard, de l'ordre de grandeur des activations et des poids d'un modèle.
let bA = dev.makeBuffer(length: Int(M) * Int(K) * 2, options: .storageModeShared)!
let bB = dev.makeBuffer(length: Int(N) * Int(K) * 2, options: .storageModeShared)!
nax_fill(bA.contents(), bB.contents(), M, N, K)
let A = bA.contents().assumingMemoryBound(to: Float16.self)
let B = bB.contents().assumingMemoryBound(to: Float16.self)
let bC = (0..<3).map { _ in dev.makeBuffer(length: Int(M) * Int(N) * 4, options: .storageModeShared)! }
var d = Dims(M: M, N: N, K: K)
let q = dev.makeCommandQueue()!

let mm = MPSMatrixMultiplication(device: dev, transposeLeft: false, transposeRight: true, resultRows: Int(M),
    resultColumns: Int(N), interiorColumns: Int(K), alpha: 1.0, beta: 0.0)
func mat(_ b: MTLBuffer, _ r: UInt32, _ c: UInt32, _ t: MPSDataType, _ bytes: Int) -> MPSMatrix {
    MPSMatrix(buffer: b, descriptor: MPSMatrixDescriptor(rows: Int(r), columns: Int(c), rowBytes: Int(c) * bytes,
        dataType: t))
}
let mA = mat(bA, M, K, .float16, 2)
let mB = mat(bB, N, K, .float16, 2)
let mC = mat(bC[0], M, N, .float32, 4)

// Un essai : « count » produits du chemin « path » dans une commande ; renvoie le temps moyen (ms).
func run(_ path: Int, _ count: Int) -> Double {
    let cb = q.makeCommandBuffer()!
    for _ in 0..<count {
        if path == 0 {
            mm.encode(commandBuffer: cb, leftMatrix: mA, rightMatrix: mB, resultMatrix: mC)
            continue
        }
        let enc = cb.makeComputeCommandEncoder()!
        enc.setComputePipelineState(path == 1 ? pSG : pNAX)
        enc.setBuffer(bA, offset: 0, index: 0)
        enc.setBuffer(bB, offset: 0, index: 1)
        enc.setBuffer(bC[path], offset: 0, index: 2)
        enc.setBytes(&d, length: MemoryLayout<Dims>.size, index: 3)
        enc.dispatchThreadgroups(MTLSize(width: Int(N) / 128, height: Int(M) / 64, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
        enc.endEncoding()
    }
    let t = DispatchTime.now()
    cb.commit()
    cb.waitUntilCompleted()
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t.uptimeNanoseconds) / 1e6
    if let e = cb.error { print("erreur du GPU : \((e as NSError).description)") }
    return ms / Double(count)
}

let names = ["MPS (Gulliver aujourd'hui)", "simdgroup_matrix 8 x 8", "accélérateurs (MPP)"]
// Exactitude.
for p in 0..<3 { _ = run(p, 1) }
var picksI = [UInt32](repeating: 0, count: 256), picksJ = [UInt32](repeating: 0, count: 256)
nax_picks(M, N, &picksI, &picksJ, 256)
for p in 0..<3 {
    let C = bC[p].contents().assumingMemoryBound(to: Float.self)
    var worst = 0.0, scale = 0.0
    for s in 0..<256 {
        let i = Int(picksI[s]), j = Int(picksJ[s])
        var ref = 0.0
        for k in 0..<Int(K) { ref += Double(A[i * Int(K) + k]) * Double(B[j * Int(K) + k]) }
        worst = max(worst, abs(ref - Double(C[i * Int(N) + j])))
        scale = max(scale, abs(ref))
    }
    print(padded(names[p]) + String(format: " écart max %.3g (valeurs jusqu'à %.3g, relatif %.2g)", worst, scale,
        worst / scale))
}
// Vitesse, en alternance.
for p in 0..<3 { _ = run(p, 3) }
var best = [1e30, 1e30, 1e30]
var all: [[Double]] = [[], [], []]
for _ in 0..<3 {
    for p in 0..<3 {
        let ms = run(p, rounds)
        all[p].append(ms)
        best[p] = min(best[p], ms)
    }
}
let flops = 2.0 * Double(M) * Double(N) * Double(K)
for p in 0..<3 {
    var line = padded(names[p])
    for ms in all[p] { line += String(format: " %.3f", ms) }
    line += String(format: " ms  -> %.1f Tflop/s (meilleur essai)", flops / (best[p] * 1e-3) / 1e12)
    print(line)
}
