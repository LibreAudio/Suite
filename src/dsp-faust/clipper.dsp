// -*-Faust-*-

declare author "Klaus Scheuermann";
declare description "Oversampled stereo clipper";
declare license "GPL-3.0-or-later";
declare name "Clipper";
declare unique_id "LAcl";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// number of channels. The mid/side path below assumes exactly 2.
Nch = 2;

//======================= oversampling =======================
//
// Faust is single-rate, so the L-times oversampled signal is carried as L
// parallel streams that each tick once per host sample -- the polyphase
// decomposition of the interpolator, written out longhand:
//
//   up:    u_p[k] = sum_i h[iL+p] x[k-i]                          p = 0..L-1
//   down:  y[k]   = sum_i d[iL] v_0[k-i]
//                 + sum_{j=1..L-1} sum_i d[iL+L-j] v_j[k-i-1]     d = h/L
//
// Clipping is memoryless, so clipping each stream equals clipping the
// interleaved L*fs waveform.
//
// h is a Kaiser lowpass (beta 8.68) at the host Nyquist, N = 40L+1, so every
// factor has the same 40-sample host-rate delay (click-free switching,
// constant latency). All four factors run all the time. Only the selected
// clipping curve is evaluated (selectn compiles to a ternary).

OSTAPS  = 40;   // taps per phase; also the oversampler's host-rate latency
OSDELAY = 20;   // phase 0 is an exact pure delay of OSTAPS/2 samples

// Phase 0 is a pure delay (h[c + kL] = 0 for k != 0); the other phases are
// normalised to unity DC gain. Tables are looked up as hp(L, phase) because a
// pattern-matched list cannot be passed as an argument.
up(L)   = _ <: (@(OSDELAY), par(p, L - 1, fi.fir(hp(L, p + 1))));
down(L) = (@(OSDELAY), par(j, L - 1, fi.fir(hp(L, L - 1 - j)) : mem)) :> /(L);

// L and R are upsampled independently, then the phases are re-paired so each
// (L_p, R_p) subsample pair reaches the linked clipper together.
lace(L)   = route(2 * L, 2 * L, par(p, L, (p + 1, 2 * p + 1, L + p + 1, 2 * p + 2)));
unlace(L) = route(2 * L, 2 * L, par(p, L, (2 * p + 1, p + 1, 2 * p + 2, L + p + 1)));

osClip(L) = (up(L), up(L))
          : lace(L)
          : par(p, L, clipPair)
          : unlace(L)
          : (down(L), down(L));

// The un-oversampled branch is padded to the same latency as the other three.
noClip = clipPair : par(i, Nch, @(OSTAPS));

// All four factors run; the menu picks one. Left candidates are gathered into
// slots 1..4 and right into 5..8 so one selectn can serve each channel.
clipSelect = _, _ <: (noClip, osClip(2), osClip(4), osClip(8))
           : route(8, 8, par(k, 4, (2 * k + 1, k + 1, 2 * k + 2, k + 5)))
           : (ba.selectn(4, osFactor), ba.selectn(4, osFactor));

//======================= clipping curves =======================
//
// Nine sigmoids from LSP's dspu::sigmoid (lsp-dsp-units, misc/sigmoid.h,
// GPL/LGPL-3) in LSP's relative order, plus Cubic. Logistic (= Tanh) and
// Gudermannian (~ Circle) are not included.
//
// LSP's contract is odd, f(0) = 0, f'(0) = 1, |f| <= 1; three curves have a
// slope above 1 at 0:
//
//                    f(1)   slope at 0   saturates
//   Hard            1.000     1.000      at x = 1
//   Quadratic       0.750     1.000      at x = 2
//   Sine            0.841     1.000      at x = pi/2
//   Arctan          0.639     1.000      asymptotic, 0.980 at x = 8
//   Tanh            0.762     1.000      asymptotic
//   Error           0.805     1.129      at x = 2.61
//   Smoothstep      0.884     1.061      at x = sqrt(2)
//   Smootherstep    0.855     1.058      at x = sqrt(pi)
//   Circle          0.707     1.000      asymptotic, 0.999 at x = 8
//   Cubic           0.852     1.000      at x = 1.5
//
// Error (+1.05 dB), Smoothstep (+0.51) and Smootherstep (+0.49) are louder at
// low level, kept as LSP has them. Error uses LSP's A&S 7.1.26 variant (t from
// x, exponential from sqrt(pi)/2*x), up to 2.5e-2 off a true erf.

CUBLIM  = 1.5;                  // where the cubic goes tangent to +/-1
CUBK    = 4.0 / 27.0;           // makes it do so exactly
SQ1_2   = 0.707106781186548;    // 1/sqrt(2)      -- smoothstep input scale
INVSQPI = 0.564189583547756;    // 1/sqrt(pi)     -- smootherstep input scale
ERFN    = 0.886226925452758;    // sqrt(pi)/2     -- LSP's nx scale
ERFP    = 0.3275911;            // A&S 7.1.26 coefficients
ERFA1   = 0.254829592;
ERFA2   = 0 - 0.284496736;
ERFA3   = 1.421413741;
ERFA4   = 0 - 1.453152027;
ERFA5   = 1.061405429;

clamp1(x)  = max(0 - 1.0, min(1.0, x));

cHard(x)   = clamp1(x);

// sign folded into |c|
cQuad(x)   = c * (1.0 - 0.25 * abs(c)) with { c = max(0 - 2.0, min(2.0, x)); };

cSine(x)   = sin(max(0 - ma.PI / 2, min(ma.PI / 2, x)));

cAtan(x)   = (2.0 / ma.PI) * atan((ma.PI / 2) * x);

// ma.tanh with LSP's +/-7 clamp (tops out at 0.9999983).
cTanh(x)   = ma.tanh(max(0 - 7.0, min(7.0, x)));

cErf(x)    = sgn * (1.0 - t * ex * poly)
with {
    ax   = abs(x);
    sgn  = select2(x < 0.0, 1.0, 0 - 1.0);
    nx   = ax * ERFN;
    ex   = exp(0 - nx * nx);
    t    = 1.0 / (1.0 + ERFP * ax);
    poly = ERFA1 + t * (ERFA2 + t * (ERFA3 + t * (ERFA4 + t * ERFA5)));
};

cSmoo(x)   = 2.0 * s * s * (3.0 - 2.0 * s) - 1.0
with { t = clamp1(x * SQ1_2); s = 0.5 * (t + 1.0); };

cSmoor(x)  = 2.0 * s * s * s * (10.0 + s * (0 - 15.0 + 6.0 * s)) - 1.0
with { t = clamp1(x * INVSQPI); s = 0.5 * (t + 1.0); };

cCircle(x) = x / sqrt(1.0 + x * x);

// pure cubic below the knee: 3rd harmonic only
cCubic(x)  = c - c * c * c * CUBK with { c = max(0 - CUBLIM, min(CUBLIM, x)); };

NCURVES = 10;

shape(x) = (cHard(x), cQuad(x), cSine(x), cAtan(x), cTanh(x),
            cErf(x), cSmoo(x), cSmoor(x), cCircle(x), cCubic(x))
         : ba.selectn(NCURVES, mode);

// Asymmetry moves the thresholds apart (+100%: 1.5 positive, 0.5 negative) by
// scaling input and output by the same factor. The DC filter removes the
// resulting offset.
sPos = 1 + 0.5 * asym;
sNeg = 1 - 0.5 * asym;

shapeAsym(x) = sc * shape(x / sc) with { sc = select2(x < 0, sPos, sNeg); };

// Gain shape(x)/x, for the stereo link; the divisor is kept off zero.
EPS = 0.000001;

gainOf(x) = shapeAsym(xg) / xg
with {
    xg = select2(x < 0, max(EPS, x), min(0 - EPS, x));
};

// Link pulls both channels toward the lower gain (100% = fully linked).
linkGains(l, r) = gl, gr
with {
    gl0 = gainOf(l);
    gr0 = gainOf(r);
    gm  = min(gl0, gr0);
    gl  = gl0 + link * (gm - gl0);
    gr  = gr0 + link * (gm - gr0);
};

clipPair = _, _ <: (_, _), linkGains
         : route(4, 4, 1,1, 3,2, 2,3, 4,4)
         : (*, *);

//======================= colour (pre/de-emphasis) =======================
//
// A tilt P before the clipper and its exact inverse after it:
// P^-1(C(P.s)) = s + P^-1.d, so the signal is restored and the distortion d is
// shaped by the inverse (Colour up: highs drive the clipping, harmonics come
// out darker). The inverse swaps numerator and denominator of an explicit
// first-order section; the zero is always inside the unit circle, and Colour 0
// is a bit-exact pass-through. The de-emphasis can lift peaks past the Ceiling,
// most at negative Colour; the guard catches most of it.

COLORFC = 630;                              // pivot, Hz -- tiltEQ's default
colorK  = tan(ma.PI * COLORFC / ma.SR);
colorR  = ba.db2linear(color) : si.smoo;    // Nyquist gain; DC gets 1/r

// LF -> 1/r, HF -> r, unity at COLORFC (span is twice the knob value).
colorPre  = fi.tf1((colorK + colorR) / d, (colorK - colorR) / d,
                   (colorK * colorR - 1) / d)
with { d = colorK * colorR + 1; };

colorPost = fi.tf1((colorK * colorR + 1) / d, (colorK * colorR - 1) / d,
                   (colorK - colorR) / d)
with { d = colorK + colorR; };

//======================= mid/side =======================
//
// Crossfaded (identity at msAmt = 0, M/S at 1). In M/S, Link ties mid and side,
// and decoded peaks can exceed the Ceiling (the guard catches them).
msAmt = msOn : si.smoo;

msEnc(l, r) = l + (0.5 * (l + r) - l) * msAmt,
              r + (0.5 * (l - r) - r) * msAmt;

msDec(m, s) = m + ((m + s) - m) * msAmt,
              s + ((m - s) - s) * msAmt;

//======================= GUI =======================

clip_group(x)   = vgroup("Clipper", x);
meter_group(x)  = clip_group(vgroup("[1]Meters", x));
knob_group(x)   = clip_group(hgroup("[0]Controls", x));

gain_group(x)   = knob_group(hgroup("[0]Gain", x));
shape_group(x)  = knob_group(hgroup("[1]Shape", x));
stereo_group(x) = knob_group(hgroup("[2]Stereo", x));
qual_group(x)   = knob_group(hgroup("[3]Quality", x));

drive = gain_group(vslider("[0]Drive[unit:dB][symbol:drive]
      [tooltip: Gain into the clipper. More drive = more clipping]",
                           0, 0, 24, 0.1));

ceiling = gain_group(vslider("[1]Ceiling[unit:dB][symbol:ceiling]
      [tooltip: Level the curve saturates at]",
                             -0.3, -24, 0, 0.1));

output = gain_group(vslider("[2]Output[unit:dB][symbol:output]
      [tooltip: Trim after the ceiling. Above 0 dB it will exceed the Ceiling]",
                            0, -24, 24, 0.1));

// Auto Gain removes the Drive gain afterwards (equivalent to lowering the
// Ceiling); not loudness matching.
autoGain = gain_group(checkbox("[3]Auto Gain[symbol:auto_gain]
      [tooltip: Backs the output off by the Drive, so more Drive shaves more off the peaks without lifting the rest]"));

drywet = gain_group(vslider("[4]Dry / Wet[unit:%][symbol:drywet]
      [tooltip: Blend of the clipped signal against the untouched input, for
       parallel clipping. 100% = clipper only, 0% = bypassed. The dry side is
       delayed to match the oversampler, so the blend never combs. Note the
       Ceiling only bounds the wet path: blending dry back in puts the peaks
       back, which is what parallel clipping is for]",
                            100, 0, 100, 1)) / 100 : si.smoo;

// Menu in LSP's relative order (see the curves section).
mode = shape_group(nentry("[0]Mode[symbol:mode]
      [style:menu{'Hard':0;'Quadratic':1;'Sine':2;'Arctan':3;'Tanh':4;
                  'Error':5;'Smoothstep':6;'Smootherstep':7;'Circle':8;
                  'Cubic':9}]
      [tooltip: Clipping curve, from a brickwall to progressively rounder knees]",
                          0, 0, NCURVES - 1, 1)) : int;

color = shape_group(vslider("[1]Colour[unit:dB][symbol:colour]
      [tooltip: Tilts the spectrum into the clipper and untilts it after, so the
       tone is unchanged and only the distortion moves. Up = highs drive the
       clipping and the artefacts come out darker; down = bass drives it and the
       grit lands higher. Pivots at 630 Hz; the span end to end is twice this.
       Strong negative settings push peaks past the Ceiling, so leave a couple
       of dB more headroom there]",
                            0, -12, 12, 0.1));

asym = shape_group(vslider("[2]Asymmetry[unit:%][symbol:asymmetry]
      [tooltip: Splits the positive and negative thresholds apart, for even harmonics]",
                           0, -100, 100, 1)) / 100 : si.smoo;

// radios, because checkboxes always initialise to 0
dcOn = shape_group(nentry("[3]DC Filter[symbol:dc_filter]
      [style:radio{'Off':0;'On':1}]
      [tooltip: Removes the offset asymmetric clipping leaves behind]",
                          1, 0, 1, 1)) : si.smoo;

link = stereo_group(vslider("[0]Link[unit:%][symbol:link]
      [tooltip: 100% clips both channels by the same amount, holding the image]",
                            100, 0, 100, 1)) / 100 : si.smoo;

msOn = stereo_group(checkbox("[1]Mid / Side[symbol:mid_side]
      [tooltip: Clip mid and side instead of left and right]"));

// named osFactor, not os -- `os` is the oscillators library's prefix
osFactor = qual_group(nentry("[0]Oversampling[symbol:oversampling]
      [style:radio{'Off':0;'2x':1;'4x':2;'8x':3}]
      [tooltip: Suppresses the aliasing clipping generates. Latency is the same either way]",
                       2, 0, 3, 1)) : int;

safeOn = qual_group(nentry("[1]Ceiling Guard[symbol:ceiling_guard]
      [style:radio{'Off':0;'On':1}]
      [tooltip: Pulls back the overshoot that band-limited clipping leaves above
       the Ceiling, and the much larger one M/S decoding can leave. A smoothed
       gain rather than a clamp, so it adds almost no aliasing of its own, at
       the cost of 16 samples of lookahead and a close rather than absolute
       bound]",
                           1, 0, 1, 1)) : si.smoo;

//---- meters ----

MAXGR = 24;         // meter top, in dB of clipping
GRFLOOR = 0.0631;   // MAXGR as a gain, so the bar pins instead of running off
// Total latency: dry tap alignment and the host report.
LATENCY    = OSTAPS + GUARDLA;
MAXLATENCY = 96;   // headroom; the wrapper asserts LATENCY < this

grRel = ba.tau2pole(0.3);

// Peak-hold with exponential decay for block-rate UI reads.
grHold = max ~ *(grRel);

grBar(i) = 0 - ba.linear2db(max(GRFLOOR, _)) : grHold : gr_meter(i);

gr_meter(0) = meter_group(hbargraph("[0]gain 1[unit:dB][symbol:gain_1][label:Clip L]", 0, MAXGR));
gr_meter(1) = meter_group(hbargraph("[1]gain 2[unit:dB][symbol:gain_2][label:Clip R]", 0, MAXGR));

// Meter: 1x-rate copy of the gain computation (misses intersample peaks).
meterTap = _, _ <: (_, _), (linkGains : par(i, Nch, grBar(i)))
         : route(4, 4, 1,1, 3,2, 2,3, 4,4)
         : (attach, attach);

// Constant latency, reported via this symbol (config.h.in).
latency_meter = attach(_, LATENCY :
    meter_group(hbargraph("[2]latency_samples[symbol:latency_samples][label:Latency]",
                          0, MAXLATENCY)));

//======================= process =======================
//
// Drive and Ceiling are folded into one pre-gain so the curves can be written
// against a fixed +/-1 threshold; the Ceiling is put back on after clipping.
preGain  = ba.db2linear(drive - ceiling) : si.smoo;
ceilLin  = ba.db2linear(ceiling) : si.smoo;
postGain = ba.db2linear(output - drive * autoGain) : si.smoo;

dcStage = _ <: (_, fi.dcblockerat(20)) : si.interpolate(dcOn);

// Ceiling Guard: a small lookahead true-peak limiter bounding the wet path to
// the Ceiling after downsampling, M/S decoding and the DC filter (Gibbs
// overshoot of band-limited clipping, about +1 to +2 dB). A smooth gain rather
// than a clamp, so it adds no aliasing corners. Output and Dry/Wet come after
// it. Worst residual overshoot about +0.1 dB with the DC filter on.
GUARDLA  = 24;                          // lookahead, samples
GUARDTAU = 8.0;                         // envelope time constant, samples

// In samples: the ringing period scales with the sample rate.
guardPole = exp(0 - 1.0 / GUARDTAU);

// Linked across L/R (after msDec).
guardStage(l, r) = (l : @(GUARDLA)) * gEff, (r : @(GUARDLA)) * gEff
with {
    peak = max(abs(l), abs(r));
    greq = min(1.0, ceilLin / max(EPS, peak));   // 1 whenever already under
    g    = greq : ba.slidingMin(GUARDLA, GUARDLA) : si.smooth(guardPole);
    // off: gain interpolated to 1; the delay stays (reported latency)
    gEff = 1 + safeOn * (g - 1);
};

wetChain = par(i, Nch, *(preGain))
         : msEnc
         : par(i, Nch, colorPre)
         : meterTap
         : clipSelect
         : par(i, Nch, colorPost)
         : msDec
         : par(i, Nch, *(ceilLin))
         : par(i, Nch, dcStage)
         : guardStage
         : par(i, Nch, *(postGain));

// Linear crossfade (dry and wet are coherent). Dry is this DSP's input; the
// whole wet chain, Output and Auto Gain included, is on the other side.
dryWetMix = (par(i, Nch, @(LATENCY)), si.bus(Nch))
          : ro.interleave(Nch, 2)
          : par(i, Nch, blend)
with {
    // si.smoo settles slightly below 1; this makes 100% exactly wet.
    dw = min(1, drywet * 1.0001);

    blend(d, w) = d * (1 - dw) + w * dw;
};

process = si.bus(Nch) <: (si.bus(Nch), wetChain)
        : dryWetMix
        : par(i, Nch, latency_meter);

//======================= polyphase coefficients =======================
// Generated: Kaiser lowpass, beta 8.68, cutoff at the host Nyquist,
// N = 40L+1 taps split into L phases each normalised to unity DC gain.
// Phase 0 is the pure delay handled by @(OSDELAY) above and is not listed.
// 2x: 81 taps -> 2 phases of [41, 40] (phase 0 is the pure delay above)
hp(2, 1) = (
      -4.37797177881e-05,  1.32549617198e-04, -3.02781836516e-04,  5.96906681537e-04,
      -1.06950572975e-03,  1.78856600971e-03, -2.83678365476e-03,  4.31330283769e-03,
      -6.33662513756e-03,  9.05001914332e-03, -1.26318474443e-02,  1.73153852784e-02,
      -2.34273674458e-02,  3.14655455896e-02, -4.22646132617e-02,  5.73870875127e-02,
      -8.01873632972e-02,  1.19430867794e-01, -2.07386721498e-01,  6.35007158559e-01,
       6.35007158559e-01, -2.07386721498e-01,  1.19430867794e-01, -8.01873632972e-02,
       5.73870875127e-02, -4.22646132617e-02,  3.14655455896e-02, -2.34273674458e-02,
       1.73153852784e-02, -1.26318474443e-02,  9.05001914332e-03, -6.33662513756e-03,
       4.31330283769e-03, -2.83678365476e-03,  1.78856600971e-03, -1.06950572975e-03,
       5.96906681537e-04, -3.02781836516e-04,  1.32549617198e-04, -4.37797177881e-05);

// 4x: 161 taps -> 4 phases of [41, 40, 40, 40] (phase 0 is the pure delay above)
hp(4, 1) = (
      -2.14894508149e-05,  7.36303681592e-05, -1.77104100382e-04,  3.59912708193e-04,
      -6.58417687801e-04,  1.11824137361e-03, -1.79516162624e-03,  2.75622755283e-03,
      -4.08154220788e-03,  5.86752411159e-03, -8.23311572781e-03,  1.13316821683e-02,
      -1.53740399632e-02,  2.06742936260e-02, -2.77461215241e-02,  3.75233567197e-02,
      -5.19358470099e-02,  7.57431173569e-02, -1.24653814479e-01,  2.98390647561e-01,
       8.99752645352e-01, -1.77214487865e-01,  9.49850571143e-02, -6.21375712475e-02,
       4.39582300018e-02, -3.22105465844e-02,  2.39442875389e-02, -1.78411885619e-02,
       1.32184544300e-02, -9.67933121573e-03,  6.96928675184e-03, -4.91014613971e-03,
       3.36776353522e-03, -2.23550422633e-03,  1.42565417993e-03, -8.64927793521e-04,
       4.92078946753e-04, -2.56525808975e-04,  1.17385276571e-04, -4.25934528967e-05);
hp(4, 2) = (
      -4.37797177881e-05,  1.32549617198e-04, -3.02781836516e-04,  5.96906681537e-04,
      -1.06950572975e-03,  1.78856600971e-03, -2.83678365476e-03,  4.31330283769e-03,
      -6.33662513756e-03,  9.05001914332e-03, -1.26318474443e-02,  1.73153852784e-02,
      -2.34273674458e-02,  3.14655455896e-02, -4.22646132617e-02,  5.73870875127e-02,
      -8.01873632972e-02,  1.19430867794e-01, -2.07386721498e-01,  6.35007158559e-01,
       6.35007158559e-01, -2.07386721498e-01,  1.19430867794e-01, -8.01873632972e-02,
       5.73870875127e-02, -4.22646132617e-02,  3.14655455896e-02, -2.34273674458e-02,
       1.73153852784e-02, -1.26318474443e-02,  9.05001914332e-03, -6.33662513756e-03,
       4.31330283769e-03, -2.83678365476e-03,  1.78856600971e-03, -1.06950572975e-03,
       5.96906681537e-04, -3.02781836516e-04,  1.32549617198e-04, -4.37797177881e-05);
hp(4, 3) = (
      -4.25934528967e-05,  1.17385276571e-04, -2.56525808975e-04,  4.92078946753e-04,
      -8.64927793521e-04,  1.42565417993e-03, -2.23550422633e-03,  3.36776353522e-03,
      -4.91014613971e-03,  6.96928675184e-03, -9.67933121573e-03,  1.32184544300e-02,
      -1.78411885619e-02,  2.39442875389e-02, -3.22105465844e-02,  4.39582300018e-02,
      -6.21375712475e-02,  9.49850571143e-02, -1.77214487865e-01,  8.99752645352e-01,
       2.98390647561e-01, -1.24653814479e-01,  7.57431173569e-02, -5.19358470099e-02,
       3.75233567197e-02, -2.77461215241e-02,  2.06742936260e-02, -1.53740399632e-02,
       1.13316821683e-02, -8.23311572781e-03,  5.86752411159e-03, -4.08154220788e-03,
       2.75622755283e-03, -1.79516162624e-03,  1.11824137361e-03, -6.58417687801e-04,
       3.59912708193e-04, -1.77104100382e-04,  7.36303681592e-05, -2.14894508149e-05);

// 8x: 321 taps -> 8 phases of [41, 40, 40, 40, 40, 40, 40, 40] (phase 0 is the pure delay above)
hp(8, 1) = (
      -9.46018969446e-06,  3.50667645661e-05, -8.68518308623e-05,  1.79441191382e-04,
      -3.31920416670e-04,  5.68327793787e-04, -9.18134081817e-04,  1.41682117445e-03,
      -2.10678287128e-03,  3.03895597505e-03, -4.27591871362e-03,  5.89782570319e-03,
      -8.01387129876e-03,  1.07849973115e-02, -1.44711959951e-02,  1.95384830781e-02,
      -2.69328147536e-02,  3.89264988873e-02, -6.26727946549e-02,  1.38130670659e-01,
       9.74346591165e-01, -1.06887558318e-01,  5.47354558721e-02, -3.52626087754e-02,
       2.47796605618e-02, -1.81031168114e-02,  1.34435206354e-02, -1.00189613626e-02,
       7.43093536138e-03, -5.45094264796e-03,  3.93410179344e-03, -2.78002422638e-03,
       1.91374287709e-03, -1.27600323913e-03,  8.18220418792e-04, -4.99843619673e-04,
       2.86960393526e-04, -1.51505715063e-04,  7.07236996204e-05, -2.66917952592e-05);
hp(8, 2) = (
      -2.14894508149e-05,  7.36303681592e-05, -1.77104100382e-04,  3.59912708193e-04,
      -6.58417687801e-04,  1.11824137361e-03, -1.79516162624e-03,  2.75622755283e-03,
      -4.08154220788e-03,  5.86752411159e-03, -8.23311572781e-03,  1.13316821683e-02,
      -1.53740399632e-02,  2.06742936260e-02, -2.77461215241e-02,  3.75233567197e-02,
      -5.19358470099e-02,  7.57431173569e-02, -1.24653814479e-01,  2.98390647561e-01,
       8.99752645352e-01, -1.77214487865e-01,  9.49850571143e-02, -6.21375712475e-02,
       4.39582300018e-02, -3.22105465844e-02,  2.39442875389e-02, -1.78411885619e-02,
       1.32184544300e-02, -9.67933121573e-03,  6.96928675184e-03, -4.91014613971e-03,
       3.36776353522e-03, -2.23550422633e-03,  1.42565417993e-03, -8.64927793521e-04,
       4.92078946753e-04, -2.56525808975e-04,  1.17385276571e-04, -4.25934528967e-05);
hp(8, 3) = (
      -3.39317592273e-05,  1.08782275504e-04, -2.54721756160e-04,  5.09633651278e-04,
      -9.22476661180e-04,  1.55445192627e-03, -2.48018724302e-03,  3.78926443624e-03,
      -5.58871924642e-03,  8.00765529090e-03, -1.12060412008e-02,  1.53915809851e-02,
      -2.08524405949e-02,  2.80227261651e-02, -3.76212565021e-02,  5.09738332570e-02,
      -7.08718931553e-02,  1.04395343349e-01, -1.76156100794e-01,  4.68662408851e-01,
       7.83099856745e-01, -2.09788162540e-01,  1.16876574472e-01, -7.75135066887e-02,
       5.51692746017e-02, -4.05340673391e-02,  3.01570454258e-02, -2.24630877120e-02,
       1.66234805642e-02, -1.21503471941e-02,  8.72705867906e-03, -6.12974822752e-03,
       4.18853766467e-03, -2.76766100721e-03,  1.75511644625e-03, -1.05725093279e-03,
       5.95865602680e-04, -3.06519678793e-04,  1.37300431835e-04, -4.76705866007e-05);
hp(8, 4) = (
      -4.37797177881e-05,  1.32549617198e-04, -3.02781836516e-04,  5.96906681537e-04,
      -1.06950572975e-03,  1.78856600971e-03, -2.83678365476e-03,  4.31330283769e-03,
      -6.33662513756e-03,  9.05001914332e-03, -1.26318474443e-02,  1.73153852784e-02,
      -2.34273674458e-02,  3.14655455896e-02, -4.22646132617e-02,  5.73870875127e-02,
      -8.01873632972e-02,  1.19430867794e-01, -2.07386721498e-01,  6.35007158559e-01,
       6.35007158559e-01, -2.07386721498e-01,  1.19430867794e-01, -8.01873632972e-02,
       5.73870875127e-02, -4.22646132617e-02,  3.14655455896e-02, -2.34273674458e-02,
       1.73153852784e-02, -1.26318474443e-02,  9.05001914332e-03, -6.33662513756e-03,
       4.31330283769e-03, -2.83678365476e-03,  1.78856600971e-03, -1.06950572975e-03,
       5.96906681537e-04, -3.02781836516e-04,  1.32549617198e-04, -4.37797177881e-05);
hp(8, 5) = (
      -4.76705866007e-05,  1.37300431835e-04, -3.06519678793e-04,  5.95865602680e-04,
      -1.05725093279e-03,  1.75511644625e-03, -2.76766100721e-03,  4.18853766467e-03,
      -6.12974822752e-03,  8.72705867906e-03, -1.21503471941e-02,  1.66234805642e-02,
      -2.24630877120e-02,  3.01570454258e-02, -4.05340673391e-02,  5.51692746017e-02,
      -7.75135066887e-02,  1.16876574472e-01, -2.09788162540e-01,  7.83099856745e-01,
       4.68662408851e-01, -1.76156100794e-01,  1.04395343349e-01, -7.08718931553e-02,
       5.09738332570e-02, -3.76212565021e-02,  2.80227261651e-02, -2.08524405949e-02,
       1.53915809851e-02, -1.12060412008e-02,  8.00765529090e-03, -5.58871924642e-03,
       3.78926443624e-03, -2.48018724302e-03,  1.55445192627e-03, -9.22476661180e-04,
       5.09633651278e-04, -2.54721756160e-04,  1.08782275504e-04, -3.39317592273e-05);
hp(8, 6) = (
      -4.25934528967e-05,  1.17385276571e-04, -2.56525808975e-04,  4.92078946753e-04,
      -8.64927793521e-04,  1.42565417993e-03, -2.23550422633e-03,  3.36776353522e-03,
      -4.91014613971e-03,  6.96928675184e-03, -9.67933121573e-03,  1.32184544300e-02,
      -1.78411885619e-02,  2.39442875389e-02, -3.22105465844e-02,  4.39582300018e-02,
      -6.21375712475e-02,  9.49850571143e-02, -1.77214487865e-01,  8.99752645352e-01,
       2.98390647561e-01, -1.24653814479e-01,  7.57431173569e-02, -5.19358470099e-02,
       3.75233567197e-02, -2.77461215241e-02,  2.06742936260e-02, -1.53740399632e-02,
       1.13316821683e-02, -8.23311572781e-03,  5.86752411159e-03, -4.08154220788e-03,
       2.75622755283e-03, -1.79516162624e-03,  1.11824137361e-03, -6.58417687801e-04,
       3.59912708193e-04, -1.77104100382e-04,  7.36303681592e-05, -2.14894508149e-05);
hp(8, 7) = (
      -2.66917952592e-05,  7.07236996204e-05, -1.51505715063e-04,  2.86960393526e-04,
      -4.99843619673e-04,  8.18220418792e-04, -1.27600323913e-03,  1.91374287709e-03,
      -2.78002422638e-03,  3.93410179344e-03, -5.45094264796e-03,  7.43093536138e-03,
      -1.00189613626e-02,  1.34435206354e-02, -1.81031168114e-02,  2.47796605618e-02,
      -3.52626087754e-02,  5.47354558721e-02, -1.06887558318e-01,  9.74346591165e-01,
       1.38130670659e-01, -6.26727946549e-02,  3.89264988873e-02, -2.69328147536e-02,
       1.95384830781e-02, -1.44711959951e-02,  1.07849973115e-02, -8.01387129876e-03,
       5.89782570319e-03, -4.27591871362e-03,  3.03895597505e-03, -2.10678287128e-03,
       1.41682117445e-03, -9.18134081817e-04,  5.68327793787e-04, -3.31920416670e-04,
       1.79441191382e-04, -8.68518308623e-05,  3.50667645661e-05, -9.46018969446e-06);

