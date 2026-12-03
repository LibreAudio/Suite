// -*-Faust-*-

declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Expander Gate";
declare unique_id "LAeg";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

// Downward expander sharing compressor.dsp's detector, sidechain, ballistics
// and layout. Below the threshold each dB of input takes Ratio dB off the
// output; the top of the Ratio travel is a gate, its depth set by Range.

import("stdfaust.lib");

// number of channels
Nch = 2;

// The engine takes 4 inputs (1-2 audio, 3-4 sidechain); `process` presents 2
// and feeds the sidechain pair a copy of the audio (see the bottom of the file).

maxGR = -60; // meter floor, also the widest Range setting
// span of the gain reduction meter
meterFloor = -60;
meterCeiling = 0;

maxLookaheadSamples = 9600; // 50 ms at 192 kHz

//======================= GUI =======================

comp_group(x)  = vgroup("Expander", x);
meter_group(x) = comp_group(vgroup("[1]Meters", x));
knob_group(x)  = comp_group(hgroup("[0]Controls", x));

ctl_group(x)   = knob_group(hgroup("[0]Expansion Control", x));
env_group(x)   = knob_group(hgroup("[1]Expansion Response", x));
det_group(x)   = knob_group(hgroup("[2]Detector", x));
sc_group(x)    = knob_group(hgroup("[3]Sidechain Filter", x));

//---- gain computer ----

threshold = ctl_group(vslider("[0]Threshold[unit:dB][symbol:threshold][accentcolor:01]
      [tooltip: Level below which the signal is turned down]",
                              -40, maxGR, 0, 0.1));

// The top of the travel is infinity (gate).
ratioMax = 20;

ratio = ctl_group(vslider("[1]Ratio[scale:log][symbol:ratio][accentcolor:01]
      [tooltip: dB out per dB in below the threshold. 1 = no expansion, the
       top of the travel = infinite, a gate]",
                          2, 1, ratioMax, 0.1));

// Slope of the mirrored upward compressor: 0 at Ratio 1, 1 at infinity.
slope = select2(ratio >= ratioMax, 1 - 1 / max(1, ratio), 1);

knee = ctl_group(vslider("[2]Knee[unit:dB][symbol:knee][accentcolor:02]
      [tooltip: Width of the soft transition at the threshold. 1:1 from
       knee/2 dB above the threshold, the full ratio a little below it. At an
       infinite ratio it rounds the gate's corner, and the gate still closes at
       the threshold]",
                         6, 0, 24, 0.1));

range = ctl_group(vslider("[3]Range[unit:dB][symbol:range][accentcolor:02]
      [tooltip: Ceiling on total gain reduction. The expander never pulls
       the signal down by more than this, no matter how far under threshold.
       It is the depth of the gate at an infinite ratio]",
                          60, 0, 0 - maxGR, 0.1));
rangeKnee = knee; 

// rangeKnee = ctl_group(vslider("[4]Range Knee[unit:dB][symbol:range_knee]
//       [tooltip: Softens the approach to the Range ceiling the same way Knee
//        softens the approach to the threshold. 0 = hard clamp]",
//                               6, 0, 24, 0.1));

//---- ballistics ----

lookaheadMs = env_group(vslider("[0]Lookahead[unit:ms][symbol:lookahead][accentcolor:06]
      [tooltip: Delays the audio so the gain is already up when the transient
       arrives. Reported to the host as latency and compensated. 0 = off]",
                                0, 0, 50, 1));

attack = env_group(vslider("[1]Attack[unit:ms][scale:log][symbol:attack][accentcolor:04]
      [tooltip: How fast the gain opens up toward a lighter reduction. A 20 dB
       step starts out at 20 dB per Attack time and eases in as it nears the
       target]",
                           1, 0.01, 50, 0.01)) * 0.001;

// between linear in dB (0) and exponential (1)
attackCurve = 0.5;

hold = env_group(vslider("[3]Hold[unit:ms][symbol:hold][accentcolor:03]
      [tooltip: How long the gain is held open at its highest point after the
       level drops, before release is allowed to start]",
                         0, 0, 100, 1)) * 0.001;

release = env_group(vslider("[4]Release[unit:ms][symbol:release][accentcolor:01]
      [tooltip: How fast the gain closes down toward a deeper reduction. Read
       as a 1/e time constant at Release Curve +1, or as the time to cover 20 dB
       at Release Curve 0]",
                            100, 1, 1000, 1)) * 0.001;

releaseCurve = env_group(vslider("[5]Release Curve[symbol:release_curve][unit:%][accentcolor:01]
      [tooltip: Shape of the release ramp. +1 = exponential, analog-style: lets
       go quickly then a long tail, and Release reads as a time constant.
       0 = straight line in dB]",
                                 100, 0, 100, 1)) /100;

holdSamples      = hold * ma.SR;

// Unmetered copy for the Listen path, so the latency bargraph is declared once.
lookaheadDelay   = int(lookaheadMs * ma.SR / 1000);
lookaheadSamples = lookaheadDelay : latency_meter;

// dB span the time knobs refer to at curve 0
curveRef = 20;

// max factor the curve may scale the nominal rate by, either direction
curveBound = 8;

//---- detector ----

rmsTime = det_group(vslider("[0]RMS Time[unit:ms][symbol:rms_time][accentcolor:05]
      [tooltip: Averaging window of the detector. Longer follows loudness and
       ignores spikes; 0 = peak, catches every transient]",
                            10, 0, 50, 1)) * 0.001;

link = det_group(vslider("[1]Link[unit:%][symbol:link][accentcolor:05]
      [tooltip: 0% = every channel gets its own gain reduction, 100% = all
       channels follow the most-reduced one, so the stereo image never shifts]",
                         100, 0, 100, 1)) / 100;

//---- sidechain source and filter ----
// Shapes what the detector hears, never the audio.

scMix = sc_group(vslider("[0]External[unit:%][symbol:sc_mix][accentcolor:03]
      [tooltip: Crossfades the detector between the plugin's own audio (0%) and
       the external sidechain (100%). While the sidechain pair is fed from a
       copy of the audio it changes nothing, but the parameter is here so the
       layout does not change once the real inputs are wired up]",
                         0, 0, 100, 1)) / 100;

scMode = sc_group(nentry("[1]SC Filter[symbol:sc_filter][accentcolor:03]
      [style:radio{'Filters':0;'Bandpass':1;'Bell':2}]
      [tooltip: Which filter shapes the detector: a high pass and low pass pair,
       a band pass, or a bell. Only the chosen filter's controls apply]",
                         0, 0, 2, 1)) : int;

scHp = sc_group(vslider("[2]SC High Pass[unit:Hz][scale:log][symbol:sc_hp][accentcolor:03]
      [tooltip: Keeps bass out of the detector so kick and low end stop driving
       the whole gain envelope. 20 Hz = effectively off]",
                        20, 20, 500, 1));

scLp = sc_group(vslider("[3]SC Low Pass[unit:Hz][scale:log][symbol:sc_lp][accentcolor:03]
      [tooltip: Keeps air and hiss out of the detector. 20 kHz = effectively off]",
                        20000, 1000, 20000, 1));

scBandFreq = sc_group(vslider("[4]SC Band Freq[unit:Hz][scale:log][symbol:sc_band_freq][accentcolor:03]
      [tooltip: Centre of the band the detector hears, in Bandpass mode]",
                              1000, 40, 16000, 1));

scBandQ = sc_group(vslider("[5]SC Band Q[scale:log][symbol:sc_band_q][accentcolor:03]
      [tooltip: Width of the band the detector hears, in Bandpass mode. Higher is
       narrower. The centre stays at 0 dB at any setting]",
                           1, 0.3, 10, 0.01));

scBellFreq = sc_group(vslider("[6]SC Bell Freq[unit:Hz][scale:log][symbol:sc_bell_freq][accentcolor:03]
      [tooltip: Centre of the bell weighting the detector, in Bell mode]",
                              1000, 40, 16000, 1));

scBellGain = sc_group(vslider("[7]SC Bell Gain[unit:dB][symbol:sc_bell_gain][accentcolor:03]
      [tooltip: Boost or cut of the bell, in Bell mode. A boost makes the
       detector react more to that band, as for de-essing]",
                              0, -18, 18, 0.1));

scTilt = sc_group(vslider("[8]SC Tilt[unit:dB][symbol:sc_tilt][accentcolor:03]
      [tooltip: Broad weighting of the detector across the spectrum, pivoting at
       SC Freq. Positive makes it hear highs, so it reacts to sibilance and
       cymbals; negative makes it hear the low end]",
                          0, -12, 12, 0.1));

scListen = sc_group(checkbox("[9]Listen[symbol:sc_listen][accentcolor:03]
      [tooltip: Replaces the output with what the detector hears - the
       sidechain mix through the sidechain filter - so the filter can be set
       by ear]"));

scFreq = 700;

scRes = 0.7; // shelf Q for the tilt pair - flat, no bump at the pivot

scBellQ = 1; // about an octave and a half wide

// Mode filter, then a tilt shelf pair pivoting at scFreq. The band pass is
// scaled by 1/Q because svf.bp peaks at Q.
scFilter = _ <: (scHpLp, scBand, scBell) : select3(scMode)
         : fi.svf.ls(scFreq, scRes, 0 - scTilt)
         : fi.svf.hs(scFreq, scRes, scTilt)
with {
    scHpLp = fi.highpass(2, scHp) : fi.lowpass(2, scLp);
    scBand = fi.svf.bp(scBandFreq, scBandQ) : /(scBandQ);
    scBell = fi.svf.bell(scBellFreq, scBellQ, scBellGain);
};

//---- meters ----

meterGain = max(meterFloor) : min(meterCeiling);

meter1 = _ <: (_, (meterGain : meter_group(hbargraph("[0]GR 1[unit:dB][symbol:gr_1]", meterFloor, meterCeiling)))) : attach;
meter2 = _ <: (_, (meterGain : meter_group(hbargraph("[1]GR 2[unit:dB][symbol:gr_2]", meterFloor, meterCeiling)))) : attach;

chanMeter(0) = meter1;
chanMeter(1) = meter2;

// Detector level, as compared against the threshold, for the UI's threshold meter.
meterAtt = 0.005;
meterRel = 0.15;

level1 = _ <: (_, (max(maxGR) : min(0) : si.onePoleSwitching(meterAtt, meterRel)
                  : meter_group(hbargraph("[3]Level 1[unit:dB][symbol:level_1]", maxGR, 0)))) : attach;
level2 = _ <: (_, (max(maxGR) : min(0) : si.onePoleSwitching(meterAtt, meterRel)
                  : meter_group(hbargraph("[4]Level 2[unit:dB][symbol:level_2]", maxGR, 0)))) : attach;

chanLevel(0) = level1;
chanLevel(1) = level2;

// The build reports this symbol as plugin latency (src/templates/dsp.cpp.in).
latency_meter = _ <: attach(_, meter_group(hbargraph("[2]latency_samples[symbol:latency_samples]", 0, maxLookaheadSamples)));

//======================= Level detector =======================
// One-pole RMS; collapses to |x| (peak) as rmsTime -> 0.

levelDb(x) = x * x
           : si.smooth(ba.tau2pole(max(rmsTime, 1e-6)))
           : sqrt
           : max(ma.EPSILON)
           : ba.linear2db;

//======================= Gain computer =======================
// Gain reduction in dB (<= 0). The curve mirrors, across the 1:1 diagonal, an
// upward compressor with a quadratic knee (L = u + slope*(knee/2 - (u -
// thresh))^2 / (2 knee)), which keeps the knee usable at an infinite ratio.
// Above thresh+knee/2: 0. Below the knee: slope/(1-slope) dB per dB (EPSILON
// keeps it finite for Range to clamp).

gainComputer(level) = select3(zone, hardPart, softPart, 0)
with {
    hi       = threshold + knee / 2;
    lo       = threshold - (1 - slope) * knee / 2;
    zone     = (level > lo) + (level > hi);

    d        = hi - level;
    u        = 2 * d / (1 + sqrt(max(0, 1 - 2 * slope * d / max(ma.EPSILON, knee))));
    softPart = d - u;

    hardPart = slope / max(ma.EPSILON, 1 - slope) * (level - threshold);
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
//   m = 1  exponential, `time` is the 1/e time constant
//   m = 0  linear in dB, curveRef dB per `time`
//
// The step depends only on the current distance, so target reversals have no
// progress to reset. Attack opens the gain, release closes it. Hold freezes
// the gain during release until the counter runs out; any attack resets it.

ballistics = loop ~ si.bus(2) : (_, !)
with {
    loop(y, hc, target) = ny, nhc
    with {
        diff = target - y;
        dist = abs(diff);
        atk  = diff > 0;        // target is higher: less gain reduction wanted

        nhc     = select2(atk, min(holdSamples, hc + 1), 0);
        holding = (diff < 0) * (nhc < holdSamples);

        tSec = select2(atk, release, attack);
        m    = select2(atk, releaseCurve, attackCurve);

        rate = curveRef / max(ma.EPSILON, tSec * ma.SR);

        step = rate * pow(min(curveBound, max(1 / curveBound, dist / curveRef)), m);

        // never overshoot the target
        delta = ma.signum(diff) * min(step, dist);

        ny  = select2(holding, y + delta, y);
    };
};

//======================= Gain reduction, N channels =======================
// Feed-forward: gain computer -> link -> Range -> ballistics.
// In: Nch audio, Nch sidechain. Out: Nch gain reductions in dB.

grComputeN = ro.interleave(Nch, 2)
           : par(i, Nch, detTarget(i))
           : linkN(Nch, link)
           : par(i, Nch, rangeLimit)
           : par(i, Nch, ballistics)
with {
    // SC Mix crossfades the signals ahead of the filter.
    detTarget(i, x, sc) = it.interpolate_linear(scMix, x, sc)
                        : scFilter : levelDb : chanLevel(i) : gainComputer;
};

// crossfade each channel's reduction against the deepest one
linkN(N, l) = si.bus(N)
            <: (si.bus(N), (ba.parallelMin(N) <: si.bus(N)))
            :  ro.interleave(N, 2)
            :  par(i, N, it.interpolate_linear(l));

//======================= expander engine =======================
// 2*Nch in, Nch out. Detector undelayed, audio through the lookahead delay.

expanderSC = si.bus(2 * Nch)
           <: (grComputeN,
               (par(i, Nch, de.delay(maxLookaheadSamples, lookaheadSamples)), par(i, Nch, !)))
           :  ro.interleave(Nch, 2)
           :  par(i, Nch, applyGain(i));

applyGain(i, grDb, x) = x * (grDb : chanMeter(i) : ba.db2linear);

//======================= process =======================
// 2 inputs (DPF has no sidechain port group): the sidechain pair is fed a copy
// of the audio. To use real sidechain inputs, replace `si.bus(Nch) <: expanderSC`
// with `expanderSC`, same for scListenPath, and widen the outer split to
// `si.bus(2 * Nch)`.

//======================= Sidechain listen =======================
// What the detector hears, delayed by the lookahead.

scListenPath = si.bus(2 * Nch)
             : ro.interleave(Nch, 2)
             : par(i, Nch, it.interpolate_linear(scMix) : scFilter)
             : par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay));

listenSelect = ro.interleave(Nch, 2) : par(i, Nch, select2(scListen));

// attach keeps the External parameter while the sidechain is a copy of the audio.
process = si.bus(Nch)
       <: ((si.bus(Nch) <: expanderSC),
           (si.bus(Nch) <: scListenPath))
        : listenSelect
        : attach(_, scMix), _;
