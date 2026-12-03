declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Flanger";
declare unique_id "LAfl";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// Three flangers behind one Mode switch, sharing tone, width and mix.
//
// Clean: pf.flanger_stereo, one delay line per channel swept by a quadrature
//   LFO pair. Delay = Offset + Delay * (1 + lfo)/2 (linear in ms). Depth sets
//   the comb depth (pf.flanger_mono sums its own dry); Dry-Wet the overall mix.
// BBD: a bucket-brigade flanger with the character inside the delay path and
//   the loop (see the engine section). Pure wet, so Dry-Wet is the flange depth,
//   deepest at 50%; about 4 dB quieter than Clean there.
// Barberpole: Shepard-tone flanging, four staggered, crossfaded combs whose
//   notches climb or fall endlessly. Pure wet.
// All three comb subtractively (see bbdEngine).
//
// Sync: each mode has a Rate knob and a Division menu; Sync picks which is read
// and BPM is shared. A division is one full sweep per note value.

/* Grey-out list - which controls actually reach the output, per mode.
   '.' = output bit-identical across the control's range (safe to disable).
   Rows in UI order.

                                Clean    BBD   Barber
    Mode [0]
      [0]  mode                   o       o       o
      [1]  sync                   o       o       o
      [2]  bpm                    t       t       t     requires sync:1
    Clean [0]
      [01] delay                  o       .       .
      [02] delay_offset           o       .       .
      [03] speed                  f       .       .
      [04] speed_div              t       .       .
      [05] depth                  o       .       .
      [06] feedback               o       .       .
    BBD [1]
      [11] bbd_manual             .       o       .
      [12] bbd_width              .       o       .
      [13] bbd_rate               .       f       .
      [14] bbd_div                .       t       .
      [15] bbd_regen              .       o       .
      [16] bbd_color              .       o       .
      [17] bbd_drive              .       o       .
    Barberpole [2]
      [21] bp_low                 .       .       o
      [22] bp_span                .       .       o
      [23] bp_rate                .       .       f
      [24] bp_div                 .       .       t
      [25] bp_direction           .       .       o
      [26] bp_resonance           .       .       o
    Stage Bottom Right [1] - global
      [31] hp_freq                o       o       o
      [32] lp_freq                o       o       o
      [33] stereo_width           o       o       o
      [34] drywet                 o       o       o

   f / t = live only with Sync on Free / Tempo (declared by mode only).

   Depth 0 makes the whole Clean delay section dead (Clean is then tone and
   width on the dry signal). Sweep Width 0 makes bbd_rate / bbd_div dead.
   Dry-Wet 0 (once settled) makes every other row dead.
*/

//======================= UI groups =======================

uiTop(x)         = hgroup("[0]Stage Top", x);
uiBottom(x)      = hgroup("[8]Stage Bottom", x);
uiBottomLeft(x)  = uiBottom(vgroup("[1]Stage Bottom Left", x));
uiBottomRight(x) = uiBottom(hgroup("[1]Stage Bottom Right", x));
uiMeters(x)      = hgroup("[9]", x);

uiClean(x) = uiBottomLeft(hgroup("[0]Clean", x));
uiBbd(x)   = uiBottomLeft(hgroup("[1]BBD", x));
uiBarber(x)= uiBottomLeft(hgroup("[2]Barberpole", x));

//======================= Mode =======================

mode = uiTop(nentry("[0]Mode[symbol:mode][style:radio{'Clean':0;'BBD':1;'Barberpole':2}]", 0, 0, 2, 1)) : int;

//======================= Tempo sync =======================
// Sync and BPM are shared by all engines; each engine has its own Division.

sync = uiTop(nentry("[1]Sync[symbol:sync][style:radio{'Free':0;'Tempo':1}]", 0, 0, 1, 1)) : int;

// Set by hand (host tempo is not read). Not smoothed: the LFOs integrate it.
bpm = uiTop(hslider("[2]BPM[style:knob][unit:bpm][symbol:bpm][label:BPM][accentcolor:03][requires:sync:1]
      [tooltip: Tempo for the note divisions, shared by all three modes. Set by hand -- the host tempo is not read yet]",
      120, 20, 300, 0.01));

// Sixteen divisions of a quarter note, long to short (dotted, straight,
// triplet), reaching eight bars for slow sweeps.
NDIV = 16;
divTable = (32.0, 16.0, 8.0, 4.0, 3.0, 2.0, 4.0/3.0, 1.5,
            1.0, 2.0/3.0, 0.75, 0.5, 1.0/3.0, 0.375, 0.25, 1.0/6.0);

// The menu string is repeated on each Division control (no label reuse in Faust).

// Multiplier for a division index, as a signal (the index comes from a knob).
divMult(idx) = divTable : ba.selectn(NDIV, idx);

// The two rate sources, picked by Sync: rate = 1 / division period. Not clamped
// at the top (fast synced rates are stable in all engines). Floored at 0.01 Hz,
// where os.oscrs's coefficient would round to 1.
syncRate(freeHz, idx) = select2(sync, freeHz, max(0.01, bpm / (60.0 * divMult(idx))));

//======================= Clean controls =======================

delayMs  = uiClean(hslider("[01]Flange Delay[style:knob][unit:ms][symbol:delay][label:Delay][requires:mode:0][accentcolor:02][bracket:DELAY]", 10, 0, 20, 0.001)) : si.smoo;
offsetMs = uiClean(hslider("[02]Delay Offset[style:knob][unit:ms][symbol:delay_offset][label:Offset][requires:mode:0][accentcolor:02][bracket:DELAY]", 1, 0, 20, 0.001)) : si.smoo;
speedFree = uiClean(hslider("[03]Speed[style:knob][unit:Hz][symbol:speed][label:Speed][requires:mode:0][accentcolor:03][bracket:LFO]
      [tooltip: Sweep rate in Hz. In Tempo sync this is replaced by Division]", 0.5, 0.01, 5, 0.0001));

// 1/1 at 120 BPM matches the free Speed default.
speedDiv = uiClean(nentry("[04]Speed Division[style:menu{'8/1':0;'4/1':1;'2/1':2;'1/1':3;'1/2.':4;'1/2':5;'1/2T':6;'1/4.':7;'1/4':8;'1/4T':9;'1/8.':10;'1/8':11;'1/8T':12;'1/16.':13;'1/16':14;'1/16T':15}][symbol:speed_div][label:Division][requires:mode:0][accentcolor:03][bracket:LFO]
      [tooltip: Sweep length as a note value, one full sweep per division. A dot lengthens by half, a T shortens to two thirds]", 3, 0, NDIV - 1, 1)) : int;

speed    = syncRate(speedFree, speedDiv);

depth    = uiClean(hslider("[05]Depth[style:knob][symbol:depth][label:Depth][requires:mode:0][accentcolor:03]", 0.5, 0, 1, 0.001)) : si.smoo;
fb       = uiClean(hslider("[06]Feedback[style:knob][symbol:feedback][label:Feedback][requires:mode:0][accentcolor:05]", 0, -0.999, 0.999, 0.001)) : si.smoo;

//======================= BBD controls =======================

// Manual is the bottom of the sweep; the sweep climbs from there.
bbd_manual = uiBbd(hslider("[11]BBD Manual[style:knob][unit:ms][scale:log][symbol:bbd_manual][label:Manual][requires:mode:1][accentcolor:02]", 0.5, 0.1, 10, 0.01)) : si.smoo;
bbd_width  = uiBbd(hslider("[12]BBD Sweep Width[style:knob][unit:%][symbol:bbd_width][label:Sweep][requires:mode:1][accentcolor:03][bracket:SWEEP]", 70, 0, 100, 1)) / 100 : si.smoo;
bbd_rate_free = uiBbd(hslider("[13]BBD Rate[style:knob][unit:Hz][scale:log][symbol:bbd_rate][label:Rate][requires:mode:1][accentcolor:03][bracket:SWEEP]
      [tooltip: Sweep rate in Hz. In Tempo sync this is replaced by Division]", 0.3, 0.02, 8, 0.001));

// 2/1 at 120 BPM is the division nearest the free default (0.3 Hz).
bbd_div    = uiBbd(nentry("[14]BBD Division[style:menu{'8/1':0;'4/1':1;'2/1':2;'1/1':3;'1/2.':4;'1/2':5;'1/2T':6;'1/4.':7;'1/4':8;'1/4T':9;'1/8.':10;'1/8':11;'1/8T':12;'1/16.':13;'1/16':14;'1/16T':15}][symbol:bbd_div][label:Division][requires:mode:1][accentcolor:03][bracket:SWEEP]
      [tooltip: Sweep length as a note value, one full sweep per division. A dot lengthens by half, a T shortens to two thirds]", 2, 0, NDIV - 1, 1)) : int;

bbd_rate   = syncRate(bbd_rate_free, bbd_div);

bbd_regen  = uiBbd(hslider("[15]BBD Regen[style:knob][symbol:bbd_regen][label:Regen][requires:mode:1][accentcolor:05]", 0.3, -0.95, 0.95, 0.001)) : si.smoo;
bbd_color  = uiBbd(hslider("[16]BBD Color[style:knob][unit:Hz][scale:log][symbol:bbd_color][label:Color][requires:mode:1][accentcolor:06]", 6000, 1000, 16000, 1)) : si.smoo;
bbd_drive  = uiBbd(hslider("[17]BBD Drive[style:knob][unit:%][symbol:bbd_drive][label:Drive][requires:mode:1][accentcolor:05]", 25, 0, 100, 1)) / 100 : si.smoo;

//======================= Barberpole controls =======================

// Low and Span are the ends of the taps' sweep; notch families end up Span/NBP
// octaves apart (one octave at the defaults).
bp_low  = uiBarber(hslider("[21]BARBER Low[style:knob][unit:ms][scale:log][symbol:bp_low][label:Low][requires:mode:2][accentcolor:02][bracket:RANGE]", 0.4, 0.2, 2, 0.01)) : si.smoo;
bp_span = uiBarber(hslider("[22]BARBER Span[style:knob][unit:oct][symbol:bp_span][label:Span][requires:mode:2][accentcolor:02][bracket:RANGE]", 4, 1, 5, 0.1)) : si.smoo;
bp_rate_free = uiBarber(hslider("[23]BARBER Rate[style:knob][unit:Hz][scale:log][symbol:bp_rate][label:Rate][requires:mode:2][accentcolor:03][bracket:SWEEP]
      [tooltip: Crawl rate in Hz. In Tempo sync this is replaced by Division]", 0.25, 0.02, 4, 0.001));

// One phasor cycle is one tap's full travel; with NBP taps a notch family
// hands over NBP times per cycle.
bp_div  = uiBarber(nentry("[24]BARBER Division[style:menu{'8/1':0;'4/1':1;'2/1':2;'1/1':3;'1/2.':4;'1/2':5;'1/2T':6;'1/4.':7;'1/4':8;'1/4T':9;'1/8.':10;'1/8':11;'1/8T':12;'1/16.':13;'1/16':14;'1/16T':15}][symbol:bp_div][label:Division][requires:mode:2][accentcolor:03][bracket:SWEEP]
      [tooltip: Length of one full tap travel as a note value. With four taps a notch family hands over four times per division]", 2, 0, NDIV - 1, 1)) : int;

bp_rate = syncRate(bp_rate_free, bp_div);

bp_dir  = uiBarber(hslider("[25]BARBER Direction[style:knob][symbol:bp_direction][label:Direction][requires:mode:2][accentcolor:03][bracket:SWEEP]", 1, 0, 1, 1)) : int;
bp_fb   = uiBarber(hslider("[26]BARBER Resonance[style:knob][symbol:bp_resonance][label:Resonance][requires:mode:2][accentcolor:05]", 0.2, -0.85, 0.85, 0.001)) : si.smoo;

//======================= Global controls =======================

hp_freq  = uiBottomRight(hslider("[31]HighPass[style:knob][unit:Hz][scale:log][symbol:hp_freq][label:HighPass][accentcolor:06][bracket:TONE]", 20, 20, 20000, 1)) : si.smoo;
lp_freq  = uiBottomRight(hslider("[32]LowPass[style:knob][unit:Hz][scale:log][symbol:lp_freq][label:LowPass][accentcolor:06][bracket:TONE]", 20000, 20, 20000, 1)) : si.smoo;
width    = uiBottomRight(hslider("[33]Stereo Width[style:knob][unit:%][symbol:stereo_width][label:Width][accentcolor:04]", 100, 0, 200, 1)) / 100;
drywet   = uiBottomRight(hslider("[34]Dry-Wet[style:knob][unit:%][symbol:drywet][label:Dry-Wet][accentcolor:01][easy]", 50, 0, 100, 1)) / 100 : si.smoo;

// FIXME: should show the comb's amplitude response. For now it shows the LFO
// sum of the selected mode (amplitude sqrt(2), hence +/-1.5).
flangeview = select3(mode, lfoR(speed) + lfoL(speed),
                           lfoR(bbd_rate) + lfoL(bbd_rate),
                           (bpDirPhase * 2 - 1) * 1.4)
           : uiMeters(hbargraph("[1]Flange LFO[symbol:lfo_meter]", -1.5, +1.5));

//======================= Shared =======================

// Quadrature pair from one oscillator: oscrs is the sine output, oscrc the
// cosine, both from the same recursive resonator and therefore rate-locked.
lfoL = os.oscrs;
lfoR = os.oscrc;

// Delay buffer in samples: Clean can reach 40 ms (7680 samples at 192 kHz).
dmax = 8192;

//======================= Clean engine =======================

// Floored at one sample for fdelay's interpolation.
curdelL = max(1, (offsetMs + delayMs * (1 + lfoL(speed)) / 2) * 0.001 * ma.SR);
curdelR = max(1, (offsetMs + delayMs * (1 + lfoR(speed)) / 2) * 0.001 * ma.SR);

// Not exposed: inverting the flange sum swaps peaks and notches.
invert = 0;

// Removes the level boost Depth adds, so Depth changes the comb, not the level.
comp      = 0.375;
levelComp = 1 / (1 + depth * comp);

// pf.flanger_mono halves its dry+wet sum, so the input is doubled going in.
cleanEngine = (_*2, _*2)
            : pf.flanger_stereo(dmax, curdelL, curdelR, depth, fb, invert)
            : (*(levelComp), *(levelComp));

//======================= BBD engine =======================
// Bucket-brigade flanger; everything below sits inside the delay path or loop:
//
//   Exponential sweep: delay = stages / (2 * clock), so the sweep moves in
//     ratio. Manual sets the bottom, Sweep Width the octaves climbed.
//   Limited bandwidth: anti-alias and reconstruction lowpasses (Color). The
//     front one is in the loop, so regenerations come back darker.
//   Companding: NE570-style 2:1 / 1:2 around the loop. Nearly cancels on steady
//     signals (about -60 dB residual at 1 kHz, -41 dB at 100 Hz) but overshoots
//     on transients. No noise floor is modelled.
//   Soft saturation: symmetric tanh (Drive) after the delay, inside the loop;
//     Drive 0 is an exact bypass. softRail is always on. The compressor in
//     front makes Drive bite similarly at any input level.

// Climb above Manual at Sweep Width 100%.
bbdOctaves = 4;

// Ceiling on the swept delay (beyond it reads as slapback); Manual eats into
// the available sweep.
bbdMaxMs = 20;

bbdDelaySamp(lfo) = max(1, min(bbdMaxMs, bbd_manual * (2.0 ^ (bbdOctaves * bbd_width * (1 + lfo) / 2)))
                           * 0.001 * ma.SR);

// Compander level floor (-50 dB): bounds the makeup gain on silence.
bbdEnvFloor = ba.db2linear(-50);
bbdEnv = an.amp_follower_ar(0.003, 0.060) : max(bbdEnvFloor);

// 2:1 going in (gain = 1/sqrt(level)), 1:2 coming out (gain = level).
bbdCompress(x) = x / sqrt(bbdEnv(x));
bbdExpand(x)   = x * bbdEnv(x);

// Crossfaded against the clean signal so Drive 0 is a true bypass.
// tanh(x*g)/g with g = 4: plainly gritty without acting as a limiter. Slope
// never exceeds 1 (safe in the loop); the makeup lives outside.
bbdSat(x) = x * (1 - bbd_drive) + (ma.tanh(x * g) / g) * bbd_drive
with {
    g = 1 + bbd_drive * 3;
};

// Soft rail for both feedback engines: bounds the comb's resonance at high
// Regen. Within 0.06 dB of unity below 0.7, asymptotic to 1 above; the
// reconstruction lowpass follows. x^8 is clamped against float overflow.
softRail(x) = x / ((1 + min(1e30, s*s*s*s)) ^ 0.125)
with {
    s = x * x;
};

// Regen and Drive level compensation, so neither knob acts as a volume control.
//
// Regen: power law in dB, fitted to rendered output; asymmetric (positive Regen
// peaks at DC where programme energy is, so the negative side is scaled by
// 0.80). Sparse percussive material ends up a few dB down at the top.
//
// Drive: the saturator costs level directly and by lowering the loop gain, so
// the Regen compensation reads the effective feedback (bbdRegenEff) and the
// makeup is fitted jointly with it. Level-dependent, like the hardware.
bbdRegenNegScale = 0.80;  //      how much less the negative side builds
bbdRegenCompDb   = 17.3;  // dB   cut at |Regen| = 1
bbdRegenExp      = 2.30;  //      curvature of that cut
bbdSatLossDb     = 6.9;   // dB   measured through-loss at Drive 100%, Regen 0
bbdDriveCompDb   = 8.5;   // dB   makeup at Drive 100%

// Effective feedback after the saturator's gain.
bbdSatGain   = ba.db2linear(0 - bbdSatLossDb * bbd_drive * bbd_drive);
bbdDriveComp = ba.db2linear(bbdDriveCompDb * bbd_drive * bbd_drive);

bbdRegenEff  = (max(bbd_regen, 0) - min(bbd_regen, 0) * bbdRegenNegScale) * bbdSatGain;
bbdRegenComp = ba.db2linear(0 - bbdRegenCompDb * (bbdRegenEff ^ bbdRegenExp));

// One bucket-brigade line: the regeneration loop with the compander outside it
// (an expander inside a loop is positive feedback). Every loop element has
// gain <= 1, so the loop gain cannot exceed |Regen|. fdelay's one-sample floor
// (bbdDelaySamp) makes the loop legal.
bbdVoice(dsamp, x) = x : bbdCompress : (loop ~ *(bbd_regen)) : bbdExpand
with {
    loop = + : fi.lowpass(2, bbd_color)
             : de.fdelay(dmax, dsamp)
             : bbdSat
             : softRail
             : fi.lowpass(2, bbd_color);
};

// Pure wet: Dry-Wet is the flange depth, deepest at 50% (equal-power legs at
// 0.707), only the delayed signal (vibrato) at 100%. Tone filters and Width act
// on the delayed signal only. The wet leg is inverted to match Clean, whose
// pf.flanger_mono comb is subtractive (the delayed leg comes out as -x).
bbdEngine(x, y) = (0 - wetL) * bbdComp, (0 - wetR) * bbdComp
with {
    bbdComp = bbdRegenComp * bbdDriveComp;
    wetL = x : bbdVoice(bbdDelaySamp(lfoL(bbd_rate)));
    wetR = y : bbdVoice(bbdDelaySamp(lfoR(bbd_rate)));
};

//======================= Barberpole engine =======================
// Shepard-tone flanging: NBP delay lines sweep the same exponential range,
// staggered by 1/NBP of a cycle, each windowed so it jumps back only while
// silent. The sin^2 windows sum to exactly NBP/2, so the wet level is constant.
// Direction runs the phasor backwards (shortening delays raise the notches;
// Up is the reversed phasor).

NBP    = 4;      // taps. 4 gives one octave of spacing at the default Span
bpDmax = 16384;  // own delay buffers: Low * 2^Span reaches further than Clean
bpMaxMs = 50;    // ceiling, as for BBD - past this it reads as echo, not comb

sq(v) = v * v;
wrap01(x) = x - floor(x);

// One phasor drives every tap; the taps differ only in where they sit on it.
bpPhasor   = os.lf_sawpos(bp_rate);
bpDirPhase = select2(bp_dir, bpPhasor, 1 - bpPhasor);

// Channel offset on the phasor: a quarter cycle (quadrature).
bpTaps(ph0) = _ <: sum(i, NBP, tap(i)) : *(bpNorm)
with {
    p(i)   = wrap01(ph0 + i / NBP);
    dms(i) = min(bpMaxMs, bp_low * (2.0 ^ (bp_span * p(i))));
    dsm(i) = max(1, dms(i) * 0.001 * ma.SR);
    win(i) = sq(sin(ma.PI * p(i)));
    tap(i) = de.fdelay(bpDmax, dsm(i)) : *(win(i));
};

// Normalises the window sum (NBP/2) to one tap. bpLevel is the trim against
// the other modes (measured at unity for this tap count and window).
bpNorm  = 2.0 / NBP;
bpLevel = 1.0;

// Resonance level compensation: signed polynomial in dB (the incoherent taps
// build less resonance, and the negative side loses level).
bpFbCompA = 2.80;   // dB per unit of Resonance
bpFbCompB = 2.15;   // dB per unit squared
bpFbComp  = ba.db2linear(0 - (bpFbCompA * bp_fb + bpFbCompB * bp_fb * bp_fb));

// Resonance with the rail inside the loop; every element has gain <= 1.
bpVoice(ph0) = (loop ~ *(bp_fb))
with {
    loop = + : bpTaps(ph0) : softRail;
};

bpEngine(x, y) = (0 - wetL) * bpComp, (0 - wetR) * bpComp
with {
    bpComp = bpLevel * bpFbComp;
    wetL = x : bpVoice(bpDirPhase);
    wetR = y : bpVoice(wrap01(bpDirPhase + 0.25));
};

//======================= Output stage =======================

// Tone filters on the wet branch only (in Clean that includes its internal dry).
tone = fi.svf.hp(hp_freq, 0.707) : fi.svf.lp(lp_freq, 0.707);

// Mid/side widening. At 100% both coefficients are 0.5 and the pair passes
// through unchanged; 0% collapses to mono, 200% doubles the side content.
stereoWidth(w) = _,_ <: (*(a),*(b):>_),(*(b),*(a):>_)
with {
    a = 0.5 * (1 + w);
    b = 0.5 * (1 - w);
};

// All engines run; the select picks one, so a switch lands on a running engine.
engines = _,_ <: (cleanEngine, bbdEngine, bpEngine) : selectOut
with {
    selectOut(aL, aR, bL, bR, cL, cR) =
        select3(mode, aL, bL, cL), select3(mode, aR, bR, cR);
};

wetPath = engines : par(i, 2, tone) : stereoWidth(width);

//======================= Mix =======================

// Equal-power crossfade: both branches at -3 dB at the centre position.
dryWetMixer3dB(dw, X) = _,_ <: (*(dG),*(dG)), (X : *(wG),*(wG)) :> _,_
with {
    dG = cos(dw * ma.PI/2.0);
    wG = sin(dw * ma.PI/2.0);
};

process = dryWetMixer3dB(drywet, wetPath) : attach(_, flangeview), _;
