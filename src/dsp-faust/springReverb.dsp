// -*-Faust-*-

declare author "Klaus Scheuermann after Daniel Leonov and faust standard library";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Spring Reverb";
declare unique_id "LAsr";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

declare graph "analyzer";

import("stdfaust.lib");


// UI

ui_main(x) = hgroup("main",x);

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

predelay_time = uiBottomLeft(vslider("[0] Predelay [style:knob][unit:ms][symbol:predelay][label:Predelay][accentcolor:05]",0,0,500,1) * ma.SR /1000);

dwell   = uiBottomLeft(vslider("[1] Dwell [style:knob][unit:%][symbol:dwell][label:Dwell][accentcolor:01][bracket:SPRING]", 50, 0, 100, 1)) /100;
tension = uiBottomLeft(vslider("[2] Tension [style:knob][unit:%][symbol:tension][label:Tension][accentcolor:02][bracket:SPRING]", 50, 0, 100, 1)) /100;
tone    = uiBottomLeft(vslider("[3] Tone [style:knob][unit:%][symbol:tone][label:Tone][accentcolor:03]", 40, 0, 100, 1)) /100;

// One knob for threshold/ratio/range/attack/release (see ducker below).
duck_amount = uiBottomRight(vslider("[6] Duck [style:knob][unit:%][symbol:duck_amount][label:Duck][accentcolor:04][bracket:DYNAMICS]", 0, 0, 100, 1)) / 100;
duck_meter  = uiMeters(hbargraph("[0] Duck GR [unit:dB][symbol:duck_meter][label:Duck GR][accentcolor:04]", 0, 18));

volL = 1; //uiBottomRight(vslider("[5]Spring L [style:knob][unit:dB][symbol:Left][label:volL][accentcolor:04][bracket:SPRINGS]",0,-60,0,1)) : ba.db2linear;
volC = uiBottomLeft(vslider("[4]Spring C [style:knob][unit:dB][symbol:Center][label:vol C][accentcolor:04]",-60,-60,0,1)) : ba.db2linear;
volR = 1; //uiBottomRight(vslider("[7]Spring R [style:knob][unit:dB][symbol:Right][label:volR][accentcolor:04][bracket:SPRINGS]",0,-60,0,1)) : ba.db2linear;

// Mid/side trim on the wet signal, after the springs and the pre-delay.
width = uiBottomRight(vslider("[8]Width [style:knob][unit:%][symbol:stereo_width][label:Width][accentcolor:05][bracket:MIXER]", 100, 0, 200, 1)) / 100 : smoo(1.0);

// Wet path only (see de-esser below).
hflim_amount = uiBottomRight(vslider("[7] De-Ess [style:knob][unit:%][symbol:deess_amount][label:De-Ess][accentcolor:02][bracket:DYNAMICS]", 0, 0, 100, 1)) / 100;
hflim_meter  = uiMeters(hbargraph("[1] De-Ess GR [unit:dB][symbol:deess_meter][label:De-Ess GR][accentcolor:02]", 0, 18));


crossfeed = uiBottomRight(vslider("[5]crossfeed [style:knob][unit:%][symbol:crossLR][label:X-feed][accentcolor:05]", 0,0,100,1)) / 100;
// Dry/wet balance: at 0 both paths pass at unity; toward Wet attenuates dry,
// toward Dry attenuates wet. Linear in amplitude; the ends mute fully.
faderMinDb = -70;
faderGain(db) = ba.db2linear(db) * (db > faderMinDb);

mix = uiBottomRight(vslider("[9]Dry-Wet[style:knob][unit:%][symbol:mix][label:Dry-Wet][accentcolor:06][bracket:MIXER][easy]", 0, -100, 100, 1)) / 100 : si.smoo;

mixAttenDb(amount) = ba.linear2db(max(0.000001, 1 - amount));

mixDry = faderGain(mixAttenDb(max(0, mix)));
mixWet = faderGain(mixAttenDb(max(0, 0 - mix)));


// in --+------------------------- dry ------> * mixDry --+--> out
//      |                                                   |
//      +--> deess --+--> springs --> width --> duck --> * mixWet
//                   |                           ^
//                   +-------- key (mono) -------+
//
// The duck key is taken after the de-esser, ahead of the pre-delay; the
// reduction is applied to the finished wet signal, so the tail itself ducks.
process = _,_ <: (dryside, wetside) :> _,_
with {
    dryside = par(i, 2, *(mixDry));
    wetside = hfLimit : wetpath : par(i, 2, *(mixWet));
};

wetpath = _,_ <: (springreverb_stereo : stereoWidth(width)), keymono : duckapply;

keymono(a, b) = (a + b) * 0.5;

// predelay
predelay = par(i,2,de.sdelay(192000,1024,predelay_time));


springreverb_stereo(l,r) = 
                            (l + (r*crossfeed) : (_ * ((-6 * crossfeed) : ba.db2linear)) : (spring(dwell, 10, tone, tension, 0) * volL)), 
                            (r + (l*crossfeed) : (_ * ((-6 * crossfeed) : ba.db2linear)) : (spring(dwell, 10, tone, tension, 1)* volR)),
                            (((l+r)*0.5) : (spring(dwell, 10, tone, tension, 2) * volC <: _,_))
                            :> _,_ : predelay
;


spring(dwell_aux, blend_aux, tone_aux, tension_aux, springs) =
    reverb
with {
    sample_rate_hz = ma.SR;  // For plugins 

    // Parameter remapping from external [0..1] to internal [0..10]
    dwell = dwell_aux * 10;
    //blend = blend_aux * 10;
    tone = tone_aux * 10;
    tension = tension_aux * 10;

    clamp(x, lo, hi) = max(lo, min(hi, x));  // Enforce UI-style parameter limits when called from the library

    dwell_ctrl = clamp(dwell, 0, 10);
    //blend_ctrl = clamp(blend, 0, 10);
    tone_ctrl = clamp(tone, 0, 10);
    tension_ctrl = clamp(tension, 0, 10);
    springs_index = clamp(round(springs), 0, 2);  // Mirror original UI bounds to keep fits/stability safe

    // Quadratic fit from original dwell sweep measurements.
    // Sweep: ({0.0, 0.26}, {5.0, 0.31}, {10.0, 0.33})
    // https://www.wolframalpha.com/input?i=quadratic+fit+calculator&assumption=%7B%22F%22%2C+%22QuadraticFitCalculator%22%2C+%22data%22%7D+-%3E%22%28%7B0.0%2C+0.26%7D%2C+%7B5.0%2C+0.31%7D%2C+%7B10.0%2C+0.33%7D%29%22
    feedback_gain_linear = dwell_ctrl * (-0.0006 * dwell_ctrl + 0.013) + 0.26;
    //wet_gain_linear = blend_ctrl * 0.08;  // Kept linear to save CPU

    // "Tone"
    // Affects only wet signal, aplies some makeup gain to compensate for lost HF energy
    // Sweep: ({0.0, 1500}, {5.0, 6000}, {10.0, 20000})
    // https://www.wolframalpha.com/input?i=quadratic+fit+calculator&assumption=%7B%22F%22%2C+%22QuadraticFitCalculator%22%2C+%22data%22%7D+-%3E%22%28%7B0.0%2C+1500%7D%2C+%7B5.0%2C+6000%7D%2C+%7B10.0%2C+20000%7D%29%22
    lowpass_freq_hz = tone_ctrl * (190 * tone_ctrl + 50) + 1500;
    makeup_gain = 0.5 * min(5, 1 + 2000 / lowpass_freq_hz);  // Protect against extreme HF loss

    // "Tension"
    // Affects base delay time of main delay lines. Higher delays result in more lush sound, but with noticeable predelay.
    // Lower values result in less diffused sound.
    // It affects the tail length, along with "Dwell" control.
    // Sweep: ({0.0, 0.07}, {5.0, 0.042}, {10.0, 0.03})
    // https://www.wolframalpha.com/input?i=quadratic+fit+calculator&assumption=%7B%22F%22%2C+%22QuadraticFitCalculator%22%2C+%22data%22%7D+-%3E%22%28%7B0.0%2C+0.07%7D%2C+%7B5.0%2C+0.042%7D%2C+%7B10.0%2C+0.03%7D%29%22
    base_spring_delay_s = tension_ctrl * (0.00032 * tension_ctrl - 0.0072) + 0.07;
    spread = spread_choice(springs_index);

    diffusion_delay_max_samples = 0.035 * sample_rate_hz : round;  // Should be large enough to accomodate largest delay length returned by diffusion_delay_samples()
    spring_delay_max_samples = 0.08 * sample_rate_hz : round;  // Should be >= than largest value returned by spring_delay_samples()
    spring_comb_filter_delay_max_samples = 0.13 * sample_rate_hz : round;  // Should be >= than largest value returned by spring_comb_filter_delay_samples()
    
    N = 8;  // Number of diffusion and delay lines

    // Calculates delay time in samples for each delay line
    // min_..max_ - target delay time range in seconds
    // bins - number of bins (intervals) in that delay range, each parallel bus line is working on it its own bin
    // bin - number of the bin
    diffusion_delay_samples(min_, max_, bin, bins) =
        abs(min_ + ((max_ - min_) / bins) * bin) * sample_rate_hz : round;

    // Initial diffusion. Long enough to sound like a reverb instead of slapback delay,
    // but short enough to not smear the "springiness" of the reverb that comes after it.
    // The delay lengths are pretty arbitrary here.
    diffusion =
        par(i, N, de.delay(diffusion_delay_samples(0.05, 0.020, i, 8), diffusion_delay_max_samples))
        : ro.hadamard(N)
        : polarity_flips_a
        : par(i, N, de.delay(diffusion_delay_samples(0.009, 0.030, i, N), diffusion_delay_max_samples))
        : ro.hadamard(N)
        : polarity_flips_b
        : par(i, N, de.delay(diffusion_delay_samples(0.010, 0.025, i, N), diffusion_delay_max_samples))
        : ro.hadamard(N)
        : polarity_flips_c
        : par(i, N, de.delay(diffusion_delay_samples(0.009, 0.032, i, N), diffusion_delay_max_samples))
    with {
        // Polarity flips add subtle decorrelation between parallel paths (optional in original).
        polarity_flips_a = _, *(-1), _, _, *(-1), _, *(-1), *(-1);  // 2 5 6 7
        polarity_flips_b = *(-1), _, _, *(-1), _, _, _, *(-1);      // 1 4 8
        polarity_flips_c = _, *(-1), *(-1), _, _, _, *(-1), _;      // 2 3 7
    };

    // Basic building block for delay lines
    spring(d, lp) = de.delay(spring_delay_max_samples, d) : fi.lowpass(1, lp);

    spring_delay_samples(i) =
        (base_spring_delay_s + ba.take(i + 1, offsets) * spread) * sample_rate_hz : round
    with {
        // Prime offsets give a lively set of inharmonic spring modes.
        offsets = 1, 2, 3, 5, 7, 11, 13, 17;
    };

    // Core of the reverb: feedback delay lines with these timings give the "springy" character.
    delay_lines = par(i, N, spring(spring_delay_samples(i), lowpass_freq_hz) : aa.hardclip);

    // Introduces crosstalk between indicidual channels, so instead of
    // having N individual feedback loops, we have one multi-channel loop.
    feedback_lines = ro.hadamard(N) : par(i, N, *(feedback_gain_linear));

    // Diffuse -> Delay lines with feedback loop.
    reverb = *(0.01) <: diffusion
        : (si.bus(N * 2) :> delay_lines) ~ (feedback_lines)
        :> fi.highpass(1, 150) : *(makeup_gain);

    spread_choice(idx) = ba.if(idx == 0, 0.2e-5, ba.if(idx == 1, 5.0e-4, 2.8e-5));
};


//======================== helpers ============================================
// Smooths the offset from the default, so the smoother starts at rest.
smoo(dflt, x) = (x - dflt) : si.smoo : +(dflt);
lerp(a, b, t) = a + (b - a) * t;


//======================== stereo width =======================================
// Mid/side trim: 0% collapses to mono, 100% passes through untouched, 200%
// cancels the centre. Sits on the wet signal only.
stereoWidth(w) = _,_ <: (*(a),*(b) :> _), (*(b),*(a) :> _)
with {
    a = 0.5 * (1 + w);
    b = 0.5 * (1 - w);
};


//======================== ducker =============================================
// Ducks the finished reverb while the source plays. One knob interpolates
// each parameter between its 0% and 100% values.
duckThreshAt0 = -12;    duckThreshAt100 = -40;    // dB
duckRatioAt0  = 1.0;    duckRatioAt100  = 8.0;
duckRangeAt0  = 0;      duckRangeAt100  = 18;     // dB, ceiling on the duck
duckAttAt0    = 0.005;  duckAttAt100    = 0.002;  // s, fast: catch the onset
// Release shortens with Amount, so a deep duck still recovers between phrases.
duckRelAt0    = 0.300;  duckRelAt100    = 0.150;  // s

duck_thresh = lerp(duckThreshAt0, duckThreshAt100, duck_amount);
duck_ratio  = lerp(duckRatioAt0,  duckRatioAt100,  duck_amount);
duck_range  = lerp(duckRangeAt0,  duckRangeAt100,  duck_amount);
duck_att    = lerp(duckAttAt0,    duckAttAt100,    duck_amount);
duck_rel    = lerp(duckRelAt0,    duckRelAt100,    duck_amount);

// Ratio 1.0 at 0% gives exactly unity gain. Mono key: one gain for both channels.
duckapply(l, r, k) = attach(l * g, redDb : duck_meter), r * g
with {
    envDb = an.amp_follower_ar(duck_att, duck_rel, k)
          : max(ba.db2linear(-120)) : ba.linear2db;

    redDb = min(max(0, envDb - duck_thresh) * (1 - 1 / duck_ratio), duck_range);
    g     = ba.db2linear(0 - redDb);
};


//======================== de-esser ===========================================
// High-frequency limiter at the head of the wet path. Detection compares the
// high band's envelope to the body band's (dB difference), so it is
// level-independent. One macro interpolates all four parameters between their
// 0% and 100% values; Range 0 dB at 0% is a true bypass.
hfLimSplitAt0  = 5000;  hfLimSplitAt100  = 4500;  // Hz - crossover; lower reaches further down into the "sh" range
hfLimThreshAt0 =   -2;  hfLimThreshAt100 =   -14; // dB - how far the high band must stick out before it counts
hfLimRatioAt0  =    2;  hfLimRatioAt100  =     8; //    - how hard the excess is squeezed
hfLimRangeAt0  =    0;  hfLimRangeAt100  =    18; // dB - ceiling on total reduction

// Absolute gate, so near-silence (spectrally flat, so "bright") does not trigger.
hfLimGateDb   = -60;  // dBFS - floor; below this the limiter idles
hfLimGateKnee =  12;  // dB   - fade-in range above the floor (full effect at -48)

hflim_split  = lerp(hfLimSplitAt0,  hfLimSplitAt100,  hflim_amount);
hflim_thresh = lerp(hfLimThreshAt0, hfLimThreshAt100, hflim_amount);
hflim_ratio  = lerp(hfLimRatioAt0,  hfLimRatioAt100,  hflim_amount);
hflim_range  = lerp(hfLimRangeAt0,  hfLimRangeAt100,  hflim_amount);

// Linked stereo: one gain from the mono sum drives both channels.
hfLimit(l, r) = attach(l : shelf, reductionDb : hflim_meter), (r : shelf)
with {
    // Detector bands only, so a true highpass is used (`mono - lowpass` would
    // roll off at only 6 dB/oct).
    mono = (l + r) * 0.5;
    low  = fi.lowpass(4, hflim_split, mono);
    high = fi.highpass(4, hflim_split, mono);

    // Floored so silence cannot produce NaN.
    envDb(att, rel, x) = an.amp_follower_ar(att, rel, x)
                       : max(ba.db2linear(-120)) : ba.linear2db;

    hiDb  = envDb(0.001, 0.03, high);
    refDb = envDb(0.001, 0.03, low);

    // Broadband level for the gate, released slower than the ratio detector.
    inDb = envDb(0.001, 0.1, mono);
    gate = min(1, max(0, (inDb - hfLimGateDb) / hfLimGateKnee));

    // dB the high band sticks out above the body band, relative to normal voice
    // spectral tilt; only the excess over threshold is limited.
    excess = max(0, hiDb - refDb - hflim_thresh);

    // The reduction is gated, so the meter reads 0 when idle.
    reductionDb = min(excess * (1 - 1 / hflim_ratio), hflim_range) * gate;

    // Reduction is a TPT SVF high shelf on the full-band signal (safe to
    // modulate); at 0 dB it passes the signal through untouched.
    shelf = fi.svf.hs(hflim_split, 0.7, 0 - reductionDb);
};
