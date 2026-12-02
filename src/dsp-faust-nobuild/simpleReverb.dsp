
declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Simple Reverb";
declare unique_id "LAsr";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info about who we are, why we do Libre Audio, and how we work:
// https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md


import("stdfaust.lib");

process = reverb;



reverb = re.vital_rev(prelow, prehigh, lowcutoff, highcutoff, lowgain, highgain, chorus_amt, chorus_freq, predelay, time, size, mix) with {
    prelow = 0.01;
    prehigh = 0.8;
    lowcutoff = 0;
    highcutoff = 1;
    lowgain = 1;
    highgain = 0.8;
    chorus_amt = 0.1;
    chorus_freq = 0.1;
    predelay = 0;
    time = 0.60;
    size = 0.5;
    mix = 1;
};