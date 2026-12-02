declare author "Klaus Scheuermann";
declare description "Loudness leveler: BS.1770 short-term control with integrated-loudness trim";
declare license "GPL-3.0-or-later";
declare name "Leveler";
declare unique_id "LAlv";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md


import("stdfaust.lib");

//======================================================================
// Configuration
//======================================================================

Nch = 2;

// Highest sample rate the sliding LUFS windows are sized for; dominates memory
// (about 2 * shortTermWindow * maxSR floats per window).
maxSR = 192000;

meters_minimum = -60;

// BS.1770-4 / EBU R128 constants
shortTermWindow = 3.0;    // LUFS-S integration window            [s]
momentaryWindow = 0.4;    // LUFS-M integration window            [s]
gateAbsolute    = -70.0;  // absolute gate                     [LUFS]
gateRelative    = -10.0;  // relative gate, below the gated mean [LU]

// Leveler internals
detectWindowSlow = 6.0;   // control detector window at speed 0   [s]
detectWindowFast = 1.0;   // control detector window at speed 1   [s]
// Brake timing: closing (freezing the gain) is fast; the hold rides through
// gaps between syllables.
brakeWindow  = 0.06;      // brake level detector window          [s]
brakeKnee    = 6.0;       // brake soft knee                     [LU]
brakeHold    = 0.15;      // brake hold time                      [s]
brakeAttack  = 0.02;      // brake opening time constant          [s]
brakeRelease = 0.03;      // brake closing time constant          [s]
trimWarmup   = 2.0;       // gated programme before trim engages  [s]
trimRatio    = 1.5;       // trim loop slowness vs. its detector

// Defaults
init_target       = -23;
init_maxboost     = 12;
init_maxcut       = 12;
init_brake_thresh = -22;
init_speed_up     = 80;
init_speed_down   = 80;
init_boost_scale  = 100;
init_cut_scale    = 100;
init_brake_hp     = 1;
init_brake_lp     = 20000;
init_trim_range   = 3;
init_trim_window  = 30;


//======================================================================
// Process
//======================================================================
//
// Two nested loops, both regulating gated mean power:
//   * fast feed-forward: rolling BS.1770-gated input loudness -> `target`
//   * slow feedback: rolling LUFS-I of the output, trimmed onto `target`
// Regulating power rather than dB keeps the integrated loudness on target.

process = si.bus(Nch) : pregain(Nch) : (leveler ~ si.bus(2)) : (!,!,_,_);


//======================================================================
// UI
//======================================================================

// --- UI structure ---
// Groups match the [bracket:] runs the plugin GUI draws, so each bracket's
// parameters stay contiguous. [nn] prefixes are two digits because Faust sorts
// them as strings.

uiLeveler(x) = hgroup("[0]LA LEVELER", x);

uiTarget(x) = uiLeveler(hgroup("[0]TARGET", x));

// uiGain(x)  = uiLeveler(hgroup("[0]GAIN", x));
uiLevel(x) = uiLeveler(vgroup("[1]LEVELER", x));
uiLimit(x) = uiLeveler(hgroup("[2]LIMITS", x));
uiBrake(x) = uiLeveler(hgroup("[3]BRAKE", x));
uiLufsI(x) = uiLeveler(hgroup("[4]LUFS-I", x));

// Not a control: written by the RNNoise speech detector in LibreAudioPlugin.cpp
// (hidden there). Last and outside every bracket.
uiExtern(x) = uiLeveler(hgroup("[8]External", x));

// Meters: unnamed and last; UIs find them by symbol.
uiMeters(x) = uiLeveler(hgroup("[9]Meters", x));

// What the five groups mean:
//
//   GAIN     fixed trims either side of the leveler (PostGain is not chased)
//   LEVELER  target and speed
//   LIMITS   gain travel and how much correction is applied
//   BRAKE    the "is there programme" decision gating both loops and LUFS-I
//   LUFS-I   authority and memory of the integrated-loudness trim

// --- Gain ---

preGainSlider = 0; //uiGain(vslider("[01]PreGain[style:knob][unit:dB][symbol:pregain][label:PreGain][accentcolor:02][bracket:GAIN]", 0, -20, 20, 0.1));

postGainSlider = 0; //uiGain(vslider("[02]PostGain[style:knob][unit:dB][symbol:postgain][label:PostGain][accentcolor:02][bracket:GAIN]", 0, -20, 20, 0.1));

// --- Leveler ---

target = uiTarget(vslider("[1]Target[unit:dB][symbol:target][label:Target][accentcolor:01][bracket:LEVELER]",
      init_target, -60, 0, 0.1));

leveler_speed_up = uiLevel(vslider("[12]Speed Up[style:knob][unit:%][symbol:speed_up][label:Speed Up][accentcolor:01][bracket:LEVELER]",
      init_speed_up, 0, 100, 1)) * 0.01;

leveler_speed_down = uiLevel(vslider("[13]Speed Down[style:knob][unit:%][symbol:speed_down][label:Speed Down][accentcolor:01][bracket:LEVELER]",
      init_speed_down, 0, 100, 1)) * 0.01;

// --- Limits ---

maxboost = uiLimit(vslider("[21]Max Boost[style:knob][unit:dB][symbol:maxboost][label:Max Boost][accentcolor:05][bracket:LIMITS]",
      init_maxboost, 0, 30, 1));

max_cut = uiLimit(vslider("[22]Max Cut[style:knob][unit:dB][symbol:max_cut][label:Max Cut][accentcolor:05][bracket:LIMITS]",
      init_maxcut, 0, 30, 1)) : ma.neg;

scale_boost = uiLimit(vslider("[23]Boost Scale[style:knob][unit:%][symbol:scale_boost][label:Boost Scale][accentcolor:05][bracket:LIMITS]",
      init_boost_scale, 0, 100, 1)) * 0.01;

scale_cut = uiLimit(vslider("[24]Cut Scale[style:knob][unit:%][symbol:scale_cut][label:Cut Scale][accentcolor:05][bracket:LIMITS]",
      init_cut_scale, 0, 100, 1)) * 0.01;

// --- Brake ---

// Expressed in LU below `target`: the brake starts to close when the levelled
// programme drops this far under the target.
leveler_brake_thresh = target +
    uiBrake(vslider("[31]Brake Threshold[style:knob][unit:dB][symbol:brake_threshold][label:Threshold][accentcolor:06][bracket:BRAKE]",
      init_brake_thresh, -90, 0, 1));

brake_hp_freq = uiBrake(vslider("[32]Brake SC High Pass[style:knob][unit:Hz][scale:log][symbol:brake_hp][label:SC HP][accentcolor:06][bracket:BRAKE]",
      init_brake_hp, 1, 500, 1));

brake_lp_freq = uiBrake(vslider("[33]Brake SC Low Pass[style:knob][unit:Hz][scale:log][symbol:brake_lp][label:SC LP][accentcolor:06][bracket:BRAKE]",
      init_brake_lp, 20, 20000, 1));

// 0 = internal level detector only, 1 = external VAD only, in between blends.
//detection_mode = uiBrake(vslider("[34]Detect[style:knob][symbol:detection_mode][label:Detect][accentcolor:06][bracket:BRAKE]", 0, 0, 1, 0.01));
detection_mode = uiBrake(nentry("[01]Detect[style:radio{'Threshold':0;'Speech':1}][symbol:mode]", 0, 0, 1, 1));
  

// --- LUFS-I trim ---

// Authority of the integrated-loudness trim. 0 disables it and turns the
// leveler back into a pure short-term device.
trim_range = uiLufsI(vslider("[41]Trim Range[style:knob][unit:dB][symbol:trim_range][label:Trim][accentcolor:04][bracket:LUFS-I]",
      init_trim_range, 0, 6, 0.1));

// Memory of the rolling integrated measurement. Short values track a live
// programme, long values behave like a whole-file LUFS-I measurement.
trim_window = uiLufsI(vslider("[42]Trim Window[style:knob][unit:s][scale:log][symbol:trim_window][label:Window][accentcolor:04][bracket:LUFS-I]",
      init_trim_window, 5, 120, 1));

// --- External speech detection ---

vad = dpf_vad : si.smoo;
dpf_vad = uiBrake(vslider("[01]dpf_vad[symbol:dpf_vad]", 0, 0, 1, 0.001));

// --- Meters ---

leveler_meter_gain = uiMeters(vbargraph("[1]Gain[unit:dB][symbol:gain_meter]", -50, 50));

// Shown as the amount of braking, so 0% is a leveler running freely.
meter_leveler_brake = _*100 : uiBrake(vbargraph("[2]Brake[unit:%][symbol:brake_meter]", 0, 100));

meter_lufs_in = uiTarget(vbargraph("[0]LUFS-S In[unit:dB][symbol:lufs_in]", meters_minimum, 0));
meter_lufs_out = uiMeters(vbargraph("[4]LUFS-S Out[unit:dB][symbol:lufs_out]", meters_minimum, 0));
meter_lufs_i = uiLufsI(vbargraph("[5]LUFS-I[unit:dB][symbol:lufs_i]", meters_minimum, 0));
meter_trim = uiLufsI(vbargraph("[6]Trim[unit:dB][symbol:trim_meter]", -6, 6));


//======================================================================
// Gain utilities
//======================================================================

pregain(n) = par(i, n, gain) with {
    gain = _ * (preGainSlider : ba.db2linear : si.smoo);
};

postGainLin = postGainSlider : ba.db2linear : si.smoo;


//======================================================================
// Loudness measurement (ITU-R BS.1770-4)
//======================================================================

// fi.itu_r_bs_1770_4_kfilter is unity at 997 Hz and already includes the
// -0.691 dB term of BS.1770-4 eq. (2), so it is not applied again.
kfilter = fi.itu_r_bs_1770_4_kfilter;

sq(x) = x * x;

// Loudness of a K-weighted, channel-summed mean-square power, and back.
lufs(p) = 10.0 * log10(max(p, 1e-12));
lufs2power(lu) = pow(10.0, lu / 10.0);

// Exact BS.1770 mean square: sliding rectangular window of T seconds
// (ba.slidingSump, numerically stable).
meanSquare(T) = ba.slidingSump(n, T*maxSR) / max(n, 1.0) with { n = rint(T*ma.SR); };

// One-pole mean square with the ENBW of a T-second rectangular window, for
// control loops.
meanSquareFast(T) = si.smooth(ba.tau2pole(T * 0.5));

// Gate thresholds as power ratios, so the gate needs no logarithms.
gateAbsolutePower = pow(10.0, gateAbsolute / 10.0);
gateRelativeRatio = pow(10.0, gateRelative / 10.0);

// Rolling, BS.1770-gated loudness of a K-weighted power signal.
//
//   win  : length of the exponential window, in seconds
//   gate : 0..1, how much of the programme this instant counts as; the
//          window only ages while it is open, so a pause neither drags the
//          measurement down nor erases the programme that came before it
//   refP : ceiling for the relative gate's reference power; pass 0 to use
//          the absolute gate alone
//
// BS.1770 gating with exponential memory. The relative gate references the
// running gated mean, capped at `refP` so a levelled signal can always gate
// back in. Bias corrected: `w` is the total weight, so `s/w` is a valid mean
// from the first gated sample.
//
// Outputs loudness in LUFS and the accumulated weight (0 until first gated).
gatedLoudness(win, gate, refP, p) = (accumulate ~ si.bus(2)) : report
with {
    a = 1.0 - exp(0.0 - 1.0 / max(1.0, win * ma.SR));
    pm = p : meanSquareFast(momentaryWindow);
    accumulate(sPrev, wPrev) = s, w
    with {
        mean = sPrev / max(wPrev, 1e-12);
        open = (pm > gateAbsolutePower)
             & (pm >= min(mean, refP) * gateRelativeRatio);
        k = gate * open * a;
        s = sPrev + k * (pm - sPrev);
        w = wPrev + k * (1.0 - wPrev);
    };
    report(s, w) = (s / max(w, 1e-12) : lufs), w;
};

//======================================================================
// Leveler
//======================================================================
//
// Feedback bus (both signals one sample old):
//   gPrev    : total gain in dB, used to refer the brake detector to the
//              levelled output without creating a delay-free loop
//   trimPrev : integrated-loudness trim in dB

leveler(gPrev, trimPrev, l, r) = gTotal, trim, outL, outR
with {

    //------------------------------------------------------------------
    // Input analysis. One K-filter pair feeds the LUFS-S meter, the
    // control detector and the brake detector.
    //------------------------------------------------------------------
    kl = l : kfilter;
    kr = r : kfilter;
    pIn = sq(kl) + sq(kr);                  // BS.1770 power, G_L = G_R = 1

    lufsInS = pIn : meanSquare(shortTermWindow) : lufs : meter_lufs_in;

    // Control detector: rolling gated input loudness; window shortens with speed.
    detectWindow = it.interpolate_linear(max(leveler_speed_up, leveler_speed_down),
                                         detectWindowSlow, detectWindowFast);
    // Gated by the brake plus the absolute gate (no relative gate on the
    // unlevelled input).
    lufsInG = pIn : gatedLoudness(detectWindow, brake, 0.0) : idleAtTarget;
    // Until something has been gated in there is nothing to correct.
    idleAtTarget(lvl, w) = select2(w > 0.0, target, lvl);

    //------------------------------------------------------------------
    // Fast loop.
    //
    // Scale, clamp, then smooth, so max boost / max cut bound the delivered gain.
    //------------------------------------------------------------------
    gFast = (target - lufsInG) : applyScale : limitGain : smoothGain;

    gRaw = gFast + trimPrev;
    gTotal = gRaw : limitGain : leveler_meter_gain;

    gLin = gTotal : ba.db2linear;
    outL0 = l * gLin * postGainLin;
    outR0 = r * gLin * postGainLin;

    //------------------------------------------------------------------
    // Output analysis: the real plugin output, post gain and post PostGain.
    //------------------------------------------------------------------
    pOut = sq(outL0 : kfilter) + sq(outR0 : kfilter);
    lufsOutS = pOut : meanSquare(shortTermWindow) : lufs : meter_lufs_out;

    // Gated by the same brake decision, so a closed brake freezes the trim.
    outGated = pOut : gatedLoudness(trim_window, brake,
                                    lufs2power(target + postGainSlider));
    lufsOutI = outGated : (_,!);
    lufsOutW = outGated : (!,_);
    lufsIdisplay = select2(lufsOutW > 0.0, meters_minimum, lufsOutI) : meter_lufs_i;

    //------------------------------------------------------------------
    // Slow loop: integrate the integrated-loudness error onto the gain.
    //
    // Targets `target` before PostGain. Integrates only while the brake is
    // open, after warm-up, and while there is headroom (anti-windup).
    //------------------------------------------------------------------
    trimErr = (target + postGainSlider) - lufsOutI;
    trimRate = trimErr / max(1.0, trimRatio * trim_window * ma.SR);
    warmedUp = lufsOutW > (1.0 - exp(0.0 - trimWarmup / max(0.001, trim_window)));
    headroom = ((trimRate > 0.0) & (gRaw < maxboost))
             | ((trimRate < 0.0) & (gRaw > max_cut));

    trim = (trimPrev + brake * warmedUp * headroom * trimRate)
         : min(trim_range) : max(0.0 - trim_range) : meter_trim;

    //------------------------------------------------------------------
    // Outputs, with the metering taps attached so they are not optimised
    // away. All meters read the wire they name; none of them feed audio.
    //------------------------------------------------------------------
    outL = outL0 : attach(_, lufsInS) : attach(_, lufsOutS) : attach(_, lufsIdisplay);
    outR = outR0;


    //------------------------------------------------------------------
    // Gain shaping
    //------------------------------------------------------------------
    applyScale(x) = x * select2(x > 0.0, scale_cut, scale_boost);
    limitGain = min(maxboost) : max(max_cut);

    // Program-dependent smoothing: `speed up` / `speed down` by the direction
    // the gain is moving.
    smoothGain(x) = go ~ _
    with {
        go(prev) = fi.dynamicSmoothing(sensitivity(speed) * brake,
                                       basefreq(speed) * brake,
                                       x)
        with {
            speed = select2(x > prev, leveler_speed_down, leveler_speed_up);
        };
    };

    //------------------------------------------------------------------
    // Brake: freezes the gain when there is no programme. The detector reads
    // the band-limited K-weighted input times the previous gain, so its
    // threshold is in LU below target on the levelled signal.
    //------------------------------------------------------------------
    brake = blended <: attach(_, (1.0 - _) : meter_leveler_brake)
    with {
        blended = detectInternal * (1.0 - detection_mode) + vad * detection_mode;
    };

    detectInternal =
        (lufsBrake - leveler_brake_thresh) / brakeKnee
        : max(0.0) : min(1.0)
        : ba.peakholder(brakeHold * ma.SR)
        : si.lag_ud(brakeAttack, brakeRelease);

    lufsBrake = pBrake : meanSquareFast(brakeWindow) : lufs : +(gPrev);
    pBrake = sq(kl : brakeFilter) + sq(kr : brakeFilter);
};

// 12 dB/octave band limiting ahead of the brake's level detector.
brakeFilter = fi.highpass(2, brake_hp_freq) : fi.lowpass(2, brake_lp_freq);

// Smoother tuning: base cutoff 0.01 Hz (tau ~ 16 s) at speed 0 up to 0.2 Hz
// (tau ~ 0.8 s) at speed 1, with the sensitivity term opening the cutoff
// further on fast level changes.
basefreq(speed) = it.interpolate_linear(speed : pow(2), 0.01, 0.2);
sensitivity(speed) = it.interpolate_linear(speed : pow(0.5), 0.00000025, 0.0000025);
