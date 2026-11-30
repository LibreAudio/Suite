/* Libre Audio Suite - https://libreaudio.org
 * Copyright (C) 2026 Klaus Scheuermann <klaus@libreaudio.org>
 * SPDX-License-Identifier: GPL-3.0-or-later
 *
 * This file is part of the Libre Audio Suite. It comes with ABSOLUTELY NO
 * WARRANTY; see the LICENSE file in the project root for the full terms.
 *
 * For some parts, a large language model was involved as a coding assistant.
 * The ideas, the design decisions and the listening behind it are purely human.
*/

// --------------------------------------------------------------------------------
// Tunables
// --------------------------------------------------------------------------------

// Starfield. Measured in centred, width-normalised space so the flight axis is the
// middle of the widget and stars stay round whatever shape it is.
const vec3  starColor  = vec3(0.86, 0.91, 1.0);
const int   starLayers = 4;     // depth slices; more = denser stream, more cost

// How fast you fly, in depth cycles per second. Unlike the clouds' brightness this
// is not a level the picture sits at but a rate, so the slow input envelope moves
// it between these two: silence drifts at starSpeedMin, a hot input flies at
// starSpeedMax, and it coasts back down over a few seconds rather than braking.
// Standalone there are no meters, so it sits halfway. See starPhase.
const float starSpeedMin   = 0.01;
const float starSpeedMax   = 0.1;
const float starNearZ      = 0.2;  // depth a slice reaches before recycling; lower = more zoom
const float starDensity    = 50.0;  // cells across the width at the far plane
const float starChance     = 0.2;  // fraction of cells that actually hold a star
const float starSize       = 0.045; // star radius as a fraction of a cell
const float starBrightness = 0.6;  // peak brightness of the brightest stars

// Overall output brightness, 0..1. In the plugin it tracks the input peak meters
// so the clouds brighten with the signal; standalone it is a flat 1.0, since the
// Shadertoy editor has no custom uniforms.
#ifndef LIBREAUDIO_HOSTED_BOT
#define brightness 0.0
#else
// Peak of the two input meters in dBFS, smoothed by the host over two different
// time constants: iLevelSlow settles in about 5 s, iLevelFast in about 1.5 s.
// The smoothing cannot live here -- a fragment shader keeps no state between
// frames -- so these arrive already integrated. See LibreAudioBackgroundShaderWidget.
uniform float iLevelSlow;
uniform float iLevelFast;

// Elapsed time weighted by the normalised slow level, in seconds -- the host's
// running integral of the same 0..1 value levelSlow works out below. It is what
// lets the starfield change speed without jumping; see starPhase.
//
// It runs on its own attack and release, set host-side, with the release the
// longer of the two: a rate that fell as fast as the brightness does would read as
// the flight being yanked back rather than coasting down.
uniform float iLevelSlowTime;

// The input window the picture responds to, in dBFS. Programme material peaks
// mostly between -40 and 0, so that is the span worth spending the whole
// brightness range on -- outside it the response just flattens off.
const float meterFloorDb = -40.0;
const float meterCeilDb  =   0.0;

// How far the picture is allowed to dim once the input reaches meterFloorDb.
// 0.5 keeps silence at half brightness rather than fully dark.
const float meterDimDepth = 0.8;

// How much of the fast envelope rides on top of the slow one. 0.0 leaves the
// brightness following the 5 s average alone; 1.0 makes it purely 0.5 s and
// twitchy. In between, the slow envelope sets the level the picture sits at and
// the fast one supplies the movement around it.
const float shortTermAmount = 0.5;

float levelSlow = clamp((iLevelSlow - meterFloorDb) / (meterCeilDb - meterFloorDb), 0.0, 1.0);
float levelFast = clamp((iLevelFast - meterFloorDb) / (meterCeilDb - meterFloorDb), 0.0, 1.0);

// Both are already 0..1, so the mix cannot leave that range.
float meterLevel = mix(levelSlow, levelFast, shortTermAmount);

// 1.0 at or above meterCeilDb, falling to 1.0 - meterDimDepth at or below the floor.
float brightness = 1.0 - meterDimDepth * (1.0 - meterLevel);
#endif

// --------------------------------------------------------------------------------
// Starfield
// --------------------------------------------------------------------------------

// Two decorrelated randoms per cell, from the usual fract/dot scramble. Cheap and
// stable: the same cell always returns the same pair, so stars stay put.
vec2 hash22(vec2 p)
{
    vec3 a = fract(p.xyx * vec3(123.34, 234.34, 345.65));
    a += dot(a, a + 34.45);
    return fract(vec2(a.x * a.y, a.y * a.z));
}

// One depth slice. `sp` is centred screen space, 0 at the middle and +-0.5 across
// the width. `z` runs 0 (far) to 1 (about to pass the camera). Returns 0..1.
float starSlice(vec2 sp, float z, float seed)
{
    // Perspective. A star sitting at a fixed (X, Y, Z) lands at (X, Y) / Z on
    // screen, so to find which star covers this pixel we go the other way and
    // sample the grid at sp * Z. As Z shrinks the patch of grid on screen shrinks
    // with it -- that magnification is the whole illusion of flying in.
    float Z = mix(1.0, starNearZ, z);

    vec2 gp   = sp * Z * starDensity + seed;
    vec2 cell = floor(gp);
    vec2 f    = fract(gp);

    vec2 rPos  = hash22(cell);
    vec2 rMisc = hash22(cell + 7.3);

    // Keep the star clear of the cell border so its falloff is never clipped by
    // the edge -- only this one cell is sampled, so a star straddling a boundary
    // would show a hard cut.
    vec2 pos = vec2(0.2, 0.2) + 0.6 * rPos;

    // The radius is fixed in grid space, so the same magnification that carries
    // the star outwards also swells it, exactly as perspective should.
    float core   = smoothstep(starSize, 0.0, length(f - pos));
    float exists = step(1.0 - starChance, rMisc.x);

    float magnitude = 0.35 + 0.65 * fract(rMisc.y * 7.13);

    // Fade up out of the distance and back down just before the slice recycles,
    // so nothing pops into or out of existence at the seam.
    float fade = smoothstep(0.0, 0.25, z) * smoothstep(1.0, 0.75, z);

    return core * exists * magnitude * fade;
}

// How far into the flight we are, in depth cycles.
//
// This has to be the *integral* of the speed over time, not iTime multiplied by
// the current speed: the speed moves with the input, and scaling the whole
// elapsed time by it would drag every star along with the change. A minute into a
// session that is already dozens of cycles per frame -- static, not acceleration.
// Integrating leaves the position continuous and lets only its rate follow the
// meter. A fragment shader keeps no state, so the host accumulates the level part
// for us:
//   phase = integral of mix(min, max, level) dt
//         = min * iTime + (max - min) * integral of level dt.
float starPhase()
{
#ifdef LIBREAUDIO_HOSTED_BOT
    return starSpeedMin * iTime + (starSpeedMax - starSpeedMin) * iLevelSlowTime;
#else
    return iTime * mix(starSpeedMin, starSpeedMax, 0.5);
#endif
}

// The slices are spread evenly through the cycle and all advance together, so
// what arrives is a steady stream rather than pulses.
float starfield(vec2 sp, float phase)
{
    float total = 0.0;

    for (int i = 0; i < starLayers; ++i)
    {
        float z = fract(float(i) / float(starLayers) + phase);
        total += starSlice(sp, z, float(i) * 37.3);
    }

    return clamp(total, 0.0, 1.0);
}

// --------------------------------------------------------------------------------

void mainImage(out vec4 fragColor, in vec2 fragCoord)
{
    vec2 flight = (fragCoord.xy - 0.5 * iResolution.xy) / iResolution.x;
    float stars = starfield(flight, starPhase());

    vec3 sky = starColor * (stars * starBrightness);

    fragColor = vec4(sky, clamp(stars * 2., 0., 1.));
}
