// -*-Faust-*-

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

declare author "Klaus Scheuermann";
declare description "Satan Saturator";
declare license "GPL-3.0-or-later";
declare name "Saturator";
declare unique_id "LAsa";

// Port of Barry's Satan Maximiser (swh-plugins) as in x42's Ardour Lua script.

import("stdfaust.lib");

Nch = 2;

//======================= GUI =======================

max_group(x)   = vgroup("Maximizer", x);
knob_group(x)  = max_group(hgroup("[0]Controls", x));
out_group(x)   = max_group(hgroup("[1]Output", x));
meter_group(x) = max_group(hgroup("[2]Meters", x));

attackTime = knob_group(hslider("[0]Attack Time[unit:ms][scale:log][symbol:attack_time][style:knob][accentcolor:03]
      [tooltip: How quickly the envelope follower rises to a louder sample.
       The shortest jumps straight to it, as the original does. Longer rides over the
       waveform instead of following it and sounds cleaner, but lets peaks
       through for a moment. The audio waits half the longer of Attack and
       Decay, reported to the host as latency]",
                                2, 0.02, 6, 0.01));

decayTime = knob_group(hslider("[1]Decay Time[unit:ms][scale:log][symbol:decay_time][style:knob][accentcolor:03]
      [tooltip: How quickly the envelope follower lets go after a peak. Shorter
       follows the waveform closely and distorts, longer is smoother. The audio
       waits half the longer of Attack and Decay, reported to the host as
       latency]",
                               2, 0.05, 6, 0.01));

pushDb = knob_group(hslider("[2]Push[unit:dB][symbol:push][style:knob][accentcolor:01]
      [tooltip: How far below full scale the maximizer starts lifting. At 0 dB
       nothing is boosted and the plugin only holds peaks down to full scale.
       Higher values lift everything between that level and full scale up, and
       half of that lift is taken back off at the output so the level stays in
       check]",
                           0, 0, 90, 0.1));

// The dsp works with the knee level, which is the push turned round.
kneeDb = 0 - pushDb;

makeupDb = out_group(hslider("[0]Makeup[unit:dB][symbol:makeup][style:knob][accentcolor:05]
      [tooltip: Gain on the maximized signal, after the compensation for
       Push and before the Dry/Wet blend, so the dry side is untouched. Adds to
       the Auto Makeup gain, when that is applied]",
                             0, -24, 24, 0.1));

drywet = out_group(hslider("[1]Dry/Wet[unit:%][symbol:drywet][style:knob][accentcolor:05]
      [tooltip: Blend of the maximized signal against the untouched input, for
       parallel maximizing. 100% = maximized only, 0% = untouched. The dry side
       is delayed to match the maximizer, so the blend never combs]",
                          100, 0, 100, 1)) / 100;

//======================= maximizer =======================
// One shared peak envelope (one-pole Attack / Decay) follows the loudest
// channel. The audio, delayed by half the longer time, is divided by
// max(envelope, knee).

MAXDELAY = 256;     // samples; half of 2 ms at 192 kHz is 192

attackSamples = max(1, attackTime * ma.SR / 1000);
decaySamples  = max(1, decayTime * ma.SR / 1000);
trAttack = 1 / attackSamples;
trDecay  = 1 / decaySamples;
delaySamples = int(0.5 + max(attackSamples, decaySamples) * 0.5) : min(MAXDELAY - 1);
knee = ba.db2linear(kneeDb);

envUpdate(e, f) = select2(f > e, e + (f - e) * trDecay, e + (f - e) * trAttack);

envelope(l, r) = loop ~ _
with { loop(e) = envUpdate(envUpdate(e, abs(l)), abs(r)); };

// Saturation meter: envelope / knee in positive dB, peak-held and released
// over SATREL for block-rate UI reads.
SATMAX = 96;        // dB, meter top: the 90 dB knee range, plus margin
SATREL = 0.3;       // s, how slowly the meter lets go

satHold(x) = loop ~ _
with {
    p       = ba.tau2pole(SATREL);
    loop(m) = select2(x > m, m + (x - m) * (1 - p), x);
};

satMeter = satHold : max(0) : meter_group(hbargraph("[2]saturation_db[unit:dB][symbol:saturation_db][label:Saturation]",
                                                    0, SATMAX));

maximizer(l, r) = attach((l : delayA) * g, satDb : satMeter), (r : delayA) * g
with {
    delayA = de.delay(MAXDELAY, delaySamples);
    g      = 1 / max(envelope(l, r), knee);
    satDb  = 0 - (ba.linear2db(g) + kneeDb);
};

// Gain compensation
// Half the knee in dB (sqrt(knee)), between full and no compensation.
compensate = par(i, Nch, *(sqrt(knee)));

// Makeup and dry/wet
// Auto Makeup meter: loudness difference (BS.1770 short-term) between the
// delayed dry and the compensated wet, measured before Makeup; holds while
// either side is silent. AUTOAPPLY = 0 leaves it as a meter only.
AUTOAPPLY = 0;      // 1 = the auto gain changes the volume, 0 = meter only
AUTOMAX = 60;       // dB, most the auto gain can be
AUTOSIL = 1e-9;     // power below this is taken as silence
LUFSWIN = 3.0;      // s, the BS.1770 short-term window

lufsPower(l, r) = sq(l : kf) + sq(r : kf) : si.smooth(ba.tau2pole(LUFSWIN * 0.5))
with {
    sq(x) = x * x;
    kf    = fi.itu_r_bs_1770_4_kfilter;
};

autoMakeupDb(dl, dr, wl, wr) = loop ~ _
with {
    pd      = lufsPower(dl, dr);
    pw      = lufsPower(wl, wr);
    audible = (pd > AUTOSIL) & (pw > AUTOSIL);
    offset  = 10 * log10(pd / max(pw, AUTOSIL))
            : max(0 - AUTOMAX) : min(AUTOMAX);
    loop(a) = select2(audible, a, offset);
};

autoMeter = _ <: attach(_, meter_group(hbargraph("[1]auto_makeup_db[unit:dB][symbol:auto_makeup_db][label:Auto Makeup]",
                                         0 - AUTOMAX, AUTOMAX)));

// dry and wet in, dry passed through, wet with the makeup on it
makeupStage(dl, dr, wl, wr) = dl, dr, wl * g, wr * g
with {
    autoDb = autoMakeupDb(dl, dr, wl, wr) : autoMeter;
    // attach keeps the measurement and meter in the program even when
    // AUTOAPPLY is 0 and the multiplication would otherwise fold them away.
    g      = attach(makeupDb + autoDb * AUTOAPPLY, autoDb) : si.smoo : ba.db2linear;
};

dryTap = par(i, Nch, de.delay(MAXDELAY, delaySamples));

dryWetMix = ro.interleave(Nch, 2) : par(i, Nch, blend)
with {
    dryAmt = (1 - drywet) : si.smoo;
    blend(d, w) = d * dryAmt + w * (1 - dryAmt);
};

// Latency
latency_meter = attach(_, delaySamples :
    meter_group(hbargraph("[0]latency_samples[symbol:latency_samples][label:Latency]",
                          0, MAXDELAY)));

process = si.bus(Nch) <: (dryTap, (tiltFilter : maximizer : tiltFilter_reverse : compensate))
        : makeupStage : dryWetMix : (latency_meter, _);






// tilt filter

scTilt = knob_group(vslider("[8]Tilt[style:knob][unit:dB][symbol:sc_tilt][accentcolor:03]
      [tooltip: Broad weighting of the detector across the spectrum, pivoting at
       700 Hz. Positive makes it hear highs, so it reacts to sibilance and
       cymbals; negative makes it hear the low end]",
                          0, -12, 12, 0.1));

scFreq  = 700; // tilt pivot
scRes   = 0.7; // tilt shelf Q, no bump at the pivot
scBellQ = 1;

tiltFilter =            par(i, Nch,(fi.svf.ls(scFreq, scRes, 0 - scTilt) : fi.svf.hs(scFreq, scRes, scTilt)));
tiltFilter_reverse =    par(i, Nch,(fi.svf.ls(scFreq, scRes, scTilt) : fi.svf.hs(scFreq, scRes, 0 - scTilt)));
