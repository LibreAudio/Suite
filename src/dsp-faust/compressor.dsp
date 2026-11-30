// -*-Faust-*-

declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Compressor";
declare unique_id "LAco";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.

// Dry/wet is built in below (dry tapped at this DSP's input), so the wrapper's
// own dry/wet stays off to avoid a duplicate control.
// declare drywet "true";

import("stdfaust.lib");

Nch = 2; // mid/side path assumes exactly 2

maxGR = -60; // meter floor, also the widest Range setting
meterFloor = -12; // span of the gain meter (GR + Makeup)
meterCeiling = 6;

maxLookaheadSamples = 9600; // 50 ms at 192 kHz

//======================= GUI =======================

comp_group(x)  = vgroup("Compressor", x);
meter_group(x) = comp_group(vgroup("[1]Meters", x));
knob_group(x)  = comp_group(hgroup("[0]Controls", x));

ctl_group(x)   = knob_group(hgroup("[0]Compression Control", x));
env_group(x)   = knob_group(hgroup("[1]Compression Response", x));
det_group(x)   = knob_group(hgroup("[2]Detector", x));
sc_group(x)    = knob_group(hgroup("[3]Sidechain Filter", x));
out_group(x)   = knob_group(hgroup("[4]Output", x));

//---- gain computer ----

threshold = ctl_group(vslider("[0]Threshold[unit:dB][symbol:threshold][accentcolor:01]
      [tooltip: Level above which the signal is compressed]",
                              -18, maxGR, 0, 0.1));

ratio = ctl_group(vslider("[1]Ratio[scale:log][symbol:ratio][accentcolor:01]
      [tooltip: dB in per dB out above the threshold. 1 = no compression]",
                          4, 1, 20, 0.1));

slope = 1 - 1 / max(1, ratio); // fraction of each dB of overshoot removed

knee = ctl_group(vslider("[2]Knee[unit:dB][symbol:knee][accentcolor:02]
      [tooltip: Width of the soft transition around the threshold. The ratio
       reaches its full value knee/2 dB above the threshold and is 1:1
       knee/2 dB below it]",
                         6, 0, 24, 0.1));

range = ctl_group(vslider("[3]Range[unit:dB][symbol:range][accentcolor:02]
      [tooltip: Ceiling on total gain reduction. The compressor never pulls
       the signal down by more than this, no matter how far over threshold]",
                          60, 0, 0 - maxGR, 0.1));

rangeKnee = knee;

//---- ballistics ----

lookaheadMs = env_group(vslider("[0]Lookahead[unit:ms][symbol:lookahead][accentcolor:06]
      [tooltip: Delays the audio so the gain is already down when the transient
       arrives. Reported to the host as latency and compensated. 0 = off]",
                                0, 0, 50, 1));

attack = env_group(vslider("[1]Attack[unit:ms][symbol:attack][accentcolor:04]
      [tooltip: How fast the gain moves toward a deeper reduction. A 20 dB
       step starts out at 20 dB per Attack time and eases in as it nears the
       target]",
                           10, 1, 50, 1)) * 0.001;

attackCurve = 0.5; // between linear in dB (0) and exponential (1)

hold = env_group(vslider("[3]Hold[unit:ms][symbol:hold][accentcolor:03]
      [tooltip: How long the gain reduction is frozen at its deepest point
       before release is allowed to start]",
                         0, 0, 100, 1)) * 0.001;

release = env_group(vslider("[4]Release[unit:ms][symbol:release][accentcolor:01]
      [tooltip: How fast the gain moves back up toward a lighter reduction. Read
       as a 1/e time constant at Release Curve +1, or as the time to cover 20 dB
       at Release Curve 0]",
                            100, 1, 1000, 1)) * 0.001;

releaseCurve = env_group(vslider("[5]Release Curve[symbol:release_curve][unit:%][accentcolor:01]
      [tooltip: Shape of the release ramp. +1 = exponential, analog-style: lets
       go quickly then a long tail, and Release reads as a time constant.
       0 = straight line in dB]",
                                 100, 0, 100, 1)) /100;

autoRelease = env_group(vslider("[6]Auto Release[unit:%][symbol:auto_release][accentcolor:01]
      [tooltip: Program dependence. Stretches Release in proportion to how much
       reduction has been sustained recently, so isolated peaks let go quickly
       while a loud passage releases slowly and stops pumping. 0% = fixed]",
                                0, 0, 100, 1)) / 100;

holdSamples = hold * ma.SR;

// The dry path uses the unmetered delay: reusing the metered one would declare
// a second latency_samples bargraph.
lookaheadDelay   = int(lookaheadMs * ma.SR / 1000);
lookaheadSamples = lookaheadDelay : latency_meter;

autoTau   = 0.5; // Auto Release averaging time (s)
autoRefDb = 6;   // sustained reduction that doubles the release time

curveRef   = 20; // dB span the time knobs refer to at curve 0
curveBound = 8;  // max factor the curve may scale the nominal rate by

//---- detector ----

peakRms = det_group(vslider("[0]Peak / RMS[unit:%][symbol:peak_rms][accentcolor:05]
      [tooltip: What the detector measures. 0% = peak, catches every transient.
       100% = RMS over the window below, follows loudness and ignores spikes]",
                            100, 0, 100, 10)) / 100;

rmsTime = det_group(vslider("[1]RMS Time[unit:ms][symbol:rms_time][accentcolor:05]
      [tooltip: Averaging window of the RMS half of the detector. Has no effect
       at Peak / RMS 0%]",
                            10, 0, 50, 1)) * 0.001;

feedback = det_group(vslider("[2]Feedback[unit:%][symbol:feedback][accentcolor:05]
      [tooltip: Where the detector listens. 0% = feed-forward (detector sees
       the input, exact ratio), 100% = feed-back (detector sees the compressed
       output, softer and more program dependent)]",
                             100, 0, 100, 10)) / 100;

link = det_group(vslider("[3]Link[unit:%][symbol:link][accentcolor:05]
      [tooltip: 0% = every channel gets its own gain reduction, 100% = all
       channels follow the most-reduced one, so the stereo image never shifts]",
                         100, 0, 100, 1)) / 100;

msOn = det_group(checkbox("[4]Mid / Side[symbol:mid_side][accentcolor:05]
      [tooltip: Compress mid and side separately instead of left and right.
       Note the common Input and Output sections already carry a global
       mid/side switch that wraps every plugin the same way]"));

//---- sidechain source and filter (detector only, never the audio) ----

scMix = sc_group(vslider("[0]External[unit:%][symbol:sc_mix][accentcolor:03]
      [tooltip: Crossfades the detector between the plugin's own audio (0%) and
       the external sidechain (100%). While the sidechain pair is fed from a
       copy of the audio it does little beyond bypassing Feedback, but the
       parameter is here so the layout does not change once the real inputs
       are wired up]",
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
       700 Hz. Positive makes it hear highs, so it reacts to sibilance and
       cymbals; negative makes it hear the low end]",
                          0, -12, 12, 0.1));

scListen = sc_group(checkbox("[9]Listen[symbol:sc_listen][accentcolor:03]
      [tooltip: Replaces the output with what the detector hears - the
       sidechain mix through the sidechain filter - so the filter can be set
       by ear. Dry / Wet does not apply while it is on]"));

scFreq  = 700; // tilt pivot
scRes   = 0.7; // tilt shelf Q, no bump at the pivot
scBellQ = 1;

//---- output (in signal order: colour, makeup, blend) ----

satDepth = out_group(vslider("[0]Drive[unit:%][symbol:drive][accentcolor:03]
      [tooltip: How much harmonic colour the output stage adds, scaled by how
       hard the compressor is working. At 0% it is an exact bypass, and it
       stays one at any setting while the compressor is idle - the drive is
       tied to gain reduction, so a passage that is not being compressed is
       not being coloured either. Only the low band is saturated, so the top
       end stays clean]",
                             0, 0, 50, 1)) / 100 : si.smoo;

satBias = 0.75; // 0 = odd harmonics only, higher adds even harmonics

makeupDb = out_group(vslider("[2]Makeup[unit:dB][symbol:makeup][accentcolor:06]
      [tooltip: Output trim, to put back the level the compressor took away.
       Applied after the gain stage and after the colour, so it lifts the whole
       signal and does not feed back into the detector, change where the
       threshold sits, or change how hard the output stage is driven]",
                             0, -12, 24, 0.1));

drywet = out_group(vslider("[3]Dry / Wet[unit:%][symbol:drywet][accentcolor:06]
      [tooltip: Blend of the compressed signal against the untouched input, for
       parallel compression. 100% = compressor only, 0% = bypassed. The dry
       side is delayed to match Lookahead, so the two stay phase aligned and
       the blend never combs]",
                           100, 0, 100, 1)) / 100 : si.smoo;

makeupGain = makeupDb : si.smoo : ba.db2linear;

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

// GR meters show reduction plus Makeup (meter branch only).
meterGain = +(makeupDb) : max(meterFloor) : min(meterCeiling);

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
// Crossfade of peak and RMS in dB. RMS collapses to |x| as rmsTime -> 0, so
// the blend is continuous.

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
    rk   = min(rangeKnee, 2 * range); // keeps the soft floor at or below 0 dB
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
// The step depends only on the current distance, so target reversals (every
// zero crossing with peak detection) have no progress to reset.
// Hold freezes the gain during release until the counter runs out; any attack
// resets it.

ballistics = loop ~ si.bus(2) : (_, !)
with {
    loop(y, hc, target) = ny, nhc
    with {
        diff = target - y;
        dist = abs(diff);
        atk  = diff < 0; // more reduction wanted

        nhc     = select2(atk, min(holdSamples, hc + 1), 0);
        holding = (diff > 0) * (nhc < holdSamples);

        // Auto Release: slow average of recent reduction stretches the release.
        hist   = abs(y) : si.smooth(ba.tau2pole(autoTau));
        relEff = release * (1 + autoRelease * hist / autoRefDb);

        tSec = select2(atk, relEff, attack);
        m    = select2(atk, releaseCurve, attackCurve);

        rate = curveRef / max(ma.EPSILON, tSec * ma.SR);
        step = rate * pow(min(curveBound, max(1 / curveBound, dist / curveRef)), m);

        delta = ma.signum(diff) * min(step, dist); // never overshoot the target

        ny = select2(holding, y + delta, y);
    };
};

//======================= Gain reduction, N channels =======================
// gain computer -> link -> Range -> ballistics, inside one feedback loop so the
// detector can see the output gain (Feedback 0% = feed-forward).
// In: Nch audio, Nch sidechain. Out: Nch gain reductions in dB.

grComputeN = loop ~ si.bus(Nch)
with {
    loop = ro.interleave(Nch, 3)
         : par(i, Nch, detTarget(i))
         : linkN(Nch, link)
         : par(i, Nch, rangeLimit)
         : par(i, Nch, ballistics);

    // Only the internal signal carries the feedback gain.
    detTarget(i, grPrev, x, sc) = it.interpolate_linear(scMix, internal, sc)
                                : scFilter : levelDb : chanLevel(i) : gainComputer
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
// Same scaling as common/input.dsp and common/output.dsp.

msEnc(l, r) = select2(msOn, l, (l + r) * 0.5),
              select2(msOn, r, (l - r) * 0.5);

msDec(m, s) = select2(msOn, m, m + s),
              select2(msOn, s, m - s);

//======================= Output colour =======================
// tanh saturation of the low band only (no aliasing, no oversampling needed),
// driven by gain reduction. Shared drive for both channels from the deeper
// reduction, to keep the image centred.

satXover    = 800;  // Hz, only below this gets shaped
satOrder    = 1;    // split lowpass order
satRefDb    = 12;   // gain reduction at which drive reaches full
satDriveMax = 64;   // shaper drive at Drive 100% and satRefDb of reduction
satBiasMax  = 0.7;  // curve offset at Bias 100%
satBiasComp = 2;    // drive reduction with Bias, keeps total distortion level

satDriveCurve(depth) = depth * depth; // spreads the useful range over the knob

satDriveOf(grDb) = satDriveCurve(satDepth) * satDriveMax * min(1, (0 - grDb) / satRefDb);

// Offset tanh, DC-free (passes through the origin) and unity small-signal gain.
satShape(d, x) = (ma.tanh(dd * (x + b)) - tb) / (dd * (1 - tb * tb))
with {
    b  = satBias * satBiasMax;
    dd = max(1e-6, d / (1 + satBiasComp * satBias));
    tb = ma.tanh(dd * b);
};

// Bit-exact bypass at zero drive.
satColour(d, x) = select2(d > 0, x, coloured)
with {
    low      = fi.lowpass(satOrder, satXover, x);
    high     = x - low;
    coloured = satShape(d, low) + high;
};

satStage(l, r, gr0, gr1) = satColour(d, l), satColour(d, r)
with {
    d = satDriveOf(min(gr0, gr1));
};

//======================= Compressor engine =======================
// In: Nch audio, Nch sidechain (both M/S encoded). Out: Nch audio.
// Detector runs undelayed, audio goes through the lookahead delay. The gain
// reductions are also passed on to drive satStage [L, R, gr0, gr1].

compressorSC = si.bus(2 * Nch)
             :  (msEnc, msEnc)
             <: (grComputeN,
                 (par(i, Nch, de.delay(maxLookaheadSamples, lookaheadSamples)), par(i, Nch, !)))
             :  ro.interleave(Nch, 2)
             <: ((par(i, Nch, applyGain(i)) : msDec), par(i, Nch, (_, !)))
             :  satStage
             :  par(i, Nch, *(makeupGain));

applyGain(i, grDb, x) = x * (grDb : chanMeter(i) : ba.db2linear);

//======================= Dry/wet =======================
// Linear crossfade (dry and wet are coherent), dry delayed by the lookahead.

dryWetMix = (par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay)), si.bus(Nch))
          : ro.interleave(Nch, 2)
          : par(i, Nch, blend)
with {
    // si.smoo settles slightly below 1; this makes 100% exactly wet.
    dw = min(1, drywet * 1.0001);

    blend(d, w) = d * (1 - dw) + w * dw;
};

//======================= Sidechain listen =======================
// What the detector hears (mix + filter, without feedback gain), decoded and
// delayed by the lookahead.

scListenPath = si.bus(2 * Nch)
             : (msEnc, msEnc)
             : ro.interleave(Nch, 2)
             : par(i, Nch, it.interpolate_linear(scMix) : scFilter)
             : msDec
             : par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay));

// Listen replaces the output after the Dry/Wet blend.
listenSelect = ro.interleave(Nch, 2) : par(i, Nch, select2(scListen));

//======================= process =======================
// 2 inputs for now (DPF has no sidechain port group): the sidechain pair is fed
// a copy of the audio. To use real sidechain inputs, replace
// `si.bus(Nch) <: compressorSC` with `compressorSC`, same for scListenPath, and
// give the dry tap the audio pair only.

process = si.bus(Nch)
       <: ((si.bus(Nch) <: (si.bus(Nch), (si.bus(Nch) <: compressorSC)) : dryWetMix),
           (si.bus(Nch) <: scListenPath))
        : listenSelect;
