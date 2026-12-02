// -*-Faust-*-

import("stdfaust.lib");

declare author "Klaus Scheuermann";
declare description "";
declare license "GPL-3.0-or-later";
declare name "Upward Compressor";
declare unique_id "LAuc";

// For some parts of this file, a large language model was involved as a coding assistant.
// The ideas, the design decisions and the listening behind it are purely human.
// More info: https://github.com/LibreAudio/Suite/tree/main/docs/ABOUT.md

Nch = 2;                      // number of channels
maxRelTime = 1;               // maximum release time in seconds
maxHold = 192000;             // maximum hold in samples: 1 s at 192 kHz
maxLookaheadSamples = 19200;  // 100 ms at 192 kHz
maxGR = -100;

process = si.bus(Nch)
       <: (si.bus(Nch),
           upwardComp(strength,threshold,range,attack,hold,release,knee,prePost,link,maxHold,Nch,sidechain,lookaheadSamples))
       : dryWetMix;

sidechain = fi.highpass(1, scfreq);

// Linear crossfade (dry and wet are coherent), dry delayed by the lookahead.
dryWetMix = (par(i, Nch, de.delay(maxLookaheadSamples, lookaheadDelay)), si.bus(Nch))
          : ro.interleave(Nch, 2)
          : par(i, Nch, blend)
with {
    // si.smoo settles slightly below 1; this makes 100% exactly wet.
    dw = min(1, drywet * 1.0001);
    blend(d, w) = d * (1 - dw) + w * dw;
};


//---------------------------------- GUI --------------------------------------

expander_group(x) = vgroup("Upward Compressor", x);
meter_group(x)    = expander_group(vgroup("[1]Meters", x));
knob_group(x)     = expander_group(hgroup("[0]Controls", x));
ctl_group(x)      = knob_group(hgroup("[3] Compression Control", x));
env_group(x)      = knob_group(hgroup("[4] Compression Response", x));
sw_group(x)       = env_group(vgroup("[4]Options", x));

meter1 = _<:(_, (max(maxGR):meter_group((hbargraph("[1]gain 1[unit:dB][tooltip: gain in dB]", 0, 20))))):attach;
meter2 = _<:(_, (max(maxGR):meter_group((hbargraph("[2]gain 2[unit:dB][tooltip: gain in dB]", 0, 20))))):attach;
chanMeter(0) = meter1;
chanMeter(1) = meter2;

latency_meter = _ <: attach(_,meter_group(hbargraph("[symbol:latency_samples]latency_samples", 0, maxLookaheadSamples)));

threshold = ctl_group(vslider("[0] Threshold [unit:dB]
      [tooltip: When the signal level exceeds the Threshold (in dB), its level is compressed according to the Strength]",
                              -17, maxGR, 10, 0.1));

strength = 0 - (ctl_group(vslider("[1] Ratio", 1, 1, 20, 1)) : co.ratio2strength);

range = 0 - ctl_group(vslider("[2] Range [unit:dB]
      [tooltip: When the signal level exceeds the Threshold (in dB), its level is compressed according to the Strength]",
                          6, 0, 24, 1));

knee = ctl_group(vslider("[3] Knee [unit:dB]
      [tooltip: soft knee amount in dB]",
                         6, 0, 24, 0.1));

scale1 = ctl_group(vslider("[4] Scale 1 [unit:%]
      [tooltip: Scales the amount of compression boost for channel 1]",
                         100, 0, 200, 1) / 100);
scale2 = ctl_group(vslider("[5] Scale 2 [unit:%]
      [tooltip: Scales the amount of compression boost for channel 2]",
                         100, 0, 200, 1) / 100);
chanScale(i) = select2(i, scale1, scale2);

// Times are shown in ms and used in s. The value used is 0.001 ms below the
// one displayed, so the log-scaled sliders can reach 0.
attack = env_group(vslider("[1] Attack [unit:ms]  [scale:log]
      [tooltip: Time constant in ms (1/e smoothing time) for the compression gain to approach (exponentially) a new lower target level (the compression `kicking in')]",
                           20, 0.001, 100, 0.1)-0.001) : *(0.001) :max(0);
hold = env_group(vslider("[2] Hold [unit:ms]  [scale:log]
      [tooltip: Time constant in ms (1/e smoothing time) for the compression gain to approach (exponentially) a new lower target level (the compression `kicking in')]",
                         0.1, 0.1, 1000, 0.1)-0.001) : *(0.001) :max(0);
release = env_group(vslider("[3] Release [unit:ms]
      [tooltip: Time constant in ms (1/e smoothing time) for the compression gain to approach (exponentially) a new higher target level (the compression 'releasing')]",
                            250, 0.001, maxRelTime*1000, 0.1)-0.001) : *(0.001) : max(0);

prePost = sw_group(checkbox("[1] slow/fast  [tooltip: Unchecked: log  domain return-to-threshold detector
      Checked: linear return-to-zero detector]")*-1)+1;

link = env_group(vslider("[5] link
      [tooltip: 0 means all channels get individual gain reduction, 1 means they all get the same gain reduction]",
                         100, 0, 100, 1) /100 );

scfreq = env_group(vslider("[6]SC HP [scale:log]", 1, 1, 200, 1));

lookaheadMs = env_group(vslider("[7] Lookahead [unit:ms]
      [tooltip: Delays the audio so the gain reacts before transients arrive. 0 = off]",
                         0, 0, 100, 1));

// The dry path uses the unmetered delay: reusing the metered one would declare
// a second latency_samples bargraph.
lookaheadDelay   = int(lookaheadMs * ma.SR / 1000);
lookaheadSamples = lookaheadDelay : latency_meter;

drywet = env_group(vslider("[8] Dry / Wet [unit:%][symbol:drywet]
      [tooltip: Blend of the processed signal against the untouched input, for
       parallel processing. 100% = upward compressor only, 0% = bypassed. The dry
       side is delayed to match Lookahead, so the two stay phase aligned]",
                         100, 0, 100, 1)) / 100 : si.smoo;


//------------------------------- Processing ----------------------------------

// N channels dynamic range expander gain computer in dB
// (after co.peak_expansion_gain_N_chan_db by Bart Brouns, GPLv3).
// strength: 0 = none, 100 = gate, < 0 = upward compression; thresh/range in dB;
// att/hold/rel in s; prePost moves the smoother after the gain computer;
// link: 0 = independent, 1 = equal gain on all channels; maxHold in samples.
// Each channel's gain is crossfaded against the maximum by link.
declare expansionGain author "Bart Brouns";
declare expansionGain license "GPLv3";

expansionGain(strength,thresh,range,att,hold,rel,knee,prePost,link,maxHold,N) =
  par(i, N, expansionGainMono(maxHold,strength,thresh,range,att,hold,rel,knee,prePost))
  <: (si.bus(N),(ba.parallelMax(N) <: si.bus(N))) : ro.interleave(N,2) : par(i,N,(it.interpolate_linear(link)));

expansionGainMono(maxHold,strength,thresh,range,attack,hold,release,knee,prePost) =
  level : ba.bypass1(prePost,si.lag_ud(attack,release)) : ba.linear2db
  : gain_computer : ba.bypass1((prePost !=1),si.lag_ud(att,rel))
with {
  gain_computer(level) =
    (select3((level>(thresh-(knee/2)))+(level>(thresh+(knee/2)))
             , (level-thresh)
             , ((level-thresh-(knee/2)):pow(2) /(min(ma.EPSILON,knee*-2)))
             , 0
             ) *abs(strength):max(range) * (-1+(2*(strength>0)))
    );
  att = select2((strength>0),release,attack);
  rel = select2((strength>0),attack,release);
  level(x) = x : abs : ba.slidingMax(hold*ma.SR,maxHold);
};

// Feed forward N channels upward compressor (after co.expanderSC_N_chan by
// Bart Brouns, GPLv3). The detector runs undelayed through SCfunction, the
// audio goes through the lookahead delay; each channel's gain is scaled,
// metered and applied.
declare upwardComp author "Bart Brouns";
declare upwardComp license "GPLv3";

upwardComp(strength,thresh,range,att,hold,rel,knee,prePost,link,maxHold,N,SCfunction,lookaheadSamp) =
  si.bus(N) <:
  ((par(i, N, SCfunction)
    : expansionGain(strength,thresh,range,att,hold,rel,knee,prePost,link,maxHold,N))
  ,(par(i, N, de.delay(maxLookaheadSamples, lookaheadSamp))))
  : ro.interleave(N,2)
  : par(i,N,(*(chanScale(i)):chanMeter(i):ba.db2linear)*_);
