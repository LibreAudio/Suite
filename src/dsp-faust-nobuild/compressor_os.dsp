// -*-Faust-*-

declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Compressor";
declare unique_id "LAco";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// number of channels. The mid/side path below assumes exactly 2.
Nch = 2;

// The engine takes 4 inputs (1-2 audio, 3-4 sidechain); `process` presents 2
// and feeds the sidechain pair a copy of the audio (see the bottom of the file).

maxGR = -60; // meter floor, also the widest Range setting
maxMeter = -20;

maxLookaheadSamples = 9600; // 50 ms at 192 kHz

//======================= GUI =======================

comp_group(x)  = vgroup("Compressor", x);
meter_group(x) = comp_group(vgroup("[1]Meters", x));
knob_group(x)  = comp_group(hgroup("[0]Controls", x));

ctl_group(x)   = knob_group(hgroup("[0]Compression Control", x));
env_group(x)   = knob_group(hgroup("[1]Compression Response", x));
det_group(x)   = knob_group(hgroup("[2]Detector", x));
sc_group(x)    = knob_group(hgroup("[3]Sidechain Filter", x));
sat_group(x)   = knob_group(hgroup("[4]Saturation", x));
out_group(x)   = knob_group(hgroup("[5]Output", x));

//---- gain computer ----

threshold = ctl_group(vslider("[0]Threshold[unit:dB][symbol:threshold]
      [tooltip: Level above which the signal is compressed]",
                              -18, maxGR, 0, 0.1));

ratio = ctl_group(vslider("[1]Ratio[scale:log][symbol:ratio]
      [tooltip: dB in per dB out above the threshold. 1 = no compression]",
                          4, 1, 20, 0.01));

// slope = the fraction of every dB of overshoot that gets removed
slope = 1 - 1 / max(1, ratio);

knee = ctl_group(vslider("[2]Knee[unit:dB][symbol:knee]
      [tooltip: Width of the soft transition around the threshold. The ratio
       reaches its full value knee/2 dB above the threshold and is 1:1
       knee/2 dB below it]",
                         6, 0, 24, 0.1));

range = ctl_group(vslider("[3]Range[unit:dB][symbol:range]
      [tooltip: Ceiling on total gain reduction. The compressor never pulls
       the signal down by more than this, no matter how far over threshold]",
                          60, 0, 0 - maxGR, 0.1));
rangeKnee = knee; 

// rangeKnee = ctl_group(vslider("[4]Range Knee[unit:dB][symbol:range_knee]
//       [tooltip: Softens the approach to the Range ceiling the same way Knee
//        softens the approach to the threshold. 0 = hard clamp]",
//                               6, 0, 24, 0.1));

// Per-channel depth trims (L/R or M/S), applied after linking so they still
// separate the channels at Link 100%.

scaleLM = ctl_group(vslider("[5]Scale L/M[unit:%][symbol:scale_lm]
      [tooltip: Multiplies the gain reduction on channel 1 - left, or mid when
       Mid / Side is on. 0% = that channel is not compressed at all whatever
       the other settings say, 100% = as computed, 200% = twice as many dB of
       reduction. Applied before Range, so the Range ceiling still holds]",
                            100, 0, 200, 1)) / 100;

scaleRS = ctl_group(vslider("[6]Scale R/S[unit:%][symbol:scale_rs]
      [tooltip: Multiplies the gain reduction on channel 2 - right, or side when
       Mid / Side is on. Pulling this below Scale L/M compresses the centre
       harder than the edges of the image, which is the usual mid/side move]",
                            100, 0, 200, 1)) / 100;

chanScale(0) = scaleLM;
chanScale(1) = scaleRS;

//---- ballistics ----

attack = env_group(vslider("[0]Attack[unit:ms][scale:log][symbol:attack]
      [tooltip: How fast the gain moves toward a deeper reduction. Read as a
       1/e time constant at Attack Curve +1, or as the time to cover 20 dB at
       Attack Curve 0 and below]",
                           10, 0.01, 100, 0.01)) * 0.001;

attackCurve = env_group(vslider("[1]Attack Curve[symbol:attack_curve]
      [tooltip: Shape of the attack ramp. +1 = exponential, analog-style: quick
       off the mark then easing in, and Attack reads as a time constant.
       0 = straight line in dB. -1 = creeps in then snaps shut at the end]",
                                1, -1, 1, 0.01));

hold = env_group(vslider("[2]Hold[unit:ms][symbol:hold]
      [tooltip: How long the gain reduction is frozen at its deepest point
       before release is allowed to start]",
                         0, 0, 100, 0.1)) * 0.001;

release = env_group(vslider("[3]Release[unit:ms][scale:log][symbol:release]
      [tooltip: How fast the gain moves back up toward a lighter reduction. Read
       as a 1/e time constant at Release Curve +1, or as the time to cover 20 dB
       at Release Curve 0 and below. With Release S-Curve on it is the time to
       cover 20 dB at every Release Curve setting, and shallower recoveries
       take proportionally less]",
                            150, 1, 2000, 0.1)) * 0.001;

releaseCurve = env_group(vslider("[4]Release Curve[symbol:release_curve]
      [tooltip: Shape of the release ramp. +1 = exponential, analog-style: lets
       go quickly then a long tail, and Release reads as a time constant.
       0 = straight line in dB. -1 = hangs, then lets go all at once.
       With Release S-Curve on this slides where the ramp is steepest instead]",
                                 1, -1, 1, 0.01));

releaseS = env_group(checkbox("[5]Release S-Curve[symbol:release_s]
      [tooltip: Eases the release out of the reduction and back into unity
       instead of running at full speed at one end. Release Curve still pushes
       and pulls it, sliding the steep part of the ramp between roughly 1 dB
       and 20 dB from the target - late and abrupt at -1, early and gentle at
       +1 - but both ends keep the soft landing. Affects release only]"));

autoRelease = env_group(vslider("[6]Auto Release[unit:%][symbol:auto_release]
      [tooltip: Program dependence. Stretches Release in proportion to how much
       reduction has been sustained recently, so isolated peaks let go quickly
       while a loud passage releases slowly and stops pumping. 0% = fixed]",
                                0, 0, 100, 1)) / 100;

lookaheadMs = env_group(vslider("[7]Lookahead[unit:ms][symbol:lookahead]
      [tooltip: Delays the audio so the gain is already down when the transient
       arrives. Reported to the host as latency and compensated. 0 = off]",
                                0, 0, 50, 0.1));

holdSamples    = hold * ma.SR;

lookaheadDelay = int(lookaheadMs * ma.SR / 1000);

// Wet path latency: lookahead plus the oversampler's group delay when it is on.
// The dry is delayed by the same total.
totalLatency   = lookaheadDelay + osLatency;

// Widest either half can be (meter range and delay line length).
maxLatency     = maxLookaheadSamples + OSTAPS;

// Auto Release window, and the sustained reduction that doubles the release.
autoTau   = 0.5;
autoRefDb = 6;

// dB span the time knobs refer to at curve 0
curveRef = 20;

// max factor the curve may scale the nominal rate by, either direction
curveBound = 8;

// ---- S-curve release ----
// The ramp is measured as a fraction of its own span (sp), so the S has the
// same shape at 2 dB as at 20 dB.
//
// sPeakMid    steepest point at Release Curve 0, as a fraction of the span
// sPeakSpread how far Release Curve slides it (0.25 .. 0.81)
// sBound      clamp on the shape's rate factor (sets how soft the landing is)
// sSpanFloor  smallest span in dB
sPeakMid    = 0.45;
sPeakSpread = 1.8;
sBound      = 64;
sSpanFloor  = 0.5;

sPeak = sPeakMid * pow(sPeakSpread, releaseCurve);

// Decay of the remembered span, tied to Release.
sSpanTau  = max(0.05, 4 * release);
sSpanPole = ba.tau2pole(sSpanTau);

// sNorm: closed-form transit time of the raw shape, divided out so Release
// keeps its meaning (time to cover curveRef dB) at any Release Curve.
sNorm = sPeak * (log(sBound) + 1) / 2 + (1 + 1 / (sBound * sBound)) / (4 * sPeak);

// Rate multiplier: a hump in the remaining fraction w, peaking at sPeak (the
// harmonic mean of the w^-1 and w^+1 laws).
sShape(dist, span) = sNorm * 2 * sPeak * w / (sPeak * sPeak + w * w)
with {
    w = min(1, max(1 / sBound, dist / span));
};

//---- detector ----

peakRms = det_group(vslider("[0]Peak / RMS[unit:%][symbol:peak_rms]
      [tooltip: What the detector measures. 0% = peak, catches every transient.
       100% = RMS over the window below, follows loudness and ignores spikes]",
                            0, 0, 100, 1)) / 100;

rmsTime = det_group(vslider("[1]RMS Time[unit:ms][symbol:rms_time]
      [tooltip: Averaging window of the RMS half of the detector. Has no effect
       at Peak / RMS 0%]",
                            10, 0, 250, 0.1)) * 0.001;

feedback = det_group(vslider("[2]Feedback[unit:%][symbol:feedback]
      [tooltip: Where the detector listens. 0% = feed-forward (detector sees
       the input, exact ratio), 100% = feed-back (detector sees the compressed
       output, softer and more program dependent)]",
                             0, 0, 100, 1)) / 100;

link = det_group(vslider("[3]Link[unit:%][symbol:link]
      [tooltip: 0% = every channel gets its own gain reduction, 100% = all
       channels follow the most-reduced one, so the stereo image never shifts]",
                         100, 0, 100, 1)) / 100;

msOn = det_group(checkbox("[4]Mid / Side[symbol:mid_side]
      [tooltip: Compress mid and side separately instead of left and right.
       Note the common Input and Output sections already carry a global
       mid/side switch that wraps every plugin the same way]"));

//---- sidechain source and filter ----
// Shapes what the detector hears, never the audio.

scMix = sc_group(vslider("[0]SC Mix[unit:%][symbol:sc_mix]
      [tooltip: Crossfades the detector between the plugin's own audio (0%) and
       the external sidechain (100%). While the sidechain pair is fed from a
       copy of the audio it does little beyond bypassing Feedback, but the
       parameter is here so the layout does not change once the real inputs
       are wired up]",
                         0, 0, 100, 1)) / 100;

scHp = sc_group(vslider("[1]SC High Pass[unit:Hz][scale:log][symbol:sc_hp]
      [tooltip: Keeps bass out of the detector so kick and low end stop driving
       the whole gain envelope. 20 Hz = effectively off]",
                        20, 20, 500, 1));

scLp = sc_group(vslider("[2]SC Low Pass[unit:Hz][scale:log][symbol:sc_lp]
      [tooltip: Keeps air and hiss out of the detector. 20 kHz = effectively off]",
                        20000, 1000, 20000, 1));

scTilt = sc_group(vslider("[3]SC Tilt[unit:dB][symbol:sc_tilt]
      [tooltip: Broad weighting of the detector across the spectrum, pivoting at
       SC Freq. Positive makes it hear highs, so it reacts to sibilance and
       cymbals; negative makes it hear the low end]",
                          0, -12, 12, 0.1));

scFreq = 700;

scRes = 0.7; // shelf Q for the tilt pair - flat, no bump at the pivot

//---- saturation ----

// Drive sets how much, the rest what kind: Colour -> curve -> Colour undone,
// inside the band split (see Output colour).

satDepth = sat_group(vslider("[0]Drive[unit:%][symbol:drive]
      [tooltip: How much harmonic colour the output stage adds, scaled by how
       hard the compressor is working. At 0% it is an exact bypass, and it
       stays one at any setting while the compressor is idle - the drive is
       tied to gain reduction, so a passage that is not being compressed is
       not being coloured either. Only the low band is saturated, so the top
       end stays clean - Colour below moves where that boundary effectively
       sits]",
                             0, 0, 100, 1)) / 100 : si.smoo;

// two entries, so a radio
satCurveSel = sat_group(nentry("[1]Curve[symbol:curve]
      [style:radio{'Tanh':0;'Smootherstep':1}]
      [tooltip: Shape of the saturating curve. Tanh is asymptotic - it
       approaches the ceiling and never reaches it, so it stays soft however
       hard it is driven. Smootherstep reaches full saturation at a finite
       level and is flat beyond it, which is a firmer, more clipper-like knee
       and a faster rise in harmonics as the drive comes up]",
                               0, 0, 1, 1)) : int;

satColourDb = sat_group(vslider("[2]Colour[unit:dB][symbol:colour]
      [tooltip: Tilts the spectrum into the saturator and untilts it after, so
       the tone is unchanged and only the distortion moves. Up = the low mids
       reach the curve as well as the bass, and the harmonics come out darker;
       down = the bass alone drives it and the grit lands higher. Pivots at
       630 Hz; the span end to end is twice this. 0 dB is an exact bypass]",
                                0, -12, 12, 0.1));

satAsym = sat_group(vslider("[3]Asymmetry[unit:%][symbol:asymmetry]
      [tooltip: How far off centre the signal sits on the curve. 0% is
       symmetric and gives odd harmonics only, which is the hard, console-ish
       sound; away from it the curve is lopsided and even harmonics come in,
       which read as warmth. The sign picks which half of the waveform gets
       squashed. Defaults to 50%, which is the fixed asymmetry this stage used
       to have and the reason it sounded the way it did]",
                            50, -100, 100, 1)) / 100 : si.smoo;

// radio, because checkboxes always initialise to 0
satDcOn = sat_group(nentry("[4]DC Filter[symbol:dc_filter]
      [style:radio{'Off':0;'On':1}]
      [tooltip: Removes the offset asymmetric saturation leaves behind. It is
       taken off the harmonics the curve generates rather than off the audio,
       so the signal itself is not high-passed and turning the Drive up cannot
       thin out the bottom end]",
                           1, 0, 1, 1)) : si.smoo;

// named satOsFactor, not os -- `os` is the oscillators library's prefix
satOsFactor = sat_group(nentry("[5]Oversampling[symbol:oversampling]
      [style:radio{'Off':0;'2x':1;'4x':2;'8x':3}]
      [tooltip: Suppresses the aliasing the curve generates. Off adds no
       latency at all; every other setting costs 40 samples, reported to the
       host and compensated]",
                               0, 0, 3, 1)) : int;

//---- output ----

// In audio-path order: makeup, then the blend.

makeupDb = out_group(vslider("[0]Makeup[unit:dB][symbol:makeup]
      [tooltip: Output trim, to put back the level the compressor took away.
       Applied after the gain stage and after the colour, so it lifts the whole
       signal and does not feed back into the detector, change where the
       threshold sits, or change how hard the output stage is driven]",
                             0, -12, 24, 0.1));

drywet = out_group(vslider("[1]Dry / Wet[unit:%][symbol:drywet]
      [tooltip: Blend of the compressed signal against the untouched input, for
       parallel compression. 100% = compressor only, 0% = bypassed. The dry
       side is delayed to match Lookahead, so the two stay phase aligned and
       the blend never combs]",
                           100, 0, 100, 1)) / 100 : si.smoo;

// Smoothed (multiplies the audio directly).
makeupGain = makeupDb : si.smoo : ba.db2linear;

// Shelf pair pivoting at scFreq.
scFilter = fi.highpass(2, scHp)
         : fi.lowpass(2, scLp)
         : fi.svf.ls(scFreq, scRes, 0 - scTilt)
         : fi.svf.hs(scFreq, scRes, scTilt);

//---- meters ----

meter1 = _ <: (_, (max(maxMeter) : meter_group(hbargraph("[0]GR 1[unit:dB][symbol:gr_1]", maxMeter, 0)))) : attach;
meter2 = _ <: (_, (max(maxMeter) : meter_group(hbargraph("[1]GR 2[unit:dB][symbol:gr_2]", maxMeter, 0)))) : attach;

//meter1 = _ <: (_, ( ma.neg : min(maxMeter) : meter_group(hbargraph("[0]GR 1[unit:dB][symbol:gr_1]", 0, maxMeter)))) : attach;
//meter2 = _ <: (_, ( ma.neg : min(maxMeter) : meter_group(hbargraph("[1]GR 2[unit:dB][symbol:gr_2]", 0, maxMeter)))) : attach;

chanMeter(0) = meter1;
chanMeter(1) = meter2;

// The build reports this symbol as plugin latency (src/templates/dsp.cpp.in):
// lookahead plus oversampler.
latency_meter = attach(_, totalLatency :
    meter_group(hbargraph("[2]latency_samples[symbol:latency_samples]", 0, maxLatency)));

//======================= Level detector =======================
// Peak and RMS crossfaded in dB; RMS collapses to |x| as rmsTime -> 0.

levelDb(x) = it.interpolate_linear(peakRms, peakDb, rmsDb)
with {
    peakDb = abs(x)
           : max(ma.EPSILON)
           : ba.linear2db;

    rmsDb  = x * x
           : si.smooth(ba.tau2pole(max(rmsTime, 1e-6)))
           : sqrt
           : max(ma.EPSILON)
           : ba.linear2db;
};

//======================= Gain computer =======================
// Gain reduction in dB (<= 0), with a quadratic soft knee matching value and
// slope at both ends.

gainComputer(level) = select3(zone, 0, softPart, hardPart)
with {
    over     = level - threshold;
    zone     = (over > 0 - knee / 2) + (over > knee / 2);
    softPart = 0 - slope * pow(over + knee / 2, 2) / (2 * max(ma.EPSILON, knee));
    hardPart = 0 - slope * over;
};

//======================= Range ceiling =======================
// Mirrored soft knee into the Range floor.

rangeLimit(gr) = select3(zone, lim, soft, gr)
with {
    lim  = 0 - range;
    d    = gr - lim;

    // Knee capped at 2*range, keeping the soft floor at or below 0 dB.
    rk   = min(rangeKnee, 2 * range);

    zone = (d > 0 - rk / 2) + (d > rk / 2);
    soft = lim + pow(d + rk / 2, 2) / (2 * max(ma.EPSILON, rk));
};

//======================= Ballistics =======================
// Rate law instead of a one-pole, so the curve shape is adjustable:
//
//     step per sample = (curveRef / (time * SR)) * (|target - y| / curveRef)^m
//
//   m = +1  exponential, `time` is the 1/e time constant
//   m =  0  linear in dB, curveRef dB per `time`
//   m = -1  hangs back, then accelerates into the target
//
// The step depends only on the current distance, so target reversals have no
// progress to reset.
//
// Release S-Curve replaces the power of m on the release side:
//
//     step per sample = (curveRef / (time * SR)) * sNorm * 2f w / (f^2 + w^2)
//
// with w = remaining fraction of the span and f = steepest point (set by
// Release Curve). The span sp is a slowly decaying peak-hold of the distance.
//
// Hold freezes the gain during release until the counter runs out; any attack
// resets it.

ballistics = loop ~ si.bus(3) : (_, !, !)
with {
    loop(y, hc, sp, target) = ny, nhc, nsp
    with {
        diff = target - y;
        dist = abs(diff);
        atk  = diff < 0;        // target is lower: more gain reduction wanted

        nhc     = select2(atk, min(holdSamples, hc + 1), 0);
        holding = (diff > 0) * (nhc < holdSamples);

        nsp = max(sSpanFloor, max(dist, sp * sSpanPole));

        // Auto Release: slow average of recent reduction stretches the release.
        hist   = abs(y) : si.smooth(ba.tau2pole(autoTau));
        relEff = release * (1 + autoRelease * hist / autoRefDb);

        tSec = select2(atk, relEff, attack);
        m    = select2(atk, releaseCurve, attackCurve);

        // Transit time over curveRef is tSec/(1-m); corrected for m <= 0.
        norm = 1 / (1 - min(0, m));
        rate = norm * curveRef / max(ma.EPSILON, tSec * ma.SR);

        // S-curve: alternative step on the release side only. Selected as finished
        // steps so the power-law expression stays unchanged.
        powStep = rate * pow(min(curveBound, max(1 / curveBound, dist / curveRef)), m);
        sStep   = curveRef / max(ma.EPSILON, tSec * ma.SR) * sShape(dist, nsp);

        step = select2(releaseS * (1 - atk), powStep, sStep);

        // never overshoot the target
        delta = ma.signum(diff) * min(step, dist);

        ny  = select2(holding, y + delta, y);
    };
};

//======================= Gain reduction, N channels =======================
// One feedback loop, so the detector can see the output gain (Feedback 0% =
// feed-forward; in feedback the effective ratio rises with level).
//   gain computer -> link -> Scale -> Range -> ballistics
// In: Nch audio, Nch sidechain. Out: Nch gain reductions in dB.

grComputeN = loop ~ si.bus(Nch)
with {
    loop = ro.interleave(Nch, 3)
         : par(i, Nch, detTarget)
         : linkN(Nch, link)
         : par(i, Nch, *(chanScale(i)) : rangeLimit)
         : par(i, Nch, ballistics);

    // SC Mix crossfades the signals ahead of the filter; only the internal signal
    // carries the feedback gain.
    detTarget(grPrev, x, sc) = it.interpolate_linear(scMix, internal, sc)
                             : scFilter : levelDb : gainComputer
    with {
        internal = x * ba.db2linear(grPrev * feedback);
    };
};

// crossfade each channel's reduction against the deepest one
linkN(N, l) = si.bus(N)
            <: (si.bus(N), (ba.parallelMin(N) <: si.bus(N)))
            :  ro.interleave(N, 2)
            :  par(i, N, it.interpolate_linear(l));

//======================= Mid/side =======================
// Same encode/decode as common/input.dsp and common/output.dsp, so the two
// agree on scaling and cancel exactly when both are engaged.

msEnc(l, r) = select2(msOn, l, (l + r) * 0.5),
              select2(msOn, r, (l - r) * 0.5);

msDec(m, s) = select2(msOn, m, m + s),
              select2(msOn, s, m - s);

//======================= Oversampling =======================
//
// Polyphase oversampler as in clipper.dsp (coefficient tables duplicated at the
// bottom; keep them in step). The L-times oversampled signal is L parallel
// streams at the host rate:
//
//   up:    u_p[k] = sum_i h[iL+p] x[k-i]                          p = 0..L-1
//   down:  y[k]   = sum_i d[iL] v_0[k-i]
//                 + sum_{j=1..L-1} sum_i d[iL+L-j] v_j[k-i-1]     d = h/L
//
// The shaper is memoryless, so shaping each stream equals shaping the
// interleaved waveform. h is a Kaiser lowpass (beta 8.68), N = 40L+1, so 2x,
// 4x and 8x share a 40-sample delay. Off is a plain 1x shaper with no delay
// (switching to or from Off changes the latency).
//
// Oversampling matters mainly above ~2 kHz and with Colour up; 4x and 8x
// measure the same as 2x here. All branches run all the time (fixed cost).

OSTAPS  = 40;   // taps per phase; also the oversampler's host-rate latency
OSDELAY = 20;   // phase 0 is an exact pure delay of OSTAPS/2 samples

// Phase 0 is a pure delay (h[c + kL] = 0 for k != 0); the other phases are
// normalised to unity DC gain. Tables are looked up as hp(L, phase) because a
// pattern-matched list cannot be passed as an argument.
up(L)   = _ <: (@(OSDELAY), par(p, L - 1, fi.fir(hp(L, p + 1))));
down(L) = (@(OSDELAY), par(j, L - 1, fi.fir(hp(L, L - 1 - j)) : mem)) :> /(L);

osLatency = int(OSTAPS * (satOsFactor > 0));

// Delay for everything beside the oversampled path.
osAlign = de.delay(OSTAPS, osLatency);

// The drive is held constant across the subsamples of a host sample.
osShape(d) = _ <: (satShape(d), sh(2), sh(4), sh(8))
           : ba.selectn(4, satOsFactor)
with {
    sh(L) = up(L) : par(p, L, satShape(d)) : down(L);
};

//======================= Output colour =======================
// Saturating output stage after the gain and the mid/side decode, before
// makeup, driven by the gain reduction. Only the low band (first-order split
// at satXover) is shaped, so most harmonics stay below Nyquist. The shaper
// acts on absolute level, so hot signals colour more.
satXover    = 800;   // Hz - crossover; only what is below this gets shaped
satOrder    = 1;      // lowpass order for the split
satRefDb    = 12;     // gain reduction at which the drive reaches full

// Shaper drive at Drive 100% and satRefDb of reduction.
satDriveMax = 21;

// Operating point up the curve, in curve units (set by Asymmetry; 0.7 at 50%).
// Added after the drive, so it stays put at any drive. The ceiling keeps the
// normalising slope well away from zero for both curves (smootherstep goes
// flat at sqrt(pi)).
SATBIASMAX = 1.4;

satBias = SATBIASMAX * satAsym;

// Squared knob, spreading the useful range over the travel.
satDriveCurve(depth) = depth * depth;

// One drive for both channels from the deeper reduction, to keep the image
// centred.
satDriveOf(grDb) = satDriveCurve(satDepth) * satDriveMax * min(1, (0 - grDb) / satRefDb);

//---- the curves ----
//
// Two odd sigmoids normalised like LSP's dspu::sigmoid (f(0) = 0, f'(0) = 1,
// |f| <= 1). Smootherstep is clipper.dsp's cSmoor (slope 1.058 at 0, as LSP).
// Tanh is asymptotic (soft knee); smootherstep goes flat at x = sqrt(pi)
// (cleaner at low drive, harder at high drive).
INVSQPI = 0.564189583547756;    // 1/sqrt(pi) -- smootherstep input scale

clamp1(x) = max(0 - 1.0, min(1.0, x));

fTanh(x)  = ma.tanh(x);
fSmoor(x) = 2.0 * s * s * s * (10.0 + s * (0 - 15.0 + 6.0 * s)) - 1.0
with { t = clamp1(x * INVSQPI); s = 0.5 * (t + 1.0); };

// Closed-form derivatives (the shaper divides by them):
//   tanh: 1 - tanh^2
//   smootherstep: 1.875/sqrt(pi) * (1-t^2)^2, t = x/sqrt(pi)
dTanh(x)  = 1.0 - th * th with { th = ma.tanh(x); };
dSmoor(x) = 1.875 * INVSQPI * u * u with { t = clamp1(x * INVSQPI); u = 1.0 - t * t; };

NCURVES = 2;

satCurve(x)  = (fTanh(x), fSmoor(x)) : ba.selectn(NCURVES, satCurveSel);
satCurveD(x) = (dTanh(x), dSmoor(x)) : ba.selectn(NCURVES, satCurveSel);

// The shaper: drive, offset up the curve by satBias, subtract f(satBias) so
// the transfer passes through the origin, and divide by dd*f'(satBias) for
// unity small-signal gain. The offset adds even harmonics at every level
// (Asymmetry; 0% is symmetric, negative mirrors). The output can still carry
// DC (see dcStage).
satShape(d, x) = (satCurve(dd * x + satBias) - fb) / (dd * max(1e-6, satCurveD(satBias)))
with {
    dd = max(1e-6, d);   // 1e-6 only keeps the division defined;
    fb = satCurve(satBias);                         // d = 0 is handled below
};

//---- Colour (pre/de-emphasis) ----
//
// Tilt P before the shaper, exact inverse after (as in clipper.dsp):
// P^-1(C(P.s)) = s + P^-1.d, so the signal is restored and the distortion d is
// shaped by the inverse. Outside the 6 dB/oct band split it also moves what
// reaches the curve: Colour up lets higher content in, down leaves the bass.
// The inverse swaps numerator and denominator of an explicit first-order
// section; the zero is inside the unit circle, and Colour 0 is bit-exact.

SATCOLORFC = 630;                                 // pivot, Hz -- tiltEQ's default
satColorK  = tan(ma.PI * SATCOLORFC / ma.SR);
satColorR  = ba.db2linear(satColourDb) : si.smoo; // Nyquist gain; DC gets 1/r

// LF -> 1/r, HF -> r, unity at SATCOLORFC (span is twice the knob value).
satColorPre  = fi.tf1((satColorK + satColorR) / d, (satColorK - satColorR) / d,
                      (satColorK * satColorR - 1) / d)
with { d = satColorK * satColorR + 1; };

satColorPost = fi.tf1((satColorK * satColorR + 1) / d, (satColorK * satColorR - 1) / d,
                      (satColorK - satColorR) / d)
with { d = satColorK + satColorR; };

//---- DC ----
//
// The asymmetric curve rectifies, so the shaper's residual can carry DC
// (up to -17 dBFS at Asymmetry 100%). The blocker filters only the residual
// (the generated harmonics), so the linear path stays untouched.
satDcStage = _ <: (_, fi.dcblockerat(20)) : si.interpolate(satDcOn);

// The select makes Drive 0 (and an idle compressor) a bit-exact bypass; the
// band split and Colour pair do not reconstruct exactly in float. Paths beside
// the oversampler go through osAlign.
satColour(d, x) = select2(d > 0, x : osAlign, coloured)
with {
    pre      = x : satColorPre;
    low      = fi.lowpass(satOrder, satXover, pre);
    lowD     = low : osAlign;
    high     = pre - low : osAlign;
    resid    = osShape(d, low) - lowD;
    coloured = lowD + (resid : satDcStage) + high : satColorPost;
};

satStage(l, r, gr0, gr1) = satColour(d, l), satColour(d, r)
with {
    d = satDriveOf(min(gr0, gr1));
};

//======================= compressor engine =======================
// 2*Nch in, Nch out: 1-2 audio, 3-4 sidechain, both M/S encoded. Detector
// undelayed, audio through the lookahead delay.

// The gain reductions are also passed on to drive satStage [L, R, gr0, gr1].
compressorSC = si.bus(2 * Nch)
             :  (msEnc, msEnc)
             <: (grComputeN,
                 (par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay)), par(i, Nch, !)))
             :  ro.interleave(Nch, 2)
             <: ((par(i, Nch, applyGain(i)) : msDec), par(i, Nch, (_, !)))
             :  satStage
             :  par(i, Nch, *(makeupGain));

applyGain(i, grDb, x) = x * (grDb : chanMeter(i) : ba.db2linear);

//======================= Dry/wet =======================
// After makeup. Linear crossfade (dry and wet are coherent); the dry is this
// DSP's input, delayed by the lookahead plus the oversampler.

dryWetMix = (par(i, Nch, de.delay(maxLatency, totalLatency)), si.bus(Nch))
          : ro.interleave(Nch, 2)
          : par(i, Nch, blend)
with {
    // si.smoo settles slightly below 1; this makes 100% exactly wet.
    dw = min(1, drywet * 1.0001);

    blend(d, w) = d * (1 - dw) + w * dw;
};

//======================= process =======================
// 2 inputs (DPF has no sidechain port group): the sidechain pair is fed a copy
// of the audio. To use real sidechain inputs, replace `si.bus(Nch) <:
// compressorSC` with `compressorSC` and hand the dry tap the audio pair only.

process = si.bus(Nch) <: (si.bus(Nch), (si.bus(Nch) <: compressorSC))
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

