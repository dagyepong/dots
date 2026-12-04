// Blade Runner 2019 — Ghostty Neon Bloom Shader (Pass 2 of 2: Vertical + Moat + Composite)
//
// Paired with blade-runner-bloom-h.glsl for locked 120+ FPS separable bloom:
//   custom-shader = shaders/blade-runner-bloom-h.glsl
//   custom-shader = shaders/blade-runner-bloom-v.glsl
//   custom-shader-animation = false
//
// Integrates packed 2x2 alpha tiles vertically via 4-way quad-cooperative
// textureGather(..., 3) (max 6 fetches/lane @ 2x with precomputed Gaussian
// weights and zero classifyPixel calls in the outer blur), skips the moat on
// rows with no nearby glowing strokes, applies a symmetric 8-tap inner bilinear
// moat around glowing glyphs so letterforms stay razor sharp, and restores alpha = 1.0.
//
// Requires opaque Ghostty background (background-opacity = 1) and, on macOS,
// window-colorspace = display-p3 (default srgb remaps #141A28 in Display P3).
//
// Tuning:
//   BLOOM_SCALE = 1.0  for 2x Retina / HiDPI displays (default)
//   BLOOM_SCALE = 0.5  for 1x standard-DPI displays (match in both -h and -v)

#define BLOOM_SCALE 1.0

const float TWO_PI = 6.28318530718;

// BEGIN GENERATED PALETTE — do not edit by hand; run scripts/build.lua
// Primary Blade Runner canvas surfaces (used for strict theme-locking)
const vec3 BG0     = vec3(0.07843, 0.10196, 0.15686); // #141A28 editor background
const vec3 BG1     = vec3(0.10588, 0.13725, 0.20784); // #1B2335 cursorline / active line
const vec3 BG_DARK = vec3(0.06275, 0.08235, 0.12549); // #101520 statusline / dark panel
const vec3 BG0_LIN = vec3(0.006995, 0.010330, 0.021219); // #141A28 linear editor background
const vec3 BG1_LIN = vec3(0.010960, 0.016807, 0.035601); // #1B2335 linear cursorline / active line
const vec3 BG0_SQ  = BG0 * BG0;
const vec3 BG1_SQ  = BG1 * BG1;

// Tinted Blade Runner surfaces (excluded from glyph classification)
const vec3 TINTED_SURFS[14] = vec3[14](
    vec3(0.08235, 0.17647, 0.21569), // BG2         #152D37 inline code / subtle cyan tint
    vec3(0.08235, 0.14902, 0.19608), // BG_HEADING  #152632 markdown heading / info tint
    vec3(0.14510, 0.16471, 0.18824), // BG_REGEX    #252A30 regexp span tint
    vec3(0.08627, 0.19216, 0.22745), // BG_DIFF_ADD #16313A diff add / doc read
    vec3(0.20392, 0.09020, 0.18039), // BG_DIFF_DEL #34172E diff delete
    vec3(0.18824, 0.17647, 0.16863), // BG_DIFF_CHG #302D2B diff change
    vec3(0.09020, 0.25098, 0.27451), // BG_DIFF_WA  #174046 diff word add / DiffText
    vec3(0.29412, 0.08235, 0.19608), // BG_DIFF_WD  #4B1532 diff word delete
    vec3(0.18431, 0.07451, 0.19608), // BG_DIAG_ERR #2F1332 diagnostic error virtual text bg
    vec3(0.18431, 0.19608, 0.12549), // BG_DIAG_WRN #2F3220 diagnostic warning virtual text bg
    vec3(0.08627, 0.20000, 0.35686), // BG_SELECT   #16335B visual selection tint
    vec3(0.30980, 0.25882, 0.18039), // BG_SEARCH   #4F422E search highlight tint
    vec3(0.21569, 0.14118, 0.21569), // BG_DOC_WRT  #372437 LspReferenceWrite tint
    vec3(0.12941, 0.20784, 0.32549) // BG_MPAREN   #213553 MatchParen / active parameter tint
);

// Per-token bloom params: x=tol, y=gain/(2*pi*s^2), z=-0.5/s^2, w=moatK (folded at compile time)
const vec4 TOK_PARM[16] = vec4[16](
    vec4(0.048, 1.60 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), -0.5 / ((12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), 1.55), // C_TEAL
    vec4(0.048, 1.60 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), -0.5 / ((12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), 1.55), // C_GRN
    vec4(0.048, 1.55 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), -0.5 / ((12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE)), 1.55), // C_CYN
    vec4(0.048, 0.32 / (TWO_PI * (5.76 * BLOOM_SCALE) * (5.76 * BLOOM_SCALE)), -0.5 / ((5.76 * BLOOM_SCALE) * (5.76 * BLOOM_SCALE)), 1.45), // C_BLUE
    vec4(0.036, 1.05 / (TWO_PI * (10.80 * BLOOM_SCALE) * (10.80 * BLOOM_SCALE)), -0.5 / ((10.80 * BLOOM_SCALE) * (10.80 * BLOOM_SCALE)), 1.90), // C_YELLOW
    vec4(0.045, 0.85 / (TWO_PI * (10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE)), -0.5 / ((10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE)), 2.10), // C_GOLD
    vec4(0.045, 0.82 / (TWO_PI * (10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE)), -0.5 / ((10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE)), 2.10), // C_AMBER
    vec4(0.048, 1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.90), // C_CORAL
    vec4(0.048, 1.00 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), -0.5 / ((10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), 1.90), // C_WARN
    vec4(0.045, 1.15 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.85), // C_PINK
    vec4(0.045, 1.15 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.85), // C_BRTMAG
    vec4(0.048, 1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.90), // C_RED
    vec4(0.048, 1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.90), // C_ANSIRED
    vec4(0.026, 1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), -0.5 / ((11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE)), 1.90), // C_BRTRED
    vec4(0.048, 1.05 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), -0.5 / ((10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), 1.85), // C_CURSOR
    vec4(0.048, 1.05 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), -0.5 / ((10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE)), 1.85) // C_ERR
);

// Precomputed ray vectors (tgt - bg) and inverse squared length (zero runtime divisions)
const vec4 DS0[16] = vec4[16](
    vec4(0.368627, 0.803922, 0.643137, 0.836259),
    vec4(0.125490, 0.627451, 0.447059, 1.641217),
    vec4(0.047059, 0.682353, 0.658824, 1.108809),
    vec4(0.254902, 0.533333, 0.843137, 0.943129),
    vec4(0.917647, 0.874510, 0.439216, 0.555632),
    vec4(0.921569, 0.713725, 0.376471, 0.666479),
    vec4(0.862745, 0.588235, 0.094118, 0.909746),
    vec4(0.921569, 0.427451, 0.270588, 0.904796),
    vec4(0.843137, 0.172549, -0.078431, 1.339037),
    vec4(0.921569, 0.411765, 0.501961, 0.786904),
    vec4(0.921569, 0.431373, 0.549020, 0.748059),
    vec4(0.921569, 0.219608, 0.243137, 1.045334),
    vec4(0.870588, 0.039216, 0.203922, 1.248368),
    vec4(0.921569, 0.290196, 0.376471, 0.930031),
    vec4(0.921569, 0.054902, 0.282353, 1.072931),
    vec4(0.921569, -0.101961, 0.094118, 1.151354)
);
const vec4 DL0[16] = vec4[16](
    vec4(0.193710, 0.810227, 0.615394, 0.932226),
    vec4(0.035433, 0.521646, 0.340115, 2.570377),
    vec4(0.009596, 0.604752, 0.640738, 1.288058),
    vec4(0.104960, 0.393203, 0.975394, 0.895240),
    vec4(0.986021, 0.943099, 0.330704, 0.507347),
    vec4(0.993849, 0.654948, 0.259839, 0.673760),
    vec4(0.879662, 0.465975, 0.038385, 1.007648),
    vec4(0.993849, 0.269881, 0.158108, 0.921176),
    vec4(0.843137, 0.064960, -0.018454, 1.397740),
    vec4(0.993849, 0.253518, 0.409443, 0.819908),
    vec4(0.993849, 0.274048, 0.473664, 0.776883),
    vec4(0.993849, 0.093010, 0.135394, 0.985496),
    vec4(0.894487, 0.009535, 0.105559, 1.232529),
    vec4(0.993849, 0.143391, 0.259839, 0.929531),
    vec4(0.993849, 0.014210, 0.168304, 0.983997),
    vec4(0.993849, -0.010396, 0.038385, 1.010799)
);
const vec4 DS1[16] = vec4[16](
    vec4(0.341176, 0.768627, 0.592157, 0.945323),
    vec4(0.098039, 0.592157, 0.396078, 1.933714),
    vec4(0.019608, 0.647059, 0.607843, 1.268162),
    vec4(0.227451, 0.498039, 0.792157, 1.078412),
    vec4(0.890196, 0.839216, 0.388235, 0.606996),
    vec4(0.894118, 0.678431, 0.325490, 0.732247),
    vec4(0.835294, 0.552941, 0.043137, 0.994707),
    vec4(0.894118, 0.392157, 0.219608, 0.998541),
    vec4(0.815686, 0.137255, -0.129412, 1.426675),
    vec4(0.894118, 0.376471, 0.450980, 0.873698),
    vec4(0.894118, 0.396078, 0.498039, 0.830311),
    vec4(0.894118, 0.184314, 0.192157, 1.148973),
    vec4(0.843137, 0.003922, 0.152941, 1.361866),
    vec4(0.894118, 0.254902, 0.325490, 1.030540),
    vec4(0.894118, 0.019608, 0.231373, 1.171833),
    vec4(0.894118, -0.137255, 0.043137, 1.219295)
);
const vec4 DL1[16] = vec4[16](
    vec4(0.188651, 0.801784, 0.596801, 0.966540),
    vec4(0.030373, 0.513203, 0.321522, 2.719785),
    vec4(0.004537, 0.596309, 0.622145, 1.346493),
    vec4(0.099900, 0.384760, 0.956801, 0.931542),
    vec4(0.980961, 0.934656, 0.312111, 0.517256),
    vec4(0.988789, 0.646505, 0.241246, 0.687818),
    vec4(0.874602, 0.457532, 0.019792, 1.026003),
    vec4(0.988789, 0.261438, 0.139516, 0.938511),
    vec4(0.838078, 0.056517, -0.037047, 1.414546),
    vec4(0.988789, 0.245075, 0.390850, 0.839963),
    vec4(0.988789, 0.265606, 0.455071, 0.796597),
    vec4(0.988789, 0.084567, 0.116801, 1.001505),
    vec4(0.889427, 0.001092, 0.086967, 1.252121),
    vec4(0.988789, 0.134948, 0.241246, 0.948664),
    vec4(0.988789, 0.005767, 0.149712, 0.999850),
    vec4(0.988789, -0.018839, 0.019792, 1.022024)
);
const vec4 DLIN0[16] = vec4[16](
    vec4(0.161274, 0.788773, 0.582608, 1.012551),
    vec4(0.027344, 0.480691, 0.301924, 3.096265),
    vec4(0.007448, 0.567251, 0.609538, 1.442241),
    vec4(0.083846, 0.350977, 0.978781, 0.918926),
    vec4(0.984107, 0.936977, 0.292770, 0.517570),
    vec4(0.993005, 0.620427, 0.224982, 0.703430),
    vec4(0.864372, 0.423824, 0.030050, 1.077972),
    vec4(0.993005, 0.231951, 0.131707, 0.945889),
    vec4(0.823774, 0.050916, -0.014224, 1.467569),
    vec4(0.993005, 0.216636, 0.370353, 0.854591),
    vec4(0.993005, 0.235872, 0.435192, 0.812291),
    vec4(0.993005, 0.074046, 0.111649, 0.996009),
    vec4(0.880928, 0.007312, 0.085804, 1.276407),
    vec4(0.993005, 0.117108, 0.224982, 0.952028),
    vec4(0.993005, 0.010889, 0.140810, 0.994032),
    vec4(0.993005, -0.010330, 0.030050, 1.013102)
);
const vec4 DLIN1[16] = vec4[16](
    vec4(0.157309, 0.782295, 0.568226, 1.042087),
    vec4(0.023380, 0.474213, 0.287542, 3.245643),
    vec4(0.003484, 0.560773, 0.595156, 1.495463),
    vec4(0.079882, 0.344499, 0.964399, 0.947754),
    vec4(0.980142, 0.930499, 0.278387, 0.525208),
    vec4(0.989040, 0.613950, 0.210600, 0.714548),
    vec4(0.860407, 0.417346, 0.015668, 1.093226),
    vec4(0.989040, 0.225474, 0.117325, 0.958953),
    vec4(0.819810, 0.044439, -0.028606, 1.481742),
    vec4(0.989040, 0.210158, 0.355971, 0.870260),
    vec4(0.989040, 0.229394, 0.420810, 0.827882),
    vec4(0.989040, 0.067569, 0.097267, 1.007835),
    vec4(0.876963, 0.000835, 0.071422, 1.291713),
    vec4(0.989040, 0.110630, 0.210600, 0.966378),
    vec4(0.989040, 0.004412, 0.126428, 1.005830),
    vec4(0.989040, -0.016807, 0.015668, 1.021734)
);
// END GENERATED PALETTE

bool nearColor(vec3 a, vec3 b, float tol) {
    vec3 d = abs(a - b);
    return max(d.r, max(d.g, d.b)) < tol;
}

// Zero-pow IEC 61966-2-1 sRGB <-> linear (0/255 quantized byte error across all 256 levels)
vec3 linearToSrgb(vec3 c) {
    vec3 cl = clamp(c, 0.0, 1.0);
    vec3 s1 = sqrt(cl);
    vec3 s2 = sqrt(s1);
    vec3 s3 = sqrt(s2);
    vec3 hi = -0.0012559 + 0.6480199 * s1 + 0.7027361 * s2 - 0.3303434 * s3 - 0.0191994 * cl;
    return mix(cl * 12.92, hi, step(vec3(0.0031308), cl));
}

vec3 srgbToLinear(vec3 c) {
    vec3 cs = clamp(c, 0.0, 1.0);
    vec3 c2 = cs * cs;
    vec3 hi = 0.0007323 + 0.0411910 * cs + 0.3112810 * c2 + 0.6576056 * c2 * sqrt(cs) - 0.0107855 * c2 * cs;
    return mix(cs / 12.92, hi, step(vec3(0.04045), cs));
}

bool isBladeRunnerCanvas(vec3 c) {
    if (nearColor(c, BG0, 0.00025)) return true;
    return nearColor(c, BG1, 0.00025) || nearColor(c, BG_DARK, 0.00025);
}

bool isBladeRunnerCanvasLin(vec3 c) {
    if (max(c.r, max(c.g, c.b)) > 0.04) return false;
    vec3 s = linearToSrgb(c);
    if (nearColor(s, BG0, 0.0018)) return true;
    return nearColor(s, BG1, 0.0018) || nearColor(s, BG_DARK, 0.0018);
}

bool isBladeRunnerBg(vec3 c) {
    if (nearColor(c, BG0, 0.012)) return true;
    if (nearColor(c, BG1, 0.014)) return true;
    if (nearColor(c, BG_DARK, 0.012)) return true;
    if (max(c.r, max(c.g, c.b)) > 0.36) return false;
    for (int i = 0; i < 14; i++) {
        if (nearColor(c, TINTED_SURFS[i], 0.020)) return true;
    }
    return false;
}

// Fast algebraic dual-ray match against sRGB and gamma-2.0 linear blends (zero runtime divisions).
float matchRayAlg(vec3 dCol, float dLen2, vec3 dColSq, float dSqLen2, vec4 ds, vec4 dl, float tol, bool useLinRay) {
    float tol2 = tol * tol;
    float best2 = tol2;
    float bestCov = 0.0;

    float dps = dot(dCol, ds.xyz);
    float ts = dps * ds.w;
    if (ts > 0.03 && ts < 1.05) {
        float tc = min(ts, 1.0);
        float vv = (ts <= 1.0) ? max(dLen2 - ts * dps, 0.0) : dot(dCol - ds.xyz, dCol - ds.xyz);
        float dm = max(ts, 0.12);
        float dm2 = dm * dm;
        if (vv < best2 * dm2) {
            best2 = vv / dm2;
            bestCov = tc;
            if (best2 <= tol2 * 0.3025) return bestCov;
        }
    }

    if (useLinRay) {
        float dpl = dot(dColSq, dl.xyz);
        float tl = dpl * dl.w;
        if (tl > 0.02 && tl < 1.05) {
            float tc = min(tl, 1.0);
            float vv = (tl <= 1.0) ? max(dSqLen2 - tl * dpl, 0.0) : dot(dColSq - dl.xyz, dColSq - dl.xyz);
            float dm = max(tl, 0.10);
            float dm2 = dm * dm;
            if (vv < best2 * dm2) {
                best2 = vv / dm2;
                bestCov = sqrt(tc);
            }
        }
    }

    if (best2 >= tol2) return 0.0;
    return (1.0 - smoothstep(tol * 0.55, tol, sqrt(best2))) * bestCov;
}

int classifyPixel(vec3 col, bool useLinRay, out float outCov, out bool outBg1) {
    outCov = 0.0;
    outBg1 = false;

    vec3 d0 = col - BG0;
    float mx = max(d0.r, max(d0.g, d0.b));
    if (mx < 0.025) return -1;
    float mn = min(d0.r, min(d0.g, d0.b));
    if ((mx - mn) < 0.18 * mx) return -1;

    if (nearColor(col, BG1, 0.014)) return -1;
    if (max(col.r, max(col.g, col.b)) <= 0.36) {
        for (int i = 0; i < 14; i++) {
            if (nearColor(col, TINTED_SURFS[i], 0.020)) return -1;
        }
    }

    int k0, k1;
    if (d0.b > d0.r && d0.b > d0.g) {
        k0 = (d0.b > d0.g + 0.018 && d0.b > 0.08) ? 3 : 2;
        k1 = 4;
    } else if (d0.g >= d0.r - 0.015) {
        bool pureTeal = (d0.g > d0.r + 0.015 && d0.r < 0.65 * d0.g);
        k0 = 0;
        k1 = pureTeal ? 3 : 5;
    } else if (d0.g > d0.b + 0.01) {
        if (d0.r > 0.18 && d0.g > 0.56 * d0.r)      { k0 = 4; k1 = 7; }
        else if (d0.r > 0.18 && d0.g < 0.50 * d0.r) { k0 = 7; k1 = 9; }
        else                                         { k0 = 4; k1 = 9; }
    } else {
        k0 = (d0.g < d0.b - 0.010 && d0.r > 0.12) ? 9 : 7;
        k1 = 16;
    }

    vec3 colSq = useLinRay ? (col * col) : vec3(0.0);
    vec3 d0Sq = useLinRay ? (colSq - BG0_SQ) : vec3(0.0);
    float d0Len2 = dot(d0, d0);
    float d0SqLen2 = useLinRay ? dot(d0Sq, d0Sq) : 0.0;

    int bestIdx = -1;
    float bestCov = 0.0;
    for (int k = k0; k < k1; k++) {
        float m = matchRayAlg(d0, d0Len2, d0Sq, d0SqLen2, DS0[k], DL0[k], TOK_PARM[k].x, useLinRay);
        if (m > bestCov) {
            bestCov = m;
            bestIdx = k;
            if (m > 0.40) { outCov = bestCov; return bestIdx; }
        }
    }
    vec3 d1 = col - BG1;
    if (max(d1.r, max(d1.g, d1.b)) >= 0.020) {
        vec3 d1Sq = useLinRay ? (colSq - BG1_SQ) : vec3(0.0);
        float d1Len2 = dot(d1, d1);
        float d1SqLen2 = useLinRay ? dot(d1Sq, d1Sq) : 0.0;
        for (int k = k0; k < k1; k++) {
            float m = matchRayAlg(d1, d1Len2, d1Sq, d1SqLen2, DS1[k], DL1[k], TOK_PARM[k].x, useLinRay);
            if (m > bestCov) {
                bestCov = m;
                bestIdx = k;
                outBg1 = true;
                if (m > 0.40) break;
            }
        }
    }
    outCov = bestCov;
    return bestIdx;
}

int classifyMoat(vec3 sRaw, vec3 sSrgb, bool isLinear, out float cov) {
    bool isBg1;
    int idx = classifyPixel(sSrgb, isLinear, cov, isBg1);
    if (isLinear && idx >= 0 && cov > 0.001) {
        vec4 dlin = isBg1 ? DLIN1[idx] : DLIN0[idx];
        float linCov = clamp(dot(sRaw - (isBg1 ? BG1_LIN : BG0_LIN), dlin.xyz) * dlin.w, 0.0, 1.0);
        cov = min(cov, linCov);
    }
    return idx;
}

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

const float PACK_SCALE = 10.0;
const float INV_PACK   = 1.0 / PACK_SCALE;
const float SIGMA_V    = 11.10 * BLOOM_SCALE;
const float V_INV2S    = -0.5 / (SIGMA_V * SIGMA_V);

// Compile-time folded vertical Gaussian weights: 2 * INV_PACK * exp((2*m)^2 * V_INV2S)
const float VW_TAB[19] = float[19](
    2.0 * INV_PACK,
    2.0 * INV_PACK * exp(   4.0 * V_INV2S),
    2.0 * INV_PACK * exp(  16.0 * V_INV2S),
    2.0 * INV_PACK * exp(  36.0 * V_INV2S),
    2.0 * INV_PACK * exp(  64.0 * V_INV2S),
    2.0 * INV_PACK * exp( 100.0 * V_INV2S),
    2.0 * INV_PACK * exp( 144.0 * V_INV2S),
    2.0 * INV_PACK * exp( 196.0 * V_INV2S),
    2.0 * INV_PACK * exp( 256.0 * V_INV2S),
    2.0 * INV_PACK * exp( 324.0 * V_INV2S),
    2.0 * INV_PACK * exp( 400.0 * V_INV2S),
    2.0 * INV_PACK * exp( 484.0 * V_INV2S),
    2.0 * INV_PACK * exp( 576.0 * V_INV2S),
    2.0 * INV_PACK * exp( 676.0 * V_INV2S),
    2.0 * INV_PACK * exp( 784.0 * V_INV2S),
    2.0 * INV_PACK * exp( 900.0 * V_INV2S),
    2.0 * INV_PACK * exp(1024.0 * V_INV2S),
    2.0 * INV_PACK * exp(1156.0 * V_INV2S),
    2.0 * INV_PACK * exp(1296.0 * V_INV2S)
);

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec2 px = 1.0 / iResolution.xy;
    vec4 base = textureLod(iChannel0, uv, 0.0);
    if (min(iResolution.x, iResolution.y) < 2.0) {
        fragColor = base;
        return;
    }

    vec2 maxOrg = max(floor((iResolution.xy - 2.0) * 0.5) * 2.0, vec2(0.0));
    vec2 blockOrg = min(floor(fragCoord * 0.5) * 2.0, maxOrg);
    vec2 blockCenter = blockOrg + vec2(1.0, 1.0);

    // Detect fine quad derivatives & Y-derivative sign (uniform across all pixels)
    ivec2 sub = ivec2(mod(floor(fragCoord), 2.0));
    float dySign = dFdy(dFdx(float(sub.x * sub.y)));
    bool fineQuad = (abs(dySign) > 0.5) && (abs(dFdy(blockOrg.y)) < 0.5);

    // Strictly screen-uniform theme-lock & color-space check on texel-centered anchors.
    // Supports both sRGB (alpha-blending = native) and linear RGB (alpha-blending = linear /
    // linear-corrected on Linux OpenGL GL_SRGB8_ALPHA8 and macOS Metal bgra8unorm_srgb).
    // isBladeRunnerCanvas (tol 0.00025) and isBladeRunnerCanvasLin (sRGB-domain tol 0.0018)
    // are strictly disjoint across all 16.7M 24-bit colors, so a single fast-path fetch
    // at (4.5, 4.5) resolves 99.9% of frames in 1 texture tap on both pipelines.
    vec3 a0 = textureLod(iChannel0, vec2(4.5, 4.5) * px, 0.0).rgb;
    bool isLinear = isBladeRunnerCanvasLin(a0);
    bool isSrgb = !isLinear && isBladeRunnerCanvas(a0);
    if (!isLinear && !isSrgb) {
        vec2 p25 = floor(iResolution.xy * 0.25) + 0.5;
        vec2 p50 = floor(iResolution.xy * 0.50) + 0.5;
        vec2 p75 = floor(iResolution.xy * 0.75) + 0.5;
        vec3 a1 = textureLod(iChannel0, vec2(iResolution.x - 4.5, 4.5) * px, 0.0).rgb;
        vec3 a2 = textureLod(iChannel0, vec2(4.5, iResolution.y - 4.5) * px, 0.0).rgb;
        vec3 a3 = textureLod(iChannel0, vec2(iResolution.x - 4.5, iResolution.y - 4.5) * px, 0.0).rgb;
        vec3 a4 = textureLod(iChannel0, p50 * px, 0.0).rgb;
        vec3 a5 = textureLod(iChannel0, p25 * px, 0.0).rgb;
        vec3 a6 = textureLod(iChannel0, vec2(p75.x, p25.y) * px, 0.0).rgb;
        vec3 a7 = textureLod(iChannel0, vec2(p25.x, p75.y) * px, 0.0).rgb;
        vec3 a8 = textureLod(iChannel0, p75 * px, 0.0).rgb;
        isLinear = isBladeRunnerCanvasLin(a1) || isBladeRunnerCanvasLin(a2)
            || isBladeRunnerCanvasLin(a3) || isBladeRunnerCanvasLin(a4) || isBladeRunnerCanvasLin(a5)
            || isBladeRunnerCanvasLin(a6) || isBladeRunnerCanvasLin(a7) || isBladeRunnerCanvasLin(a8);
        isSrgb = !isLinear && (isBladeRunnerCanvas(a1) || isBladeRunnerCanvas(a2)
            || isBladeRunnerCanvas(a3) || isBladeRunnerCanvas(a4) || isBladeRunnerCanvas(a5)
            || isBladeRunnerCanvas(a6) || isBladeRunnerCanvas(a7) || isBladeRunnerCanvas(a8));
        if (!isLinear && !isSrgb) {
            fragColor = base;
            return;
        }
    }

    // 4-way quad-cooperative vertical Gaussian via textureGather(..., 3) (max 6 fetches/lane @ 2x!)
    // textureGather at blockCenter returns: .w=(0,0)=rq, .z=(1,0)=gq, .x=(0,1)=bq, .y=(1,1)=wq
    const int HALF_TAPS = (BLOOM_SCALE <= 0.55) ? 7 : ((BLOOM_SCALE <= 1.05) ? 11 : 17);
    int q = sub.y * 2 + sub.x;
    int lane = fineQuad ? q : sub.x;
    int stride = fineQuad ? 4 : 2;

    vec4 part = vec4(0.0);
    float nearPart = 0.0;
    float bxU = (blockOrg.x + 1.0) * px.x;

    for (int m = -HALF_TAPS + lane; m <= HALF_TAPS; m += stride) {
        float by = clamp(blockOrg.y + float(m) * 2.0, 0.0, maxOrg.y);
        vec4 g = textureGather(iChannel0, vec2(bxU, (by + 1.0) * px.y), 3);
        if (g.y > 0.0) {
            float vw = VW_TAB[abs(m)];
            vec4 sq = g * g;
            part += vec4(sq.w, sq.z, sq.x, sq.y) * vw;
            if (abs(m) <= 2) nearPart += g.y;
        }
    }

    vec4 total = -dFdx((sub.x == 0) ? part : -part);
    float nearTotal = -dFdx((sub.x == 0) ? nearPart : -nearPart);
    if (fineQuad) {
        total = (-dySign) * dFdy((sub.y == 0) ? total : -total);
        nearTotal = (-dySign) * dFdy((sub.y == 0) ? nearTotal : -nearTotal);
    }

    vec3 colAccum = total.rgb;
    float gainAccum = total.a;
    if (gainAccum <= 0.0005) {
        fragColor = vec4(base.rgb, 1.0);
        return;
    }

    vec3 baseSrgb = isLinear ? linearToSrgb(base.rgb) : base.rgb;
    bool baseIsBg = isBladeRunnerBg(baseSrgb);
    bool onSurface = baseIsBg;
    if (!onSurface) {
        vec3 s0 = textureLod(iChannel0, uv + vec2( 6.0,  6.0) * px, 0.0).rgb;
        vec3 s1 = textureLod(iChannel0, uv + vec2(-6.0,  6.0) * px, 0.0).rgb;
        vec3 s2 = textureLod(iChannel0, uv + vec2( 6.0, -6.0) * px, 0.0).rgb;
        vec3 s3 = textureLod(iChannel0, uv + vec2(-6.0, -6.0) * px, 0.0).rgb;
        if (isLinear) {
            s0 = linearToSrgb(s0); s1 = linearToSrgb(s1);
            s2 = linearToSrgb(s2); s3 = linearToSrgb(s3);
        }
        onSurface = isBladeRunnerBg(s0) || isBladeRunnerBg(s1) || isBladeRunnerBg(s2) || isBladeRunnerBg(s3);
    }
    if (!onSurface) {
        fragColor = vec4(base.rgb, 1.0);
        return;
    }

    // Exact foreground core coverage at current pixel so crisp glyph cores never wash out
    float baseCore = 0.0;
    if (!baseIsBg) {
        vec3 d1b = baseSrgb - BG1;
        vec3 d0b = baseSrgb - BG0;
        vec3 bgRef = (dot(d1b, d1b) < dot(d0b, d0b)) ? BG1 : BG0;
        vec3 baseDelta = max(baseSrgb - bgRef, vec3(0.0));
        baseCore = clamp(max(baseDelta.r, max(baseDelta.g, baseDelta.b)) / 0.85, 0.0, 1.0);
        if (baseCore >= 0.98) {
            fragColor = vec4(base.rgb, 1.0);
            return;
        }
    }

    // Exact-coverage inner moat (skipped mathematically when no glowing stroke is within +/-4px vertically)
    float moatSuppress = 1.0;
    if (nearTotal > 0.0) {
        const float MOAT_SIGMA = 1.90 * BLOOM_SCALE;
        const float MOAT_INV2S = 1.0 / (2.0 * MOAT_SIGMA * MOAT_SIGMA);
        float moatSum = 0.0, moatNorm = 0.0, moatKAcc = 0.0;

        if (BLOOM_SCALE <= 0.55) {
            for (int my = -2; my <= 2; my++) {
                for (int mx = -2; mx <= 2; mx++) {
                    float r2 = float(mx * mx + my * my);
                    if (r2 > 4.5) continue;
                    float mw = exp(-r2 * MOAT_INV2S);
                    moatNorm += mw;
                    vec3 sRaw, sSrgb;
                    if (mx == 0 && my == 0) {
                        if (baseIsBg) continue;
                        sRaw = base.rgb;
                        sSrgb = baseSrgb;
                    } else {
                        sRaw = textureLod(iChannel0, uv + vec2(float(mx), float(my)) * px, 0.0).rgb;
                        if (isLinear) {
                            vec3 dl0 = sRaw - BG0_LIN;
                            if (max(dl0.r, max(dl0.g, dl0.b)) < 0.0025) continue;
                        }
                        sSrgb = isLinear ? linearToSrgb(sRaw) : sRaw;
                    }
                    float cov;
                    int idx = classifyMoat(sRaw, sSrgb, isLinear, cov);
                    if (idx >= 0 && cov > 0.001) {
                        float wc = cov * mw;
                        moatSum += wc;
                        moatKAcc += wc * TOK_PARM[idx].w;
                    }
                }
            }
        } else {
            // Symmetric 8-tap bilinear moat + cached center covers all 25 pixels of [-2,+2]x[-2,+2]
            const float MW1 = 2.0 * exp(-2.25 * MOAT_INV2S);
            const float MW2 = 4.0 * exp(-4.50 * MOAT_INV2S);
            moatNorm = 1.0 + 4.0 * (MW1 + MW2);
            if (!baseIsBg) {
                float cov;
                int idx = classifyMoat(base.rgb, baseSrgb, isLinear, cov);
                if (idx >= 0 && cov > 0.001) {
                    moatSum += cov;
                    moatKAcc += cov * TOK_PARM[idx].w;
                }
            }
            const vec3 MOAT_8[8] = vec3[8](
                vec3(-1.5,  0.0, MW1), vec3( 1.5,  0.0, MW1),
                vec3( 0.0, -1.5, MW1), vec3( 0.0,  1.5, MW1),
                vec3(-1.5, -1.5, MW2), vec3( 1.5, -1.5, MW2),
                vec3(-1.5,  1.5, MW2), vec3( 1.5,  1.5, MW2)
            );
            for (int i = 0; i < 8; i++) {
                vec3 mt = MOAT_8[i];
                vec3 sRaw = textureLod(iChannel0, uv + mt.xy * px, 0.0).rgb;
                if (isLinear) {
                    vec3 dl0 = sRaw - BG0_LIN;
                    if (max(dl0.r, max(dl0.g, dl0.b)) < 0.0025) continue;
                }
                vec3 sSrgb = isLinear ? linearToSrgb(sRaw) : sRaw;
                float cov;
                int idx = classifyMoat(sRaw, sSrgb, isLinear, cov);
                if (idx >= 0 && cov > 0.001) {
                    float wc = cov * mt.z;
                    moatSum += wc;
                    moatKAcc += wc * TOK_PARM[idx].w;
                }
            }
        }

        float moatDensity = moatSum / moatNorm;
        float avgMoatK = (moatSum > 0.001) ? (moatKAcc / moatSum) : 1.75;
        moatSuppress = 1.0 - clamp(moatDensity * avgMoatK, 0.0, 0.90);
    }

    vec3 haloColor = colAccum / max(gainAccum, 1e-5);
    float haloAlpha = clamp(gainAccum * moatSuppress, 0.0, 0.36);

    // Subtle IGN dither (+/- 0.5/255) in sRGB space eliminates 8-bit banding in the dark glow tail
    float dither = (ign(fragCoord) - 0.5) / 255.0;
    vec3 outRgb = mix(baseSrgb, haloColor, haloAlpha * (1.0 - baseCore));
    outRgb += vec3(dither) * step(0.003, haloAlpha);
    outRgb = clamp(outRgb, 0.0, 1.0);
    fragColor = vec4(isLinear ? srgbToLinear(outRgb) : outRgb, 1.0);
}
