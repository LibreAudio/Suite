declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Delay";
declare unique_id "LAdl";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// Stereo delay: three character modes, tempo-synced or free times, optional
// ping-pong, a de-esser at the head of the wet path, tone shaping inside the
// feedback loop, and ducking driven by the dry signal.
//
// Digital: the delay line, Tone filters and softRail (a safety rail, inaudible
//   below +12 dBFS).
// Tape: 45 Hz - 6.5 kHz per pass, +3 dB head bump at 90 Hz, gentle saturation,
//   wow and flutter.
// BBD: 120 Hz - 3 kHz, harder saturation, slow clock drift. No compander: an
//   expander inside the shared loop would be positive feedback.
// Every element in the loop has gain <= 1, so the engine is stable at any
// Feedback setting.
//
// Sync: BPM is set by hand (host tempo is not read).
// Glide: the delay time is always slewed, so moving Time bends the pitch.

Nch = 2;                            // delay is stereo

maxSR      = 192000;
maxDelayMs = 4000;

// Buffer size, and the largest index the tap may reach (fdelay4 reads a few
// samples beyond; asking for exactly DLEN would double the allocation).
DLEN   = 1 << 20;                   // 1048576 >= 4000 ms * 192 kHz = 768000
MAXTAP = DLEN - 16;

process = si.bus(Nch) : delayFx;

// --- UI structure ---

// Groups match the [bracket:] runs the plugin GUI draws, so each bracket's
// parameters stay contiguous.
uiMode(x)    = hgroup("[0]MODE", x);
uiTime(x)    = hgroup("[1]TIME", x);
uiRepeats(x) = hgroup("[2]REPEATS", x);
uiDynamics(x)= hgroup("[3]DYNAMICS", x);
uiOutput(x)  = hgroup("[4]OUTPUT", x);


// Meters: unnamed and last; UIs find them by symbol.
uiMeters(x)  = hgroup("[9]", x);

//   MODE     machine emulation and topology
//   TIME     when a repeat arrives (Sync and Link included)
//   REPEATS  what a repeat sounds like: Feedback, Drive, modulation, De-Ess, Tone
//   OUTPUT   Duck, Width, Dry-Wet

/* Grey-out list -- which controls actually reach the output.

   Time R and Div R also depend on Sync; they declare only the Link condition.

                              Free        Tempo
    MODE [0]
      [01] mode               o           o
      [02] pingpong           o           o     Normal / Ping-Pong L / Ping-Pong R
    TIME [1]
      [11] sync               o           o
      [12] link               o           o
      [13] time_l             o           .     requires sync:0
      [14] time_r             lk          .     requires link:0
      [15] bpm                .           o     requires sync:1
      [16] div_l              .           o     requires sync:1
      [17] div_r              .           lk    requires link:0
      [18] offset_l           o           o
      [19] offset_r           o           o
    REPEATS [2]
      [21] feedback           o           o
      [22] cross              o           o     requires pingpong:0
      [23] drive              o           o
      [24] mod_rate           o           o
      [25] mod_depth          o           o
      [26] mod_stereo_phase   o           o
      [27] deess_amount       o           o
      [28] hp_freq            o           o
      [29] lp_freq            o           o
    OUTPUT [3]
      [31] duck               o           o
      [32] width              o           o
      [33] drywet             o           o

   lk = live only with Link on Free.
   offset_l / offset_r are live in every Sync / Link combination.
   drywet at -100 (once settled) makes every other row dead.
   mod_rate and mod_stereo_phase are inert at Depth 0.
   deess_amount at 0 is a true bypass.
*/

// --- Mode pills ---

mode = uiMode(nentry("[01]mode[style:radio{'Digital':0;'Tape':1;'BBD':2}][symbol:mode][integer]", 0, 0, 2, 1)) : int;

// Normal / Ping-Pong L (first repeat left) / Ping-Pong R. Decomposed into two
// crossfade coefficients so topology changes morph. smooInit, so the saved
// topology applies from the first sample.
ppSel = uiMode(nentry("[02]pingpong[style:radio{'Normal':0;'Ping':1;'Pong':2}][symbol:pingpong][accentcolor:06][integer]", 0, 0, 2, 1)) : int;

// One coefficient per handedness; their sum is how ping-pong the engine is.
// The sum is clamped to 1 (float rounding during a direct L <-> R switch could
// exceed it by ~4e-6), which keeps the stability bound in crossL / crossR.
ppL   = float(ppSel == 1) : smooInit;
ppR   = float(ppSel == 2) : smooInit;
ppAmt = min(1.0, ppL + ppR);

// Sync and Link only change how the time controls are read.
sync = uiTime(nentry("[11]Sync[style:radio{'Free':0;'Tempo':1}][symbol:sync][accentcolor:01][integer]", 0, 0, 1, 1)) : int;

link = uiTime(nentry("[12]Link[style:radio{'Free':0;'Linked':1}][symbol:link][accentcolor:05][integer]", 1, 0, 1, 1)) : int;

// --- Time ---

// Logarithmic: the useful part of 1-4000 ms is the bottom decade.
timeLms = uiTime(hslider("[13]Time L[style:knob][unit:ms][scale:log][symbol:time_l][label:Time L][accentcolor:01][bracket:TIME][easy]
      [tooltip: Left channel delay time. In Tempo sync this is replaced by Div L]",
      375, 1, maxDelayMs, 1));

timeRms = uiTime(hslider("[14]Time R[style:knob][unit:ms][scale:log][symbol:time_r][label:Time R][accentcolor:01][bracket:TIME]
      [tooltip: Right channel delay time. Only reaches the output with Link on Free]",
      500, 1, maxDelayMs, 1));

// Not smoothed: timeGlide removes the steps.
bpm = uiTime(hslider("[15]BPM[style:knob][unit:bpm][symbol:bpm][label:BPM][accentcolor:02]
      [tooltip: Tempo for the note divisions. Set by hand -- the host tempo is not read yet]",
      120, 20, 300, 0.01)) : meter_bpm;

meter_bpm = _ <: attach(_, hbargraph("meter bpm",50,300));

// Eleven divisions of a quarter note, long to short (dotted, straight, triplet).
NDIV = 11;
divTable = (4.0, 2.0, 1.5, 1.0, 2.0/3.0, 0.75, 0.5, 1.0/3.0, 0.375, 0.25, 1.0/6.0);
divIdxL = uiTime(nentry("[16]Div L[style:menu{'1/1':0;'1/2':1;'1/4.':2;'1/4':3;'1/4T':4;'1/8.':5;'1/8':6;'1/8T':7;'1/16.':8;'1/16':9;'1/16T':10}][symbol:div_l][label:Div L][accentcolor:01][bracket:TIME]
      [tooltip: Left channel note division. A dot lengthens by half, a T shortens to two thirds]", 6, 0, NDIV - 1, 1)) : int;

divIdxR = uiTime(nentry("[17]Div R[style:menu{'1/1':0;'1/2':1;'1/4.':2;'1/4':3;'1/4T':4;'1/8.':5;'1/8':6;'1/8T':7;'1/16.':8;'1/16':9;'1/16T':10}][symbol:div_r][label:Div R][accentcolor:01][bracket:TIME]
      [tooltip: Right channel note division. Only reaches the output with Link on Free]", 6, 0, NDIV - 1, 1)) : int;

// Multiplier for a division index, as a signal (the index comes from a knob).
divMult(idx) = divTable : ba.selectn(NDIV, idx);

// Beat length in ms (bpm is floored by the slider range).
beatMs = 60000.0 / bpm;

// The two time sources, picked by Sync; clamped once at the end of the chain.
timeMs(freeMs, idx) = select2(sync, freeMs, divMult(idx) * beatMs);

// --- Per-channel offsets ---

// Percentage trim on each channel's time, live in every Sync / Link setting,
// so a linked or synced pair can be pulled apart. Multiplicative, so it keeps
// its weight at any time. Not smoothed: timeGlide handles it.
offsetPctMax = 20;

offsetLpct = uiTime(hslider("[18]Offset L[style:knob][unit:%][symbol:offset_l][label:Offset L][bracket:OFFSET][accentcolor:05]
      [tooltip: Trims the left delay time by a percentage. Works in every Sync and Link setting, so a Linked pair can still be pulled apart. 0 = off]",
      0, 0 - offsetPctMax, offsetPctMax, 1));

offsetRpct = uiTime(hslider("[19]Offset R[style:knob][unit:%][symbol:offset_r][label:Offset R][bracket:OFFSET][accentcolor:05]
      [tooltip: Trims the right delay time by a percentage. Works in every Sync and Link setting, so a Linked pair can still be pulled apart. 0 = off]",
      0, 0 - offsetPctMax, offsetPctMax, 1));

offsetL = 1.0 + offsetLpct / 100.0;
offsetR = 1.0 + offsetRpct / 100.0;

// Final clamp (a slow whole note or a positive offset can exceed the buffer).
clampMs = max(1.0) : min(maxDelayMs);

// Link resolves first, then each offset trims its own channel. Linked, the
// right channel takes the left channel's value, so equal offsets give an
// identical time.
rawMsL = timeMs(timeLms, divIdxL);
rawMsR = select2(link, timeMs(timeRms, divIdxR), rawMsL);

baseMsL = rawMsL * offsetL : clampMs;
baseMsR = rawMsR * offsetR : clampMs;

// --- Glide ---

// Always on: the delay time is slewed and read by an interpolating tap, so a
// change in Time bends the pitch like moving a tape head. 180 ms glide.
//
// smooInit: si.smoo with its state starting at the control's value instead of
// zero (needed for ppL / ppR and timeGlide; used for every control here).
smooInit = si.smooth(ba.tau2pole(0.02) * float(ba.time > 0));

glideSec = 0.180;

// Starts on the target (also after a host reset), so the delay does not glide
// up from zero.
timeGlide = si.smooth(ba.tau2pole(glideSec) * float(ba.time > 0));

// --- Feedback ---

// Capped at 100%, the sustain point (every loop element has gain <= 1). Drive
// shortens the tail (see driveSat).
feedback = uiRepeats(hslider("[21]Feedback[style:knob][unit:%][symbol:feedback][label:Feedback][accentcolor:02][bracket:REPEATS][easy]
      [tooltip: How much of each repeat is fed back into the delay line. At 100% the repeats sustain rather than decay]",
      35, 0, 100, 1)) / 100 : smooInit;

// --- Cross-feedback ---

// Share of each tail returned to the other line. A gain-conserving rotation:
//
//     self = Feedback * (1 - Cross)      cross = Feedback * Cross
//
// Eigenvectors are mid and side: mid decays at g, side at g(1-2c). The spectral
// radius stays g, so Cross cannot destabilise. 50% collapses the tail to the
// centre, above 50% the side alternates sign each pass. Unlike Ping-Pong the
// input stays stereo. Inert in Ping-Pong (already fully crossed).
crossFb = uiRepeats(hslider("[22]Cross[style:knob][unit:%][symbol:cross][label:Cross][accentcolor:02][bracket:REPEATS]
      [tooltip: How much of each repeat is fed back into the opposite channel. 0 = two independent delays, 50 = the tail collapses to the centre, 100 = it alternates sides. Ping-Pong is already fully crossed, so this is a Normal-mode control]",
      0, 0, 100, 1)) / 100 : smooInit;

// --- Drive ---

drive = uiRepeats(hslider("[23]Drive[style:knob][unit:%][symbol:drive][label:Drive][bracket:REPEATS][accentcolor:05]
      [tooltip: Saturation inside the feedback loop. The repeats thicken and compress as they go round, and the loudest of them shorten. 0 = off]",
      0, 0, 100, 1)) / 100 : smooInit;

// --- Modulation ---

// Detunes the repeats. One LFO for both channels with a phase offset (modPhase).
modRate = uiRepeats(hslider("[24]Mod Rate[style:knob][unit:Hz][scale:log][symbol:mod_rate][label:Rate][accentcolor:03][bracket:MODULATION]
      [tooltip: Speed of the pitch modulation on the delay lines]",
      0.4, 0.02, 8, 0.001));

modDepthMs = uiRepeats(hslider("[25]Mod Depth[style:knob][unit:ms][symbol:mod_depth][label:Depth][accentcolor:03][bracket:MODULATION]
      [tooltip: How far the delay time is swung by the modulation. 0 = off]",
      0, 0, 20, 0.01)) : smooInit;

// L/R phase difference of the modulation: 0 = both sweep together (mono-safe),
// 180 = opposite. Smoothed (it sits inside a sine argument).
stereoPhaseDeg = uiRepeats(hslider("[26]Stereo Phase[style:knob][unit:deg][symbol:mod_stereo_phase][label:Phase][accentcolor:04][bracket:MODULATION]
      [tooltip: Phase difference between the left and right modulation. 0 = both channels sweep together, 180 = they move in opposition. Inert at Depth 0]",
      180, 0, 180, 1)) : smooInit;

modPhase = stereoPhaseDeg * ma.PI / 180.0;

// os.osc (accurate down to 0.02 Hz). The right channel is os.oscp, a
// quadrature rotation of the same phasor, so both channels stay locked.
modL = os.osc(modRate)             * modDepthMs;
modR = os.oscp(modRate, modPhase)  * modDepthMs;

// --- Mode-specific time modulation ---

// Wow and flutter, fixed depths in ms regardless of delay time.
tapeWow     = os.osc(0.7)  * 0.9;    // ms, capstan/reel eccentricity
tapeFlutter = os.osc(6.3)  * 0.12;   // ms, faster idler-scrape component
bbdDrift    = os.osc(0.35) * 0.4;    // ms, clock oscillator drift

isTape = float(mode == 1);
isBbd  = float(mode == 2);

// Not crossfaded: a mode change swaps the colour block anyway.
machineMod = tapeWow * isTape + tapeFlutter * isTape + bbdDrift * isBbd;

// --- De-Esser (head of the wet path) ---

// vocalDoubler.dsp's high-frequency limiter, ahead of the delay lines and
// outside the loop, so sibilance never enters the buffer and the reduction does
// not compound per pass. Detection compares the high band's envelope to the
// body band's (dB difference), so it is level-independent.

// One macro interpolates all four parameters between their 0% and 100% values.
hfLimSplitAt0  = 5000;  hfLimSplitAt100  = 4500;  // Hz   - crossover; lower reaches further down into the "sh" range
hfLimThreshAt0 =   -2;  hfLimThreshAt100 =   -14; // dB   - how far the high band must stick out before it counts
hfLimRatioAt0  =    2;  hfLimRatioAt100  =     8; //      - how hard the excess is squeezed
hfLimRangeAt0  =    0;  hfLimRangeAt100  =    18; // dB   - ceiling on total reduction; 0 at the bottom makes 0% a true bypass

// Absolute gate, so near-silence and decaying tails (spectrally flat, so
// "bright") do not trigger.
hfLimGateDb   = -60;  // dBFS - floor; below this the limiter idles
hfLimGateKnee =  12;  // dB   - fade-in range above the floor (full effect at -48)

lerp(a, b, t) = a + (b - a) * t;

// Smoothed like every other control reaching the audio.
hflim_amount = uiDynamics(hslider("[31]De-Ess[style:knob][unit:%][symbol:deess_amount][label:De-Ess][accentcolor:02][bracket:DYNAMICS]
      [tooltip: Tames sibilance in the feed to the delay, so an s does not come back on every repeat. Detects the high band relative to the body of the signal, so it works at any level. 0 = off]",
      0, 0, 100, 1)) / 100 : smooInit;

hflim_split  = lerp(hfLimSplitAt0,  hfLimSplitAt100,  hflim_amount);
hflim_thresh = lerp(hfLimThreshAt0, hfLimThreshAt100, hflim_amount);
hflim_ratio  = lerp(hfLimRatioAt0,  hfLimRatioAt100,  hflim_amount);
hflim_range  = lerp(hfLimRangeAt0,  hfLimRangeAt100,  hflim_amount);

// Linked stereo: one gain from the mono sum drives both channels.
deEss(l, r) = attach(outL, reductionDb : deess_meter), outR
with {
    // Detector bands only, so a true highpass is used (`mono - lowpass` would
    // roll off at only 6 dB/oct).
    mono = (l + r) * 0.5;
    low  = fi.lowpass(4, hflim_split, mono);
    high = fi.highpass(4, hflim_split, mono);

    // EPSILON floor so silence cannot produce NaN.
    envDb(att, rel) = an.amp_follower_ar(att, rel) : max(ma.EPSILON) : ba.linear2db;

    hiDb  = high : envDb(0.001, 0.03);
    refDb = low  : envDb(0.001, 0.03);

    // Broadband level for the gate, released slower than the ratio detector.
    inDb = mono : envDb(0.001, 0.1);
    gate = min(1, max(0, (inDb - hfLimGateDb) / hfLimGateKnee));

    // dB the high band sticks out above the body band, relative to normal
    // voice spectral tilt; only the excess over threshold is limited.
    diff   = hiDb - refDb;
    excess = max(0, diff - hflim_thresh);

    // The reduction is gated, so the meter reads 0 when idle.
    reductionDb = min(excess * (1 - 1 / hflim_ratio), hflim_range) * gate;

    // Reduction is a TPT SVF high shelf on the full-band signal (safe to
    // modulate); at 0 dB it passes the signal through untouched.
    shelf = fi.svf.hs(hflim_split, 0.7, 0 - reductionDb);

    outL = l : shelf;
    outR = r : shelf;
};

// --- Tone (inside the feedback loop) ---

// Applied on every pass. Defaults are effectively out of circuit.
hpFreq = uiRepeats(hslider("[28]High Pass[style:knob][unit:Hz][scale:log][symbol:hp_freq][label:HighPass][shortlabel:HP][accentcolor:06][bracket:REPEATS]
      [tooltip: Thins the repeats a little more on every pass, so the tail steps back from the low end. 20 Hz = effectively off]",
      20, 20, 2000, 1));

lpFreq = uiRepeats(hslider("[29]Low Pass[style:knob][unit:Hz][scale:log][symbol:lp_freq][label:LowPass][shortlabel:LP][accentcolor:06][bracket:REPEATS]
      [tooltip: Darkens the repeats a little more on every pass. 20 kHz = effectively off]",
      20000, 200, 20000, 1));

// --- Ducking ---

duck = uiDynamics(hslider("[32]Duck[style:knob][unit:%][symbol:duck][label:Duck][accentcolor:03][bracket:DYNAMICS]
      [tooltip: Pulls the repeats down while the dry signal plays so they swell into the gaps. 0 = off]",
      0, 0, 100, 1)) / 100 : smooInit;

// No threshold: the reduction ramps across a fixed window, -40 to -10 dBFS.
duckLoDb  = -40;
duckHiDb  = -10;

// Maximum duck. Programme above duckHiDb gets the full amount, so this is
// effectively the attenuation while the dry plays.
duckMaxDb = 12;

// The level follower only rectifies; the release acts on the reduction in dB
// (see duckGain), so recovery does not wait for the level to cross the window.
duckDetAtt = 0.001;

// Rectifier window.
duckDetRel = 0.020;

duckAtt = 0.005;   // fast enough to be under the first syllable

// Release of the reduction: the tail audibly returns within a phrase gap.
duckRel = 0.120;

// --- Mix ---

width = uiOutput(hslider("[41]Width[style:knob][unit:%][symbol:width][label:Width][accentcolor:04][bracket:OUTPUT]
      [tooltip: Stereo width of the repeats only. The dry signal is untouched. 0% mono, 100% unmodified, 200% double width]",
      100, 0, 200, 1)) / 100;

// Dry-kill / wet-kill on one knob: at the centre both paths pass at unity;
// toward Wet attenuates dry, toward Dry attenuates wet. Linear in amplitude.
// Default -50: wet at 0.5 against dry at unity.
drywetPct = uiOutput(hslider("[42]Dry-Wet[style:knob][unit:%][symbol:drywet][label:Dry-Wet][accentcolor:01][bracket:OUTPUT][easy]
      [tooltip: Balance of repeats against dry. At the centre both pass at full level; toward Wet pulls the dry down, toward Dry pulls the repeats down]",
      -50, -100, 100, 1)) / 100 : smooInit;

// Mute floor: each leg is (1-a), gated off below -70 dB so the ends silence
// their path fully.
faderMinLin = ba.db2linear(-70);

fade(amount) = (1 - amount) * ((1 - amount) > faderMinLin);

mixDry = fade(max(0.0, drywetPct));
mixWet = fade(max(0.0, 0 - drywetPct));

// --- Meter ---

deess_meter = uiMeters(hbargraph("[1]HFlim Reduction[unit:dB][symbol:deess_meter]", 0, 30));
duck_meter  = uiMeters(hbargraph("[2]Duck Reduction[unit:dB][symbol:duck_meter]", 0, duckMaxDb));

// --- Nonlinearities ---

// The loop's safety rail: tanh scaled to +12 dBFS (0.18 dB and a third harmonic
// near -50 dB at 0 dBFS).
rail = 4.0;
softRail(x) = rail * ma.tanh(x / rail);

// Odd-harmonic saturation for the coloured modes (0.5 in -> 0.4475 out).
tapeSat(x) = ma.tanh(x * 1.2) / 1.2;
bbdSat(x)  = ma.tanh(x * 1.8) / 1.8;

// Drive saturator, in the loop. tanh(kx)/k has unity slope at the origin, so
// the small-signal loop gain stays exactly Feedback, and its gain never
// exceeds 1, so Drive only shortens the tail.
//
// kMin keeps k off zero (no NaN under -ffast-math). driveOn gates the branch
// out at Drive 0 so the bypass is exact (k*x/k does not round-trip in float);
// it is fully on by Drive 2%.
driveKMax = 4.0;
driveKMin = 0.001;

driveK  = max(driveKMin, drive * driveKMax);
driveOn = min(1.0, drive * 50.0);

driveSat(x) = it.interpolate_linear(driveOn, x, ma.tanh(driveK * x) / driveK);

// --- Colour blocks ---

// One pass of a mode's character, inside the loop after the tap, so the nth
// repeat has passed through it n times. Includes the user Tone filters.
tone = fi.highpass(2, hpFreq) : fi.lowpass(2, lpFreq);

// Tone filters only.
colourDigital = tone;

// 45 Hz - 6.5 kHz with a +3 dB head bump at 90 Hz.
colourTape = fi.highpass(1, 45)
           : fi.peak_eq_cq(ba.db2linear(3), 90, 1.2)
           : fi.lowpass(2, 6500)
           : tone
           : tapeSat;

// 120 Hz - 3 kHz, third-order low pass.
colourBbd = fi.highpass(2, 120)
          : fi.lowpass(3, 3000)
          : tone
          : bbdSat;

// All three branches run (the delay lines are shared), so a mode change does
// not land on cold filters. Drive and then softRail follow the select; the
// rail goes last, so nothing leaves above +12 dBFS.
colour = _ <: (colourDigital, colourTape, colourBbd) : ba.selectn(3, mode)
       : driveSat
       : softRail;

// --- Delay line ---

// Floored at 4 samples for fdelay4's interpolator. Fourth order, because a
// linear interpolator's HF loss would compound on every pass.
minSamples = 4.0;

// Glide on the base time, modulation added after (unfiltered by the glide).
delaySamples(baseMs, modMs) =
    (baseMs * ma.SR / 1000.0 : timeGlide) + ((modMs + machineMod) * ma.SR / 1000.0)
    : max(minSamples) : min(float(MAXTAP));

line(baseMs, modMs) = de.fdelay4(MAXTAP, delaySamples(baseMs, modMs));

// --- Engine ---

// Two lines with a crossable feedback path. fwd carries the taps and colour,
// fb the feedback gains. The `~` adds one sample of delay (not compensated).
engine = fwd ~ fb
with {
    // Topology morph: at ppAmt 0 each line gets its own tail, at 1 they are
    // exchanged. ppL / ppR decide which line receives the input (first repeat).
    //
    // The hand-off runs at unity and Feedback sets the return that closes the
    // ring, so Ping-Pong always bounces at least once; repeats arrive in pairs
    // (1, 1, g, g, g^2, g^2).
    //
    // Loop matrix [[g(1-p), g*p], [p, g(1-p)]], spectral radius
    // g(1-p) + p*sqrt(g) <= sqrt(g) <= 1, for either handedness and the direct
    // L <-> R transition.
    ppHandoff = 1.0;

    // Normal branch gains; at Cross 0 crossG is exactly zero.
    selfG  = feedback * (1 - crossFb);
    crossG = feedback * crossFb;

    // Per row: own tail at selfG plus the other at crossG (Normal), the return
    // leg at feedback, and the hand-off at unity. Cross affects Normal only.
    crossL(wL, wR) = (wL * selfG + wR * crossG) * (1 - ppAmt)
                   + wR * feedback   * ppL
                   + wR * ppHandoff  * ppR;

    crossR(wL, wR) = (wR * selfG + wL * crossG) * (1 - ppAmt)
                   + wL * ppHandoff  * ppL
                   + wL * feedback   * ppR;

    // Ping-pong feeds the input, summed to mono and halved, into one line only.
    inL(l, r) = l * (1 - ppAmt) + (l + r) * 0.5 * ppL;
    inR(l, r) = r * (1 - ppAmt) + (l + r) * 0.5 * ppR;

    fwd(fbL, fbR, l, r) = wetL, wetR
    with {
        wetL = inL(l, r) + crossL(fbL, fbR) : line(baseMsL, modL) : colour;
        wetR = inR(l, r) + crossR(fbL, fbR) : line(baseMsR, modR) : colour;
    };

    // Raw wet; the direction-dependent gains are applied in crossL / crossR.
    fb(wL, wR) = wL, wR;
};

// --- Ducking gain ---

// One gain from a mono detector of the dry input drives both channels.
duckGain(l, r) = gain
with {
    // Rectification only; floored before the log.
    env   = abs(l) + abs(r) : an.amp_follower_ar(duckDetAtt, duckDetRel);
    envDb = env : max(ba.db2linear(duckLoDb - 1)) : ba.linear2db;

    // 0 below -40 dBFS, 1 above -10, linear in dB between. (duckDrive, so the
    // file-scope `drive` is not shadowed.)
    duckDrive = (envDb - duckLoDb) / (duckHiDb - duckLoDb) : max(0.0) : min(1.0);

    // Timing on the reduction: fast attack ducks down, slow release swells back.
    redDb = duck * duckMaxDb * duckDrive : si.onePoleSwitching(duckAtt, duckRel);

    gain  = ba.db2linear(0 - redDb) : attach(_, redDb : duck_meter);
};

// --- Output ---

// Width acts on the wet signal only.
stereoWidth(l, r) = m + s, m - s
with {
    m = (l + r) * 0.5;
    s = (l - r) * 0.5 * width;
};

// mixDry and mixWet are never both below unity (see drywetPct), so no
// equal-power law.
delayFx(l, r) = outL, outR
with {
    g = duckGain(l, r);

    // De-essed on the way in; the dry leg and duckGain read l and r untouched.
    wet = (l, r) : deEss : engine : stereoWidth;
    wetL = wet : _, !;
    wetR = wet : !, _;

    outL = l * mixDry + wetL * g * mixWet;
    outR = r * mixDry + wetR * g * mixWet;
};
