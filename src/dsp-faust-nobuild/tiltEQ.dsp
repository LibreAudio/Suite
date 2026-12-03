import("stdfaust.lib");

declare author "Klaus Scheuermann";
declare description "Stereo Tilt EQ - linear / resonant shelf / dual shelf modes";
declare license "GPL-3.0-or-later";
declare name "Tilt EQ";
declare unique_id "LAti";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

//----------------------------------------------------------------- constants
Nch      = 2;     // stereo
N        = 1;     // shelf order (shelf-based modes)
DSQmin   = 0.5;   // dual-shelf resonance bell Q at low resonance (wide, gentle)
DSQmax   = 6.0;   // ... at full resonance (narrow, steep)
LinOrder = 8;     // spectral-tilt order (mode 1) - enough poles for a smooth line
LinF0    = 10;    // Hz, roll-off band low edge  (below audible)
LinF1    = 18000; // Hz, band high edge - below Nyquist at 44.1 kHz keeps the
                  // top pole stable (a pole above Nyquist makes spectral_tilt blow up)

// UI
uiTop(x)    = hgroup("[0]Stage Top", x);
uiBottom(x) = hgroup("[8]Stage Bottom", x);
uiBottomLeft(x) = uiBottom(hgroup("[1]Stage Bottom Left", x));
uiBottomCenter(x) = uiBottom(hgroup("[2]Stage Bottom Center", x));
uiBottomRight(x) = uiBottom(hgroup("[3]Stage Bottom Right", x));

//----------------------------------------------------------------- UI
mode   = uiTop(nentry("[0] Mode [style:menu{'Linear':0;'Shelf + Resonance':1;'Dual Shelf':2}][symbol:mode]", 0, 0, 2, 1));

// shared by every mode
tilt   = uiBottomCenter(hslider("[1] Tilt [unit:dB][style:knob][symbol:tilt][easy][label:Tilt][accentcolor:01]", 0, -12, 12, 0.1)) : si.smoo;
freq   = uiBottomCenter(hslider("[2] Frequency [unit:Hz][style:knob][scale:log][symbol:freq][label:Center][accentcolor:03]", 630, 20, 20000, 1)) : si.smoo;

// per-mode
res    = uiBottomCenter(hslider("[3] Resonance [style:knob][symbol:res][label:Q][accentcolor:06]", 0.707, 0.4, 8, 0.01)) : si.smoo;         // Shelf + Resonance
spread = uiBottomCenter(hslider("[4] Spread [style:knob][symbol:spread][label:Spread][accentcolor:04]", 2, 1, 20, 0.01)) : si.smoo;               // Dual Shelf
dsres  = uiBottomCenter(hslider("[5] DS Resonance [style:knob][unit:dB][symbol:ds_res][label:Q][accentcolor:06]", 0, 0, 12, 0.1)) : si.smoo; // Dual Shelf

//----------------------------------------------------------------- process
process = par(i, Nch, tiltMono);

// Every mode runs and the active one is selected (click-free switching).
// tilt > 0 boosts highs / cuts lows; every mode pivots at freq.
// dualShelf (asymmetric spread) is defined but not exposed in the menu.
tiltMono = _ <: (linear, shelfRes, dualShelfSym) : ba.selectn(3, mode)
with {
    ntilt = 0 - tilt;

    // Mode 0 - Linear: constant-slope tilt (straight line on log-f), pivoting at freq.
    //   alpha is the slope in nepers/neper (+-0.4 => ~+-2.4 dB/oct at +-12 dB).
    //   Koff (dB) cancels spectral_tilt's A(alpha) so the curve crosses 0 dB at freq;
    //   polynomial fit for this LinF0/LinF1/order over alpha in [-0.4,0.4], err < 0.01 dB.
    alpha    = tilt / 30;
    Koff     = alpha * (4.70119 + alpha * (4.70851 - 0.13213 * alpha));
    compGain = pow(LinF0 / freq, alpha) * ba.db2linear(0 - Koff);
    linear   = fi.spectral_tilt(LinOrder, LinF0, LinF1 - LinF0, alpha) : *(compGain);

    // Mode 1 - Shelf + Resonance: shelf pair pivoting at freq, res sets Q/resonance.
    shelfRes  = fi.svf.ls(freq, res, ntilt) : fi.svf.hs(freq, res, tilt);

    // Mode 2 - Dual Shelf + Spread: two shelves pushed apart around freq.
    //   The overlapping shelves leave a boost at freq of sqrt(1 + dsD^2) (N=1),
    //   dsD = spread*(a-b)/(1+spread^2), a = 10^(-tilt/20), b = 10^(tilt/20);
    //   dividing it out pivots the tilt at 0 dB.
    dsA       = ba.db2linear(ntilt);
    dsB       = ba.db2linear(tilt);
    dsD       = spread * (dsA - dsB) / (1 + spread * spread);
    dsPivot   = 1.0 / sqrt(1 + dsD * dsD);
    dualShelf = fi.lowshelf(N, ntilt, freq / spread)
              : fi.highshelf(N, tilt, freq * spread)
              : *(dsPivot);

    // Mode 2 - Dual Shelf (symmetric): a true mirror-image tilt about freq.
    //   Symmetry needs fH*fL = 10^(tilt/20) * freq^2; the factor is split as a sqrt
    //   onto both corners, so spread widens the transition monotonically (spread = 1
    //   => single shelf). |H| is antisymmetric in dB and pivots at 0 dB (exact for N=1).
    dsBh         = ba.db2linear(tilt / 2);   // sqrt(10^(tilt/20)) - corner-centre offset
    symShelf     = fi.highshelf(N, tilt, freq * dsBh * spread)
                 : fi.lowshelf(N, ntilt, freq * dsBh / spread);

    //   Resonance (dsres, dB): peak at freq*spread, mirror dip at freq/spread, sign
    //   following tilt. dsQ rises with dsres; at dsres = 0 the bells are flat.
    dsSgn        = select2(tilt < 0, dsres, 0 - dsres);
    dsQ          = DSQmin + (dsres / 12) * (DSQmax - DSQmin);
    resBells     = fi.svf.bell(freq * spread, dsQ, dsSgn)
                 : fi.svf.bell(freq / spread, dsQ, 0 - dsSgn);
    dualShelfSym = symShelf : resBells;
};
