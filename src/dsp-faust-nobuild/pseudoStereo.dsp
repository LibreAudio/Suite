declare author "Klaus Scheuermann";
declare description "Pseudo-stereo widener — Haas or comb from one mono-sum delay";
declare license "GPL-3.0-or-later";
declare name "Pseudo Stereo";
declare unique_id "LAps";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

// Port of Liteon's (Lubomir I. Ivanov) "MDA Pseudo-Stereo" JSFX, 2008-2009,
// itself based on Paul Kellett's mdaStereo. Original released under GPL.
//
// One delay line fed the mono sum, mixed back into L and R two ways:
//   Amount < 0  Haas: inverted delayed tap on the right only, right dry share
//               fading out towards -100.
//   Amount > 0  comb: equal dry, opposite delayed coefficients (rd = -ld), so
//               the comb is complementary L/R and cancels on a mono sum.
// At 0 both channels get 0.5 of the dry mono sum (not a bypass). The two halves
// use different divisors (200 / 115), so the knob is not symmetric.

import("stdfaust.lib");

MAXDEL = 1 << 17;   // delay line size in samples — covers the longest delay up to 192 kHz

//----------------------------------------------------------------- UI
uiBottom(x)      = hgroup("[8]Stage Bottom", x);
uiBottomLeft(x)  = uiBottom(hgroup("[1]Stage Bottom Left", x));
uiBottomRight(x) = uiBottom(hgroup("[1]Stage Bottom Right", x));

amount  = uiBottomLeft(hslider("[01]Amount[style:knob][unit:%][symbol:amount][label:Amount][accentcolor:01][bracket:WIDTH][easy]", 0, -100, 100, 0.01));
delayms = uiBottomLeft(hslider("[02]Delay[style:knob][unit:ms][symbol:delay][label:Delay][accentcolor:02][bracket:WIDTH]", 20, 1, 50, 0.01));
balance = uiBottomRight(hslider("[03]Balance[style:knob][unit:%][symbol:balance][label:Balance][accentcolor:04][bracket:OUTPUT]", 0, -100, 100, 0.01));
out_db  = uiBottomRight(hslider("[04]Output[style:knob][unit:dB][symbol:output][label:Output][accentcolor:06][bracket:OUTPUT]", 0, -20, 20, 0.01));

//----------------------------------------------------------------- coefficients
// si.smoo is applied to the mix coefficients and the delay time, not the knobs.

fxk      = select2(amount > 0, 200.0, 115.0);
fxamount = 0.5 + amount / fxk;      // 0 .. 1.37, and *not* centred at 0.5 in travel
comb     = fxamount >= 0.5;

// Haas half: dry rises on the left, the delayed tap only ever appears on the right.
haas_li = 0.25 + 1.5 * fxamount;
haas_ld = 0.0;
haas_ri = 2.0 * fxamount;
haas_rd = 1.0 - haas_ri;

// Comb half: identical dry coefficients, mirrored delayed coefficients.
comb_li = 1.5 - fxamount;
comb_ld = fxamount - 0.5;
comb_ri = comb_li;
comb_rd = 0.0 - comb_ld;

// Depth trim: unity at centre, rising towards either end to hold level.
depth = 0.5 + abs(fxamount - 0.5);

li = select2(comb, haas_li, comb_li) * depth : si.smoo;
ld = select2(comb, haas_ld, comb_ld) * depth : si.smoo;
ri = select2(comb, haas_ri, comb_ri) * depth : si.smoo;
rd = select2(comb, haas_rd, comb_rd) * depth : si.smoo;

// Delay curve quadratic in the knob and sample-rate dependent; accurate in ms
// only near the top of the range (1 ms reads as ~0.47 ms at 44.1 kHz).
del = max(0.0, min(MAXDEL - 2, sq((ma.SR * (22.0 + 4.0 * delayms) - 200000.0) / 208000.0))) : si.smoo
with { sq(x) = x * x; };

//----------------------------------------------------------------- output stage
// Balance attenuates one side, the other stays at unity. 0.7 is a fixed makeup trim.
bal     = balance / 100.0;
outgain = out_db : ba.db2linear;
bl      = min(1.0 - bal, 1.0) * outgain * 0.7 : si.smoo;
br      = min(1.0 + bal, 1.0) * outgain * 0.7 : si.smoo;

//----------------------------------------------------------------- process
process(l, r) = chl * bl, chr * br
with {
    a   = (l + r) * 0.5;                    // mono sum feeding the delay line
    b   = a : de.fdelay(MAXDEL, del);       // fractional delay
    chl = l + a * li - b * ld;
    chr = r + a * ri - b * rd;
};
