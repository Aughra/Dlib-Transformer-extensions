// Copyright (C) 2026  papy cyber
// License: Boost Software License   See LICENSE.txt for the full license.
//
// Sonde du fork (hors moteur) : le GPU du Mac lit-il les poids Q4_K / Q6_K plus vite que le processeur ?  En Swift
// depuis le 2026-12-01 (avant : probe.mm) ; le modèle, l'exactitude et le processeur restent au moteur de Gulliver
// (probe_engine.cpp).
// usage : [Q4=mv3_q4_K] [Q6=mv_q6_K] [ROWS=4] [SGS=4] [QUICK=1] metal-sonde kernels.metal modele.gguf [threads]
// Voir README.md.

import Foundation
import Metal

func env(_ name: String) -> String? {
    ProcessInfo.processInfo.environment[name]
}

func now() -> UInt64 {
    DispatchTime.now().uptimeNanoseconds
}

func ms(since t: UInt64) -> Double {
    Double(now() - t) / 1e6
}

func fail(_ text: String) -> Never {
    print(text)
    exit(1)
}

struct Mat {
    let m: sonde_matrix
    let buf: MTLBuffer
    let off: Int
}

let args = CommandLine.arguments
let ROWS = env("ROWS").map { atol($0) } ?? 4, SGS = env("SGS").map { atol($0) } ?? 2
guard let kernels = try? String(contentsOfFile: args[1], encoding: .utf8) else { fail("lecture : \(args[1])") }
let source = "#define ROWS \(ROWS)\n#define SG_PER_TG \(SGS)\n" + kernels
let model = sonde_open(args[2])!
let threads = args.count > 3 ? Int32(atoi(args[3])) : 8
guard let dev = MTLCreateSystemDefaultDevice() else { fail("pas de GPU") }
let lib: MTLLibrary
do {
    lib = try dev.makeLibrary(source: source, options: nil)
} catch {
    fail("compile: \((error as NSError).localizedDescription)")
}
func pipeline(_ name: String) -> MTLComputePipelineState {
    guard let f = lib.makeFunction(name: name), let p = try? dev.makeComputePipelineState(function: f) else {
        fail("noyau introuvable : \(name)")
    }
    return p
}
let p4 = pipeline(env("Q4") ?? "mv_q4_K"), p6 = pipeline(env("Q6") ?? "mv_q6_K"), pt = pipeline("tiny")
print(String(format: "%@, mémoire unifiée %d, max %llu Mo", dev.name, dev.hasUnifiedMemory ? 1 : 0,
    dev.recommendedMaxWorkingSetSize >> 20))

// Les matrices Q4_K et Q6_K du modèle, enveloppées en place (pages du fichier projeté).
let page = Int(getpagesize())
var mats: [Mat] = []
var total = 0
for i in 0..<sonde_count(model) {
    let m = sonde_get(model, i)
    let p = UInt(bitPattern: m.data), base = p & ~UInt(page - 1)
    let off = Int(p - base)
    let len = (off + m.bytes + page - 1) / page * page
    guard let buf = dev.makeBuffer(bytesNoCopy: UnsafeMutableRawPointer(bitPattern: base)!, length: len,
        options: .storageModeShared, deallocator: nil)
    else { fail("NoCopy refusé pour la matrice \(i)") }
    total += m.bytes
    mats.append(Mat(m: m, buf: buf, off: off))
}
print(String(format: "%zu matrices, %.0f Mo", mats.count, Double(total) / 1048576.0))

let maxc = mats.map { $0.m.cols }.max() ?? 0
let xb = dev.makeBuffer(length: maxc * 4, options: .storageModeShared)!
let x = xb.contents().assumingMemoryBound(to: Float.self)
sonde_fill_x(model, x, maxc)
let yb = mats.map { dev.makeBuffer(length: $0.m.rows * 4, options: .storageModeShared)! }

func encode(_ enc: MTLComputeCommandEncoder, _ i: Int) {
    var rows = mats[i].m.rows, cols = mats[i].m.cols
    enc.setComputePipelineState(mats[i].m.q4 != 0 ? p4 : p6)
    enc.setBuffer(mats[i].buf, offset: mats[i].off, index: 0)
    enc.setBuffer(xb, offset: 0, index: 1)
    enc.setBuffer(yb[i], offset: 0, index: 2)
    enc.setBytes(&rows, length: 8, index: 3)
    enc.setBytes(&cols, length: 8, index: 4)
    let per = ROWS * SGS, tgs = (rows + per - 1) / per
    enc.dispatchThreadgroups(MTLSize(width: tgs, height: 1, depth: 1),
        threadsPerThreadgroup: MTLSize(width: 32 * SGS, height: 1, depth: 1))
}
let q = dev.makeCommandQueue()!
func fullPass(_ reps: Int = 1) -> Double {
    let cb = q.makeCommandBuffer()!
    let enc = cb.makeComputeCommandEncoder()!
    for _ in 0..<reps { for i in 0..<mats.count { encode(enc, i) } }
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    return (cb.gpuEndTime - cb.gpuStartTime) * 1000.0
}

// Exactitude : contre un produit en double des lignes décompressées, sur 64 lignes par matrice.
_ = fullPass()
var worst = 0.0, worstCPU = 0.0
let ys = yb.map { UnsafePointer($0.contents().assumingMemoryBound(to: Float.self)) as UnsafePointer<Float>? }
ys.withUnsafeBufferPointer { sonde_check(model, x, $0.baseAddress, &worst, &worstCPU) }
print(String(format: "écart max rapporté à sum|w x| : GPU %.2e, processeur (activations en 8 bits) %.2e", worst,
    worstCPU))

// (a) Tous les poids en une commande.
var gp: [Double] = [], wall: [Double] = []
for _ in 0..<12 {
    let t = now()
    gp.append(fullPass())
    wall.append(ms(since: t))
}
gp.sort()
wall.sort()
do {
    _ = fullPass(10)
    let g5 = fullPass(10)
    print(String(format: "(a') soutenu, 10 passes en une commande : %.2f ms par passe -> %.1f Go/s", g5 / 10,
        Double(total) / (g5 / 10) / 1e6))
}
do {
    // Plafond : lecture pure de toutes les matrices, en une commande, 10 fois.
    let pr = pipeline("read_only")
    for pass in 0..<3 {
        let cb = q.makeCommandBuffer()!
        let enc = cb.makeComputeCommandEncoder()!
        for _ in 0..<10 {
            for i in 0..<mats.count {
                var n16 = mats[i].m.bytes / 16
                enc.setComputePipelineState(pr)
                enc.setBuffer(mats[i].buf, offset: mats[i].off & ~15, index: 0)
                enc.setBuffer(yb[i], offset: 0, index: 2)
                enc.setBytes(&n16, length: 8, index: 3)
                enc.dispatchThreads(MTLSize(width: min(n16, 10 * 1024 * 32), height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
            }
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let g = (cb.gpuEndTime - cb.gpuStartTime) * 1000.0 / 10
        if pass == 2 {
            print(String(format: "plafond, lecture pure : %.2f ms par passe -> %.1f Go/s", g, Double(total) / g / 1e6))
        }
    }
    // Q4_K seuls, Q6_K seuls, soutenus.
    for kind in 0..<2 {
        var bytes = 0
        let cb = q.makeCommandBuffer()!
        let enc = cb.makeComputeCommandEncoder()!
        for rp in 0..<10 {
            for i in 0..<mats.count where (mats[i].m.q4 != 0) == (kind == 0) {
                encode(enc, i)
                if rp == 0 { bytes += mats[i].m.bytes }
            }
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        let g = (cb.gpuEndTime - cb.gpuStartTime) * 1000.0 / 10
        print(String(format: "%@ seuls : %.0f Mo, %.2f ms -> %.1f Go/s", kind == 0 ? "Q4_K" : "Q6_K",
            Double(bytes) / 1048576.0, g, Double(bytes) / g / 1e6))
    }
}
if env("QUICK") != nil { exit(0) }
print(String(format: "(a) une commande, tous les poids : GPU %.2f ms (médiane %.2f), mur %.2f ms -> %.1f Go/s", gp[0],
    gp[6], wall[6], Double(total) / gp[6] / 1e6))

// (b) Coût d'un aller-retour (une commande minuscule, attendue).
do {
    let tb = dev.makeBuffer(length: 256, options: .storageModeShared)!
    var v: [Double] = []
    for _ in 0..<300 {
        let t = now()
        let cb = q.makeCommandBuffer()!
        let enc = cb.makeComputeCommandEncoder()!
        enc.setComputePipelineState(pt)
        enc.setBuffer(tb, offset: 0, index: 0)
        enc.dispatchThreads(MTLSize(width: 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64,
            height: 1, depth: 1))
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        v.append(ms(since: t) * 1000.0)
    }
    v.sort()
    print(String(format: "(b) aller-retour : médiane %.0f µs, 10e centile %.0f µs, 90e %.0f µs", v[150], v[30], v[270]))
}

// (c) Une commande par couche, attendue (le schéma de layer_pass sans attention sur le GPU).
do {
    var v: [Double] = []
    for _ in 0..<8 {
        let t = now()
        var i = 0
        while i < mats.count {
            let layer = mats[i].m.layer
            let cb = q.makeCommandBuffer()!
            let enc = cb.makeComputeCommandEncoder()!
            while i < mats.count && mats[i].m.layer == layer {
                encode(enc, i)
                i += 1
            }
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        v.append(ms(since: t))
    }
    v.sort()
    print(String(format: "(c) une commande attendue par couche : %.2f ms (médiane)", v[4]))
}

// (d) Une commande par produit (le schéma de matmul_offload pour la génération).
do {
    var v: [Double] = []
    for _ in 0..<4 {
        let t = now()
        for i in 0..<mats.count {
            let cb = q.makeCommandBuffer()!
            let enc = cb.makeComputeCommandEncoder()!
            encode(enc, i)
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
        v.append(ms(since: t))
    }
    v.sort()
    print(String(format: "(d) une commande attendue par produit : %.2f ms (médiane)", v[2]))
}

// Le processeur, mêmes matrices, un token, noyaux du moteur.
let cpu = sonde_cpu(model, x, threads)
print(String(format: "processeur, %d threads, mêmes produits : %.2f ms (médiane) -> %.1f Go/s", threads, cpu,
    Double(total) / cpu / 1e6))
