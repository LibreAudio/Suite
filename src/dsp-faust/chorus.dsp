declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Chorus";
declare unique_id "LAcs";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

// declare drywet "true";
declare graph "analyzer";

import("stdfaust.lib");

// Roland Juno-60 Stereo Chorus / Roland SDD-320 Dimension D / string ensemble
//
// Emulates the MN3009 BBD (256-stage bucket-brigade) chorus circuit.
//
// Chorus I:   single LFO at ~0.513 Hz — warm, subtle stereo widening
// Chorus II:  two LFOs (~0.513 + 0.863 Hz) summed — richer, shimmering
// Chorus I+II: single fast LFO (~9.75 Hz) at about a fifth of the depth.
// Dimension D: one modulated copy sent anti-phase to L and R (pure side,
//   mono-safe); the dim switch steps depth. Fixed delay/rate/depth.
// Ensemble: three BBD lines on a three-phase LFO (slow sweep + fast shimmer),
//   panned left / right / centre. Fixed constants.
//
// In the Juno modes L and R receive opposite-polarity LFO modulation.

// --- UI ---
// Grouping and [n] prefixes set the generated parameter order (signal flow).

/* Grey-out list — which controls actually reach the output, per mode.
   '.' = output bit-identical across the control's range (safe to disable).
   Rows in UI order.

                              I    II   I+II  Dim D  Ens
    Mode [0]
      [02] stereo             o    o    o     o      o
    Stage Bottom Left [1]
      [11] dctr               o    o    o     .      .
      [12] ddepth             o    o    o     .      .
      [13] rate1              o    o    o     .      .
      [14] rate2              .    o    o     .      .
      [15] dim                .    .    .     o      .
      [16] detune            ts   ts   ts    ts     ts
    Stage Bottom Right [1]
      [21] deess_amount       o    o    o     o      o
      [22] hp_freq            o    o    o     o      o
      [23] lp_freq            o    o    o     o      o
      [24] width              o    o    o     .      o
      [25] drywet             o    o    o     o      o

   ts = live only with Stereo on True Stereo.
   drywet at 0 (unsmoothed) makes every other row dead.
*/


uiTop(x)    = hgroup("[0]Stage Top", x);
uiBottom(x) = hgroup("[8]Stage Bottom", x);
uiBottomLeft(x) = uiBottom(hgroup("[1]Stage Bottom Left", x));
uiBottomRight(x) = uiBottom(hgroup("[1]Stage Bottom Right", x));
uiMeters(x) = hgroup("[9]", x);

uiMode(x)   = uiTop((hgroup("[0]Mode",  x)));
uiDelay(x)  = uiBottom(hgroup("[1]Delay", x));
uiLFO(x)    = uiBottom(hgroup("[2]LFO",   x));
uiMix(x)    = uiBottom(hgroup("[3]Mix",   x));
uiTone(x)   = uiBottom(hgroup("[4]Tone",  x));
uiDeEss(x)  = uiBottom(hgroup("[5]De-Esser", x));

// Pills
mode        = uiMode(nentry("[01]mode[style:radio{'Juno I':0;'Juno II':1;'Juno I+II':2;'Dimension D':3;'Ensemble':4}][symbol:mode]", 0, 0, 4, 1)) : int;
true_stereo = uiMode(nentry("[02]stereo[style:radio{'Mono':0;'True Stereo':1}][symbol:stereo]", 0, 0, 1, 1)) : int;

// Parameters
dctr        = uiBottomLeft(hslider("[11]Center [style:knob][unit:ms][symbol:dctr][label:Center][accentcolor:02][bracket:DELAY]",       6.0,   1.0,  20.0,  0.1))  / 1000;
ddepth      = uiBottomLeft(hslider("[12]Depth [style:knob][unit:ms][symbol:ddepth][label:Depth][accentcolor:02][bracket:DELAY]",     3.0,   0.0,  10.0,  0.01)) / 1000;
rate1       = uiBottomLeft(hslider("[13]Rate 1[style:knob][unit:Hz][scale:log][symbol:rate1][label:Rate 1][accentcolor:03][bracket:LFO]",  0.513, 0.05, 5.0,    0.001));  // primary LFO (Hz)
rate2       = uiBottomLeft(hslider("[14]Rate 2[style:knob][unit:Hz][scale:log][symbol:rate2][label:Rate 2][accentcolor:03][bracket:LFO]",  0.863, 0.05, 5.0,    0.001));  // secondary LFO, modes II and I+II only (Hz)

dim         = uiBottomLeft(hslider("[15]Dim-D[style:knob][symbol:dim][label:Dimension][accentcolor:02]", 1, 1, 4, 1)) -1 : int; // SDD-320 four-button switch, Dimension D mode only

detune      = uiBottomLeft(hslider("[16]Detune [style:knob][unit:%][symbol:detune][label:Detune][accentcolor:02]",      5.0,   0.0,  50.0,  0.1))  / 100;   // LFO rate detune between L/R instances (true stereo)

hflim_amount = uiBottomRight(hslider("[21]De-Ess[style:knob][unit:%][symbol:deess_amount][label:De-Ess][accentcolor:02]", 0, 0, 100, 1)) / 100;
hflim_meter  = uiMeters(hbargraph("[1]HFlim Reduction[unit:dB][symbol:deess_meter]", 0, 30));

hp_freq     = uiBottomRight(hslider("[22]HighPass [style:knob][unit:Hz][scale:log][symbol:hp_freq][label:HighPass][accentcolor:06][bracket:TONE]",    20,    20,   20000,  1));
lp_freq     = uiBottomRight(hslider("[23]LowPass [style:knob][unit:Hz][scale:log][symbol:lp_freq][label:LowPass][accentcolor:06][bracket:TONE]",    20000, 20,  20000, 1));

width       = uiBottomRight(hslider("[24]Width [style:knob][unit:%][symbol:width][accentcolor:04][label:Width]",     100.0,   0.0, 200.0,  1.0))  / 100;  // stereo width: 0% mono, 100% unmodified, 200% double width
drywet      = uiBottomRight(hslider("[25]Dry-Wet [style:knob][unit:%][symbol:drywet][label:Dry-Wet][accentcolor:01][easy]",50,0,100,1)) / 100;


MAXN = 1 << 17;    // delay buffer size in samples

// Delay time in samples, clamped to >= 1
samp(t) = max(1.0, t * float(ma.SR));

// Mode I+II: fast, shallow LFO scaled off both rate controls.
BOTH_RATE_SCALE  = 7.087;   // (0.513 + 0.863) * 7.087 ~= 9.75 Hz
BOTH_DEPTH_SCALE = 0.2;

rateB   = min(20.0, (rate1 + rate2) * BOTH_RATE_SCALE);
ddepthB = ddepth * BOTH_DEPTH_SCALE;

// --- LFOs ---
lfo1 = os.osc(rate1);
lfo2 = os.osc(rate2);
lfoB = os.osc(rateB);

// Chorus I: single LFO, L/R polarity inverted for stereo spread
dtI_L = samp(dctr + lfo1 * ddepth);
dtI_R = samp(dctr - lfo1 * ddepth);

// Chorus II: two-LFO sum, cross-mixed between channels for shimmer
// Left gets  (+lfo1 + lfo2), right gets (-lfo1 + lfo2)
// The 0.5 factor keeps total depth the same as Chorus I
dtII_L = samp(dctr + ( lfo1 + lfo2) * ddepth * 0.5);
dtII_R = samp(dctr + (-lfo1 + lfo2) * ddepth * 0.5);

// Chorus I+II: single fast LFO, shallow, opposite polarity per channel
dtB_L = samp(dctr + lfoB * ddepthB);
dtB_R = samp(dctr - lfoB * ddepthB);

// True stereo: two detuned instances, one per channel
// Instance A processes L (rates detuned down), instance B processes R (rates detuned up)
// Their stereo outputs are summed back to a stereo pair
lfo1_a = os.osc(rate1 * (1 - detune));
lfo1_b = os.osc(rate1 * (1 + detune));
lfo2_a = os.osc(rate2 * (1 - detune));
lfo2_b = os.osc(rate2 * (1 + detune));
lfoB_a = os.osc(rateB * (1 - detune));
lfoB_b = os.osc(rateB * (1 + detune));

tsI_LL = samp(dctr + lfo1_a * ddepth);
tsI_LR = samp(dctr - lfo1_a * ddepth);
tsI_RL = samp(dctr + lfo1_b * ddepth);
tsI_RR = samp(dctr - lfo1_b * ddepth);

tsII_LL = samp(dctr + ( lfo1_a + lfo2_a) * ddepth * 0.5);
tsII_LR = samp(dctr + (-lfo1_a + lfo2_a) * ddepth * 0.5);
tsII_RL = samp(dctr + ( lfo1_b + lfo2_b) * ddepth * 0.5);
tsII_RR = samp(dctr + (-lfo1_b + lfo2_b) * ddepth * 0.5);

tsB_LL = samp(dctr + lfoB_a * ddepthB);
tsB_LR = samp(dctr - lfoB_a * ddepthB);
tsB_RL = samp(dctr + lfoB_b * ddepthB);
tsB_RR = samp(dctr - lfoB_b * ddepthB);

// --- Dimension D ---
// Fixed delay, rate and depth; the four buttons step depth
// (peak deviation 1.1 / 2.2 / 3.3 / 4.4 cents).
DIM_DELAY      = 0.005;    // s, fixed delay centre (1024-stage BBD, ~100 kHz clock)
DIM_RATE       = 0.5;      // Hz, fixed LFO, same for all four buttons
DIM_DEPTH_BASE = 0.0002;   // 0.2 ms peak deviation on button 1
DIM_DEPTH_STEP = 0.0002;   // +0.2 ms per button, up to 0.8 ms on button 4

ddepthD  = DIM_DEPTH_BASE + dim * DIM_DEPTH_STEP;
dimMix   = 1; // same level on all four buttons

lfoD   = os.osc(DIM_RATE);
lfoD_a = os.osc(DIM_RATE * (1 - detune));
lfoD_b = os.osc(DIM_RATE * (1 + detune));

// True stereo: one BBD per channel, opposite phase, detuned; same anti-phase
// output stage.
dtD   = samp(DIM_DELAY + lfoD * ddepthD);
tsD_L = samp(DIM_DELAY + lfoD_a * ddepthD);
tsD_R = samp(DIM_DELAY - lfoD_b * ddepthD);

// --- Ensemble ---
// Three BBD lines on a three-phase LFO (120 degrees apart), slow sweep plus
// fast shimmer. Fixed constants.
ENS_DELAY      = 0.005;    // s, delay centre
ENS_RATE_SLOW  = 0.6;      // Hz, the slow sweep
ENS_RATE_FAST  = 6.0;      // Hz, the shimmer riding on top
ENS_DEPTH_SLOW = 0.0015;   // s peak, ~10 cents on its own
ENS_DEPTH_FAST = 0.0002;   // s peak, ~13 cents on its own
ENS_GAIN       = 1.03;     // level-matches the three summed taps to the Juno modes

// Tap j of 3. In true stereo detune pulls the outer taps apart in opposite
// directions; the centre tap is untouched.
ensK(j)   = 1 + ba.take(j + 1, (-1.0, 1.0, 0.0)) * detune * true_stereo;
ensPh(j)  = j * 2.0 * ma.PI / 3.0;
ensMod(j) = os.oscp(ENS_RATE_SLOW * ensK(j), ensPh(j)) * ENS_DEPTH_SLOW
          + os.oscp(ENS_RATE_FAST * ensK(j), ensPh(j)) * ENS_DEPTH_FAST;
ensDt(j)  = samp(ENS_DELAY + ensMod(j));

// --- High Frequency Limiter ---
// De-esser on the wet path only. Detection compares the high band's envelope
// to the body band's (dB difference), so it is level-independent.

// One macro interpolates all four parameters between their 0% and 100% values.
hfLimSplitAt0  = 5000;  hfLimSplitAt100  = 4500;  // Hz   - crossover; lower reaches further down into the "sh" range
hfLimThreshAt0 =   -2;  hfLimThreshAt100 =   -14; // dB   - how far the high band must stick out before it counts
hfLimRatioAt0  =    2;  hfLimRatioAt100  =     8; //      - how hard the excess is squeezed
hfLimRangeAt0  =    0;  hfLimRangeAt100  =    18; // dB   - ceiling on total reduction; 0 at the bottom makes 0% a true bypass

lerp(a, b, t) = a + (b - a) * t;

// Defaults to 0 (true bypass).


hflim_split  = lerp(hfLimSplitAt0,  hfLimSplitAt100,  hflim_amount);
hflim_thresh = lerp(hfLimThreshAt0, hfLimThreshAt100, hflim_amount);
hflim_ratio  = lerp(hfLimRatioAt0,  hfLimRatioAt100,  hflim_amount);
hflim_range  = lerp(hfLimRangeAt0,  hfLimRangeAt100,  hflim_amount);

// Linked stereo: one gain from the mono sum drives both channels.
hfLimit(l, r) = attach(outL, reductionDb : hflim_meter), outR
with {
    // Detector bands only, so a true highpass is used (`mono - lowpass` would
    // roll off at only 6 dB/oct).
    mono = (l + r) * 0.5;
    low  = fi.lowpass(4, hflim_split, mono);
    high = fi.highpass(4, hflim_split, mono);

    // Floored at -120 dB so silence cannot produce NaN.
    env(x) = an.amp_follower_ar(0.001, 0.03, x) : max(ba.db2linear(-120)) : ba.linear2db;

    hiDb  = env(high);
    refDb = env(low);

    // dB the high band sticks out above the body band, relative to normal
    // voice spectral tilt; only the excess over threshold is limited
    diff   = hiDb - refDb;
    excess = max(0, diff - hflim_thresh);

    reductionDb = min(excess * (1 - 1 / hflim_ratio), hflim_range);

    // Reduction is a TPT SVF high shelf on the full-band signal (safe to
    // modulate); at 0 dB it passes the signal through untouched.
    shelf = fi.svf.hs(hflim_split, 0.7, 0 - reductionDb);

    outL = l : shelf;
    outR = r : shelf;
};
dryWetMixerUnity(dw, X) = _,_ <: (*(dG),*(dG)), (X : *(wG),*(wG)) :> _,_
with { dG = min(1.0, 2.0*(1.0-dw)); wG = min(1.0, 2.0*dw); };

// equal-power crossfade: both channels at -3 dB at mid position
dryWetMixer3dB(dw, X) = _,_ <: (*(dG),*(dG)), (X : *(wG),*(wG)) :> _,_
with { dG = cos(dw * ma.PI/2.0); wG = sin(dw * ma.PI/2.0); };

// The de-esser feeds the delay lines, ahead of the chorus.
process = dryWetMixer3dB(drywet, hfLimit : chorus);

chorus(L, R) = outL, outR
with {
    mono    = L + R;
    juno    = mode < 3;
    dimD    = mode == 3;
    jmode   = min(mode, 2);   // clamp so the Juno selects stay in range

    // --- Juno modes I / II / I+II ---
    // Mono path: single delay pair, delay time picked per mode
    dtL_m   = select3(jmode, dtI_L, dtII_L, dtB_L);
    dtR_m   = select3(jmode, dtI_R, dtII_R, dtB_R);
    wL_m    = de.fdelay(MAXN, dtL_m, mono);
    wR_m    = de.fdelay(MAXN, dtR_m, mono);

    // True stereo path: same topology in every mode, so select the delay
    // times first and run a single set of four delay lines
    dt_LL   = select3(jmode, tsI_LL, tsII_LL, tsB_LL);
    dt_LR   = select3(jmode, tsI_LR, tsII_LR, tsB_LR);
    dt_RL   = select3(jmode, tsI_RL, tsII_RL, tsB_RL);
    dt_RR   = select3(jmode, tsI_RR, tsII_RR, tsB_RR);
    wL_ts   = de.fdelay(MAXN, dt_LL, L) + de.fdelay(MAXN, dt_RL, R);
    wR_ts   = de.fdelay(MAXN, dt_LR, L) + de.fdelay(MAXN, dt_RR, R);

    wL_juno = select2(true_stereo, wL_m, wL_ts);
    wR_juno = select2(true_stereo, wR_m, wR_ts);

    // --- Dimension D ---
    // A single modulated copy sent anti-phase to L and R, so the wet ends
    // up purely in the side channel and cancels exactly on a mono sum.
    // Mono path takes the summed input, true stereo takes one BBD per
    // channel; both feed the same amount of signal into the output stage.
    wD_m    = de.fdelay(MAXN, dtD, mono);
    wD_ts   = de.fdelay(MAXN, tsD_L, L) + de.fdelay(MAXN, tsD_R, R);
    wD      = select2(true_stereo, wD_m, wD_ts) * dimMix;

    wL_dim  = wD;
    wR_dim  = 0.0 - wD;

    // --- Ensemble ---
    // Three taps panned left / right / centre. In true stereo the outer taps
    // take one input channel each and the centre tap the sum, which keeps the
    // line count at three either way.
    ensIn0  = select2(true_stereo, mono, L);
    ensIn1  = select2(true_stereo, mono, R);
    e0      = de.fdelay(MAXN, ensDt(0), ensIn0);
    e1      = de.fdelay(MAXN, ensDt(1), ensIn1);
    e2      = de.fdelay(MAXN, ensDt(2), mono);
    wL_ens  = (e0 + e2 * 0.5) * ENS_GAIN;
    wR_ens  = (e1 + e2 * 0.5) * ENS_GAIN;

    wL_raw = select2(juno, select2(dimD, wL_ens, wL_dim), wL_juno);
    wR_raw = select2(juno, select2(dimD, wR_ens, wR_dim), wR_juno);
    wL     = wL_raw : fi.svf.hp(hp_freq,0.707) : fi.svf.lp(lp_freq,0.707);
    wR     = wR_raw : fi.svf.hp(hp_freq,0.707) : fi.svf.lp(lp_freq,0.707);
    // outL   = L * dry + wL * wet;
    // outR   = R * dry + wR * wet;
    // Mid/side widening of the wet signal; unity in Dimension D (pure side).
    width_eff = select2(dimD, width, 1.0);
    mid    = (wL + wR) * 0.25;
    side   = (wL - wR) * 0.25;
    outL   = mid + side * width_eff;
    outR   = mid - side * width_eff;
};

