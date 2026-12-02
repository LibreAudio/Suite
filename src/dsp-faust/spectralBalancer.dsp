import("stdfaust.lib");

declare author "Klaus Scheuermann";
declare description "Adaptive spectral balancer - 20 band K-weighted tonal-balance correction";
declare license "GPL-3.0-or-later";
declare name "Spectral Balancer";
declare unique_id "LAsb";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

//=============================================================================
// SPECTRAL BALANCER
//
// Stereo, fully linked: analysis runs on the mono sum, both channels get the
// same correction.
//
//   1. Analysis: Nbands log-spaced constant-Q bandpasses plus fullrange, RMS
//      envelopes with attack/release; band levels K-weighted (weightDb).
//   2. Curve: each band relative to a fullrange envelope with the band's own
//      time constants (spectral shape, independent of level).
//   3. Target: per-band sliders plus a global Tilt in dB/octave.
//   4. Level neutrality: the weighted mean deviation is removed, so the
//      corrections sum to zero.
//   5. Gating: Threshold (fullrange level, applied after the ballistics) and
//      Band Range (bands far below the average are neither corrected nor
//      counted).
//   6. Correction: one svf bell per band in series; gains through ballistics
//      tilted by Band Speed, scaled by Strength, clipped to +-Range, and
//      de-overlapped (kern).
//=============================================================================

process = balancer;

//----------------------------------------------------------------- constants
Nbands = 20;        // analysis bands = correction bells = target sliders
fLo    = 30.0;      // Hz, centre of the lowest band
fHi    = 16000.0;   // Hz, centre of the highest band

// Log-spaced band centres, clamped below Nyquist.
bandRatio  = pow(fHi/fLo, 1.0/(Nbands - 1));            // ~1.392, i.e. 0.477 oct
fc(i)      = min(fLo * pow(bandRatio, i), 0.45*ma.SR);
fRef       = sqrt(fLo*fHi);                             // tilt pivot, ~693 Hz
octSpacing = log(bandRatio)/log(2.0);                   // band spacing in octaves

// Q of a filter whose -3 dB bandwidth is bw octaves:  Q = 1/(2 sinh(ln2/2 bw))
qOct(bw) = 1.0/(2.0*sh(0.5*log(2.0)*bw)) with { sh(x) = 0.5*(exp(x) - exp(0.0-x)); };

qAnalysis = qOct(octSpacing);               // analysis bandpasses: one spacing wide
bellWidth = 1.0;                            // correction bells, in band spacings
qBell     = qOct(octSpacing*bellWidth);

// De-overlap kernel. Overlapping bells sum: applied = W . g, W(i,j) = bellW(|i-j|).
// The wanted curve is run through g = W^-1 . want, a short symmetric FIR across
// the band index. Taps are the centre row of inv(W), computed with
//
//   import numpy as np, math
//   N, fLo, fHi = 20, 30., 16000.
//   r = (fHi/fLo)**(1/(N-1)); Q = 1/(2*math.sinh(math.log(2)/2*math.log2(r)))
//   w = lambda d: 1/math.sqrt(1 + (Q*(r**abs(d) - r**-abs(d)))**2)
//   print(np.linalg.inv([[w(i-j) for j in range(N)] for i in range(N)])[N//2])
//
// Regenerate if Nbands, fLo, fHi or bellWidth change.
kTaps    = 5;                 // kernel half-width, in bands
kern(0)  =  1.4719;
kern(1)  = -0.5128;
kern(2)  = -0.0162;
kern(3)  = -0.0249;
kern(4)  = -0.0119;
kern(5)  = -0.0070;
bandIdx(k) = max(0, min(Nbands - 1, k));   // edge bands repeat, folded at compile time

// Nyquist warping compensation: bands near Nyquist collect less energy and read
// low (about 4 dB at 16 kHz / 44.1 kHz). warpDb is the -3 dB bandwidth
// shortfall, BW = g*SR/(pi*(1+g^2)) vs fc/Q, plus a small quadratic term.
gTan(i)   = tan(ma.PI*fc(i)/ma.SR);
relBW(i)  = gTan(i)*ma.SR / (ma.PI*(1.0 + gTan(i)*gTan(i))*fc(i));
warpDb(i) = x - 0.03*x*x with { x = min(8.0, 0.0 - 10.0*log10(relBW(i))); };

// Correction bells are widened by the same factor (capped at 2x) to keep
// their coverage near Nyquist.
qBellOf(i) = max(qBell*relBW(i), 0.5*qBell);

// Detector weighting: the BS.1770 K-weighting high shelf (no RLB high-pass) as a
// per-band dB offset; the fullrange envelope stays unweighted. Flat sliders aim
// for a spectrum flat when weighted. RBJ analog high-shelf magnitude:
//   |H|^2 = A^2 * ((1 - A x^2)^2 + A x^2/Q^2) / ((A - x^2)^2 + A x^2/Q^2)
kwGain = 3.999843853973347;   // dB, BS.1770 stage 2
kwFreq = 1681.974450955533;   // Hz
kwQ    = 0.7071752369554196;
kwA    = pow(10.0, kwGain/40.0);
weightDb(i) = 10.0*log10(kwA*kwA*num/den)
with {
    x2  = (fc(i)/kwFreq)*(fc(i)/kwFreq);
    im2 = kwA*x2/(kwQ*kwQ);
    num = (1.0 - kwA*x2)*(1.0 - kwA*x2) + im2;
    den = (kwA - x2)*(kwA - x2) + im2;
};

// One-pole coefficient for tau in s: first-order approximation of
// exp(-1/(tau*SR)), within 1% over these ranges.
pole(tau) = 1.0 - 1.0/max(1.0, tau*ma.SR);

gateKnee   = 6.0;   // dB, soft knee of both gates

maxLookaheadSamples = 9600;   // 50 ms at 192 kHz; also sizes the host's
                              // latency buffer (see src/templates/config.h.in)

//----------------------------------------------------------------- UI groups
// CONTROLS: analysis, amount, correction. BANDS: target, measured and applied
// strips. [n] prefixes stay single-digit (Faust sorts them as text).
uiControls(x)   = hgroup("[0]CONTROLS", x);
uiAnalysis(x)   = uiControls(hgroup("[0]ANALYSIS", x));
uiAmount(x)     = uiControls(hgroup("[1]AMOUNT", x));
uiCorrection(x) = uiControls(hgroup("[2]CORRECTION", x));

uiBands(x)    = vgroup("[1]BANDS", x);
uiTarget(x)   = uiBands(hgroup("[0]Target", x));
uiSpectrum(x) = uiBands(hgroup("[1]Spectrum", x));
uiGain(x)     = uiBands(hgroup("[2]Gain", x));

//----------------------------------------------------------------- controls
// Amount of the measured deviation that is actually corrected.
strength = uiAmount(hslider("[0]Strength[unit:%][style:knob][symbol:strength]
      [label:Strength][accentcolor:01][easy]
      [tooltip: How much of the difference between the measured spectrum and
       the target curve is corrected. 0% = analysis only, 100% = the balancer
       tries to hit the target exactly]",
                                  50, 0, 100, 1)) / 100;

// Ceiling on any single band's correction.
range = uiAmount(hslider("[1]Range[unit:dB][style:knob][symbol:range]
      [label:Range][accentcolor:01][easy]
      [tooltip: Maximum boost or cut per band]",
                               12, 0, 24, 0.5));

// Broad target shape on top of the sliders: dB per octave around fRef.
tilt = uiAmount(hslider("[2]Tilt[unit:dB/oct][style:knob][symbol:tilt]
      [label:Tilt][accentcolor:03][easy]
      [tooltip: Tilts the whole target curve. 0 = pink (equal energy per
       octave), negative = darker, positive = brighter]",
                              0, -3, 3, 0.05));

// Deviations smaller than this are left alone.
tolerance = uiAmount(hslider("[3]Tolerance[unit:dB][style:knob][symbol:tolerance]
      [label:Tolerance][accentcolor:04]
      [tooltip: Deadband. A band whose deviation from the target is smaller
       than this gets no correction at all]",
                                   1, 0, 6, 0.1));

//--- left: ANALYSIS - how the spectrum is measured, and when it counts
envAttack = uiAnalysis(hslider("[0]Env Attack[unit:ms][scale:log][style:knob][symbol:env_attack]
      [label:Env Att][accentcolor:06][bracket:ANALYSIS]
      [tooltip: Integration time of the level detectors on the way up]",
                                 20, 1, 500, 1)) / 1000;

envRelease = uiAnalysis(hslider("[1]Env Release[unit:ms][scale:log][style:knob][symbol:env_release]
      [label:Env Rel][accentcolor:06][bracket:ANALYSIS]
      [tooltip: Integration time of the level detectors on the way down. Also
       sets how quickly the Threshold gate notices that the programme stopped]",
                                  200, 5, 2000, 1)) / 1000;

threshold = uiAnalysis(hslider("[2]Threshold[unit:dB][style:knob][symbol:threshold]
      [label:Threshold][accentcolor:05][bracket:ANALYSIS][easy]
      [tooltip: Fullrange level below which nothing is corrected, so pauses and
       fades are left alone. The measured curve freezes with it, so a pause is
       held rather than re-learned]",
                                 -50, -80, 0, 0.5));

bandRange = uiAnalysis(hslider("[3]Band Range[unit:dB][style:knob][symbol:band_range]
      [label:Band Rng][accentcolor:05][bracket:ANALYSIS]
      [tooltip: How far a band may sit below the average band and still count.
       Bands quieter than that hold no programme - a band-limited source, air
       above 16 kHz on an MP3 - and are neither corrected nor averaged, which
       stops the balancer boosting what is not there]",
                                 18, 6, 48, 1));

//--- right: CORRECTION - how the gains move once the deviation is known
attack = uiCorrection(hslider("[0]Attack[unit:ms][scale:log][style:knob][symbol:attack]
      [label:Attack][accentcolor:02][bracket:CORRECTION]
      [tooltip: How fast a correction grows]",
                               100, 5, 2000, 1)) / 1000;

release = uiCorrection(hslider("[1]Release[unit:ms][scale:log][style:knob][symbol:release]
      [label:Release][accentcolor:02][bracket:CORRECTION]
      [tooltip: How fast a correction falls back towards flat]",
                                500, 20, 5000, 1)) / 1000;

// Correction speed across the spectrum: low bands slower, high bands faster.
bandSpeed = uiCorrection(hslider("[2]Band Speed[style:knob][scale:log][symbol:band_speed]
      [label:Speed][accentcolor:02][bracket:CORRECTION]
      [tooltip: How much faster the top of the spectrum corrects than the
       bottom. 1 = every band shares Attack and Release exactly. 8 = the
       highest band is eight times faster than the lowest, the two spread
       evenly around the middle band, so the overall pace stays put as this
       knob is turned. It tilts the measurement windows with them]",
                                  4, 1, 32, 0.1));

// Times spread geometrically around the middle band (bottom sqrt(bandSpeed)
// slower, top that much faster), as a running product. The unreachable min()
// stops Faust folding the product back into a pow per band.
speedStep  = pow(max(1.0, bandSpeed), 0.0 - 1.0/(Nbands - 1));
speedOf(0) = sqrt(max(1.0, bandSpeed));
speedOf(i) = min(1.0e30, speedOf(i - 1)*speedStep);

// Delays the audio; the detector reads it undelayed.
lookaheadMs = uiCorrection(hslider("[3]Lookahead[unit:ms][style:knob][symbol:lookahead]
      [label:Lookahead][accentcolor:02][bracket:CORRECTION]
      [tooltip: Delays the audio so the correction is already in place when the
       sound arrives, instead of following it by an envelope's worth of time.
       Reported to the host as latency and compensated. 0 = off]",
                                    0, 0, 50, 0.1));

lookaheadSamples = int(lookaheadMs * ma.SR / 1000);

// The build reports this symbol as plugin latency (src/templates/dsp.cpp.in).
// Exactly one instance, on the detector.
latencyMeter = uiCorrection(hbargraph("[4]latency_samples[symbol:latency_samples][label:Latency]",
                                   0, maxLookaheadSamples));

// Target curve, one slider per band.
targetSlider(i) = uiTarget(vslider("[%2i]Band %2i[unit:dB][symbol:target_%{i}]
      [label:%{i}]
      [tooltip: Wanted level of this band relative to the overall balance]",
                                   0, -18, 18, 0.1));

//----------------------------------------------------------------- balancer
balancer(l, r) = (l : lookahead : correction), (r : lookahead : correction)
with {
    // One detector and one set of gains for both channels (shared by Faust).
    m          = attach(detector(l, r), lookaheadSamples : latencyMeter);
    correction = (gains, _) : bells;

    //---------------------------------------------------------- measurement
    // The detector taps the input ahead of the delay: that gap is the lookahead.
    detector(a, b) = 0.5*(a + b);
    lookahead      = de.delay(maxLookaheadSamples, lookaheadSamples);

    // Mean-square envelope with attack/release (only ratios are used, so no sqrt).
    envPow(att, rel) = _ <: * : loop ~ _
    with {
        loop(y, x) = x*(1.0 - p) + p*y
        with { p = pole(select2(x > y, rel, att)); };
    };
    powDb = max(ma.MIN) : log10 : *(10.0);

    bandpass(i) = fi.svf.bp(fc(i), qAnalysis) : /(qAnalysis);  // unity at centre

    // Band Speed tilts the measurement windows too. Each band is normalised
    // against a fullrange envelope with its own time constants, so level
    // changes and decays cancel. The plain fullrange envelope feeds Threshold.
    fullDb = m : envPow(envAttack, envRelease) : powDb;

    bandPow(i)    = m : bandpass(i) : envPow(envAtt(i), envRel(i));
    refPow(i) = m : envPow(envAtt(i), envRel(i));
    envAtt(i)    = envAttack*speedOf(i);
    envRel(i)    = envRelease*speedOf(i);

    //---------------------------------------------------------- the curve
    // Level-normalised spectrum, updated only while the level gate is open
    // (pauses hold the last reading).
    analysing  = gateRaw >= 1.0;
    specRaw(i) = 10.0*log10(max(ma.MIN, bandPow(i)) / max(ma.MIN, refPow(i)))
               + warpDb(i) + weightDb(i)
               : ba.sAndH(analysing);

    // Unweighted mean of the raw curve, the Band Range reference. Band values
    // travel as a bus and cross-band quantities are routes over it (keeps
    // compile time low).
    curveBus = par(i, Nbands, specRaw(i));

    // Lay a copy of one scalar beside every signal on an n-bus.
    withScalar(n) = route(n + 1, 2*n, (par(i, n, (i + 1, 2*i + 1)),
                                       par(i, n, (n + 1, 2*i + 2))));

    // Interleave two n-buses into n pairs.
    pairUp(n) = route(2*n, 2*n, par(i, n, ((i + 1, 2*i + 1), (n + i + 1, 2*i + 2))));

    // Global gate on the fullrange level, applied to the gains after the
    // ballistics so it acts immediately; si.smoo prevents steps.
    gateRaw   = (fullDb - threshold) / gateKnee : clamp01;
    levelGate = gateRaw : si.smoo;

    // Target curve: sliders plus the global tilt, in dB/octave around fRef.
    targetRaw(i) = targetSlider(i) + tilt*log(fc(i)/fRef)/log(2.0);

    // curve bus -> weight bus: 1 within bandRange of the unweighted mean band,
    // fading out below.
    weights = si.bus(Nbands) <: (si.bus(Nbands), (si.bus(Nbands) :> _ : /(Nbands)))
            : withScalar(Nbands)
            : par(i, Nbands, weightOf)
    with {
        weightOf(c, mean) = (c - mean + bandRange) / gateKnee : clamp01;
    };

    // (curve bus, weight bus) -> weighted mean deviation (removed from every
    // band) and weighted mean curve (meter reference).
    stats = si.bus(2*Nbands) : pairUp(Nbands) <: (wSum, cSum, tSum) <: (devMean, specWMean)
    with {
        wSum = par(i, Nbands, (!, _))                              :> _ : max(ma.EPSILON);
        cSum = par(i, Nbands, *)                                   :> _;
        tSum = par(i, Nbands, ((!, _) : *(targetRaw(i))))          :> _;
        devMean(w, c, t)   = (t - c) / w;
        specWMean(w, c, t) = c / w;
    };

    // (curve bus, weight bus) -> want bus: the correction curve we want the
    // bank to produce, band by band.
    toWant = si.bus(2*Nbands) <: (si.bus(2*Nbands), stats) : spread : par(i, Nbands, wantOf(i))
    with {
        spread = route(2*Nbands + 2, 4*Nbands,
                   par(i, Nbands, ((i + 1,          4*i + 1),
                                   (Nbands + i + 1, 4*i + 2),
                                   (2*Nbands + 1,   4*i + 3),
                                   (2*Nbands + 2,   4*i + 4))));

        wantOf(i, c, w, dMean, sMean) = ((targetRaw(i) - c) - dMean)
                                      : deadband(tolerance)
                                      : *(strength)
                                      : clip(range)
                                      : *(w)
                                      : specMeter(i, c - sMean);
    };

    // The bell gains that produce it, once the overlap between neighbouring
    // bells is taken out (see kern).
    gains = curveBus <: (si.bus(Nbands), weights)
          : toWant
          : deconvolve
          : par(i, Nbands, ballistics(attack*speedOf(i), release*speedOf(i))
                          : *(levelGate) : gainMeter(i));

    // Fan each band out to the taps that need it, then sum each band's taps.
    deconvolve = route(Nbands, Nbands*taps,
                   par(i, Nbands, par(k, taps, (bandIdx(i + k - kTaps) + 1, i*taps + k + 1))))
               : par(i, Nbands, par(k, taps, *(kern(abs(k - kTaps)))) :> _)
    with { taps = 2*kTaps + 1; };

    // Nbands gains and the audio in, one channel out; cascade peeled from the
    // top band down.
    bells = bc(Nbands)
    with {
        bc(0) = _;
        bc(n) = (si.bus(n - 1), bellAt(n - 1)) : bc(n - 1);
    };
    bellAt(i, g, x) = x : bell(fc(i), qBellOf(i), g);

    // fi.svf.bell with exp instead of pow (10^(g/40) = e^(g*ln10/40)) and a
    // precomputed reciprocal; coefficients are shared by both channels.
    bell(f, q, gDb) = tick ~ (_,_) : !,!,si.dot(3, mix)
    with {
        a   = exp(gDb*(log(10.0)/40.0));
        g   = tan(ma.PI*f/ma.SR);        // f is constant, so this is init-time
        k   = 1.0/(q*a);
        d   = 1.0/(1.0 + g*(g + k));
        mix = 1.0, k*(a*a - 1.0), 0.0;
        tick(ic1eq, ic2eq, v0) = 2.0*v1 - ic1eq, 2.0*v2 - ic2eq, v0, v1, v2
        with {
            v1 = (ic1eq + g*(v0 - ic2eq))*d;
            v2 = ic2eq + g*v1;
        };
    };

    //---------------------------------------------------------- meters
    // The level-normalised spectrum, mean removed: what the balancer sees.
    specMeter(i, v, x) = attach(x, v
        : uiSpectrum(vbargraph("[%2i]Spectrum %2i[unit:dB][symbol:spec_%{i}][label:%{i}]", -30, 30)));

    // The gain this band's bell is applying right now.
    gainMeter(i) = _ <: attach(_, uiGain(vbargraph("[%2i]Gain %2i[unit:dB][symbol:gain_%{i}][label:%{i}]", -6, 6)));

    //---------------------------------------------------------- helpers
    clamp01      = max(0.0) : min(1.0);
    clip(lim)    = max(0.0 - lim) : min(lim);
    deadband(t, x) = ma.signum(x) * max(0.0, abs(x) - t);

    // One-pole on the dB gain, faster while the correction grows away from
    // flat (attack) than while it falls back towards it (release).
    ballistics(att, rel) = loop ~ _
    with {
        loop(prev, x) = prev*p + x*(1.0 - p)
        with { p = pole(select2(abs(x) > abs(prev), rel, att)); };
    };
};
