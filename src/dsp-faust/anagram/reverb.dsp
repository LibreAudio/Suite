declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Reverb";
declare unique_id "LArv";


import("stdfaust.lib");

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md


// Musical hall reverb with two stages:
// early reflections (sparse taps -> allpass diffusion), then a
// Griesinger loop tail.
//
// Early reflections:
// - Full 2x2 tap matrix: L->L, R->R, L->R and R->L each have their own tap set,
//   so a mono source arrives decorrelated at both outputs.
// - Taps are summed in three time blocks, each with its own lowpass, later
//   blocks darker (cheap air absorption).
// - Diffusion is the main character axis: 0 = discrete
//   reflections, 1 = smeared bloom.
// - No modulation.

process = reverb;

// lerp utilities
lerp(a, b, t) = a + (b - a) * t;
lerpLog(a, b, t) = a * pow(b / a, t);

// curve
curve(k) = pow(_, k);

// lambda: 0 = lerp, 1 = lerpLog, smooth power-mean path in between.
// p = 1-lambda; p -> 0 is the geometric limit, where 1/p and pow(x, 1/p) blow up.
lerpMix(a, b, t, lambda) = select2(abs(p) < 1e-3, pm, lerpLog(a, b, t)) with {
    p  = 1.0 - lambda;
    pv = select2(abs(p) < 1e-3, p, 1.0);        // keeps 1/pv finite when p == 0
    pm = pow((1.0 - t) * pow(a, p) + t * pow(b, p), 1.0 / pv);
};

//======================== tap tables =========================================
// Times in ms, gains linear, one set per matrix path. Direct sets (A, B) and
// cross sets (C, D) carry matched energy. Gain envelopes are a hand-drawn
// decay; times and polarities are fitted to minimise the 1/12-octave magnitude
// ripple per output across ER Spread. Allpass diffusion is magnitude-flat, so
// tap coloration can only be fixed here. First and last taps are pinned
// (onset / L-R offset, and ER length).

NTAP = 12;

// L -> L
tA(i) = ba.take(i+1, (11.30, 20.29, 30.94, 40.99, 49.83, 58.69,
                      68.94, 83.48, 90.01, 96.63, 104.40, 111.10));
gA(i) = ba.take(i+1, (1.00,  0.82,  0.71, -0.63,  0.55, -0.48,
                     -0.41,  0.35, -0.30, -0.25,  0.21, -0.17));

// R -> R
tB(i) = ba.take(i+1, (13.10, 20.64, 26.84, 34.37, 46.77, 58.72,
                      67.62, 76.93, 90.38, 98.53, 105.65, 116.90));
gB(i) = ba.take(i+1, (1.00,  0.79,  0.74, -0.60, -0.57,  0.46,
                      0.43, -0.33,  0.31, -0.24, -0.22,  0.16));

// L -> R
tC(i) = ba.take(i+1, (15.70, 24.63, 43.66, 54.61, 61.06, 67.41,
                      74.07, 88.99, 95.18, 101.76, 112.30, 121.30));
gC(i) = ba.take(i+1, (0.88, -0.76, -0.68,  0.58, -0.52,  0.44,
                     -0.38, -0.33, -0.28, -0.23,  0.19, -0.15));

// R -> L
tD(i) = ba.take(i+1, (14.30, 28.62, 44.68, 53.87, 60.61, 68.48,
                      74.89, 81.22, 95.85, 103.41, 112.03, 119.70));
gD(i) = ba.take(i+1, (0.85,  0.78,  0.66, -0.61,  0.50,  0.45,
                     -0.37, -0.34,  0.29, -0.22,  0.20,  0.14));

// ER diffuser delays in ms. Kept short (~10 ms total) because an allpass at
// coefficient 0 is a plain delay, so a long chain would shift the reflections
// later as Diffusion goes down. L and R differ slightly for decorrelation.
apL(i) = ba.take(i+1, (0.71, 1.39, 2.87, 4.61));
apR(i) = ba.take(i+1, (0.79, 1.51, 3.07, 4.87));
NAP = 4;

// Allpass coefficient ceiling: above ~0.62 the feedforward term
// re-concentrates energy into a slap at the front of the cloud.
GMAX = 0.62;

//======================== shape / spread =====================================
// Spread sets how long the tail takes to build, Shape the contour of that
// build. Each injection point into the tank gets exactly one delayed arrival,
// and Shape warps the arrival times (t = Spread * u^p) rather than weighting
// tap gains, so nothing is summed with a delayed copy of itself (no comb
// filtering) and the injected energy is constant. The first arrival is always
// at 0 and the last at Spread; large p crowds arrivals to the front (explosive
// attack), p < 1 bunches them late (bloom). The first u is just above 0 so
// log(u) stays finite.
SHAPEP(sh) = pow(6.0, 1.0 - 1.5*sh);   // Shape 0 -> 6, 0.67 -> 1, 1 -> 0.41

// Arrival order across the four injection points. Point k also carries stereo
// angle k, so mirrored points (0/3, 1/2) are paired to keep the build centred.
gtu(k)  = ba.take(k+1, (0.000001, 0.666667, 1.0, 0.333333));

// Each injection point takes both channels at its own stereo angle.
// Sum of cos^2 over the four angles is 2, hence 1/sqrt(2).
gcos(k) = cos(ma.PI/4 * (k + 0.5));
gsin(k) = sin(ma.PI/4 * (k + 0.5));
GIONORM = 1.0 / sqrt(2.0);

//======================== tail: the loop =====================================
// Griesinger figure-of-eight loop: half A feeds half B feeds half A. Each half
// is modulated allpass -> delay -> loss -> allpass -> delay -> gain. The output
// is read from seven taps inside the loop rather than from its end, which is
// what makes the tail seem to arrive from every direction.

gapA1  = 16.31; gdelA1 = 82.43; gapA2 = 38.71; gdelA2 = 67.53;
gapB1  = 21.17; gdelB1 = 76.19; gapB2 = 47.23; gdelB2 = 59.87;
GLOOPMS = 409.44;                        // one full trip, for the T60 maths

// Input diffuser for the tail feed. Densifies the onset when the tank is fed
// raw input (Tail Feed 0).
gdifL(i) = ba.take(i+1, (0.97, 2.11, 4.13, 6.89));
gdifR(i) = ba.take(i+1, (1.09, 2.47, 4.61, 7.31));
NGDIF = 4;

// Seven taps per output. Each offset is shorter than the delay it reads, so
// the taps share that delay's buffer. Left leans on half B, right on half A,
// with a few crossed taps; alternating signs break up comb structure.
NGTAP = 7;
GTAPNORM = 1.0 / sqrt(NGTAP) * 0.69;    // 0.69: measured level trim

//======================== dimension ==========================================
// Roland SDD-320 style widener: fixed delay, rate and depth; the macro steps
// depth. Peak pitch deviation is ~1.1 cents per 0.2 ms of depth.
DIM_DELAY      = 0.005;    // s, delay centre
DIM_RATE       = 0.5;      // Hz, LFO
DIM_DEPTH_BASE = 0.0002;   // 0.2 ms peak deviation at mode 1
DIM_DEPTH_STEP = 0.0002;   // +0.2 ms per mode step

//======================== sizing =============================================
// Max delay lengths, budgeted for the longest time at the largest Size at 192 kHz.

MAXSR    = 192000;
MAXSIZE  = 2.0;
MAXTAPMS = 130;
MAXPDMS  = 250;
MAXAPMS  = 16;

MAXMODMS = 3;

MAXTAPD   = int(MAXTAPMS * MAXSIZE * MAXSR / 1000.0) + 2;
MAXPDD    = int(MAXPDMS  * MAXSR / 1000.0) + 2;
MAXAPD    = int(MAXAPMS  * MAXSIZE * MAXSR / 1000.0) + 2;
MAXGDIFD  = int(10 * MAXSR / 1000.0) + 2;
MAXGDELD  = int(90 * MAXSIZE * MAXSR / 1000.0) + 2;
MAXGAPD   = int((50 * MAXSIZE + MAXMODMS + 4) * MAXSR / 1000.0) + 2;
MAXSHPD   = int(500 * MAXSR / 1000.0) + 2;
MAXDIMD   = int(0.010 * MAXSR) + 2;
MAXMODD   = int(2 * MAXMODMS * MAXSR / 1000.0) + 8;

// 3*ln(10): converts a T60 in seconds into a per-pass loop gain.
LN1000 = 6.9077553;

ms2samp(t) = t * ma.SR / 1000.0;

// Size-dependent delays. A gliding delay time would pitch-shift the signal
// (Doppler), so the delay jumps between integer lengths and crossfades the
// two reads over XFADE samples instead. int() makes a settling smoother
// produce discrete steps rather than an endless stream of new targets.
XFADE = int(0.3 * ma.SR);
sdel(n, d) = de.sdelay(n, XFADE, int(d));

// fi.allpass_fcomb with the crossfading delay.
allpass_scomb(n, d, g) = (+ <: sdel(n, d - 1), *(g)) ~ *(-g) : mem, _ : +;

// Modulated variant: the crossfading delay carries the length minus a fixed
// offset, a short fractional delay carries the offset plus the modulation.
MODOFF = ms2samp(MAXMODMS) + 2;
allpass_smcomb(n, d, m, g) = (+ <: (sdel(n, d - MODOFF) : de.fdelay5(MAXMODD, MODOFF + m - 1)), *(g))
                           ~ *(-g) : mem, _ : +;

// Smooths the offset from a default value, so the smoother starts at rest
// instead of ramping up from 0 (which would collapse Size or mute a lowpass).
smoo(dflt, x) = (x - dflt) : si.smoo : +(dflt);

//======================== the reverb =========================================

// UI layout. File scope so the de-esser and ducker can share these groups.
rev_group(x)  = vgroup("REVERB", x);
anagram1_group(x) = rev_group(hgroup("[9]Anagram 1", x));
anagram2_group(x) = rev_group(hgroup("[9]Anagram 2", x));
top_group(x)  = rev_group(hgroup("[0] Top", x));
er_group(x)   = top_group(vgroup("[0] ER", x));
er_top(x)     = er_group(hgroup("[0]Top", x));
er_bot(x)     = er_group(hgroup("[1]Bottom", x));
er_meters(x)  = top_group(hgroup("[1] ER Meters", x));
io_group(x)   = rev_group(hgroup("[2] Input/Output", x));
in_group(x)   = io_group(hgroup("[0] Input", x));
// Tail: top row is routing and time, bottom row is tone and texture.
tail_group(x) = top_group(vgroup("[2] TAIL", x));
tail_top(x)   = tail_group(hgroup("[0]Time", x));
tail_bot(x)   = tail_group(hgroup("[1]Tone", x));
tail_meters(x) = top_group(hgroup("[3] TAIL Meters", x));
hidden_group(x) = rev_group(hgroup("[9] Hidden", x));
eq_group(x)   = hidden_group(x);
eq_b1(x)      = eq_group(vgroup("[0] Bell 1", x));
eq_b2(x)      = eq_group(vgroup("[1] Bell 2", x));
eq_tilt(x)    = eq_group(vgroup("[2] Tilt", x));
out_group(x)  = io_group(hgroup("[1] Output", x));

uiMeters(x) = hgroup("[9]", x);


reverb = _,_ <: dry, wet :> _,_
with {

    // --- macro: Size ---
    // One control sweeps the whole space from small and tight to large and
    // long. It drives the six parameters below linearly between their
    // endpoints, replacing their individual sliders. The macro is smoothed
    // once, so all six glide together and keep their relationship.
    macro_size = anagram1_group(hslider("[1]Decay[unit:s][scale:log][style:knob][symbol:macro_size][accentcolor:01]",
                                1.7, 0.2, 10, 0.1)) : it.remap(0.5,10,0,1) : curve(0.6) : smoo(0.5);

    // --- macro: Tone ---
    // Dark to bright. Both damping cutoffs sweep together on a log scale,
    // while the bass multiplier falls, so the low end tightens as the top
    // opens. Replaces the Damping, HF Damping and Bass Multiply sliders.
    macro_tone = anagram1_group(hslider("[2]Tone[unit:%][style:knob][symbol:macro_tone][accentcolor:02] ",
                                0, -100, 100, 1)) : it.remap(-100,100,0,1) : smoo(0.5);

    macro_modulation = anagram1_group(hslider("[4]Modulation[unit:%][style:knob] [symbol:macro_modulation][accentcolor:03]",
                                0, 0, 100, 1)) /100 : smoo(0.5);

    macro_diffusion = anagram1_group(hslider("[3]Diffusion[unit:%][style:knob] [symbol:macro_diffusion][accentcolor:04]",
                                50, 0, 100, 1)) /100 : smoo(0.5);

    // --- early reflection controls ---
    predelay = lerp(5,30,macro_size);

    // Scales every tap time and ER diffuser delay (distance cue).
    size = lerpLog(0.5, MAXSIZE, macro_size);              // 0.5 .. 2.0

    diffusion = macro_diffusion : smoo(0.6) : *(GMAX);

    // Cutoff of the first tap block; later blocks are darker by fixed ratios.
    damp = lerpLog(1000, 10000, macro_tone) : min(0.45 * ma.SR);   // 1 .. 10 kHz (log)

    // Level of the cross paths (L->R, R->L).
    spread = lerp(10, 50, macro_size) / 100;            // 10 .. 50 %

    // --- tail controls ---
    // What the tank is fed: 0 = pre-delayed input (independent of the ER
    // stage), 1 = ER output (tail continues the reflections).
    tailfeed = lerp(0,40, macro_diffusion) / 100 : smoo(0.5);

    decay = lerpMix(0.2, 12.0, macro_size,0.7);                // 0.2 .. 12 s

    tsize = lerpLog(0.5, MAXSIZE, macro_size);             // 0.5 .. 2.0

    // Decay below Bass Freq, as a multiple of Decay.
    bassmult = lerp(1.8, 0.8, macro_tone);              // 1.8 .. 0.8
    bassfreq = 400;

    // Per-pass treble loss; HF decay is always shorter than mid decay.
    hfdamp = lerpLog(1000, 10000, macro_tone) : min(0.45 * ma.SR); // 1 .. 10 kHz (log)

    modrate = lerp(0 , 1, macro_modulation);


    moddepth = lerp(0,10,macro_modulation) / 100 * MAXMODMS : smoo(0.35 * MAXMODMS);

    // Coefficient of the input diffuser and of the four in-loop allpasses.
    density = macro_diffusion : smoo(0.75) : *(GMAX);

    // Shape has no effect with Spread at 0.
    tshape = lerp(5, 40, macro_size) / 100 : SHAPEP;    // 5 .. 40 %
    tspread = lerp(5, 70, macro_size);                  // 5 .. 70 ms

    // --- input ---
    // Wet-path cuts, ahead of the taps and the tank.
    // lowcut = lerp(40,60,macro_tone);
    // highcut = lerp(7000,8000,macro_tone) : min(0.45 * ma.SR);
    lowcut = anagram2_group(hslider("[5]Highpass[unit:Hz] [scale:log] [style:knob] [symbol:lowcut][accentcolor:03]",
                              40, 20, 1000, 1));
    highcut = anagram2_group(hslider("[6]Lowpass[unit:Hz] [scale:log] [style:knob] [symbol:highcut][accentcolor:03]",
                               8000, 1000, 20000, 1)) : min(0.45 * ma.SR);


    // --- dimension ---
    // One macro: sweeps mode 1 -> 2 depth and raises the added side signal
    // from 0 to 100%. 0 bypasses the stage.
    dimmacro = lerp(0,50,macro_modulation) / 100 : smoo(0.0);
    dimsel = 1 + dimmacro;
    dimwet = dimmacro;

    // --- eq ---
    // Wet only: two bells, then a tilt. fi.svf bells pass through untouched at
    // 0 dB. The tilt is fi.spectral_tilt, a constant slope on log frequency
    // pivoting at Tilt Freq (positive brightens).
    //   alpha: slope, +-0.4 at +-12 dB (~+-2.4 dB/oct).
    //   Koff (dB) cancels spectral_tilt's in-band gain A(alpha) so the curve
    //   crosses 0 dB at the pivot; polynomial fit for this LinF0/LinF1/order,
    //   err < 0.01 dB over alpha in [-0.4, 0.4].
    //   LinF1 stays below Nyquist at 44.1 kHz, otherwise spectral_tilt blows up.
    
    eqq1 = 1; //eq_b1(hslider("[0] Q [scale:log] [style:knob] [symbol:eq_q_1]", 1.0, 0.2, 8, 0.01)) : smoo(1.0);
    eqf1 = 250; //eq_b1(hslider("[1] Freq [unit:Hz] [scale:log] [style:knob] [symbol:eq_freq_1]", 250, 20, 20000, 1)) : smoo(400) : min(0.45 * ma.SR);
    eqg1 = -2; //eq_b1(hslider("[2] Gain [unit:dB] [style:knob] [symbol:eq_gain_1]", -2, -18, 18, 0.1)) : smoo(0.0);

    eqq2 = 0.5; //eq_b2(hslider("[0] Q [scale:log] [style:knob] [symbol:eq_q_2]", 0.5, 0.2, 8, 0.01)) : smoo(1.0);
    eqf2 = 2000; //eq_b2(hslider("[1] Freq [unit:Hz] [scale:log] [style:knob] [symbol:eq_freq_2]", 2000, 20, 20000, 1)) : smoo(1500) : min(0.45 * ma.SR);
    eqg2 = -3; //eq_b2(hslider("[2] Gain [unit:dB] [style:knob] [symbol:eq_gain_2]", -3, -18, 18, 0.1)) : smoo(0.0);

    tiltdb = -3; //eq_tilt(hslider("[0] Tilt [unit:dB] [style:knob] [symbol:eq_tilt]", -3, -12, 12, 0.1)) : smoo(0.0);
    tiltf  = 600; //eq_tilt(hslider("[1] Freq [unit:Hz] [scale:log] [style:knob] [symbol:eq_tilt_freq]", 600, 20, 20000, 1)) : smoo(630);

    LinOrder = 8;
    LinF0    = 10;
    LinF1    = 18000;
    tiltA    = tiltdb / 30;
    tiltKoff = tiltA * (4.70119 + tiltA * (4.70851 - 0.13213 * tiltA));
    tiltGain = pow(LinF0 / tiltf, tiltA) * ba.db2linear(0 - tiltKoff);
    tilt     = fi.spectral_tilt(LinOrder, LinF0, LinF1 - LinF0, tiltA) : *(tiltGain);

    eq = fi.svf.bell(eqf1, eqq1, eqg1)
       : fi.svf.bell(eqf2, eqq2, eqg2)
       : tilt;

    // --- output ---
    // Mid/side width of the wet signal (ER and tail).
    width = lerp(100,120, macro_size) / 100 : smoo(1.0);

    // Centre passes dry and wet at unity; toward Wet attenuates dry, toward
    // Dry attenuates wet.
    drywet = anagram1_group(hslider("[6] Dry-Wet [unit:%] [style:knob] [symbol:drywet][label:Dry-Wet][accentcolor:06]
        [tooltip: At centre both dry and wet pass at full level. Toward Dry reduces wet; toward Wet reduces dry.]",
        -50, -100, 100, 1)) / 100 : si.smoo;
    // Overshoot slightly and clamp so the ends mute fully.
    balance = max(-1, min(1, drywet * 1.0001));
    drygain = 1 - max(0, balance);
    wetgain = 1 + min(0, balance);

    // ER/Tail balance: -100 = early reflections only, 0 = both at full level,
    // +100 = tail only. Same overshoot-and-clamp trick as Dry-Wet, so the ends
    // mute one stage completely. Multiplies the two Volume faders.
    ertail = anagram1_group(hslider("[5] Early-Tail [unit:%] [style:knob] [symbol:er_tail][label:ER/Tail][accentcolor:05]
        [tooltip: -100 = early reflections only, 0 = both at full level, +100 = tail only.]",
        0, -100, 100, 1)) / 100 : si.smoo;
    ertailb = max(-1, min(1, ertail * 1.0001));
    ergain = 1 - max(0, ertailb);
    tailgain = 1 + min(0, ertailb);

    erlevel = 1 *(ergain);
    er_meterL = _; //er_meters(vbargraph("[0] ER L [unit:dB] [symbol:er_meter_l]", -60, 12));
    er_meterR = _; //er_meters(vbargraph("[1] ER R [unit:dB] [symbol:er_meter_r]", -60, 12));

    taillevel = 1 *(tailgain);

    tail_meterL = _; //tail_meters(vbargraph("[0] Tail L [unit:dB] [symbol:tail_meter_l]", -60, 12));
    tail_meterR = _; //tail_meters(vbargraph("[1] Tail R [unit:dB] [symbol:tail_meter_r]", -60, 12));

    // Post-fader stage meters, floored at the fader minimum, slow release.
    meterdb = an.amp_follower_ar(0.003, 0.3) : max(ba.db2linear(-60)) : ba.linear2db;

    // --- signal path ---
    //   in --> hfLimit --> cuts = incutd --+---------------- key (mono) --+
    //                        |             |                             |
    //                  pre-delay --> dimension                           |
    //                        |                                           |
    //          +-------------+---------------+                           |
    //          |                             |                           |
    //       erstage ------------------> ER out * erlevel                 |
    //          |                                                         |
    //          +--> feedmix --> gdiffuse --> gtank --> * taillevel       |
    //                                    |                               |
    //                              width --> eq --> duck <--------------+
    //                                                        |
    //                                            * wetgain + dry * drygain
    dry = par(i, 2, *(drygain));

    // De-esser, then the cuts. Feeds the reverb and the ducker's key.
    incutd = hfLimit : par(i, 2, incut);

    predelayed = par(i, 2, sdel(MAXPDD, ms2samp(predelay))) : dimension;

    // Adds a modulated copy of the mono sum, + on L and - on R: pure side
    // content on top of the untouched input. Placed before the taps and the
    // tank so the reverb inherits the width.
    dimension(l, r) = l + wet, r - wet
    with {
        mono  = (l + r) * 0.5;
        depth = DIM_DEPTH_BASE + (dimsel - 1) * DIM_DEPTH_STEP;
        dt    = max(1.0, (DIM_DELAY + os.osci(DIM_RATE) * depth) * ma.SR);
        wet   = de.fdelay(MAXDIMD, dt, mono) * dimwet;
    };

    // The reverb proper, from the taps through to the EQ.
    wetbody = _,_ <: (erstage, si.bus(2))
        : fanout
        : si.bus(2), feedmix
        : si.bus(2), (gdiffuse(gdifL), gdiffuse(gdifR) : gtank)
        : sumtwo
        : stereoWidth(width)
        : par(i, 2, eq);

    // The key is taken before the pre-delay so the duck follows the source.
    // The duck is applied to the finished wet signal, not the tank input.
    wet = incutd <: (predelayed : wetbody), keymono : duckapply : par(i, 2, *(wetgain));

    keymono(a, b) = (a + b) * 0.5;

    // erL,erR,srcL,srcR -> ER for the output, plus (ER, src) for the tail feed.
    fanout(e1, e2, s1, s2) = e1, e2, e1, e2, s1, s2;

    // ER + tail, each scaled by its level and metered via `attach`.
    sumtwo(e1, e2, g1, g2) = outL, outR
    with {
        erL = e1 * erlevel;
        erR = e2 * erlevel;
        tlL = g1 * taillevel;
        tlR = g2 * taillevel;

        outL = attach(attach(erL + tlL, erL : meterdb : er_meterL),
                      tlL : meterdb : tail_meterL);
        outR = attach(attach(erR + tlR, erR : meterdb : er_meterR),
                      tlR : meterdb : tail_meterR);
    };

    // incut = fi.highpass(1, lowcut) : fi.lowpass(1, highcut);
    incut = fi.highpass(5, lowcut) : fi.lowpass(1, highcut);
    // incut = fi.svf.hp(lowcut,0.7) : fi.svf.lp(highcut,0.7);


    // Equal-power crossfade between ER output and source for the tank feed.
    // FEEDNORM makes up the ER leg's lower level (measured at default ER
    // settings) so Tail Feed doesn't act as a volume control.
    FEEDNORM = 1.43;
    feedmix(el, er2, sl, sr) = el*ke + sl*ks, er2*ke + sr*ks
    with {
        ke = sqrt(tailfeed) * FEEDNORM;
        ks = sqrt(max(0, 1 - tailfeed));
    };

    gdiffuse(d) = seq(i, NGDIF, fi.allpass_fcomb(MAXGDIFD, ms2samp(d(i)), -density));

    //---- early reflections ----
    erstage = ermatrix : diffuse(apL), diffuse(apR) : par(i, 2, *(ernorm));

    // Trims the worst-case correlated gain (ER Spread 100%) back to unity.
    ernorm = 0.39;

    // 2x2 matrix: each input feeds its own direct and cross set.
    ermatrix(l, r) = erpath(tA, gA, l) + erpath(tD, gD, r) * spread,
                     erpath(tB, gB, r) + erpath(tC, gC, l) * spread;

    // Taps in three blocks of four, each block lowpassed, later blocks darker.
    erpath(t, g, x) = tapblock(t, g,  0, damp)
                    + tapblock(t, g,  4, damp * 0.72)
                    + tapblock(t, g,  8, damp * 0.5)
    with {
        tapblock(t, g, i0, fc) =
            sum(k, 4, tap(i0 + k)) : fi.lowpass(1, fc);
        tap(i) = sdel(MAXTAPD, ms2samp(t(i) * size), x) * g(i);
    };

    // Series allpass chain: smears each tap into a cloud, magnitude-flat.
    diffuse(d) = seq(i, NAP, ap(d(i)))
    with {
        ap(msec) = allpass_scomb(MAXAPD, ms2samp(msec * size), -diffusion);
    };

    //---- the tank ----
    gtank(l, r) = ((body ~ project) : keep : taps)
    with {
        // Four injection points around the loop, each with its own Shape
        // arrival time and stereo angle.
        ginj(k) = (sdel(MAXSHPD, gti, l) * gcos(k)
                 + sdel(MAXSHPD, gti, r) * gsin(k)) * GIONORM
        with {
            gti = ms2samp(tspread * exp(tshape * log(gtu(k))));
        };

        // One trip round A then B. Returns the feedback signal plus the four
        // node signals for the taps; `project` keeps only the feedback.
        body(fb) = fbout, sA1, sA2, sB1, sB2
        with {
            sA1   = (fb + ginj(0)) : gap(gapA1, mod1, density);
            sA2   = sA1 : gdel(gdelA1) : loss(gapA1 + gdelA1) : +(ginj(1)) : gap(gapA2, 0, density*0.72);
            za    = sA2 : gdel(gdelA2) : *(ggain(gapA2 + gdelA2));
            sB1   = (za + ginj(2)) : gap(gapB1, mod2, density);
            sB2   = sB1 : gdel(gdelB1) : loss(gapB1 + gdelB1) : +(ginj(3)) : gap(gapB2, 0, density*0.72);
            fbout = sB2 : gdel(gdelB2) : *(ggain(gapB2 + gdelB2));
        };
        project = _, !, !, !, !;
        keep    = !, si.bus(4);

        gdel(msec)        = sdel(MAXGDELD, ms2samp(msec * tsize));
        gap(msec, m, g)   = allpass_smcomb(MAXGAPD, ms2samp(msec * tsize), m, -g);

        // Modulation on the first allpass of each half, at unrelated rates.
        mod1 = ms2samp(moddepth * os.osci(0.93 * modrate));
        mod2 = ms2samp(moddepth * os.osci(1.31 * modrate));

        // Per-segment gain; the segments multiply out to the requested T60.
        // Every factor in the loop is <= unity at all frequencies, so it is
        // stable for any setting.
        ggain(msec) = exp(-LN1000 * msec * tsize / 1000.0 / decay);

        // Two shelves per trip, each supplying half the bass boost.
        glfb = exp(-LN1000 * GLOOPMS * tsize / 1000.0 / decay
                   * (1.0/bassmult - 1.0) / 2.0);
        loss(msec) = fi.lowpass(1, hfdamp)
                   : fi.low_shelf1_l(glfb, bassfreq)
                   : *(ggain(msec));

        taps(a1, a2, b1, b2) = tl, tr
        with {
            tp(sig, msec) = sdel(MAXGDELD, ms2samp(msec * tsize), sig);
            tl = ( tp(b1,  8.9) + tp(b1, 31.7) - tp(b2, 12.3) + tp(b2, 41.1)
                 + tp(a1, 22.6) - tp(a2, 17.9) + tp(a1, 61.3) ) * GTAPNORM;
            tr = ( tp(a1, 11.3) + tp(a1, 37.9) - tp(a2,  9.7) + tp(a2, 48.7)
                 + tp(b1, 26.9) - tp(b2, 21.3) + tp(b1, 63.7) ) * GTAPNORM;
        };
    };

    stereoWidth(w) = _,_ <: (*(a),*(b) :> _), (*(b),*(a) :> _)
    with {
        a = 0.5 * (1 + w);
        b = 0.5 * (1 - w);
    };
};


// meter ballistics
vumeter_envelope = si.onePoleSwitching(0.4,0.08);


//======================== de-esser ===========================================
// High-frequency limiter at the head of the wet path. Detection is relative:
// the high band's envelope is compared to the low band's (dB difference), so
// it responds to sibilance independent of overall level. One macro drives all
// four parameters, interpolated linearly between the 0% and 100% values below.
// Range 0 dB at 0% makes it a true bypass.
hfLimSplitAt0  = 3000;  hfLimSplitAt100  = 1000;  // Hz - crossover
hfLimThreshAt0 =   -2;  hfLimThreshAt100 =   -14; // dB - high-over-low excess before limiting
hfLimRatioAt0  =    2;  hfLimRatioAt100  =     8;
hfLimRangeAt0  =    0;  hfLimRangeAt100  =    18; // dB - max reduction

hflim_amount = anagram2_group(hslider("[1]HF Compr[style:knob][unit:%][symbol:deess_amount][label:De-Ess][accentcolor:01]", 0, 0, 100, 1)) / 100;
hflim_meter  = ma.neg : vumeter_envelope : anagram2_group(vbargraph("[2]HF GR[unit:dB][symbol:deess_meter][accentcolor:01]", -20, 3));

hflim_split  = lerp(hfLimSplitAt0,  hfLimSplitAt100,  hflim_amount);
hflim_thresh = lerp(hfLimThreshAt0, hfLimThreshAt100, hflim_amount);
hflim_ratio  = lerp(hfLimRatioAt0,  hfLimRatioAt100,  hflim_amount);
hflim_range  = lerp(hfLimRangeAt0,  hfLimRangeAt100,  hflim_amount);

// Linked stereo: one detector on the mono sum drives both channels.
hfLimit(l, r) = attach(outL, reductionDb : hflim_meter), outR
with {
    // Detector bands only (never summed back), so a true 4th-order highpass is
    // used rather than `mono - lowpass`, which rolls off at only 6 dB/oct.
    mono = (l + r) * 0.5;
    low  = fi.lowpass(4, hflim_split, mono);
    high = fi.highpass(4, hflim_split, mono);

    // Floored at -120 dB so silence can't produce -inf - -inf = NaN.
    env(x) = an.amp_follower_ar(0.001, 0.03, x) : max(ba.db2linear(-120)) : ba.linear2db;

    hiDb  = env(high);
    refDb = env(low);

    excess      = max(0, hiDb - refDb - hflim_thresh);
    reductionDb = min(excess * (1 - 1 / hflim_ratio), hflim_range);

    // Reduction is a 2nd-order SVF high shelf on the full-band signal; at 0 dB
    // it passes the signal through untouched.
    shelf = fi.svf.hs(hflim_split, 0.7, 0 - reductionDb);

    outL = l : shelf;
    outR = r : shelf;
};


//======================== ducker =============================================
// One knob: ducks the finished wet signal while the source plays. The key is
// taken after the input cuts and before the pre-delay; the reduction is
// applied after the EQ, so the tail itself is ducked rather than the tank's
// input. The dry path is never ducked.
duckThreshAt0 = -12;    duckThreshAt100 = -40;    // dB
duckRatioAt0  = 1.0;    duckRatioAt100  = 8.0;
duckRangeAt0  = 0;      duckRangeAt100  = 18;     // dB, max duck
duckAttAt0    = 0.005;  duckAttAt100    = 0.002;  // s
// Release shortens as Amount rises: with deep ducking a long release keeps the
// tail suppressed through gaps between phrases.
duckRelAt0    = 0.300;  duckRelAt100    = 0.150;  // s

duck_amount = anagram2_group(hslider("[3] Duck [unit:%] [style:knob] [symbol:duck_amount][accentcolor:02]", 0, 0, 100, 1)) / 100;
duck_meter  = ma.neg : vumeter_envelope : anagram2_group(vbargraph("[4] Duck GR [unit:dB] [symbol:duck_meter][accentcolor:02]", -20, 3));


duck_thresh = lerp(duckThreshAt0, duckThreshAt100, duck_amount);
duck_ratio  = lerp(duckRatioAt0,  duckRatioAt100,  duck_amount);
duck_range  = lerp(duckRangeAt0,  duckRangeAt100,  duck_amount);
duck_att    = lerp(duckAttAt0,    duckAttAt100,    duck_amount);
duck_rel    = lerp(duckRelAt0,    duckRelAt100,    duck_amount);

// Ratio 1.0 at 0% gives exactly unity gain. Key is mono: one gain for both
// channels.
duckapply(l, r, k) = attach(l * g, redDb : duck_meter), r * g
with {
    envDb = an.amp_follower_ar(duck_att, duck_rel, k)
          : max(ba.db2linear(-120)) : ba.linear2db;

    redDb = min(max(0, envDb - duck_thresh) * (1 - 1 / duck_ratio), duck_range);
    g     = ba.db2linear(0 - redDb);
};
