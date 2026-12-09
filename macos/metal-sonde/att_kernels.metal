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
    uint per_group;   // lignes confiées à un groupe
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
template <uint REP, uint HD, uint SGS>
kernel void read_keys_full(device const uchar* ks [[buffer(0)]], device const float* qin [[buffer(1)]],
    device float* out [[buffer(2)]], constant att_probe_args& a [[buffer(3)]],
    uint3 tg [[threadgroup_position_in_grid]], uint sg [[simdgroup_index_in_threadgroup]],
    uint lane [[thread_index_in_simdgroup]])
{
    constexpr uint PER = HD / 32;
    threadgroup float qs[REP * HD];
    for (uint idx = sg * 32 + lane; idx < REP * HD; idx += SGS * 32) qs[idx] = qin[idx];
    threadgroup_barrier(mem_flags::mem_threadgroup);
    // Bit 31 de per_group : les valeurs se lisent dans l'autre moitié du tampon, comme le slab séparé
    // du moteur, au lieu des mêmes lignes que les clés (où le cache les sert gratuitement).
    const uint per = a.per_group & 0x3fffffffu;
    const bool epilogue = (a.per_group & 0x40000000u) != 0;
    const uint vshift = (a.per_group & 0x80000000u) != 0 ? a.rows / 2 : 0u;
    const uint p0 = tg.x * per;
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
        if (ok)
        {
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
        for (uint j0 = 0; j0 < n; j0 += 4)
        {
            float vf[4][PER];
            for (uint u = 0; u < 4; ++u)
            {
                const uint j = min(j0 + u, n - 1);
                const uint row = (pb + j + vshift) % a.rows;
                device const uchar* q8 = ks + ulong(row) * HD + e0;
                const float d = float(as_type<half>(*(device const ushort*)(ks + a.scales
                    + ulong(row) * (HD / 32) * 2 + (e0 / 32) * 2)));
                for (uint e = 0; e < PER; e += 4)
                {
                    const float4 v = float4(*(device const char4*)(q8 + e));
                    vf[u][e] = d * v.x; vf[u][e + 1] = d * v.y; vf[u][e + 2] = d * v.z; vf[u][e + 3] = d * v.w;
                }
            }
            for (uint u = 0; u < 4 && j0 + u < n; ++u)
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

#define ATT_PROBE(R, H, S) \
    template [[host_name("read_keys_" #R "_" #H "_" #S)]] kernel void read_keys<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint);
#define ATT_PROBE_SM(R, H, S) \
    template [[host_name("read_keys_sm_" #R "_" #H "_" #S)]] kernel void read_keys_sm<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint); \
    template [[host_name("read_keys_full_" #R "_" #H "_" #S)]] kernel void read_keys_full<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint);
#define ATT_PROBE_TG(R, H, S) \
    template [[host_name("read_keys_tg_" #R "_" #H "_" #S)]] kernel void read_keys_tg<R, H, S>(device const uchar*, \
        device const float*, device float*, constant att_probe_args&, uint3, uint, uint);
ATT_PROBE(2, 256, 4)      // Gemma 3 4B, comme le moteur
ATT_PROBE(2, 256, 2)      // le même à deux simdgroups, pour comparer à la version mémoire de groupe
ATT_PROBE(4, 128, 4)      // Qwen3-4B, comme le moteur
ATT_PROBE_TG(2, 256, 2)   // 2 x 32 x 256 = 16 Kio de clés en mémoire de groupe
ATT_PROBE_TG(4, 128, 4)   // 4 x 32 x 128 = 16 Kio
ATT_PROBE_SM(2, 256, 4)
ATT_PROBE_SM(4, 128, 4)
