// Copyright (C) 2026  papy cyber
//
// Sonde du motif de lecture du cache d'attention (chantier Vitesse, pas 4).  Programme autonome : il
// n'ouvre aucun modèle et ne dépend pas du moteur.  Il alloue un tampon de la taille d'un cache
// d'écriture réel, le fait lire par les noyaux d'att_kernels.metal, et donne leurs débits en Go/s.
//
//   build/att-sonde macos/metal-sonde/att_kernels.metal [Mio] [essais]
import Foundation
import Metal

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: att-sonde <att_kernels.metal> [Mio] [essais]\n".data(using: .utf8)!)
    exit(2)
}
let mib = args.count > 2 ? Int(args[2]) ?? 1224 : 1224
let tries = args.count > 3 ? Int(args[3]) ?? 3 : 3

let dev = MTLCreateSystemDefaultDevice()!
let q = dev.makeCommandQueue()!
let src = try String(contentsOfFile: args[1], encoding: .utf8)
let lib = try dev.makeLibrary(source: src, options: nil)
print("GPU \(dev.name), mémoire de groupe \(dev.maxThreadgroupMemoryLength / 1024) Kio")

// row0 : la première ligne du groupe 0 d'un lancement (pas 8), pour que des lancements successifs
// lisent des tranches distinctes, comme les couches du moteur lisent des caches distincts.
struct Args { var rows: UInt32; var scales: UInt32; var per_group: UInt32; var positions: UInt32
    var row0: UInt32 = 0 }

// Un tampon de `mib` Mio : des lignes de HD octets, puis leurs échelles (une par 32 éléments).
// bits : 8 (une valeur par octet) ou 4 (deux par octet) ; les échelles restent une par 32 valeurs.
func makeCache(hd: Int, bits: Int = 8) -> (MTLBuffer, Int, Int) {
    let rowBytes = hd * bits / 8
    let rows = (mib * 1024 * 1024) / (rowBytes + hd / 32 * 2)
    let bytes = rows * rowBytes + rows * (hd / 32) * 2
    let buf = dev.makeBuffer(length: bytes, options: .storageModeShared)!
    // De quoi lire : des octets variés, et des échelles en demi-précision qui ne soient pas nulles.
    let p = buf.contents().bindMemory(to: UInt8.self, capacity: bytes)
    for i in 0..<(rows * rowBytes) { p[i] = UInt8((i * 37 + 11) & 0xff) }
    let s = buf.contents().advanced(by: rows * rowBytes)
        .bindMemory(to: UInt16.self, capacity: rows * (hd / 32))
    for i in 0..<(rows * (hd / 32)) { s[i] = 0x3000 }   // 0,125 en half
    return (buf, rows, rows * rowBytes)
}

let outb = dev.makeBuffer(length: 256 * 1024 * 1024, options: .storageModeShared)!
// Deux tables de blocs : l'une rend l'ordre contigu, l'autre l'entrelace entre 36 couches comme le pool
// du moteur le fait en attribuant les blocs au fil du prompt.
var tableBuf = dev.makeBuffer(length: 4, options: .storageModeShared)!
func makeTable(blocks: Int, interleave: Int) -> MTLBuffer {
    let b = dev.makeBuffer(length: max(4, blocks * 4), options: .storageModeShared)!
    let p = b.contents().bindMemory(to: Int32.self, capacity: max(1, blocks))
    let perLayer = (blocks + interleave - 1) / interleave
    for i in 0..<blocks {
        p[i] = interleave <= 1 ? Int32(i) : Int32(min(blocks - 1, (i % perLayer) * interleave + i / perLayer))
    }
    return b
}
var qb: [Int: MTLBuffer] = [:]
for hd in [128, 256] {
    // Assez grand pour l'adressage croisé de la tuile : deux tokens séparés par q_stride (4 096 flottants).
    let n = max(8 * hd, 2 * 4096 + 8 * hd)
    let b = dev.makeBuffer(length: n * 4, options: .storageModeShared)!
    let p = b.contents().bindMemory(to: Float.self, capacity: n)
    for i in 0..<n { p[i] = Float((i % 17)) * 0.01 - 0.08 }
    qb[hd] = b
}

// Un lancement : `groups` groupes de SGS simdgroups, chacun prenant sa tranche de lignes.
func run(_ name: String, hd: Int, sgs: Int, groups: Int, buf: MTLBuffer, rows: Int, scales: Int,
         perGroup: Int = 0, slices: Int = 1, distinct: Bool = false) -> Double {
    guard let fn = lib.makeFunction(name: name) else { print("  \(name) : absent"); return 0 }
    let pipe = try! dev.makeComputePipelineState(function: fn)
    var best = Double.greatestFiniteMagnitude
    let a = Args(rows: UInt32(rows), scales: UInt32(scales),
        per_group: UInt32(perGroup > 0 ? perGroup : (rows + groups - 1) / groups), positions: 256)
    // Un tour de chauffe : sur un tampon neuf, le premier lancement paie la migration des pages et
    // donnerait un débit deux fois trop bas (constaté le 9 décembre sur le premier noyau de chaque HD).
    for essai in 0..<(tries + 1) {
        let cb = q.makeCommandBuffer()!
        let enc = cb.makeComputeCommandEncoder()!
        // slices : le moteur lance ce noyau une fois par couche ; on imite ce découpage.
        let gps = max(1, groups / slices)
        for sl in 0..<slices {
            // distinct : la tranche sl commence à sa propre ligne, comme la couche sl lit son propre cache.
            var aa = a
            aa.row0 = distinct ? UInt32(sl * gps) : 0
            enc.setComputePipelineState(pipe)
            enc.setBuffer(buf, offset: 0, index: 0)
            enc.setBuffer(qb[hd]!, offset: 0, index: 1)
            enc.setBuffer(outb, offset: 0, index: 2)
            enc.setBytes(&aa, length: 20, index: 3)
            enc.setBuffer(tableBuf, offset: 0, index: 4)
            enc.dispatchThreadgroups(MTLSize(width: gps, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: sgs * 32, height: 1, depth: 1))
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        if essai > 0 { best = min(best, (cb.gpuEndTime - cb.gpuStartTime) * 1000.0) }
    }
    return best
}

for hd in [256, 128] {
    let rep = hd == 256 ? 2 : 4
    let (buf, rows, scales) = makeCache(hd: hd)
    let bytes = rows * hd + rows * (hd / 32) * 2
    print(String(format: "\n== HD %d, REP %d : %d lignes, %.0f Mio ==", hd, rep, rows,
        Double(bytes) / 1048576.0))
    // La référence coalescée, sur le même tampon.
    let tr = run("read_ref", hd: hd, sgs: 8, groups: 2048, buf: buf, rows: rows, scales: scales)
    print(String(format: "  read_ref (coalescé, référence)   %7.2f ms -> %6.1f Go/s", tr,
        Double(scales) / tr / 1e6))
    // Le motif du moteur, à plusieurs occupations.
    for sgs in (hd == 256 ? [4, 2] : [4]) {
        for groups in [32, 128, 512, 2048] {
            let t = run("read_keys_\(rep)_\(hd)_\(sgs)", hd: hd, sgs: sgs, groups: groups, buf: buf,
                rows: rows, scales: scales)
            if t > 0 {
                print(String(format: "  read_keys  %d simdgroups, %4d groupes  %7.2f ms -> %6.1f Go/s",
                    sgs, groups, t, Double(bytes) / t / 1e6))
            }
        }
    }
    // Les paliers : clés seules (ci-dessus), puis + le softmax en ligne, puis + les valeurs.
    for (nom, note, mult) in [("read_keys_sm", "clés + softmax", 1), ("read_keys_full", "clés + softmax + valeurs", 2)] {
        for groups in [128, 512, 2048] {
            let t = run("\(nom)_\(rep)_\(hd)_4\(nom == "read_keys_full" ? "_4" : "")", hd: hd, sgs: 4,
                groups: groups, buf: buf, rows: rows, scales: scales)
            if t > 0 {
                print(String(format: "  %-26s %4d groupes %7.2f ms -> %6.1f Go/s", (note as NSString).utf8String!,
                    groups, t, Double(bytes * mult) / t / 1e6))
            }
        }
    }
    // Le point décisif : la longueur du travail d'un groupe.  Le moteur donne part_len positions à
    // chaque groupe (256 par défaut, 128 pour une couche à fenêtre), soit deux itérations à 128 fils ;
    // la sonde en donnait des milliers.  On refait donc le palier 3 à la longueur du moteur.
    // Le découpage par couche : 36 lancements d'un trente-sixième du volume, dans le même encodeur.
    for sl in [1, 36] {
        let per = 256
        let g = (rows + per - 1) / per
        let t = run("read_keys_full_\(rep)_\(hd)_4_4", hd: hd, sgs: 4, groups: g, buf: buf,
            rows: rows, scales: scales, perGroup: per | (1 << 31) | (1 << 30), slices: sl)
        if t > 0 {
            print(String(format: "  tout + épilogue, %2d lancement(s) %7.2f ms -> %6.1f Go/s", sl, t,
                Double(bytes * 2) / Double(sl == 1 ? 1 : 1) / t / 1e6))
        }
    }
    /*
        Pas 8 : la géométrie du dispatch.  Le moteur lance ce noyau une fois par couche, avec
        parts x têtes de clés groupes — chez Qwen3-4B à 16 384 positions, 64 x 8 = 512 groupes de 256
        positions, soit les 131 072 lignes du cache d'une couche — et les 34 couches lisent des caches
        *distincts*.  La sonde, jusqu'ici, balayait 1,2 Gio d'un trait avec 36 700 groupes.  Quatre cas
        séparent ce que la géométrie coûte : le nombre de lancements, et la froideur d'une zone neuve.
    */
    do {
        let per = 256, gpl = 512, launches = 34
        let octets = hd + hd / 32 * 2
        tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: 1)
        let drap = per | (1 << 31) | (1 << 30) | (1 << 29)
        let nom = "read_keys_full_\(rep)_\(hd)_4_4"
        let cas: [(String, Int, Int, Bool, Int)] = [
            ("34 lancements de 512 groupes, zones distinctes (le moteur)", gpl * launches, launches, true,
                gpl * launches * per),
            ("34 lancements de 512 groupes, la même zone (l'ancien palier)", gpl * launches, launches, false,
                gpl * launches * per),
            ("1 lancement, tout le tampon (le régime de la sonde)", (rows + per - 1) / per, 1, false, rows),
            ("1 lancement de 512 groupes (une couche seule)", gpl, 1, false, gpl * per),
        ]
        for (note, g, sl, dist, lignes) in cas {
            guard g * per <= rows else { continue }
            let t = run(nom, hd: hd, sgs: 4, groups: g, buf: buf, rows: rows, scales: scales,
                perGroup: drap, slices: sl, distinct: dist)
            if t > 0 {
                print(String(format: "  %-60s %7.2f ms -> %6.1f Go/s", (note as NSString).utf8String!, t,
                    Double(lignes) * Double(octets) * 2.0 / t / 1e6))
            }
        }
        /*
            Si c'est la petitesse de la grille qui freine, il faut plus de groupes : à volume constant, on
            donne moins de positions à chacun.  128 est le plancher utile — un groupe de 128 fils y fait un
            seul tour de ses quatre simdgroups ; en dessous, des simdgroups resteraient inoccupés.  Le
            moteur a déjà le réglage (part_len, GULLIVER_ATT_PART), donc la mesure sera refaisable sur lui
            sans écrire une ligne.
        */
        let lignesParCouche = 512 * 256
        for p2 in [256, 128] {
            let g2 = lignesParCouche / p2
            let t = run(nom, hd: hd, sgs: 4, groups: g2 * launches, buf: buf, rows: rows, scales: scales,
                perGroup: p2 | (1 << 31) | (1 << 30) | (1 << 29), slices: launches, distinct: true)
            if t > 0 {
                print(String(format: "  34 x %4d groupes de %3d positions%@ %7.2f ms -> %6.1f Go/s", g2, p2,
                    p2 == 256 ? " (le moteur)   " : "               ", t,
                    Double(lignesParCouche * launches) * Double(octets) * 2.0 / t / 1e6))
            }
        }
    }
    /*
        Le cache en 4 bits (chantier suivant, étape 1) : même travail, même géométrie, deux fois moins
        d'octets de données.  Une ligne tient HD/2 octets plus ses HD/32 échelles, soit 18 octets pour
        32 valeurs au lieu de 34 (53 %).  On mesure le **temps par couche**, seul chiffre comparable, et
        non le débit : c'est le temps qui tombe dans le pas d'écriture.
    */
    do {
        let per = 256, gpl = 512, launches = 34
        let (buf4, rows4, scales4) = makeCache(hd: hd, bits: 4)
        tableBuf = makeTable(blocks: (rows4 + 255) / 256, interleave: 1)
        let drap = per | (1 << 31) | (1 << 30) | (1 << 29)
        let oct8 = hd + hd / 32 * 2, oct4 = hd / 2 + hd / 32 * 2
        print(String(format: "  -- cache 4 bits : %d octets par ligne contre %d, soit %.0f %% --", oct4,
            oct8, Double(oct4) / Double(oct8) * 100.0))
        for vpf in [4, 2] {
            let t = run("read_keys_full4_\(rep)_\(hd)_4_\(vpf)", hd: hd, sgs: 4, groups: gpl * launches,
                buf: buf4, rows: rows4, scales: scales4, perGroup: drap, slices: launches, distinct: true)
            if t > 0 {
                print(String(format: "  4 bits, %d positions d'avance : %7.2f ms, %.4f ms par couche", vpf,
                    t, t / Double(launches)))
            }
        }
        // Et la référence 8 bits, refaite ici même pour que la comparaison soit de la même minute.
        tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: 1)
        let t8 = run("read_keys_full_\(rep)_\(hd)_4_4", hd: hd, sgs: 4, groups: gpl * launches, buf: buf,
            rows: rows, scales: scales, perGroup: drap, slices: launches, distinct: true)
        if t8 > 0 {
            print(String(format: "  8 bits, la référence             : %7.2f ms, %.4f ms par couche", t8,
                t8 / Double(launches)))
        }
    }
    // Le dernier palier : l'indirection par la table des blocs, puis leur dispersion.
    for (inter, note) in [(1, "blocs contigus"), (36, "blocs entrelacés entre 36 couches")] {
        let per = 256
        let g = (rows + per - 1) / per
        tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: inter)
        let t = run("read_keys_full_\(rep)_\(hd)_4_4", hd: hd, sgs: 4, groups: g, buf: buf,
            rows: rows, scales: scales, perGroup: per | (1 << 31) | (1 << 30) | (1 << 29))
        if t > 0 {
            print(String(format: "  tout + table, %-34s %7.2f ms -> %6.1f Go/s",
                (note as NSString).utf8String!, t, Double(bytes * 2) / t / 1e6))
        }
    }
    // Pas 7 : le noyau scindé en deux passes, mesurées dans le même encodeur l'une après l'autre.
    do {
        let per = 256, g = (rows + per - 1) / per
        var a = Args(rows: UInt32(rows), scales: UInt32(scales), per_group: UInt32(per), positions: 256)
        _ = a.row0
        let ws = dev.makeBuffer(length: rows * rep * 4, options: .storageModePrivate)!
        guard let f1 = lib.makeFunction(name: "scores_pass_\(rep)_\(hd)_4"),
              let f2 = lib.makeFunction(name: "values_pass_\(rep)_\(hd)_4") else { break }
        let p1 = try! dev.makeComputePipelineState(function: f1)
        let p2 = try! dev.makeComputePipelineState(function: f2)
        var best = Double.greatestFiniteMagnitude
        for essai in 0..<(tries + 1) {
            let cb = q.makeCommandBuffer()!
            let enc = cb.makeComputeCommandEncoder()!
            for (pipe, wIn, wOut) in [(p1, qb[hd]!, ws), (p2, ws, outb)] {
                enc.setComputePipelineState(pipe)
                enc.setBuffer(buf, offset: 0, index: 0)
                enc.setBuffer(wIn, offset: 0, index: 1)
                enc.setBuffer(wOut, offset: 0, index: 2)
                enc.setBytes(&a, length: 20, index: 3)
                enc.setBuffer(tableBuf, offset: 0, index: 4)
                enc.dispatchThreadgroups(MTLSize(width: g, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
            }
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            if essai > 0 { best = min(best, (cb.gpuEndTime - cb.gpuStartTime) * 1000.0) }
        }
        print(String(format: "  deux passes (scores puis valeurs)             %7.2f ms", best))
    }
    // Le point décisif : la pression sur les registres.  Charger les valeurs une position à la fois
    // retire douze floats par voie chez Qwen, au prix d'une latence moins masquée.
    for vpf in [1, 2, 4, 8] {
        let t = run("read_keys_full_\(rep)_\(hd)_4_\(vpf)", hd: hd, sgs: 4, groups: (rows + 255) / 256,
            buf: buf, rows: rows, scales: scales, perGroup: 256 | (1 << 31) | (1 << 30) | (1 << 29))
        if t > 0 {
            print(String(format: "  tout + table, %d positions d'avance%@ %7.2f ms", vpf,
                vpf == 4 ? " (le moteur)" : "            ", t))
        }
    }
    // La granularité de la lecture des valeurs : celle du moteur contre celle des clés.
    for by in (hd == 256 ? [8, 16] : [4, 16]) {
        let t = run("read_vals_\(rep)_\(hd)_4_\(by)", hd: hd, sgs: 4, groups: (rows + 255) / 256,
            buf: buf, rows: rows, scales: scales, perGroup: 256)
        if t > 0 {
            print(String(format: "  valeurs seules, %2d octets par voie %7.2f ms -> %6.1f Go/s", by, t,
                Double(bytes) / t / 1e6))
        }
    }
    tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: 1)
    for per in [256] {
        for (sep, note) in [(1 << 31, "valeurs à part"), ((1 << 31) | (1 << 30), "valeurs à part + épilogue")] {
            let g = (rows + per - 1) / per
            let t = run("read_keys_full_\(rep)_\(hd)_4_4", hd: hd, sgs: 4, groups: g, buf: buf,
                rows: rows, scales: scales, perGroup: per | sep)
            if t > 0 {
                print(String(format: "  tout, %5d par groupe, %-32s %7.2f ms", per,
                    (note as NSString).utf8String!, t))
            }
        }
    }
    // Le même motif, les lignes passant par la mémoire de groupe.
    let sgs = hd == 256 ? 2 : 4
    for groups in [32, 128, 512, 2048] {
        let t = run("read_keys_tg_\(rep)_\(hd)_\(sgs)", hd: hd, sgs: sgs, groups: groups, buf: buf,
            rows: rows, scales: scales)
        if t > 0 {
            print(String(format: "  read_keys_tg %d simdgroups, %4d groupes %7.2f ms -> %6.1f Go/s",
                sgs, groups, t, Double(bytes) / t / 1e6))
        }
    }
}

/*
    Le coût d'une requête de plus, à octets constants (2026-12-09, après l'abandon du cache en 4 bits).
    REP est le nombre de têtes de requête qui se partagent une tête de clés : le noyau lit le cache **une
    fois** et en sert REP.  La question est celle des brouillons (décodage spéculatif) : une passe de
    plusieurs tokens pourrait, de la même façon, lire le cache une fois pour tous ses tokens, au lieu de le
    relire par token comme le moteur le fait aujourd'hui.  Si le temps est plat quand REP croît, les
    lectures dominent et le partage paierait ; s'il croît comme REP, c'est le calcul et les registres qui
    dominent, et il ne paierait pas.  Même géométrie que le moteur, même volume lu dans les quatre cas.
*/
print("\n== Le coût d'une requête de plus, à octets constants (HD 128) ==")
do {
    let hd = 128, per = 256, gpl = 512, launches = 34
    let (buf, rows, scales) = makeCache(hd: hd)
    let octets = hd + hd / 32 * 2
    tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: 1)
    let drap = per | (1 << 31) | (1 << 30) | (1 << 29)
    var base = 0.0
    for rep in [1, 2, 4, 8] {
        let t = run("read_keys_full_\(rep)_\(hd)_4_4", hd: hd, sgs: 4, groups: gpl * launches, buf: buf,
            rows: rows, scales: scales, perGroup: drap, slices: launches, distinct: true)
        if t > 0 {
            if rep == 1 { base = t }
            print(String(format: "  REP %d : %7.2f ms, %.4f ms par couche, %.2f fois REP 1, %6.1f Go/s",
                rep, t, t / Double(launches), t / base,
                Double(gpl * per * launches) * Double(octets) * 2.0 / t / 1e6))
        }
    }
}

/*
    La tuile : ce que coûtent, en plus du partage déjà mesuré, le masque par token, l'adressage croisé des
    requêtes et la dispersion des sorties.  Trois mesures à volume et géométrie égaux : la référence
    d'aujourd'hui (4 requêtes, borne commune), la même avec les trois ajouts (4 requêtes : le coût des
    ajouts seuls), puis la tuile (8 requêtes pour une lecture).  Une passe de 8 tokens vaut aujourd'hui
    8 lancements du premier ; par tuiles de 2, 4 lancements du troisième.
*/
print("\n== La tuile : 2 tokens par groupe (HD 128, REP 4) ==")
do {
    let hd = 128, rep = 4, per = 256, gpl = 512, launches = 34
    let (buf, rows, scales) = makeCache(hd: hd)
    tableBuf = makeTable(blocks: (rows + 255) / 256, interleave: 1)
    let drap = per | (1 << 31) | (1 << 30) | (1 << 29)
    var ref = 0.0
    let cas: [(String, String, Int)] = [
        ("read_keys_full_\(rep)_\(hd)_4_4", "référence : 4 requêtes, borne commune", 1),
        ("read_keys_tile_\(rep)_\(hd)_4_1", "+ masque, adressage croisé, sorties dispersées", 1),
        ("read_keys_tile_\(rep)_\(hd)_4_2", "la tuile : 8 requêtes pour une lecture", 2),
    ]
    for (nom, note, tok) in cas {
        let t = run(nom, hd: hd, sgs: 4, groups: gpl * launches, buf: buf, rows: rows, scales: scales,
            perGroup: drap, slices: launches, distinct: true)
        if t > 0 {
            let couche = t / Double(launches)
            if ref == 0 { ref = couche }
            // Le coût d'une passe de 8 tokens : 8 / tok lancements de ce noyau.
            let passe = couche * Double(8 / tok)
            print(String(format: "  %-48s %.4f ms par couche, passe de 8 tokens %.3f ms (%+.1f %%)",
                (note as NSString).utf8String!, couche, passe, passe / (ref * 8.0) * 100.0 - 100.0))
        }
    }
}
