// Blade Runner 2019 — Ghostty Neon Bloom Shader (Pass 1 of 2: Horizontal)
//
// Paired with blade-runner-bloom-v.glsl for locked 120+ FPS separable bloom:
//   custom-shader = shaders/blade-runner-bloom-h.glsl
//   custom-shader = shaders/blade-runner-bloom-v.glsl
//   custom-shader-animation = false
//
// Preserves full-resolution terminal text untouched in fragColor.rgb and packs
// the half-resolution horizontal Gaussian bloom (colH.rgb + gainH) into 2x2
// alpha tiles using sqrt() encoding for banding-free dark tails. Each 2x2 pixel
// quad cooperates via dFdx/dFdy (4-way on fine-derivative GPUs, automatic 2-way
// fallback on coarse GPUs) so every fragment evaluates at most 6 horizontal taps.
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

// Glowing Blade Runner tokens ordered by RGB hue sector relative to BG0:
// [0..2] Teal/Green/Cyan, [3] Blue, [4..6] Yellow/Gold/Amber, [7..8] Coral/Warn, [9..15] Pink/Red/Magenta
const vec3 TOK_RGB[16] = vec3[16](
    vec3(0.44706, 0.90588, 0.80000), // C_TEAL    #72E7CC functions / methods / headings (Widest 490)
    vec3(0.20392, 0.72941, 0.60392), // C_GRN     #34BA9A ANSI green (Widest 490)
    vec3(0.12549, 0.78431, 0.81569), // C_CYN     #20C8D0 ANSI cyan (Widest 490)
    vec3(0.33333, 0.63529, 1.00000), // C_BLUE    #55A2FF operators / brackets (Shimmer 460)
    vec3(0.99608, 0.97647, 0.59608), // C_YELLOW  #FEF998 builtins / booleans / attributes / escapes (Strong 475)
    vec3(1.00000, 0.81569, 0.53333), // C_GOLD    #FFD088 types / interfaces (Balanced 470)
    vec3(0.94118, 0.69020, 0.25098), // C_AMBER   #F0B040 ANSI yellow / active line nr (Balanced 470)
    vec3(1.00000, 0.52941, 0.42745), // C_CORAL   #FF876D built-in types / bold (Strong 475)
    vec3(0.92157, 0.27451, 0.07843), // C_WARN    #EB4614 diagnostic warning (Strong 475)
    vec3(1.00000, 0.51373, 0.65882), // C_PINK    #FF83A8 keywords (Strong 475)
    vec3(1.00000, 0.53333, 0.70588), // C_BRTMAG  #FF88B4 ANSI bright magenta (Strong 475)
    vec3(1.00000, 0.32157, 0.40000), // C_RED     #FF5266 numbers / italic / crimson (Strong 475)
    vec3(0.94902, 0.14118, 0.36078), // C_ANSIRED #F2245C ANSI red (Strong 475)
    vec3(1.00000, 0.39216, 0.53333), // C_BRTRED  #FF6488 ANSI bright red (Strong 475; tol=0.026 keeps #FF6090 crisp)
    vec3(1.00000, 0.15686, 0.43922), // C_CURSOR  #FF2870 cursor / ANSI magenta (Strong 475)
    vec3(1.00000, 0.00000, 0.25098) // C_ERR     #FF0040 diagnostic error (Strong 475)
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

// Precomputed horizontal pass weight: 2 * gain/(2*pi*s^2) * (s / SIGMA_V), folded at compile time
const float TOK_HGAIN[16] = float[16](
    2.0 * (1.60 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE))) * (12.00 / 11.10), // C_TEAL
    2.0 * (1.60 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE))) * (12.00 / 11.10), // C_GRN
    2.0 * (1.55 / (TWO_PI * (12.00 * BLOOM_SCALE) * (12.00 * BLOOM_SCALE))) * (12.00 / 11.10), // C_CYN
    2.0 * (0.32 / (TWO_PI * (5.76 * BLOOM_SCALE) * (5.76 * BLOOM_SCALE))) * (5.76 / 11.10), // C_BLUE
    2.0 * (1.05 / (TWO_PI * (10.80 * BLOOM_SCALE) * (10.80 * BLOOM_SCALE))) * (10.80 / 11.10), // C_YELLOW
    2.0 * (0.85 / (TWO_PI * (10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE))) * (10.08 / 11.10), // C_GOLD
    2.0 * (0.82 / (TWO_PI * (10.08 * BLOOM_SCALE) * (10.08 * BLOOM_SCALE))) * (10.08 / 11.10), // C_AMBER
    2.0 * (1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_CORAL
    2.0 * (1.00 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE))) * (10.50 / 11.10), // C_WARN
    2.0 * (1.15 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_PINK
    2.0 * (1.15 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_BRTMAG
    2.0 * (1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_RED
    2.0 * (1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_ANSIRED
    2.0 * (1.10 / (TWO_PI * (11.04 * BLOOM_SCALE) * (11.04 * BLOOM_SCALE))) * (11.04 / 11.10), // C_BRTRED
    2.0 * (1.05 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE))) * (10.50 / 11.10), // C_CURSOR
    2.0 * (1.05 / (TWO_PI * (10.50 * BLOOM_SCALE) * (10.50 * BLOOM_SCALE))) * (10.50 / 11.10) // C_ERR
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

// Zero-pow IEC 61966-2-1 linear -> sRGB (0/255 quantized byte error across all 256 levels)
vec3 linearToSrgb(vec3 c) {
    vec3 cl = clamp(c, 0.0, 1.0);
    vec3 s1 = sqrt(cl);
    vec3 s2 = sqrt(s1);
    vec3 s3 = sqrt(s2);
    vec3 hi = -0.0012559 + 0.6480199 * s1 + 0.7027361 * s2 - 0.3303434 * s3 - 0.0191994 * cl;
    return mix(cl * 12.92, hi, step(vec3(0.0031308), cl));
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

// Fast algebraic ray match against both sRGB and gamma-2.0 linear blends (zero runtime divisions).
// dLen2 = dot(dCol, dCol) and dSqLen2 = dot(dColSq, dColSq) are computed once per pixel.
float matchRayAlg(vec3 dCol, float dLen2, vec3 dColSq, float dSqLen2, vec4 ds, vec4 dl, float tol) {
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

    if (best2 >= tol2) return 0.0;
    return (1.0 - smoothstep(tol * 0.55, tol, sqrt(best2))) * bestCov;
}

int classifyPixel(vec3 col, out float outCov, out bool outBg1) {
    outCov = 0.0;
    outBg1 = false;

    // Fast reject: background, near-neutral grays/white text (#E8EEF5, #606870)
    vec3 d0 = col - BG0;
    float mx = max(d0.r, max(d0.g, d0.b));
    if (mx < 0.025) return -1;
    float mn = min(d0.r, min(d0.g, d0.b));
    if ((mx - mn) < 0.18 * mx) return -1;

    // Reject CursorLine & tinted UI/diff surfaces (all have max channel <= 0.36)
    if (nearColor(col, BG1, 0.014)) return -1;
    if (max(col.r, max(col.g, col.b)) <= 0.36) {
        for (int i = 0; i < 14; i++) {
            if (nearColor(col, TINTED_SURFS[i], 0.020)) return -1;
        }
    }

    // Hue-sector dispatch narrows 16 tokens down to 1-7 candidates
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

    vec3 colSq = col * col;
    vec3 d0Sq = colSq - BG0_SQ;
    float d0Len2 = dot(d0, d0);
    float d0SqLen2 = dot(d0Sq, d0Sq);

    int bestIdx = -1;
    float bestCov = 0.0;
    for (int k = k0; k < k1; k++) {
        float m = matchRayAlg(d0, d0Len2, d0Sq, d0SqLen2, DS0[k], DL0[k], TOK_PARM[k].x);
        if (m > bestCov) {
            bestCov = m;
            bestIdx = k;
            if (m > 0.40) { outCov = bestCov; return bestIdx; }
        }
    }
    vec3 d1 = col - BG1;
    if (max(d1.r, max(d1.g, d1.b)) >= 0.020) {
        vec3 d1Sq = colSq - BG1_SQ;
        float d1Len2 = dot(d1, d1);
        float d1SqLen2 = dot(d1Sq, d1Sq);
        for (int k = k0; k < k1; k++) {
            float m = matchRayAlg(d1, d1Len2, d1Sq, d1SqLen2, DS1[k], DL1[k], TOK_PARM[k].x);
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

const float PACK_SCALE = 10.0;

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv = fragCoord / iResolution.xy;
    vec2 px = 1.0 / iResolution.xy;
    vec4 base = textureLod(iChannel0, uv, 0.0);
    if (min(iResolution.x, iResolution.y) < 2.0) {
        fragColor = base;
        return;
    }

    // Compute 2x2 block origin (clamped on odd viewports so edge blocks stay complete)
    vec2 maxOrg = max(floor((iResolution.xy - 2.0) * 0.5) * 2.0, vec2(0.0));
    vec2 blockOrg = min(floor(fragCoord * 0.5) * 2.0, maxOrg);
    vec2 blockCenter = blockOrg + vec2(1.0, 1.0);

    // Detect fine quad derivatives & Y-derivative sign (uniform across all pixels;
    // handles OpenGL, Vulkan, Metal/SPIRV-Cross Y-flip, and coarse-GPU 2-way fallback)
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

    // 4-way quad-cooperative horizontal Gaussian (23 taps @ 2x -> max 6 iterations/lane!)
    const int HALF_TAPS = (BLOOM_SCALE <= 0.55) ? 7 : ((BLOOM_SCALE <= 1.05) ? 11 : 17);
    int q = sub.y * 2 + sub.x;
    int lane = fineQuad ? q : sub.x;
    int stride = fineQuad ? 4 : 2;

    vec3 colH = vec3(0.0);
    float gainH = 0.0;

    for (int k = -HALF_TAPS + lane; k <= HALF_TAPS; k += stride) {
        float dx = float(k) * 2.0;
        vec3 sRaw = textureLod(iChannel0, (blockCenter + vec2(dx, 0.0)) * px, 0.0).rgb;
        if (isLinear) {
            vec3 dl0 = sRaw - BG0_LIN;
            if (max(dl0.r, max(dl0.g, dl0.b)) < 0.0025) continue;
        }
        vec3 s = isLinear ? linearToSrgb(sRaw) : sRaw;
        float cov;
        bool isBg1;
        int idx = classifyPixel(s, cov, isBg1);
        if (idx >= 0 && cov > 0.001) {
            // In linear sRGB-FBO mode, hardware 2x2 bilinear filtering averages in linear light,
            // so project sRaw onto precomputed DLIN0/DLIN1 (zero runtime divisions) for exact area.
            if (isLinear) {
                vec4 dlin = isBg1 ? DLIN1[idx] : DLIN0[idx];
                float linCov = clamp(dot(sRaw - (isBg1 ? BG1_LIN : BG0_LIN), dlin.xyz) * dlin.w, 0.0, 1.0);
                cov = min(cov, linCov);
            }
            float w = cov * TOK_HGAIN[idx] * exp(dx * dx * TOK_PARM[idx].z);
            colH += TOK_RGB[idx] * w;
            gainH += w;
        }
    }

    // Sum partial results across the 2x2 quad in 1-2 derivative instructions
    vec4 partial = vec4(colH, gainH);
    vec4 total = -dFdx((sub.x == 0) ? partial : -partial);
    if (fineQuad) {
        total = (-dySign) * dFdy((sub.y == 0) ? total : -total);
    }

    // Pack R, G, B, gain into the 4 alpha slots of the 2x2 block using sqrt() encoding
    float val = (q == 0) ? total.r : ((q == 1) ? total.g : ((q == 2) ? total.b : total.a));
    float enc = sqrt(clamp(val * PACK_SCALE, 0.0, 1.0));
    fragColor = vec4(base.rgb, enc);
}
