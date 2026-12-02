declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Vibrato";
declare unique_id "LAvi";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// Stereo vibrato: sine-modulated fractional delay per channel, 100% wet
// (a dry blend would turn it into a chorus). One LFO, with an L/R phase offset.
//
// Depth is the upward peak in cents at any rate: ratio - 1 = D * 2*PI*rate
// (D = excursion in s). The downward swing is deeper (500 -> +500/-706 cents).

rate     = hslider("[0]Rate[unit:Hz][scale:log][symbol:rate]", 5, 0.1, 12, 0.01);
cents    = hslider("[1]Depth[unit:cents][symbol:depth]", 50, 0, 500, 0.1);
phaseDeg = hslider("[2]Stereo Phase[unit:deg][symbol:stereo_phase]", 90, 0, 180, 1);

// Seconds of delay swing needed for `cents` of peak deviation at `rate`.
// Slew-limited, so large excursion changes at slow rates glide instead of
// tearing. maxSlope is in delay-samples per sample (vibrato peak: 0.335 at
// 500 cents).
maxSlope = 0.15;

// (1 + lfo) peaks at 2, so the delay travels at twice the excursion's rate.
slew(step, x) = fb ~ _
with {
    init  = 1 - 1';   // take the target as-is on sample 0, so no fade-in
    fb(y) = select2(init, y + max(0 - step, min(step, x - y)), x);
};

excursion = (ba.cent2ratio(cents) - 1) / (2 * ma.PI * rate)
          : slew(maxSlope / (2 * ma.SR));

// Worst case 500 cents at 0.1 Hz: 1.07 s swing, ~205k samples at 192 kHz.
maxDel = 1 << 18;

// sin() of a phase accumulator (no wavetable steps at slow rates); both
// channels share it.
lfoPhase = os.lf_sawpos(rate);                       // 0..1 ramp
lfoL     = sin(2 * ma.PI * lfoPhase);                // sine, -1..+1
lfoR     = sin(2 * ma.PI * lfoPhase + phaseDeg * ma.PI / 180);

// Delay sweeps 0..2*excursion, clamped to the line length.
vibrato(lfo) = de.fdelay(maxDel, delaySamp)
with {
    delaySamp = min(maxDel - 2, max(1, excursion * (1 + lfo) * ma.SR));
};

process = os.osc(220) <: vibrato(lfoL), vibrato(lfoR);
