declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "6171 Reverb";
declare unique_id "LA61";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// declare author "Evermind";
// declare license "BSD 3-clause";

//Constants
// Longest delay one allpass can hold (de.delay clamps here); the real ceiling
// on Delay * Delay Scale.
MAXDELAY = ba.sec2samp(1.0);

// Coefficient of the two loop allpasses; must stay below 1.
loop_diffusion = 0.7;

// Smooths the offset from the default, so the smoother starts at rest.
smoo(dflt, x) = (x - dflt) : si.smoo : +(dflt);

//Parameters
// No tab groups (src/FaustDSP.hpp has no openTabBox). Explicit [symbol:...] on
// every control: the build derives ids from labels alone, which repeat here.
feedback_amount = vslider("h:[0]Main/[0]Feedback %[symbol:feedback]", 70, 0, 90, 0.1) / 100;
crosstalk = vslider("h:[0]Main/[1]Crosstalk[symbol:crosstalk]", 30, 0, 100, 1) / 100;
wet_level = vslider("h:[0]Main/[2]Wet %[symbol:wet]", 25, 0, 100, 1) / 100;
outgain = vslider("h:[0]Main/[3]Out Gain[symbol:out_gain]", 0, -24, 24, .1) : ba.db2linear : si.smoo;

ldelay1 = hslider("v:[1]Timings/h:Left Channel/Delay 1[unit:ms][style:knob][symbol:ldelay1]", 100, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
ldelay2 = hslider("v:[1]Timings/h:Left Channel/Delay 2[unit:ms][style:knob][symbol:ldelay2]", 68, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
ldelay3 = hslider("v:[1]Timings/h:Left Channel/Delay 3[unit:ms][style:knob][symbol:ldelay3]", 19.7, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
ldelay4 = hslider("v:[1]Timings/h:Left Channel/Delay 4[unit:ms][style:knob][symbol:ldelay4]", 5.9, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
rdelay1 = hslider("v:[1]Timings/h:Right Channel/Delay 1[unit:ms][style:knob][symbol:rdelay1]", 112, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
rdelay2 = hslider("v:[1]Timings/h:Right Channel/Delay 2[unit:ms][style:knob][symbol:rdelay2]", 53, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
rdelay3 = hslider("v:[1]Timings/h:Right Channel/Delay 3[unit:ms][style:knob][symbol:rdelay3]", 21.7, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;
rdelay4 = hslider("v:[1]Timings/h:Right Channel/Delay 4[unit:ms][style:knob][symbol:rdelay4]", 7, 1, 400, 0.1) * delay_scale / 1000 : ba.sec2samp;

delay_scale = vslider("h:[0]Main/[4]Delay Scale[symbol:delay_scale]", 1,0.01,10,0.01);

// Air absorption inside every allpass, capped below Nyquist.
damping = vslider("h:[0]Main/[5]HF Damping[unit:Hz][scale:log][symbol:hf_damping]", 6000, 500, 20000, 1)
        : smoo(6000) : min(0.45 * ma.SR);

//Functions
// Absorbent Schroeder allpass: s[n] = x[n] - g*s[n-dt], y[n] = s[n-dt] + g*s[n],
// with a one-pole lowpass inside the delay line. With D = z^-dt * L(z),
// H = (D + g) / (1 + g*D) and |H| <= 1 for |D| <= 1, 0 <= g < 1, so it stays
// stable at any setting (the filter in the feedback path only would not).
// `~` supplies one sample of delay, hence dt-1 and the mem on the way out.
allpass(dt,gain) = (+ <: (de.delay(MAXDELAY,dtc-1) : fi.lowpass(1, damping)),*(gain)) ~ *(-gain) : mem,_ : +
with {
    // max(1) keeps dtc-1 non-negative.
    dtc = dt : max(1) : min(MAXDELAY);
};
schroeder_verb(dt1, dt2, dt3, gain) = allpass(dt1,gain) : allpass(dt2, gain) : allpass(dt3, gain);
schroeder_delays(dt1, dt2, dt3, dt4, dt5, dt6, lgain, rgain) = schroeder_verb(dt1, dt2, dt3, lgain),
                                   schroeder_verb(dt4, dt5, dt6, rgain);

// Diffusion inside the recirculating loop. The coefficient must be below 1;
// at exactly 1 the allpass reduces to a pass-through.
gerzon_delays(dt1, dt2) = (allpass(dt1,loop_diffusion),
                           allpass(dt2,loop_diffusion));
routing(a,b,c,d) = (a+c), (b+d);
mix_channels(ct) = _,_ <: *(1-ct)+*(ct), *(ct)+*(1-ct);

// Per-pass loop gain, capped at 0.90; with unity-bounded allpasses the loop
// cannot run away.
loop_gain = *(feedback_amount);

reverb = schroeder_delays(ldelay1, ldelay2, ldelay3, rdelay1, rdelay2, rdelay3, feedback_amount, feedback_amount) :
        (routing : gerzon_delays(ldelay4, rdelay4) : mix_channels(crosstalk)) ~ (loop_gain, loop_gain);

process = _,_ <: (_,_), reverb: ro.interleave(2,2) : it.interpolate_linear(wet_level), it.interpolate_linear(wet_level) : * (outgain), *(outgain);
