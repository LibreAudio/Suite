declare author "Klaus Scheuermann";
declare description "Automatic Double Tracking";
declare license "GPL-3.0-or-later";
declare name "ADT Doubler Stereo";
declare unique_id "LAas";
declare drywet "true";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// UI
uiAdt(x) = hgroup("[0]Adt", x);

//======================= ADT (tape-style) =======================
// Delayed voice with LFO-wobbled delay time (tape "wow"). The 2nd Voice switch
// adds a second, longer-delayed machine with an unrelated, slower wow rate.

adt_delayMs = uiAdt(hslider("[1]Delay[style:knob][unit:ms][symbol:adt_delay]", 18, 5, 40, 0.1)) : si.smoo;
adt_rateHz  = uiAdt(hslider("[2]Rate[style:knob][unit:Hz][symbol:adt_wow_rate]", 0.6, 0.05, 5, 0.01));
adt_depthMs = uiAdt(hslider("[4]Depth[style:knob][unit:ms][symbol:adt_wow_depth]", 2.5, 0, 10, 0.1)) :si.smoo;

adt_voice(delayMs, rateHz, x) = x : de.fdelay(maxDel, delaySamp)
with {
    maxDel    = 65536;
    baseDelay = delayMs * ma.SR / 1000;
    depthSamp = adt_depthMs * ma.SR / 1000;
    delaySamp = max(1, baseDelay + os.osc(rateHz) * depthSamp);
};

// Constant-power pan, p in 0..1 (0 = left, 1 = right), normalised to unity
// at centre to match the dry level.
panNorm = sqrt(2);
panL(p) = cos(p * ma.PI / 2) * panNorm;
panR(p) = sin(p * ma.PI / 2) * panNorm;

// second machine, derived from the single-voice settings
adt_delay2  = adt_delayMs * 1.6 + 4;
adt_rate2   = adt_rateHz * 0.73;

// Stereo in, wet pair out. One voice runs off the mono sum; two voices take
// left (A) and right (B) separately.
adt(l, r) = wetL, wetR
with {
    srcA   = l;
    srcB   = r;

    voiceA = srcA : adt_voice(adt_delayMs, adt_rateHz);
    voiceB = srcB : adt_voice(adt_delay2,  adt_rate2);

    // select before the EQ so it stays one instance per channel either way
    wetL = voiceA : wetEq;
    wetR = voiceB : wetEq;
};

wetEq = dualFilter;

//======================= Dual Filter =======================
// Bipolar DJ-style filter on the wet path: left of centre lowpass, right of
// centre highpass, flat around centre.

df_knob = uiAdt(hslider("[6]HP/LP Filter[style:knob][symbol:dual_filter]", 0, -1, 1, 0.001)) : si.smoo;

df_neutral = 0.05;   // dead zone either side of centre, in knob units
df_fade    = 0.05;   // knob travel over which the filtered signal fades in

df_hpLo = 20;      df_hpHi = 2000;    // highpass sweeps up from the bottom
df_lpHi = 20000;   df_lpLo = 200;     // lowpass sweeps down from the top

// Position within each half: 0 at the dead-zone edge, 1 at full travel.
df_tHp = max(0, ( df_knob - df_neutral) / (1 - df_neutral));
df_tLp = max(0, (-df_knob - df_neutral) / (1 - df_neutral));

// Log sweep: equal knob travel, equal octaves.
df_hpHz = df_hpLo * pow(df_hpHi / df_hpLo, df_tHp);
df_lpHz = df_lpHi * pow(df_lpLo / df_lpHi, df_tLp);

// Fade the filter in over the first df_fade of travel (a filter at 20 Hz /
// 20 kHz is not flat near the band edges).
df_mixHp = min(1, df_tHp / df_fade);
df_mixLp = min(1, df_tLp / df_fade);

df_blend(g, fx) = _ <: (fx : *(g)), *(1 - g) :> _;

dualFilter = df_blend(df_mixHp, fi.highpass(2, df_hpHz))
           : df_blend(df_mixLp, fi.lowpass(2, df_lpHz));




// ======================= Tape Saturation ================

tape_saturation = hy.ja_processor_stereo(ms, a, alpha, k, c, drive, trim) with {
  ms = 800;
  a = 720;
  alpha = 0.05;
  k = 380;
  c = 0.25;
  drive = 40 : ba.db2linear;
  trim = -1 : ba.db2linear;
};



// ==================== Main function ====================

process = adt : tape_saturation;
