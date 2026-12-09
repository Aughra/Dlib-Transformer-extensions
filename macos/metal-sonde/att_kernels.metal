// Copyright (C) 2026  papy cyber
//
// Sonde du motif de lecture du cache d'attention (chantier Vitesse, pas 4).
//
// On reproduit ici la **boucle des clés** d'attention_dec() du moteur, et rien d'autre : même nombre de
// simdgroups par groupe, même découpage des positions, même déquantisation 8 bits, même ordre de sommes.
// Pas de softmax, pas de valeurs, pas de réunion des parties.  Le but est de savoir à quel débit cette
// lecture-là peut aller, pour comparer au plafond de la puce que read_only établit.
//
// Trois noyaux :
//   read_ref     lecture coalescée pure, les voies consécutives lisent des octets consécutifs ;
//   read_keys    le motif du moteur : une voie prend une position et lit sa ligne entière ;
//   read_keys_tg le même, mais les 32 lignes passent d'abord en mémoire de groupe par une lecture
//                coalescée, puis chaque voie lit la sienne depuis cette mémoire.
#include <metal_stdlib>
using namespace metal;


struct att_probe_args
{
    uint rows;        // nombre de lignes (positions) du cache
    uint scales;      // décalage des échelles, en octets, depuis le début du tampon
    uint per_group;   // lignes confiées à un groupe, plus les drapeaux des bits 29 à 31
    uint positions;   // positions par bloc du cache (256 dans le moteur)
    /*
        Première ligne confiée au groupe 0 (pas 8, 2026-12-09).  Le moteur lance ce noyau une fois par
        couche, et chaque couche lit *un autre* cache ; la sonde, elle, redispatchait la même grille, donc
        ses lancements relisaient tous la même zone, assez petite pour être servie par le cache de dernier
        niveau.  row0 donne à chaque lancement sa propre tranche.  À 0, le noyau est celui d'avant.
    */
    uint row0;
};

// Lecture coalescée pure, sur le même tampon : la référence.
kernel void read_ref(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    uint gid [[thread_position_in_grid]], uint gsize [[threads_per_grid]])
{
    // Le volume des quants, en uint4 : les échelles commencent juste après eux, donc a.scales = rows * HD.
    const long n16 = long(a.scales) / 16;
    uint4 s = 0;
    device const uint4* w = (device const uint4*)ks;
    for (long i = long(gid); i < n16; i += long(gsize)) s += w[i];
    // Garde-fou : sans lui le compilateur a le droit d'effacer la lecture.
    if ((s.x ^ s.y ^ s.z ^ s.w) == 0x12345678u) out[0] = float(s.x);
}

// Le motif du moteur : une position par voie, la ligne entière lue par elle.
template <uint REP, uint HD, uint SGS>
kernel void read_keys(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);

    const uint p0 = tg.x * a.per_group;
    const uint p1 = min(a.rows, p0 + a.per_group);
    float acc[REP];
    for (uint i = 0; i < REP; ++i) acc[i] = 0.0f;
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint p = pb + lane;
        if (p >= p1) continue;
        float sc[REP];
        for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
        device const uchar* kr = ks + ulong(p) * HD;
        device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(p) * (HD / 32) * 2);
        for (uint e = 0; e < HD; e += 16)
        {
            const float d = float(as_type<half>(kd[e / 32]));
            device const char4* k4 = (device const char4*)(kr + e);
            float4 kv[4];
            for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
            for (uint i = 0; i < REP; ++i)
            {
                threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
            }
        }
        for (uint i = 0; i < REP; ++i) acc[i] += sc[i];
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) s += acc[i];
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

// Le même, les lignes passant par la mémoire de groupe en lecture coalescée.
template <uint REP, uint HD, uint SGS>
kernel void read_keys_tg(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    threadgroup float qs[REP * HD];
    threadgroup uchar tk[SGS][32 * HD];
    threadgroup ushort td[SGS][32 * (HD / 32)];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);

    const uint p0 = tg.x * a.per_group;
    const uint p1 = min(a.rows, p0 + a.per_group);
    float acc[REP];
    for (uint i = 0; i < REP; ++i) acc[i] = 0.0f;
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint n = min(32u, p1 - pb);
        // Les 32 lignes sont contiguës : les voies lisent 16 octets chacune, à la file.
        threadgroup uint4* dst = (threadgroup uint4*)tk[sg];
        device const uint4* src = (device const uint4*)(ks + ulong(pb) * HD);
        for (uint i = lane; i < n * (HD / 16); i += 32) dst[i] = src[i];
        threadgroup ushort* dd = td[sg];
        device const ushort* sd = (device const ushort*)(ks + a.scales + ulong(pb) * (HD / 32) * 2);
        for (uint i = lane; i < n * (HD / 32); i += 32) dd[i] = sd[i];
        simdgroup_barrier(mem_flags::mem_threadgroup);

        if (lane < n)
        {
            float sc[REP];
            for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
            threadgroup const uchar* kr = tk[sg] + lane * HD;
            threadgroup const ushort* kd = dd + lane * (HD / 32);
            for (uint e = 0; e < HD; e += 16)
            {
                const float d = float(as_type<half>(kd[e / 32]));
                threadgroup const char4* k4 = (threadgroup const char4*)(kr + e);
                float4 kv[4];
                for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
                for (uint i = 0; i < REP; ++i)
                {
                    threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                    for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
                }
            }
            for (uint i = 0; i < REP; ++i) acc[i] += sc[i];
        }
        simdgroup_barrier(mem_flags::mem_threadgroup);
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) s += acc[i];
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

// Palier 2 : les clés et le softmax en ligne, sans les valeurs.  On ajoute à read_keys la seule chaîne
// de dépendances du maximum et de la somme courants : si le temps monte, c'est elle qui freine.
template <uint REP, uint HD, uint SGS>
kernel void read_keys_sm(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);
    const uint p0 = tg.x * a.per_group;
    const uint p1 = min(a.rows, p0 + a.per_group);
    float m[REP], l[REP];
    for (uint i = 0; i < REP; ++i) { m[i] = -INFINITY; l[i] = 0.0f; }
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint p = pb + lane;
        if (p >= p1) continue;
        float sc[REP];
        for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
        device const uchar* kr = ks + ulong(p) * HD;
        device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(p) * (HD / 32) * 2);
        for (uint e = 0; e < HD; e += 16)
        {
            const float d = float(as_type<half>(kd[e / 32]));
            device const char4* k4 = (device const char4*)(kr + e);
            float4 kv[4];
            for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
            for (uint i = 0; i < REP; ++i)
            {
                threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
            }
        }
        // Le softmax en ligne du moteur : maximum courant, remise à l'échelle, somme courante.
        for (uint i = 0; i < REP; ++i)
        {
            const float mx = max(m[i], sc[i]);
            const float f = m[i] == -INFINITY ? 0.0f : exp(m[i] - mx);
            l[i] = l[i] * f + exp(sc[i] - mx);
            m[i] = mx;
        }
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) s += m[i] + l[i];
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

// Palier 3 : le noyau entier, valeurs comprises, sans l'écriture des parties ni la réunion.  Les valeurs
// sont lues du même tampon, avec le motif de load_row() : les 32 voies se partagent une ligne.
template <uint REP, uint HD, uint SGS, uint VPF>
kernel void read_keys_full(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint PER = HD / 32;
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);
    // Bit 31 de per_group : les valeurs se lisent dans l'autre moitié du tampon, comme le slab séparé
    // du moteur, au lieu des mêmes lignes que les clés (où le cache les sert gratuitement).
    const uint per = a.per_group & 0x1fffffffu;
    const bool epilogue = (a.per_group & 0x40000000u) != 0;
    // Bit 29 : l'adresse de chaque ligne passe par la table des blocs, comme dans le moteur.
    const bool paged = (a.per_group & 0x20000000u) != 0;
    // Bit 28 : les valeurs chargées une position à la fois (vf[PER]) au lieu de quatre d'avance
    // (vf[4][PER]) : douze floats de registres en moins par voie chez Qwen, une latence moins masquée.

    const uint vshift = (a.per_group & 0x80000000u) != 0 ? a.rows / 2 : 0u;
    const uint p0 = (a.row0 + tg.x) * per;
    const uint p1 = min(a.rows, p0 + per);
    const uint e0 = lane * PER;
    float m[REP], l[REP], o[REP][PER];
    for (uint i = 0; i < REP; ++i)
    {
        m[i] = -INFINITY; l[i] = 0.0f;
        for (uint e = 0; e < PER; ++e) o[i][e] = 0.0f;
    }
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint n = min(32u, p1 - pb);
        const uint p = pb + lane;
        const bool ok = p < p1;
        float sc[REP];
        for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
        // La traduction du moteur : le bloc par la table, la ligne par le reste.
        const uint pk_row = paged ? uint(table[p / a.positions]) * a.positions + p % a.positions : p;
        if (ok)
        {
            device const uchar* kr = ks + ulong(pk_row) * HD;
            device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(pk_row) * (HD / 32) * 2);
            for (uint e = 0; e < HD; e += 16)
            {
                const float d = float(as_type<half>(kd[e / 32]));
                device const char4* k4 = (device const char4*)(kr + e);
                float4 kv[4];
                for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
                for (uint i = 0; i < REP; ++i)
                {
                    threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                    for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
                }
            }
        }
        float pk[REP];
        for (uint i = 0; i < REP; ++i)
        {
            const float mx = max(m[i], ok ? sc[i] : -INFINITY);
            const float f = m[i] == -INFINITY ? 0.0f : exp(m[i] - mx);
            pk[i] = ok ? exp(sc[i] - mx) : 0.0f;
            l[i] = l[i] * f + pk[i];
            m[i] = mx;
            for (uint e = 0; e < PER; ++e) o[i][e] *= f;
        }
        // Les valeurs, comme le moteur : une ligne partagée par les 32 voies, le poids par simd_shuffle.
        // Les valeurs, comme le moteur : une ligne partagée par les 32 voies, le poids par simd_shuffle.
        // VPF positions chargées d'avance : 4 dans le moteur, moins pour alléger les registres.
        for (uint j0 = 0; j0 < n; j0 += VPF)
        {
            float vf[VPF][PER];
            for (uint u = 0; u < VPF; ++u)
            {
                const uint j = min(j0 + u, n - 1);
                uint row = (pb + j + vshift) % a.rows;
                if (paged) row = uint(table[row / a.positions]) * a.positions + row % a.positions;
                device const uchar* q8 = ks + ulong(row) * HD + e0;
                const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
                    + ulong(row) * (HD / 32) * 2 + (e0 / 32) * 2)));
                for (uint e = 0; e < PER; e += 4)
                {
                    const float4 v = float4(*(device const char4*)(q8 + e));
                    vf[u][e] = d * v.x; vf[u][e + 1] = d * v.y; vf[u][e + 2] = d * v.z; vf[u][e + 3] = d * v.w;
                }
            }
            for (uint u = 0; u < VPF && j0 + u < n; ++u)
                for (uint i = 0; i < REP; ++i)
                {
                    const float w = simd_shuffle(pk[i], ushort(j0 + u));
                    for (uint e = 0; e < PER; ++e) o[i][e] += w * vf[u][e];
                }
        }
    }
    if (epilogue)
    {
        // La réunion des simdgroups du moteur, à l'identique.
        threadgroup float tm[SGS][REP], tl[SGS][REP], to[SGS][REP][HD];
        for (uint i = 0; i < REP; ++i)
            if (lane == 0) { tm[sg][i] = m[i]; tl[sg][i] = l[i]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        float jm[REP], jl[REP];
        for (uint i = 0; i < REP; ++i)
        {
            float mx = -INFINITY;
            for (uint t = 0; t < SGS; ++t) mx = max(mx, tm[t][i]);
            jm[i] = mx;
            float sum = 0;
            for (uint t = 0; t < SGS; ++t) if (tl[t][i] > 0.0f) sum += tl[t][i] * exp(tm[t][i] - mx);
            jl[i] = sum;
        }
        for (uint i = 0; i < REP; ++i)
        {
            const float f = l[i] > 0.0f ? exp(m[i] - jm[i]) : 0.0f;
            for (uint e = 0; e < PER; ++e) to[sg][i][e0 + e] = o[i][e] * f;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (sg == 0)
            for (uint i = 0; i < REP; ++i)
                for (uint idx = lane; idx < HD; idx += 32)
                {
                    float sum = 0;
                    for (uint t = 0; t < SGS; ++t) sum += to[t][i][idx];
                    // L'écriture des parties, dans la zone de sortie.
                    out[(ulong(tg.x) * REP + i) * HD + idx] = sum;
                }
        return;
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) { s += m[i] + l[i]; for (uint e = 0; e < PER; ++e) s += o[i][e]; }
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

/*
    Le même noyau entier, le cache rangé en 4 bits (chantier du cache en 4 bits, étape 1, 2026-12-09) :
    une ligne tient HD/2 octets, deux valeurs par octet (la paire dans les 4 bits de poids faible,
    l'impaire dans les 4 de poids fort) et garde ses HD/32 échelles en demi-précision — 18 octets pour
    32 valeurs au lieu de 34, soit 53 %.  On ne mesure ici que le **débit** du motif : les produits
    scalaires prennent les requêtes dans l'ordre du tampon, donc le résultat n'est pas celui d'une vraie
    attention (il faudrait entrelacer les requêtes, ce que prepare_queries ferait sans rien coûter).  Le
    coût des lectures, du dépaquetage et des échelles, lui, est exact, et c'est ce qu'on cherche.
*/
template <uint REP, uint HD, uint SGS, uint VPF>
kernel void read_keys_full4(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint PER = HD / 32;      // valeurs prises par une voie dans une ligne de valeurs
    constexpr uint VB = PER / 2;       // ... soit VB octets en 4 bits (2 chez Qwen, 4 chez Gemma 3)
    constexpr uint ROW = HD / 2;       // octets d'une ligne
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);
    const uint per = a.per_group & 0x1fffffffu;
    const bool epilogue = (a.per_group & 0x40000000u) != 0;
    const bool paged = (a.per_group & 0x20000000u) != 0;
    const uint vshift = (a.per_group & 0x80000000u) != 0 ? a.rows / 2 : 0u;
    const uint p0 = (a.row0 + tg.x) * per;
    const uint p1 = min(a.rows, p0 + per);
    const uint e0 = lane * PER;
    float m[REP], l[REP], o[REP][PER];
    for (uint i = 0; i < REP; ++i)
    {
        m[i] = -INFINITY; l[i] = 0.0f;
        for (uint e = 0; e < PER; ++e) o[i][e] = 0.0f;
    }
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint n = min(32u, p1 - pb);
        const uint p = pb + lane;
        const bool ok = p < p1;
        float sc[REP];
        for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
        const uint pk_row = paged ? uint(table[p / a.positions]) * a.positions + p % a.positions : p;
        if (ok)
        {
            device const uchar* kr = ks + ulong(pk_row) * ROW;
            device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(pk_row) * (HD / 32) * 2);
            // Seize valeurs par tour, comme la version 8 bits : quatre registres float4 vivants.
            for (uint e = 0; e < HD; e += 16)
            {
                const float d = float(as_type<half>(kd[e / 32]));
                const uchar4 b = *(device const uchar4*)(kr + e / 2);
                float4 kv[4];
                kv[0] = d * (float4(b & uchar4(0x0f)) - 8.0f);
                kv[1] = d * (float4(b >> uchar4(4)) - 8.0f);
                for (uint i = 0; i < REP; ++i)
                {
                    threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                    sc[i] += dot(kv[0], qv[0]) + dot(kv[1], qv[1]);
                }
            }
        }
        float pk[REP];
        for (uint i = 0; i < REP; ++i)
        {
            const float mx = max(m[i], ok ? sc[i] : -INFINITY);
            const float f = m[i] == -INFINITY ? 0.0f : exp(m[i] - mx);
            pk[i] = ok ? exp(sc[i] - mx) : 0.0f;
            l[i] = l[i] * f + pk[i];
            m[i] = mx;
            for (uint e = 0; e < PER; ++e) o[i][e] *= f;
        }
        for (uint j0 = 0; j0 < n; j0 += VPF)
        {
            float vf[VPF][PER];
            for (uint u = 0; u < VPF; ++u)
            {
                const uint j = min(j0 + u, n - 1);
                uint row = (pb + j + vshift) % a.rows;
                if (paged) row = uint(table[row / a.positions]) * a.positions + row % a.positions;
                device const uchar* q4 = ks + ulong(row) * ROW + e0 / 2;
                const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
                    + ulong(row) * (HD / 32) * 2 + (e0 / 32) * 2)));
                // VB octets par voie : 2 chez Qwen (PER 4), 4 chez Gemma 3 (PER 8).
                for (uint b = 0; b < VB; b += 2)
                {
                    const uchar2 pr = *(device const uchar2*)(q4 + b);
                    vf[u][b * 2 + 0] = d * (float(pr.x & 0x0f) - 8.0f);
                    vf[u][b * 2 + 1] = d * (float(pr.x >> 4) - 8.0f);
                    vf[u][b * 2 + 2] = d * (float(pr.y & 0x0f) - 8.0f);
                    vf[u][b * 2 + 3] = d * (float(pr.y >> 4) - 8.0f);
                }
            }
            for (uint u = 0; u < VPF && j0 + u < n; ++u)
                for (uint i = 0; i < REP; ++i)
                {
                    const float w = simd_shuffle(pk[i], ushort(j0 + u));
                    for (uint e = 0; e < PER; ++e) o[i][e] += w * vf[u][e];
                }
        }
    }
    if (epilogue)
    {
        threadgroup float tm[SGS][REP], tl[SGS][REP], to[SGS][REP][HD];
        for (uint i = 0; i < REP; ++i)
            if (lane == 0) { tm[sg][i] = m[i]; tl[sg][i] = l[i]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        float jm[REP], jl[REP];
        for (uint i = 0; i < REP; ++i)
        {
            float mx = -INFINITY;
            for (uint t = 0; t < SGS; ++t) mx = max(mx, tm[t][i]);
            jm[i] = mx;
            float sum = 0;
            for (uint t = 0; t < SGS; ++t) if (tl[t][i] > 0.0f) sum += tl[t][i] * exp(tm[t][i] - mx);
            jl[i] = sum;
        }
        for (uint i = 0; i < REP; ++i)
        {
            const float f = l[i] > 0.0f ? exp(m[i] - jm[i]) : 0.0f;
            for (uint e = 0; e < PER; ++e) to[sg][i][e0 + e] = o[i][e] * f;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (sg == 0)
            for (uint i = 0; i < REP; ++i)
                for (uint idx = lane; idx < HD; idx += 32)
                {
                    float sum = 0;
                    for (uint t = 0; t < SGS; ++t) sum += to[t][i][idx];
                    out[(ulong(tg.x) * REP + i) * HD + idx] = sum + jl[i] * 0.0f;
                }
        return;
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) { s += m[i] + l[i]; for (uint e = 0; e < PER; ++e) s += o[i][e]; }
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

/*
    La tuile : un groupe qui sert TOK tokens au lieu d'un, donc REP x TOK requêtes pour **une** lecture du
    cache (chantier du partage, étape 1, 2026-12-09).  Ce noyau n'est pas une copie de read_keys_full à
    REP x TOK : il y ajoute les trois coûts que la courbe du partage ne contenait pas, et qui sont tout
    l'enjeu de la mesure —

      1. le **masque par token** : le token k d'une passe voit L + k positions, donc une borne par token au
         lieu d'une borne commune, testée à chaque position ;
      2. l'**adressage croisé des requêtes** : les REP x TOK lignes ne viennent plus d'une seule tête d'un
         seul token mais de TOK tokens, séparés par q_stride (4 096 flottants chez Qwen3-4B) ;
      3. la **dispersion des sorties** : chaque token écrit sa part des résultats à sa place.

    Le reste est identique à read_keys_full, pour que la comparaison porte sur ces trois coûts seuls.
*/
template <uint REP, uint HD, uint SGS, uint TOK>
kernel void read_keys_tile(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint PER = HD / 32;
    constexpr uint R2 = REP * TOK;          // requêtes servies par une lecture
    constexpr uint QSTRIDE = 4096;          // q_stride de Qwen3-4B : 32 têtes de 128 valeurs
    threadgroup float qs[R2 * HD];
    // Les requêtes des TOK tokens, à des adresses séparées par QSTRIDE flottants.
    for (uint idx = sg * 32 + lane; idx < R2 * HD; idx += SGS * 32)
    {
        const uint t = idx / (REP * HD), r = idx % (REP * HD);
        qs[idx] = qin[t * QSTRIDE + r];
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    const uint per = a.per_group & 0x1fffffffu;
    const bool epilogue = (a.per_group & 0x40000000u) != 0;
    const bool paged = (a.per_group & 0x20000000u) != 0;
    const uint vshift = (a.per_group & 0x80000000u) != 0 ? a.rows / 2 : 0u;
    const uint p0 = (a.row0 + tg.x) * per;
    const uint p1 = min(a.rows, p0 + per);
    const uint e0 = lane * PER;
    float m[R2], l[R2], o[R2][PER];
    for (uint i = 0; i < R2; ++i)
    {
        m[i] = -INFINITY; l[i] = 0.0f;
        for (uint e = 0; e < PER; ++e) o[i][e] = 0.0f;
    }
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint n = min(32u, p1 - pb);
        const uint p = pb + lane;
        const bool ok = p < p1;
        float sc[R2];
        for (uint i = 0; i < R2; ++i) sc[i] = 0.0f;
        const uint pk_row = paged ? uint(table[p / a.positions]) * a.positions + p % a.positions : p;
        if (ok)
        {
            device const uchar* kr = ks + ulong(pk_row) * HD;
            device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(pk_row) * (HD / 32) * 2);
            for (uint e = 0; e < HD; e += 16)
            {
                const float d = float(as_type<half>(kd[e / 32]));
                device const char4* k4 = (device const char4*)(kr + e);
                float4 kv[4];
                for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
                for (uint i = 0; i < R2; ++i)
                {
                    threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                    for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
                }
            }
        }
        float pk[R2];
        for (uint i = 0; i < R2; ++i)
        {
            // Le masque par token : le token i / REP voit p1 - (TOK - 1 - i / REP) positions.
            const uint t = i / REP;
            const bool seen = ok && p + (TOK - 1 - t) < p1;
            const float mx = max(m[i], seen ? sc[i] : -INFINITY);
            const float f = m[i] == -INFINITY ? 0.0f : exp(m[i] - mx);
            pk[i] = seen ? exp(sc[i] - mx) : 0.0f;
            l[i] = l[i] * f + pk[i];
            m[i] = mx;
            for (uint e = 0; e < PER; ++e) o[i][e] *= f;
        }
        for (uint j0 = 0; j0 < n; j0 += 2)
        {
            float vf[2][PER];
            for (uint u = 0; u < 2; ++u)
            {
                const uint j = min(j0 + u, n - 1);
                uint row = (pb + j + vshift) % a.rows;
                if (paged) row = uint(table[row / a.positions]) * a.positions + row % a.positions;
                device const uchar* q8 = ks + ulong(row) * HD + e0;
                const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
                    + ulong(row) * (HD / 32) * 2 + (e0 / 32) * 2)));
                for (uint e = 0; e < PER; e += 4)
                {
                    const float4 v = float4(*(device const char4*)(q8 + e));
                    vf[u][e] = d * v.x; vf[u][e + 1] = d * v.y; vf[u][e + 2] = d * v.z; vf[u][e + 3] = d * v.w;
                }
            }
            for (uint u = 0; u < 2 && j0 + u < n; ++u)
                for (uint i = 0; i < R2; ++i)
                {
                    const float w = simd_shuffle(pk[i], ushort(j0 + u));
                    for (uint e = 0; e < PER; ++e) o[i][e] += w * vf[u][e];
                }
        }
    }
    if (epilogue)
    {
        threadgroup float tm[SGS][R2], tl[SGS][R2], to[SGS][R2][HD];
        for (uint i = 0; i < R2; ++i)
            if (lane == 0) { tm[sg][i] = m[i]; tl[sg][i] = l[i]; }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        float jm[R2], jl[R2];
        for (uint i = 0; i < R2; ++i)
        {
            float mx = -INFINITY;
            for (uint t = 0; t < SGS; ++t) mx = max(mx, tm[t][i]);
            jm[i] = mx;
            float sum = 0;
            for (uint t = 0; t < SGS; ++t) if (tl[t][i] > 0.0f) sum += tl[t][i] * exp(tm[t][i] - mx);
            jl[i] = sum;
        }
        for (uint i = 0; i < R2; ++i)
        {
            const float f = l[i] > 0.0f ? exp(m[i] - jm[i]) : 0.0f;
            for (uint e = 0; e < PER; ++e) to[sg][i][e0 + e] = o[i][e] * f;
        }
        threadgroup_barrier(mem_flags::mem_threadgroup);
        if (sg == 0)
            for (uint i = 0; i < R2; ++i)
                for (uint idx = lane; idx < HD; idx += 32)
                {
                    float sum = 0;
                    for (uint t = 0; t < SGS; ++t) sum += to[t][i][idx];
                    // La dispersion des sorties : le token i / REP écrit à sa place.
                    const uint t2 = i / REP, r = i % REP;
                    out[((ulong(tg.x) * TOK + t2) * REP + r) * HD + idx] = sum + jl[i] * 0.0f;
                }
        return;
    }
    float s = 0;
    for (uint i = 0; i < R2; ++i) { s += m[i] + l[i]; for (uint e = 0; e < PER; ++e) s += o[i][e]; }
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

// Les valeurs seules, à granularité choisie.  BY = octets lus par voie et par tour : 4 reproduit
// load_row() du moteur (PER = HD/32 octets, soit 4 chez Qwen), 16 reproduit la largeur de la boucle des
// clés.  À 16 octets, HD/BY voies couvrent une ligne et 32/(HD/BY) lignes avancent de front ; la réunion
// finale des sous-groupes n'est pas faite ici (elle est hors boucle et ne change pas le temps mesuré) :
// ce noyau sert à comparer deux motifs de lecture, pas à produire un résultat juste.
template <uint REP, uint HD, uint SGS, uint BY>
kernel void read_vals(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint LPR = HD / BY;        // voies par ligne
    constexpr uint RPI = 32 / LPR;       // lignes de front
    const uint per = a.per_group & 0x1fffffffu;
    const uint p0 = tg.x * per;
    const uint p1 = min(a.rows, p0 + per);
    const uint mine = lane / LPR;              // la ligne de cette voie, dans le tour
    const uint e0 = (lane % LPR) * BY;         // sa tranche d'éléments
    float o[REP][BY];
    for (uint i = 0; i < REP; ++i) for (uint e = 0; e < BY; ++e) o[i][e] = 0.0f;
    for (uint pb = p0 + sg * RPI; pb < p1; pb += SGS * RPI)
    {
        const uint row = min(pb + mine, p1 - 1);
        device const uchar* q8 = ks + ulong(row) * HD + e0;
        const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
            + ulong(row) * (HD / 32) * 2 + (e0 / 32) * 2)));
        float vf[BY];
        for (uint e = 0; e < BY; e += 4)
        {
            const float4 v = float4(*(device const char4*)(q8 + e));
            vf[e] = d * v.x; vf[e + 1] = d * v.y; vf[e + 2] = d * v.z; vf[e + 3] = d * v.w;
        }
        for (uint i = 0; i < REP; ++i)
        {
            const float w = simd_shuffle(d, ushort((lane + i + 1) & 31));
            for (uint e = 0; e < BY; ++e) o[i][e] += w * vf[e];
        }
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) for (uint e = 0; e < BY; ++e) s += o[i][e];
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

// Pas 7 : le noyau scindé en deux passes, pour que chacune porte moins de registres.
//   scores_pass : les clés et le softmax en ligne (registres : sc, m, l), et il écrit les poids ;
//   values_pass : il relit les poids et accumule les valeurs (registres : o et vf).
// Le prix est un aller-retour en mémoire sur les poids : n x REP floats par partie, soit 4 Kio pour
// 64 Kio de cache lu.  Le gain espéré est l'occupation.
template <uint REP, uint HD, uint SGS>
kernel void scores_pass(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* w [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);
    const uint per = a.per_group & 0x1fffffffu;
    const uint p0 = tg.x * per;
    const uint p1 = min(a.rows, p0 + per);
    float m[REP], l[REP];
    for (uint i = 0; i < REP; ++i) { m[i] = -INFINITY; l[i] = 0.0f; }
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint p = pb + lane;
        if (p >= p1) continue;
        float sc[REP];
        for (uint i = 0; i < REP; ++i) sc[i] = 0.0f;
        const uint pr = uint(table[p / a.positions]) * a.positions + p % a.positions;
        device const uchar* kr = ks + ulong(pr) * HD;
        device const ushort* kd = (device const ushort*)(ks + a.scales + ulong(pr) * (HD / 32) * 2);
        for (uint e = 0; e < HD; e += 16)
        {
            const float d = float(as_type<half>(kd[e / 32]));
            device const char4* k4 = (device const char4*)(kr + e);
            float4 kv[4];
            for (uint u = 0; u < 4; ++u) kv[u] = d * float4(k4[u]);
            for (uint i = 0; i < REP; ++i)
            {
                threadgroup const float4* qv = (threadgroup const float4*)(qs + i * HD + e);
                for (uint u = 0; u < 4; ++u) sc[i] += dot(kv[u], qv[u]);
            }
        }
        for (uint i = 0; i < REP; ++i)
        {
            const float mx = max(m[i], sc[i]);
            const float f = m[i] == -INFINITY ? 0.0f : exp(m[i] - mx);
            const float e1 = exp(sc[i] - mx);
            l[i] = l[i] * f + e1;
            m[i] = mx;
            // Les poids, écrits pour la seconde passe : 32 positions x REP floats, à la file.
            w[ulong(p) * REP + i] = e1;
        }
    }
}

template <uint REP, uint HD, uint SGS>
kernel void values_pass(device const uchar* ks [[buffer(0)]], device const float* w [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    device const int* table [[buffer(4)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint PER = HD / 32;
    const uint per = a.per_group & 0x1fffffffu;
    const uint p0 = tg.x * per;
    const uint p1 = min(a.rows, p0 + per);
    const uint e0 = lane * PER;
    const uint vshift = a.rows / 2;
    float o[REP][PER];
    for (uint i = 0; i < REP; ++i) for (uint e = 0; e < PER; ++e) o[i][e] = 0.0f;
    for (uint pb = p0 + sg * 32; pb < p1; pb += SGS * 32)
    {
        const uint n = min(32u, p1 - pb);
        for (uint j = 0; j < n; ++j)
        {
            const uint row = (pb + j + vshift) % a.rows;
            const uint pr = uint(table[row / a.positions]) * a.positions + row % a.positions;
            device const uchar* q8 = ks + ulong(pr) * HD + e0;
            const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
                + ulong(pr) * (HD / 32) * 2 + (e0 / 32) * 2)));
            float vf[PER];
            for (uint e = 0; e < PER; e += 4)
            {
                const float4 v = float4(*(device const char4*)(q8 + e));
                vf[e] = d * v.x; vf[e + 1] = d * v.y; vf[e + 2] = d * v.z; vf[e + 3] = d * v.w;
            }
            for (uint i = 0; i < REP; ++i)
            {
                const float ww = w[ulong(pb + j) * REP + i];
                for (uint e = 0; e < PER; ++e) o[i][e] += ww * vf[e];
            }
        }
    }
    float s = 0;
    for (uint i = 0; i < REP; ++i) for (uint e = 0; e < PER; ++e) s += o[i][e];
    if (s == 1.2345678e30f) out[0] = s;   // garde-fou
}

#define ATT_PROBE(R, H, S) \
    template [[host_name("read_keys_" #R "_" #H "_" #S)]] kernel void read_keys<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint);
#define ATT_PROBE_SM(R, H, S) \
    template [[host_name("read_keys_sm_" #R "_" #H "_" #S)]] kernel void read_keys_sm<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint); \
    template [[host_name("read_keys_full_" #R "_" #H "_" #S "_4")]] kernel void read_keys_full<R, H, S, 4>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, device const int*, uint3, uint, uint); \
    template [[host_name("read_keys_full_" #R "_" #H "_" #S "_2")]] kernel void read_keys_full<R, H, S, 2>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, device const int*, uint3, uint, uint); \
    template [[host_name("read_keys_full_" #R "_" #H "_" #S "_8")]] kernel void read_keys_full<R, H, S, 8>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, device const int*, uint3, uint, uint); \
    template [[host_name("read_keys_full_" #R "_" #H "_" #S "_1")]] kernel void read_keys_full<R, H, S, 1>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, device const int*, uint3, uint, uint);
#define ATT_TILE(R, H, S, T) \
    template [[host_name("read_keys_tile_" #R "_" #H "_" #S "_" #T)]] kernel void read_keys_tile<R, H, S, T>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, device const int*, \
        uint3, uint, uint);
#define ATT_PROBE4(R, H, S) \
    template [[host_name("read_keys_full4_" #R "_" #H "_" #S "_4")]] kernel void read_keys_full4<R, H, S, 4>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, device const int*, \
        uint3, uint, uint); \
    template [[host_name("read_keys_full4_" #R "_" #H "_" #S "_2")]] kernel void read_keys_full4<R, H, S, 2>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, device const int*, \
        uint3, uint, uint);
#define ATT_PROBE_TG(R, H, S) \
    template [[host_name("read_keys_tg_" #R "_" #H "_" #S)]] kernel void read_keys_tg<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint);
ATT_TILE(4, 128, 4, 2)    // la tuile : 2 tokens par groupe, masque et adressage croisés compris
ATT_TILE(4, 128, 4, 1)    // la même, un seul token : le témoin
ATT_PROBE_SM(1, 128, 4)   // la courbe du partage : une requête de plus sur les mêmes octets
ATT_PROBE_SM(2, 128, 4)
ATT_PROBE_SM(8, 128, 4)
ATT_PROBE4(2, 256, 4)     // le même cache en 4 bits
ATT_PROBE4(4, 128, 4)
ATT_PROBE(2, 256, 4)      // Gemma 3 4B, comme le moteur
ATT_PROBE(2, 256, 2)      // le même à deux simdgroups, pour comparer à la version mémoire de groupe
ATT_PROBE(4, 128, 4)      // Qwen3-4B, comme le moteur
ATT_PROBE_TG(2, 256, 2)   // 2 x 32 x 256 = 16 Kio de clés en mémoire de groupe
ATT_PROBE_TG(4, 128, 4)   // 4 x 32 x 128 = 16 Kio
ATT_PROBE_SM(2, 256, 4)
ATT_PROBE_SM(4, 128, 4)
#define ATT_VALS(R, H, S, B) \
    template [[host_name("read_vals_" #R "_" #H "_" #S "_" #B)]] kernel void read_vals<R, H, S, B>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, \
        device const int*, uint3, uint, uint);
ATT_VALS(2, 256, 4, 8)
ATT_VALS(2, 256, 4, 16)
ATT_VALS(4, 128, 4, 4)
ATT_VALS(4, 128, 4, 16)
#define ATT_TWO(R, H, S) \
    template [[host_name("scores_pass_" #R "_" #H "_" #S)]] kernel void scores_pass<R, H, S>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, \
        device const int*, uint3, uint, uint); \
    template [[host_name("values_pass_" #R "_" #H "_" #S)]] kernel void values_pass<R, H, S>( \
        device const uchar*, device const float*, device float*, constant att_probe_args&, \
        device const int*, uint3, uint, uint);
ATT_TWO(2, 256, 4)
ATT_TWO(4, 128, 4)
