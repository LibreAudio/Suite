// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "extra/ScopedSafeLocale.hpp"

#include "LibreAudioParameter.hpp"

#include <cerrno>

#ifndef M_Ef
#define M_Ef static_cast<float>(M_E)
#endif

#ifndef M_LN10f
#define M_LN10f static_cast<float>(M_LN10)
#endif

#ifndef M_PIf
#define M_PIf static_cast<float>(M_PI)
#endif

START_NAMESPACE_DISTRHO

// --------------------------------------------------------------------------------------------------------------------
// define a few useful constants, so we don't need to calculate them on runtime

// exp(1)
inline constexpr const float kExp1f = M_Ef;

// exp(2)
inline constexpr const float kExp2f = 7.38905609893065f;

// exp(3)
inline constexpr const float kExp3f = 20.085536923187668f;

// log(10)
inline constexpr const float kLog10f = M_LN10;

// log(100)
inline constexpr const float kLog100f = 4.605170185988092f;

// log(1000)
inline constexpr const float kLog1000f = 6.907755278982137f;

// --------------------------------------------------------------------------------------------------------------------
// dB level related functions

inline constexpr const float kDbMin = -96.f;
inline constexpr const float kDbScale = 20.f;
inline constexpr const float kDbScaleHalf = kDbScale * 0.5f;
inline constexpr const float kDbScaleHalf__log = kLog10f; // std::log(kDbScaleHalf)

[[nodiscard]] inline constexpr float db2coef(const float db, const float min = kDbMin)
{
    return db > min ? std::pow(kDbScaleHalf, db / kDbScale) : 0.f;
}

[[nodiscard]] inline constexpr float coef2db(const float coef, const float min = kDbMin)
{
    return d_isNotZero(coef) ? std::max(min, std::log(coef) / kDbScaleHalf__log * kDbScale) : min;
}

// --------------------------------------------------------------------------------------------------------------------
// Hz frequency related helpers

inline constexpr const int kFreqMin = 20;
inline constexpr const int kFreqMax = 20'000;
inline constexpr const int kFreqScale = 1000;
inline constexpr const float kFreqMinf = kFreqMin;
inline constexpr const float kFreqMaxf = kFreqMax;
inline constexpr const float kFreqScalef = kFreqScale;
inline constexpr const float kFreqScale__log = kLog1000f; // std::log(kFreqScale)

[[nodiscard]] inline constexpr float freq2norm(const float freq)
{
    return std::log(freq / kFreqMin) / kFreqScale__log;
}

[[nodiscard]] inline constexpr float norm2freq(const float norm)
{
    return kFreqMin * std::pow(kFreqScale, norm);
}

// --------------------------------------------------------------------------------------------------------------------
// degrees <-> angles related helpers, based on NanoVG code

[[nodiscard]] inline constexpr float deg2rad(const float deg)
{
    return deg / 180.f * M_PIf;
}

[[nodiscard]] inline constexpr float rad2deg(const float rad)
{
    return rad / M_PIf * 180.f;
}

// --------------------------------------------------------------------------------------------------------------------
// linear <-> log related helpers (normalized)

[[nodiscard]] inline constexpr float linear2exp1(const float normalized)
{
    return (std::exp(normalized) - 1.f) / (kExp1f - 1.f);
}

[[nodiscard]] inline constexpr float linear2exp2(const float normalized)
{
    return (std::exp(normalized * 2.f) - 1.f) / (kExp2f - 1.f);
}

[[nodiscard]] inline constexpr float linear2exp3(const float normalized)
{
    return (std::exp(normalized * 3.f) - 1.f) / (kExp3f - 1.f);
}

[[nodiscard]] inline constexpr float linear2log10(const float normalized)
{
    return std::log(1.f + normalized * 9.f) / kLog10f;
}

[[nodiscard]] inline constexpr float linear2log100(const float normalized)
{
    return std::log(1.f + normalized * 99.f) / kLog100f;
}

[[nodiscard]] inline constexpr float linear2log1000(const float normalized)
{
    return std::log(1.f + normalized * 999.f) / kLog1000f;
}

// --------------------------------------------------------------------------------------------------------------------

[[nodiscard]] inline bool string2number(const char* const string, float& value, bool integer = false) noexcept
{
    char* end = nullptr;
    int errnoval;
    errno = 0;

    if (integer)
    {
        value = std::strtol(string, &end, 10);
        errnoval = errno;
    }
    else
    {
        const ScopedSafeLocale ssl;
        value = std::strtof(string, &end);
        errnoval = errno;
    }

    return errnoval == 0 && string != end;
}

// --------------------------------------------------------------------------------------------------------------------

template<size_t size>
static inline void _renderParameterValue(char str[size], const LibreAudioParameter& param, const float value)
{
    if (param.scalePointCount != 0)
    {
        if (const int ivalue = d_roundToInt(value); value >= 0 && value < param.scalePointCount)
        {
            std::snprintf(str, size, "%s", param.scalePoints[ivalue].label);
            str[size - 1] = '\0';
            return;
        }
    }

    /**/ if (param.step >= 1.f)
        std::snprintf(str, size, "%d", d_roundToInt(value));
    else if (param.step >= 0.1f)
        std::snprintf(str, size, "%.1f", d_roundToInt(value * 10.f) * 0.1f);
    else
        std::snprintf(str, size, "%.2f", d_roundToInt(value * 100.f) * 0.01f);

    str[size - 1] = '\0';
}

#define renderParameterValue(str, param, value) _renderParameterValue<std::size(str)>(str, param, value)

// --------------------------------------------------------------------------------------------------------------------

END_NAMESPACE_DISTRHO
