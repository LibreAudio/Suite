declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Volume Fader";
declare unique_id "LAvf";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

import("stdfaust.lib");

// N-channel volume fader, -inf .. +12 dB; the bottom detent is an exact 0.0 gain.
// Gain = level * open:
//   level  fader in dB, smoothed in the dB domain (perceptually even moves)
//   open   0 at the bottom detent, 1 above it, smoothed linearly and snapped
//          to 0 below `silence`, so a mute fades like any move, then lands on zero.

Nch = 2;

// Bottom of the dial (-inf); a finite target for the smoother.
dBmin = -60;
dBmax = 12;

// -140 dB, below one 24-bit LSB.
silence = 1e-7;

fader = hslider("[0][unit:dB]Volume[symbol:volume]", 0, dBmin, dBmax, 0.1);

level = fader : si.smoo;
open  = (fader > dBmin) : si.smoo : gate
with {
    gate(x) = x * (x > silence);
};

gain = ba.db2linear(level) * open;

process = par(i, Nch, *(gain));
