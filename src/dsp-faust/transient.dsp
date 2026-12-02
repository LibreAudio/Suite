declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Transient";
declare unique_id "LAtd";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");


Nch = 2;                    // stereo    

maxSR = 192000;
maxLookaheadMs = 10;
maxLookaheadSamples = int(maxLookaheadMs * maxSR / 1000);   // 1920

// The dry tap is the input as this DSP receives it, delayed to meet the wet.
// The clipper sits after the blend, so its ceiling holds at any Dry/Wet setting.
process = si.bus(Nch) <: (dryTap, (transient : makeup)) : dryWetMix : clipper;

// --- UI structure ---

uiMain(x) = hgroup("[8]Transient Control", x);
uiShape(x)   = uiMain(hgroup("[1]Shape", x));
uiTime(x) = uiMain(hgroup("[2]Time", x));
uiSidechain(x)  = uiMain(hgroup("[3]Sidechain", x));
uiOutput(x) = uiMain(hgroup("[4]Output", x));
uiMeters(x) = hgroup("[9]Meters", x);

// --- Parameters ---


attack = uiShape(hslider("[01]Attack[style:knob][unit:%][symbol:attack][label:Attack][accentcolor:01][easy]
      [tooltip: Emphasises (positive) or softens (negative) the leading edge of every hit. Acts only while the level is rising]",
      0, -100, 100, 1)) / 100 : si.smoo;

sustain = uiShape(hslider("[02]Sustain[style:knob][unit:%][symbol:sustain][label:Sustain][accentcolor:02][easy]
      [tooltip: Lifts (positive) or shortens (negative) the tail of every hit. Acts only while the level is falling]",
      0, -100, 100, 1)) / 100 : si.smoo;


maxRange = 24;

range = uiShape(hslider("[03]Range[style:knob][unit:dB][symbol:range][label:Range][accentcolor:04]
      [tooltip: Ceiling on how far Attack and Sustain may push the gain, in either direction. The gain approaches it smoothly rather than clipping to it]",
      12, 1, maxRange, 0.1)) : si.smoo : max(1.0);

// makeup
makeup_dB = uiOutput(hslider("[03]makeup[style:knob][unit:dB][symbol:makeup][label:Makeup][accentcolor:05]", 0, -12, 12, 0.1)) : si.smoo : ba.db2linear;
makeup = par(i,Nch, _ * makeup_dB);

// dry / wet
drywet = uiOutput(hslider("[05]Dry / Wet[style:knob][unit:%][symbol:drywet][label:Dry/Wet][accentcolor:05]
      [tooltip: Blend of the shaped signal against the untouched input, for parallel transient shaping. 100% = shaped only, 0% = untouched. The dry side is delayed to match Lookahead, so the blend never combs. The clipper comes after the blend]",
      100, 0, 100, 1)) / 100;

dryTap = par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay));

dryWetMix = ro.interleave(Nch, 2) : par(i, Nch, blend)
with {
    dryAmt = min(1, ((1 - drywet) : si.smoo) * 1.0001);
    blend(d, w) = d * dryAmt + w * (1 - dryAmt);
};

// hard clipper
// Exact ceiling at the threshold with a quadratic knee from clipKneeDb below.
// Off (bit-exact) at 0 dB.
clipThreshDb = uiOutput(hslider("[04]Clip Threshold[style:knob][unit:dB][symbol:clip_threshold][label:Clip][accentcolor:05]
      [tooltip: Ceiling of the output clipper. No sample leaves above it; a small knee rounds off the corner just below. 0 dB = off]",
      0, -6, 0, 0.1));

clipKneeDb = 1;
clipKnee   = ba.db2linear(0 - clipKneeDb);

// Ceiling drops instantly with the knob and glides only on the way up.
clipTRaw = ba.db2linear(clipThreshDb);
clipT    = min(clipTRaw, 1 - ((1 - clipTRaw) : si.smoo));

// Linear below s, parabola from s to e = T + (T - s) meeting T with zero slope,
// flat at T beyond.
hardClip(x) = ma.signum(x) * min(clipT, y)
with {
    a = abs(x);
    s = clipT * clipKnee;
    w = clipT - s;
    y = ba.if(a <= s, a, ba.if(a >= clipT + w, clipT, a - (a - s) * (a - s) / (4 * w)));
};

// Switched instantly; a crossfade would leak unclipped peaks.
clipOn = clipThreshDb < 0;

// Larger channel reduction in positive dB, peak-held with 0.3 s decay for
// block-rate UI reads.
clipper(l, r) = attach(yl, clipDb : clipHold : clip_meter), yr
with {
    clip1(x) = ba.if(clipOn, hardClip(x), x);
    yl = clip1(l);
    yr = clip1(r);

    // 1 below the knee, where the clipper passes the sample untouched
    gainOf(x, y) = ba.if(abs(x) > clipT * clipKnee, abs(y) / max(abs(x), 1e-9), 1);
    clipDb = 0 - ba.linear2db(max(ba.db2linear(0 - maxClipDb), min(gainOf(l, yl), gainOf(r, yr))));
};

// Times are floored at one sample
oneSample = 1.0 / float(ma.SR);

// Attack
attackTime = uiTime(hslider("[10]Attack Time[style:knob][unit:ms][scale:log][symbol:attack_time][label:Atk Time][accentcolor:03][bracket:ENVELOPE][easy]
      [tooltip: How long a rise is followed as an attack. Short reads the stick alone, long reaches into the body of the note]",
      15, 1, 100, 0.1)) : *(0.001) : max(oneSample);

// Release
sustainTime = uiTime(hslider("[11]Sustain Time[style:knob][unit:ms][scale:log][symbol:sustain_time][label:Sus Time][accentcolor:03][bracket:ENVELOPE][easy]
      [tooltip: How long a decay is followed as sustain. Sets the stretch of tail the Sustain knob acts on]",
      200, 20, 1000, 1)) : *(0.001) : max(oneSample);

// Lookahead and latency
lookaheadMs = uiTime(hslider("[3]Lookahead[style:knob][unit:ms][symbol:lookahead][label:Lookahead][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Delays the audio so the gain is fully up by the time the leading edge arrives, rather than still ramping through it. 1-2 ms is all it takes. Reported to the host as latency and compensated. 0 = off]",
      0, 0, maxLookaheadMs, 0.1));

lookaheadDelay = int(lookaheadMs * ma.SR / 1000);

//---- sidechain filter ----
scHp = uiSidechain(hslider("[20]SC High Pass[style:knob][unit:Hz][scale:log][symbol:sc_hp][label:SC HP][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Keeps bass out of the detector, so the kick stops deciding what counts as a transient and the snare and the picking hand drive the shaping instead. 20 Hz = effectively off]",
      20, 20, 500, 1));

scLp = uiSidechain(hslider("[21]SC Low Pass[style:knob][unit:Hz][scale:log][symbol:sc_lp][label:SC LP][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Keeps air, hiss and cymbal spill out of the detector, so the shaping follows the body of the kit rather than its top end. 20 kHz = effectively off]",
      20000, 1000, 20000, 1));

scFilter = fi.highpass(2, scHp) : fi.lowpass(2, scLp);

// --- Detector constants ---

// Floor for the detector
detFloorDb = -90;
detFloorLin = ba.db2linear(detFloorDb);

// Release of the peak follower
detRelease = 0.050;

// Gain smoothing
// gainSmoothTau = 0.0005;
gainSmoothTau = uiTime(hslider("[2]Smooth[style:knob][unit:ms][scale:log][symbol:gain_smooth][label:Smooth][accentcolor:03][bracket:ENVELOPE]", 5, 1, 50, 1)) / 10000;

// --- Meters ---
gain_meter = uiMeters(hbargraph("[1]Transient Gain[unit:dB][symbol:gain_meter]", 0 - maxRange, maxRange));

maxClipDb = 24;
clipHold = max ~ *(ba.tau2pole(0.3));
clip_meter = uiMeters(hbargraph("[3]Clip Reduction[unit:dB][symbol:clip_meter][label:Clip]", 0, maxClipDb));

// Latency report to DPF
latency_meter = _ <: attach(_, uiMeters(hbargraph("[2]latency_samples[symbol:latency_samples][unit:samples]",
                                                  0, maxLookaheadSamples + 1)));

lookaheadSamples = lookaheadDelay : latency_meter;

// --- Transient shaper ---


transient(l, r) = attach(outL, gainDb : gain_meter), outR
with {
    delayed = de.delay(maxLookaheadSamples, lookaheadSamples);

 
    levelDb = abs(l : scFilter) + abs(r : scFilter)
            : si.onePoleSwitching(oneSample, detRelease)
            : max(detFloorLin)
            : ba.linear2db
            : -(detFloorDb);


    lagAttack  = si.smooth(ba.tau2pole(attackTime));
    lagSustain = si.onePoleSwitching(oneSample, sustainTime);

    // Rising
    dAttack  = max(0, levelDb - (levelDb : lagAttack));
    dSustain = max(0, (levelDb : lagSustain) - levelDb);

    // Range
    raw    = attack * dAttack + sustain * dSustain;
    gainDb = range * ma.tanh(raw / range);

    // Smoothed in dB
    gain = gainDb : si.smooth(ba.tau2pole(gainSmoothTau)) : ba.db2linear;

    outL = delayed(l) * gain;
    outR = delayed(r) * gain;
};
