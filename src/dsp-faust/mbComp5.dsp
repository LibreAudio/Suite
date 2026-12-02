// -*-Faust-*-

declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "5-Band M-S Compressor";
declare unique_id "LAm5";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

declare graph "analyzer";

import("stdfaust.lib");

// Always mid/side, around the wet path only. Channel Link links mid and side;
// the two gain reduction meters per band read mid and side.

// number of channels, and number of bands. The mid/side path assumes exactly 2.
Nch = 2;
Nba = 5;

maxGR    = -60;  // meter floor, also the widest Range setting
maxMeter = maxGR; // expose the full reduction to the native response display

maxLookaheadSamples = 9600; // 50 ms at 192 kHz

//======================= GUI =======================
// Band groups use their number (1..5) as group index; globals at 0. %n needs
// an integer parameter or par/seq index, so per-band widgets are functions of n.

main_group(x)   = vgroup("5-Band Compressor", x);
row1_group(x)   = main_group(hgroup("Row 1", x));
row2_group(x)   = main_group(hgroup("Row 2", x));
glob_group(x)   = row1_group(hgroup("[0]Global", x));
band_group(n,x) = row2_group(hgroup("[%n]Band %n", x));
xo_group(x)     = row1_group(hgroup("[6]Crossovers", x));
meter_group(x)  = row1_group(vgroup("[7]Meters", x));
mid_meters(x)   = meter_group(hgroup("[0]Mid", x));
side_meters(x)  = meter_group(hgroup("[1]Side", x));

//======================= Global controls =======================

// ---- gain computer ----

knee = glob_group(vslider("[0]Knee[unit:dB][symbol:knee]
      [tooltip: Width of the soft transition around each band's threshold. The
       ratio reaches its full value knee/2 dB above the threshold and is 1:1
       knee/2 dB below it. Shared by all five bands]",
                          6, 0, 24, 0.1));

range = glob_group(vslider("[1]Range[unit:dB][symbol:range]
      [tooltip: Ceiling on the gain reduction any one band may reach. The
       compressor never pulls a band down by more than this, no matter how far
       over its threshold the signal goes]",
                           60, 0, 0 - maxGR, 0.1));

// The Range ceiling uses the threshold knee.
rangeKnee = knee;

// ---- detector ----

rmsTime = glob_group(vslider("[2]RMS Time[unit:ms][symbol:rms_time]
      [tooltip: Averaging window of the level detector. 0 ms is peak detection:
       the average collapses to the rectified signal, so the two meet
       continuously and there is no mode switch to click. Turning it up makes
       every band follow loudness instead of transients]",
                             10, 0, 250, 1)) * 0.001;

// ---- envelope shape ----

shape = glob_group(vslider("[3]Shape[unit:%][symbol:shape]
      [tooltip: Shape of the release ramp, shared by all bands. 0% = a straight
       line in dB, constant dB per second, which lets go of a long reduction
       as fast as a short one. 100% = exponential, the analog-style curve where
       Release reads as a 1/e time constant: quick at first, then a long tail]",
                           100, 0, 100, 1)) / 100;

// Exponential attack, so Attack reads as a time constant.
attackCurve = 1;

// ---- linking ----

chanLink = glob_group(vslider("[4]Channel Link[unit:%][symbol:chan_link]
      [tooltip: How much the mid and side of a band share their gain reduction.
       0% = each gets its own, so the band's width moves with the programme -
       the side compressing on its own is what widens a loud passage.
       100% = both follow the more reduced one, so the image never shifts.
       Applied within a band, across mid and side]",
                              100, 0, 100, 1)) / 100;

bandLink = glob_group(vslider("[5]Band Link[unit:%][symbol:band_link]
      [tooltip: How much the five bands share their gain reduction. 0% =
       independent multiband behaviour, 100% = every band follows the
       most-reduced one and the plugin acts as a wideband compressor that still
       has five thresholds feeding it. Applied within a channel, across bands]",
                              0, 0, 100, 1)) / 100;

// ---- crossover slope ----

// Three filter orders for the detector split and the shelf cascade.
slopeSel = glob_group(nentry("[6]Slope[symbol:slope]
      [style:menu{'6':0;'12':1;'24':2}][unit:dB]
      [tooltip: Steepness of the band split. Applies to both halves of the
       crossover: how selectively each band listens, and how sharply the gain
       it computes is applied. Shallow settings overlap and behave more like a
       broadband compressor with tilt; steep settings isolate the bands]",
                             1, 0, 2, 1));

// ---- output ----

lookaheadMs = glob_group(vslider("[7]Lookahead[unit:ms][symbol:lookahead]
      [tooltip: Delays the audio so the gain is already down when the transient
       arrives. Reported to the host as latency and compensated. 0 = off]",
                                 0, 0, 50, 1));

drywet = glob_group(vslider("[8]Dry / Wet[unit:%][symbol:drywet]
      [tooltip: Blend of the compressed signal against the untouched input, for
       parallel compression. 100% = compressor only, 0% = bypassed. The dry
       side is delayed to match Lookahead, so the blend never combs]",
                            100, 0, 100, 1)) / 100 : si.smoo;

// Listen uses the shelves, so reachable rejection depends on the Slope; a
// deeper floor costs level in the auditioned band. Measured at 1 kHz, default
// crossovers, band 3 on Listen (auditioned level / muted rejection):
//
//            floor -60      floor -36      floor -24      floor -18
//   6 dB/oct  -1.9/-20.1     -1.9/-19.9     -1.9/-18.6     -1.9/-16.0
//   12        -36.0/-59.6   -13.8/-36.0     -5.9/-24.0     -3.4/-18.0
//   24        -13.7/-60.0    -1.9/-36.0     -0.5/-24.0     -0.3/-18.0
//
// -18 works at every slope. At 6 dB/oct rejection saturates around -20 dB.
listenFloorDb = -18; /*glob_group(vslider("[9]Listen Floor[unit:dB][symbol:listen_floor]
      [tooltip: How far the bands you are not listening to are pushed down.
       Listen auditions a band through the same shelves that apply the
       compression rather than splitting the audio, so it is a steep tilt
       rather than a clean isolation: the steeper the Slope, the deeper this
       can usefully go. Past about -18 dB at 12 dB/oct the band you are
       listening to starts losing level of its own instead of the others
       losing more]",
                                   -18, -48, -6, 1));*/

//======================= Crossover frequencies =======================
// 40 Hz to 12 kHz, adjacent crossovers at least one octave apart, with room
// reserved for the higher ones. Clamps the effective frequencies only, not the
// host parameters. Keep in sync with mbComp5/response.hpp.

nyq = min(12000, 0.45 * ma.SR);
xoRatio = 2;
xoFloor = min(40, nyq / pow(xoRatio, 3));
clampXo(n, lo, f) = max(lo, min(f, nyq / pow(xoRatio, 4-n)));

xoRaw(n) = xo_group(vslider("[%n]Crossover %n[unit:Hz][scale:log][symbol:xover%n]
      [tooltip: Split point between band %n and the band above it. Adjacent
       crossovers stay at least one octave apart, between 40 Hz and 12 kHz
       and below Nyquist]",
                            ba.take(n, (100, 500, 2000, 8000)),
                            40 * pow(xoRatio, n-1), 12000 / pow(xoRatio, 4-n), 1))
         : si.smoo;

xf(1) = clampXo(1, xoFloor, xoRaw(1));
xf(2) = clampXo(2, xf(1) * xoRatio, xoRaw(2));
xf(3) = clampXo(3, xf(2) * xoRatio, xoRaw(3));
xf(4) = clampXo(4, xf(3) * xoRatio, xoRaw(4));

xoverFreqs = xf(1), xf(2), xf(3), xf(4);

//======================= Per-band controls =======================
// Instantiated once per band inside a par() and passed as a bus; never read
// as a scalar (a second call would declare a duplicate widget).

threshOf(n) = band_group(n, vslider("[0]Threshold[unit:dB][symbol:band%{n}_threshold]
      [tooltip: Level in this band above which it is compressed]",
                                    -18, maxGR, 0, 0.1));

ratioOf(n) = band_group(n, vslider("[1]Ratio[scale:log][symbol:band%{n}_ratio]
      [tooltip: dB in per dB out above this band's threshold. 1 = that band is
       left alone]",
                                   2, 1, 20, 0.1));

// Per-band defaults: slow at the bottom, fast at the top.
attackOf(n) = band_group(n, vslider("[2]Attack[unit:ms][symbol:band%{n}_attack]
      [tooltip: How fast this band's gain moves toward a deeper reduction. A
       1/e time constant, since the attack curve is exponential]",
                                    ba.take(n, (30, 20, 10, 6, 4)), 1, 100, 0.1))
            * 0.001;

releaseOf(n) = band_group(n, vslider("[3]Release[unit:ms][symbol:band%{n}_release]
      [tooltip: How fast this band's gain moves back toward unity. Read as a
       1/e time constant at Shape 100%, or as the time to cover 20 dB at
       Shape 0%]",
                                     ba.take(n, (300, 250, 180, 120, 90)), 1, 2000, 1))
             * 0.001;

makeupOf(n) = band_group(n, vslider("[4]Makeup[unit:dB][symbol:band%{n}_makeup]
      [tooltip: Static trim for this band, to put back the level the band lost.
       It rides the same shelf cascade the gain reduction does, so it is a band
       gain in the exact same sense - the plugin doubles as a 5-band EQ with
       Ratio at 1]",
                                    0, -24, 24, 0.1));

bypassOf(n) = band_group(n, checkbox("[5]Bypass[symbol:band%{n}_bypass]
      [tooltip: Leaves this band at 0 dB - no gain reduction and no makeup -
       while the other four keep working]"));

listenOf(n) = band_group(n, checkbox("[6]Listen[symbol:band%{n}_listen]
      [tooltip: Auditions this band by pushing every other band down to Listen
       Floor. More than one band may be on Listen at a time]"));

thresh_array  = par(b, Nba, threshOf(b+1));
ratio_array   = par(b, Nba, ratioOf(b+1));
attack_array  = par(b, Nba, attackOf(b+1));
release_array = par(b, Nba, releaseOf(b+1));
listen_array  = par(b, Nba, listenOf(b+1));

//======================= Meters =======================

// The build reports this symbol as plugin latency (src/templates/dsp.cpp.in).
latency_meter = _ <: attach(_, meter_group(hbargraph("[9]latency_samples[symbol:latency_samples]",
                                                     0, maxLookaheadSamples)));

// Unmetered copy for the dry path, so the latency bargraph is declared once.
lookaheadDelay   = int(lookaheadMs * ma.SR / 1000);
lookaheadSamples = lookaheadDelay : latency_meter;

// One meter per band per channel (mid and side): reduction after Bypass and
// Listen, before Makeup. Display ballistics only, negated so the fast edge is
// more reduction.
meterAtt = 0.005;
meterRel = 0.15;
meterBallistics = max(maxMeter) : neg : si.onePoleSwitching(meterAtt, meterRel) : neg
with { neg = *(-1); };

bandMeterM(n) = meterBallistics : mid_meters(hbargraph("[%n]Band %n M[unit:dB][symbol:gr_band%{n}_mid]",
                                                     maxMeter, 0));
bandMeterS(n) = meterBallistics : side_meters(hbargraph("[%n]Band %n S[unit:dB][symbol:gr_band%{n}_side]",
                                                      maxMeter, 0));

// Detector levels for the native UI's threshold meters, after the GR meters
// (keeps their parameter ids). Same ballistics, unnegated.
detectorMeter(c, n, x) = attach(x, max(-60, min(0, x))
                                   : si.onePoleSwitching(meterAtt, meterRel) : meter)
with {
    meter = meter_group(hgroup("[2]Detector", hgroup("[%c]Channel %c",
        hbargraph("[%n]Band %n[unit:dB][symbol:level_band%{n}_ch%c]", -60, 0))));
};

//======================= Level detector =======================
// RMS; collapses to |x| (peak) as RMS Time -> 0.

levelDb(x) = x * x
           : si.smooth(ba.tau2pole(max(rmsTime, 1e-6)))
           : sqrt
           : max(ma.EPSILON)
           : ba.linear2db;

//======================= Gain computer =======================
// Gain reduction in dB (<= 0), with a quadratic soft knee matching value and
// slope at both ends. Threshold and ratio arrive as signals.

gainComputer(thresh, ratio, level) = select3(zone, 0, softPart, hardPart)
with {
    // slope = the fraction of every dB of overshoot that gets removed
    slope    = 1 - 1 / max(1, ratio);
    over     = level - thresh;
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
//   m = 1  exponential, `time` is the 1/e time constant (attack)
//   m = 0  linear in dB, curveRef dB per `time`
// Shape sets m for the release. The step depends only on the current distance,
// so target reversals have no progress to reset.

// dB span the time knobs refer to at m = 0
curveRef = 20;

// max factor the curve may scale the nominal rate by
curveBound = 8;

ballistics(attack, release) = loop ~ _
with {
    loop(y, target) = y + delta
    with {
        diff = target - y;
        dist = abs(diff);
        atk  = diff < 0;        // target is lower: more gain reduction wanted

        tSec = select2(atk, release, attack);
        m    = select2(atk, shape, attackCurve);

        // Transit time over curveRef is tSec/(1-m); corrected for m <= 0.
        norm = 1 / (1 - min(0, m));
        rate = norm * curveRef / max(ma.EPSILON, tSec * ma.SR);

        step = rate * pow(min(curveBound, max(1 / curveBound, dist / curveRef)), m);

        // never overshoot the target
        delta = ma.signum(diff) * min(step, dist);
    };
};

// One band's pair of envelopes, sharing Attack and Release.
ballBand(attack, release) = ballistics(attack, release), ballistics(attack, release);

//======================= Linking =======================
// Crossfade each member's own reduction against the deepest one of the set.
// Used twice with different N: across channels within a band, then across
// bands within a channel.

linkN(N, l) = si.bus(N)
            <: (si.bus(N), (ba.parallelMin(N) <: si.bus(N)))
            :  ro.interleave(N, 2)
            :  par(i, N, it.interpolate_linear(l));

//======================= Detector band split =======================
// an.analyzer emits its bands high-first, hence the ro.cross. All three orders
// run and are selected (the order must be constant); the outputs only feed the
// detectors. The select is unsmoothed; the ballistics downstream ramp it.

bandSplit = _ <: (splitAt(1), splitAt(2), splitAt(4))
          :  ro.interleave(Nba, 3)
          :  par(b, Nba, select3(slopeSel))
with {
    splitAt(o) = an.analyzer(o, xoverFreqs) : ro.cross(Nba);
};

//======================= Shelf gain application =======================
// The audio is never split. Five band gains are applied to the full-range
// signal by a cascade of low shelves, one per crossover, each carrying the
// *difference* between the bands on either side of it, plus a broadband trim
// for the top band:
//
//   y = x : ls(f1, g0-g1) : ls(f2, g1-g2) : ls(f3, g2-g3) : ls(f4, g3-g4) : *(g4)
//
// Shelf gains add in dB and telescope, so each band lands on its own gain.
//
// ---- the slope switch ----
//
// Each shelf is three sections whose gains are weighted by a smoothed
// indicator of the Slope setting:
//
//   6 dB/oct   a 1st-order shelf,  the svf pair idle
//   12 dB/oct  one svf at Q .707,  the others idle
//   24 dB/oct  two svf at the 4th-order Butterworth Q pair, g/2 each
//
// An idle section (G = 0) passes the input unchanged. The weights sum to 1, so
// a slope change morphs the transition without moving a band's gain.

w6  = (slopeSel < 0.5) : si.smoo;
w12 = (slopeSel >= 0.5) * (slopeSel < 1.5) : si.smoo;
w24 = (slopeSel >= 1.5) : si.smoo;

// Q of the first svf section; w6 keeps it away from 0 while idle.
shelfQB = 0.5 * w6 + 0.70710678 * w12 + 0.54119610 * w24;
shelfQC = 1.30656296;   // second half of the 4th-order Butterworth pair

// First-order low shelf as a complementary split with the low half scaled
// (identity at 0 dB).
ls1(f, g) = _ <: (fi.lowpass(1, f) : *(g : ba.db2linear)), fi.highpass(1, f) :> _;

lowShelf(f, g) = ls1(f, g * w6)
               : fi.svf.ls(f, shelfQB, g * (w12 + 0.5 * w24))
               : fi.svf.ls(f, shelfQC, g * (0.5 * w24));

// (g0..g4, x) -> y, band gains low first.
shelfCascade(g0, g1, g2, g3, g4, x) =
    x : lowShelf(xf(1), g0 - g1)
      : lowShelf(xf(2), g1 - g2)
      : lowShelf(xf(3), g2 - g3)
      : lowShelf(xf(4), g3 - g4)
      : *(g4 : ba.db2linear);

//======================= Bypass, listen and makeup =======================
// Everything static about a band collapses into two numbers: an offset in dB
// and a scale on the gain reduction.
//
//   audible, not bypassed     ->  offset = Makeup,       scale = 1
//   bypassed                  ->  offset = 0,            scale = 0
//   muted by another Listen   ->  offset = Listen Floor, scale = 0
//
// Offset and scale are smoothed; the gain reduction is not (the ballistics
// smooth it). Listen is read once as a bus and its sum broadcast back.

bandStatic(n, listen, anyListen) = offset, scale
with {
    byp     = bypassOf(n);
    audible = select2(anyListen > 0, 1, listen);
    active  = audible * (1 - byp);
    offset  = select2(audible, listenFloorDb, makeupOf(n) * active) : si.smoo;
    scale   = active : si.smoo;
};

bandStatics = listen_array
            <: (si.bus(Nba), (si.bus(Nba) :> _ <: si.bus(Nba)))
            :  ro.interleave(Nba, 2)
            :  par(b, Nba, bandStatic(b+1));

// (offset, scale, gr per channel) -> the band's dB gain per channel, with each
// channel's own reduction metered on the way past.
bandGains(n, offset, scale, y0, y1) = attach(g0, m0), attach(g1, m1)
with {
    r0 = y0 * scale;
    r1 = y1 * scale;
    m0 = r0 : bandMeterM(n);
    m1 = r1 : bandMeterS(n);
    g0 = r0 + offset;
    g1 = r1 + offset;
};

//======================= Routing =======================
// Two layouts are used throughout and swapped with ro.interleave, which reads
// C groups of R and writes R groups of C:
//
//   band-major     Nba groups of Nch   (b0c0 b0c1 b1c0 ...)
//   channel-major  Nch groups of Nba   (c0b0 c0b1 ... c1b0 ...)
//
// The routes below merge buses of different group sizes.

// (offset,scale per band) ++ (gr, band-major) -> Nba groups of (2 + Nch)
zipStatics = route(Nba * (2 + Nch), Nba * (2 + Nch),
    par(b, Nba, (2*b + 1, (2+Nch)*b + 1,
                 2*b + 2, (2+Nch)*b + 2)),
    par(b, Nba, par(c, Nch, (2*Nba + Nch*b + c + 1, (2+Nch)*b + 2 + c + 1))));

// (gains, channel-major) ++ (audio) -> Nch groups of (Nba + 1)
mergeAudio = route(Nch*Nba + Nch, Nch*(Nba + 1),
    par(c, Nch, par(b, Nba, (c*Nba + b + 1, c*(Nba+1) + b + 1))),
    par(c, Nch, (Nch*Nba + c + 1, c*(Nba+1) + Nba + 1)));

//======================= Gain reduction, all bands =======================
// Nch audio in, Nba*Nch band gains out in channel-major order.
//
// Feed-forward:
//   level -> gain computer -> channel link -> band link -> Range -> ballistics

grCompute = par(c, Nch, bandSplit : par(b, Nba, levelDb : detectorMeter(c, b+1))) // channel-major
          : (thresh_array, ratio_array, si.bus(Nba * Nch))
          : ro.interleave(Nba, 2 + Nch)                     // (th, ratio, x..) per band
          : par(b, Nba, gcBand)                             // band-major
          : ro.interleave(Nch, Nba)                         // channel-major
          : par(c, Nch, linkN(Nba, bandLink))
          : par(i, Nba * Nch, rangeLimit)
          : (attack_array, release_array, si.bus(Nba * Nch))
          : ro.interleave(Nba, 2 + Nch)                     // (att, rel, gr..) per band
          : par(b, Nba, ballBand)                           // band-major
          : (bandStatics, si.bus(Nba * Nch))
          : zipStatics
          : par(b, Nba, bandGains(b+1))                     // band-major
          : ro.interleave(Nch, Nba)                         // channel-major
with {
    gcBand(thresh, ratio) = gainComputer(thresh, ratio), gainComputer(thresh, ratio)
                          : linkN(Nch, chanLink);
};

//======================= Mid/side =======================
// Same scaling as common/input.dsp and common/output.dsp. Idle, the wet path
// nulls against its input to about -125 dBFS (float rounding).

msEnc(l, r) = (l + r) * 0.5, (l - r) * 0.5;
msDec(m, s) = m + s, m - s;

//======================= Wet path =======================
// Detector undelayed, audio through the lookahead delay. Mid on channel 0,
// side on channel 1 between encode and decode.

wetChain = msEnc
         <: (grCompute,
             par(c, Nch, de.delay(maxLookaheadSamples, lookaheadSamples)))
         :  mergeAudio
         :  par(c, Nch, shelfCascade)
         :  msDec;

//======================= Dry/wet =======================
// Linear crossfade (dry and wet are coherent), dry delayed by the lookahead.

dryWetMix = (par(c, Nch, de.delay(maxLookaheadSamples, lookaheadDelay)), si.bus(Nch))
          : ro.interleave(Nch, 2)
          : par(c, Nch, blend)
with {
    // si.smoo settles slightly below 1; this makes 100% exactly wet.
    dw = min(1, drywet * 1.0001);

    blend(d, w) = d * (1 - dw) + w * dw;
};

//======================= process =======================

process = si.bus(Nch) <: (si.bus(Nch), wetChain) : dryWetMix;
