declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Gate";
declare unique_id "LAga";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// Noise gate built on ef.gate_gain_mono (Julius O. Smith III, misceffects.lib)
// with a Schmitt-trigger comparison (see gateGain).
//   Hysteresis  closes only after the level falls a further Hysteresis dB
//   Range       floor of the closed gate; the top of the travel is a true mute
//   Linked      one gain from |L| + |R| drives both channels
//   Sidechain   external source, filter and tilt shape the detector only;
//               Listen monitors it
//   Release Curve  compressor.dsp's rate law: 0% linear in dB, 100% exponential
//   Lookahead   delays the audio while the detector reads it undelayed

Nch = 2;                            // gate is stereo

maxSR = 192000;
maxLookaheadMs = 10;
maxLookaheadSamples = int(maxLookaheadMs * maxSR / 1000);   // 1920

// The engine takes 4 inputs (1-2 audio, 3-4 sidechain); with 2 plugin inputs
// the sidechain pair gets a copy of the audio. For real sidechain inputs use
// `process = gate;`.
process = si.bus(Nch) <: si.bus(2 * Nch) : gate;

// --- UI structure ---

uiTop(x)    = hgroup("[0]Stage Top", x);
uiBottom(x) = hgroup("[8]Stage Bottom", x);
uiBottomLeft(x)  = uiBottom(hgroup("[1]Stage Bottom Left", x));
uiBottomRight(x) = uiBottom(hgroup("[1]Stage Bottom Right", x));
uiMeters(x) = hgroup("[9]", x);

uiMonitor(x) = uiTop(hgroup("[0]Monitor", x));

// --- Parameters ---

// Smoothed, so a step does not snap the gate.
threshold = uiBottomLeft(hslider("[01]Threshold[style:knob][unit:dB][symbol:threshold][label:Threshold][accentcolor:01][easy]
      [tooltip: Level below which the signal is muted]", -30, -120, 0, 0.1)) : si.smoo;

// Not smoothed (a per-block scalar); any flip it causes is ramped by the envelope.
hysteresis = uiBottomLeft(hslider("[02]Hysteresis[style:knob][unit:dB][symbol:hysteresis][label:Hysteresis][accentcolor:01]
      [tooltip: How far below Threshold the level must fall before the gate closes. Stops it chattering on a signal that hovers at the threshold. 0 dB = off]",
      0, 0, 20, 0.1));

// Floor of the envelope in dB. At the top of the knob the gain drops to exactly
// zero once the envelope reaches -60 dB. Not smoothed (the envelope chases it).
rangeMax = 60;

range = uiBottomLeft(hslider("[03]Range[style:knob][unit:dB][symbol:range][label:Range][accentcolor:01]
      [tooltip: Ceiling on how far the gate pulls the signal down. Lower values duck instead of muting, so room tone stays. At maximum the gate mutes completely]",
      rangeMax, 0, rangeMax, 0.1));

//---- sidechain source and filter ----
// Shapes what the detector hears, never the audio. Defaults are effectively flat.

scMix = uiBottomLeft(hslider("[04]External[style:knob][unit:%][symbol:sc_mix][label:External][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Crossfades the detector between the plugin's own audio (0%) and the external sidechain (100%). While the sidechain pair is fed from a copy of the audio it changes nothing, but the parameter is here so the layout does not change once the real inputs are wired up]",
      0, 0, 100, 1)) / 100;

scMode = uiBottomLeft(nentry("[05]SC Filter[symbol:sc_filter][label:SC Filter][accentcolor:06][bracket:SIDECHAIN]
      [style:radio{'Filters':0;'Bandpass':1;'Bell':2}]
      [tooltip: Which filter shapes the detector: a high pass and low pass pair, a band pass, or a bell. Only the chosen filter's controls apply]",
      0, 0, 2, 1)) : int;

scHp = uiBottomLeft(hslider("[06]SC High Pass[style:knob][unit:Hz][scale:log][symbol:sc_hp][label:SC HP][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Keeps bass out of the detector, so kick and rumble stop holding the gate open. 20 Hz = effectively off]",
      20, 20, 500, 1));

scLp = uiBottomLeft(hslider("[07]SC Low Pass[style:knob][unit:Hz][scale:log][symbol:sc_lp][label:SC LP][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Keeps air, hiss and cymbal spill out of the detector. 20 kHz = effectively off]",
      20000, 1000, 20000, 1));

scBandFreq = uiBottomLeft(hslider("[08]SC Band Freq[style:knob][unit:Hz][scale:log][symbol:sc_band_freq][label:Band Freq][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Centre of the band the detector hears, in Bandpass mode]",
      1000, 40, 16000, 1));

scBandQ = uiBottomLeft(hslider("[09]SC Band Q[style:knob][scale:log][symbol:sc_band_q][label:Band Q][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Width of the band the detector hears, in Bandpass mode. Higher is narrower. The centre stays at 0 dB at any setting]",
      1, 0.3, 10, 0.01));

scBellFreq = uiBottomLeft(hslider("[10]SC Bell Freq[style:knob][unit:Hz][scale:log][symbol:sc_bell_freq][label:Bell Freq][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Centre of the bell weighting the detector, in Bell mode]",
      1000, 40, 16000, 1));

scBellGain = uiBottomLeft(hslider("[11]SC Bell Gain[style:knob][unit:dB][symbol:sc_bell_gain][label:Bell Gain][accentcolor:06][bracket:SIDECHAIN]
      [tooltip: Boost or cut of the bell, in Bell mode. A boost makes the detector react more to that band, so the gate opens on it]",
      0, -18, 18, 0.1));

scBellQ = 1;   // about an octave and a half wide

// Shelf pair pivoting at a fixed frequency; exact bypass at 0 dB.
scTilt = uiBottomLeft(hslider("[12]SC Tilt[style:knob][unit:dB][symbol:sc_tilt][label:SC Tilt][accentcolor:04][bracket:SIDECHAIN]
      [tooltip: Weights the detector across the spectrum, pivoting at 700 Hz. Positive makes it hear the highs, so it reacts to snare and sibilance; negative makes it hear the low end]",
      0, -12, 12, 0.1));

scTiltFreq = 700;   // pivot
scTiltRes  = 0.7;   // shelf Q -- flat, no bump at the pivot

// Monitors the filtered sidechain instead of the gated audio. Smoothed.
scListen = uiMonitor(checkbox("[01]Listen[symbol:sc_listen][label:Listen]
      [tooltip: Monitors the filtered sidechain, ungated, for setting the sidechain filters by ear. Turn off before printing]")) : si.smoo;

// Mode filter, then the tilt. The band pass is scaled by 1/Q because svf.bp
// peaks at Q.
scFilter = _ <: (scHpLp, scBand, scBell) : select3(scMode)
         : fi.svf.ls(scTiltFreq, scTiltRes, 0 - scTilt)
         : fi.svf.hs(scTiltFreq, scTiltRes, scTilt)
with {
    scHpLp = fi.highpass(2, scHp) : fi.lowpass(2, scLp);
    scBand = fi.svf.bp(scBandFreq, scBandQ) : /(scBandQ);
    scBell = fi.svf.bell(scBellFreq, scBellQ, scBellGain);
};

// Times are floored at one sample (a zero time constant divides by zero).
oneSample = 1.0 / float(ma.SR);

// Reported as latency; whole samples, unsmoothed, so it matches the report.
lookaheadMs = uiBottomRight(hslider("[10]Lookahead[style:knob][unit:ms][symbol:lookahead][label:Lookahead][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Delays the audio so the gate is already open when the transient arrives. Reported to the host as latency and compensated. 0 = off]",
      0, 0, maxLookaheadMs, 0.1));

lookaheadDelay = int(lookaheadMs * ma.SR / 1000);

// In ms, like the other envelope controls.
attack = uiBottomRight(hslider("[11]Attack[style:knob][unit:ms][scale:log][symbol:attack][label:Attack][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Time constant for the gate to open (exponentially) from muted to unmuted]",
      0.01, 0.01, 10, 0.001)) : *(0.001) : max(oneSample);

hold = uiBottomRight(hslider("[12]Hold[style:knob][unit:ms][scale:log][symbol:hold][label:Hold][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Time the gate stays open after the level falls below the Threshold]",
      200, 1, 1000, 1)) : *(0.001) : max(oneSample);

release = uiBottomRight(hslider("[13]Release[style:knob][unit:ms][scale:log][symbol:release][label:Release][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Time constant for the gate to close. At Release Curve 0% the gain falls 8.7 dB per Release time; at 100% it covers 63% of the way to the Range floor in one Release time]",
      100, 1, 1000, 1)) : *(0.001) : max(oneSample);

releaseCurve = uiBottomRight(hslider("[14]Release Curve[style:knob][unit:%][symbol:release_curve][label:Curve][accentcolor:03][bracket:ENVELOPE]
      [tooltip: Shape of the release. 0% = straight line in dB, the classic gate fade. 100% = exponential into the Range floor: lets go quickly, then a long tail]",
      0, 0, 100, 1)) / 100;

// dB span Release refers to at curve 0: 20/ln(10), one time constant of a
// linear-gain one-pole.
curveRef = 20 / log(10);

// max factor the curve may scale the nominal rate by, either direction
curveBound = 8;

// --- Meter ---

// Reduction in positive dB, read off the dB envelope.
maxGR = 60;
gate_meter = uiMeters(hbargraph("[1]Gate Reduction[unit:dB][symbol:gate_meter]", 0, maxGR));

// The build reports this symbol as plugin latency (src/templates/dsp.cpp.in).
// Its max sizes the latency buffer and must exceed the latency, hence +1.
latency_meter = _ <: attach(_, uiMeters(hbargraph("[2]latency_samples[symbol:latency_samples][unit:samples]",
                                                  0, maxLookaheadSamples + 1)));

lookaheadSamples = lookaheadDelay : latency_meter;

// --- Gate gain ---


// ef.gate_gain_mono up to its envelope, with the comparison replaced by a
// Schmitt trigger (open and close thresholds). Returns the held decision,
// 1 = open. At Hysteresis 0 it equals the library's `inlevel > db2linear(thresh)`.
gateGain(x) = x : extendedrawgate
with {
    // the library's detector
    minrate = min(attack, release);
    inlevel = an.amp_follower_ar(minrate, minrate);

    // close threshold = open threshold scaled by a per-block constant
    openAt  = ba.db2linear(threshold);
    closeAt = openAt * ba.db2linear(0 - hysteresis);

    holdsamps = int(hold * ma.SR);

    // The held gate is fed back as state, so it survives the dips between
    // waveform peaks (the fast detector tracks the waveform).
    extendedrawgate(x) = inlevel(x) : gateState;

    gateState = step ~ _
    with {
        step(wasOpen, lv) = extended
        with {
            // open while shut, close while open: the sticky comparison
            raw      = lv > select2(wasOpen > 0.5, openAt, closeAt);

            // hold: a down-counter reloaded whenever the raw gate falls
            reload   = raw < raw';
            counter  = (max(reload * holdsamps, _) ~ -(1));
            extended = max(float(raw), counter > 0);
        };
    };
};

// --- Envelope ---

// Runs in dB between 0 (open) and -range (closed). Attack is the library's
// linear-gain one-pole. Release is compressor.dsp's rate law:
//
//     step per sample = (curveRef / (release * SR)) * (distance / curveRef)^curve
//
// curve 0: linear in dB; curve 1: exponential. The step never overshoots, so
// the envelope lands exactly on the floor. Starts closed.
gateEnvelope(open) = loop ~ _
with {
    target   = (open - 1) * range;
    floorLin = ba.db2linear(0 - range);
    pole     = ba.tau2pole(attack);

    loop(yPrev) = select2(atk, rel, atk_)
    with {
        y    = select2(1 - 1', yPrev, target);
        diff = target - y;
        dist = abs(diff);
        atk  = diff > 0;

        tLin = select2(open > 0.5, floorLin, 1);
        atk_ = ba.linear2db(tLin + (ba.db2linear(y) - tLin) * pole);

        rate = curveRef / (release * ma.SR);
        step = rate * pow(min(curveBound, max(1 / curveBound, dist / curveRef)), releaseCurve);
        rel  = y - min(step, dist);
    };
};

// --- Gate ---

// One gain for both channels and the meter. Detector undelayed, audio through
// the lookahead delay. attach keeps the External parameter while the sidechain
// is a copy of the audio.
gate(l, r, scInL, scInR) = attach(outL, reductionDb : gate_meter), attach(outR, scMix)
with {
    delayed = de.delay(maxLookaheadSamples, lookaheadSamples);

    // External crossfades the signals ahead of the filter. Filtered per channel,
    // then |L| + |R| (as ef.gate_stereo).
    scL = it.interpolate_linear(scMix, l, scInL) : scFilter;
    scR = it.interpolate_linear(scMix, r, scInR) : scFilter;

    envDb = gateGain(abs(scL) + abs(scR)) : gateEnvelope;

    // Mute at the top of Range, once the envelope has landed on the floor.
    gr = ba.db2linear(envDb) * ((range < rangeMax) | (envDb > 0 - range));

    // The meter reads what is actually applied, so it tops out at Range.
    reductionDb = 0 - envDb;

    // The monitored sidechain is delayed like the audio, and not gated.
    outL = it.interpolate_linear(scListen, delayed(l) * gr, delayed(scL));
    outR = it.interpolate_linear(scListen, delayed(r) * gr, delayed(scR));
};
