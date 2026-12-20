// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "DistrhoPluginInfo.h"
#include "DistrhoDetails.hpp"

#include LIBREAUDIO_PLUGIN_PARAMETERS_INCLUDE

#ifdef LIBREAUDIO_PLUGINS_DESKTOP
#include "common_input-parameters.hpp"
#include "common_output-parameters.hpp"
#endif

#if LIBREAUDIO_WANT_EXTRA_PROCESSOR
#include LIBREAUDIO_EXTRA_PARAMETERS_INCLUDE
#endif

// --------------------------------------------------------------------------------------------------------------------

static_assert(kFaustParameters.size() == kFaustParameterCount, "wrong number of parameters");

template<uint16_t kFaustParameterIndex = 0>
struct ParameterChecker
{
    static constexpr const LibreAudioParameter& kParameter = kFaustParameters[kFaustParameterIndex];
    static_assert(kParameter.name != nullptr, "name must not be null");
    static_assert(kParameter.unit != nullptr, "unit must not be null");
    static constexpr const std::conditional_t<
        kFaustParameterIndex + 1 < kFaustParameterCount,
        ParameterChecker<kFaustParameterIndex + 1>,
        char> kNext {};
};

inline constexpr const std::conditional_t<kFaustParameterCount != 0, ParameterChecker<>, char> _kParameterChecker {};

// --------------------------------------------------------------------------------------------------------------------

START_NAMESPACE_DISTRHO

// --------------------------------------------------------------------------------------------------------------------

inline constexpr const uint32_t kCommonIOParameters = 1;

enum CommonParameters {
    kCommonParameterBypass,
    kCommonParameterReset,
   #if LIBREAUDIO_WANT_DRYWET
    kCommonParameterDryWet,
   #endif
    kCommonParameterCount
};

#ifdef LIBREAUDIO_PLUGINS_DESKTOP
enum Groups {
    kGroupInput,
    kGroupOutput,
    kGroupMain,
};
#endif

enum Parameters {
    kParametersCommonStart,
    kParametersCommonEnd = kParametersCommonStart + kCommonParameterCount - 1,
   #ifdef LIBREAUDIO_PLUGINS_DESKTOP
    kParametersInputStart,
    kParametersInputEnd = kParametersInputStart + common_input::kFaustParameterCount - 1,
    kParametersOutputStart,
    kParametersOutputEnd = kParametersOutputStart + common_output::kFaustParameterCount - 1 - kCommonIOParameters,
   #endif
    kParametersMainStart,
    kParametersMainEnd = kParametersMainStart + kFaustParameterCount - 1,
   #if LIBREAUDIO_WANT_EXTRA_PROCESSOR
    kParametersExtraStart,
    kParametersCount = kParametersExtraStart + extra::kParameterCount - 1
   #else
    kParametersCount
   #endif
};

#if LIBREAUDIO_WANT_DRYWET
inline constexpr const uint32_t kFirstUsableParameterSymbol = kCommonParameterDryWet;
#else
inline constexpr const uint32_t kFirstUsableParameterSymbol = kCommonParameterCount;
#endif

inline constexpr const char* kCommonParameterSymbols[kCommonParameterCount] = {
    ParameterDesignationSymbols::bypass,
    ParameterDesignationSymbols::reset,
   #if LIBREAUDIO_WANT_DRYWET
    "dry_wet",
   #endif
};

#if LIBREAUDIO_WANT_DRYWET
inline constexpr const LibreAudioParameter kCommonDryWetParameter = {
    .bracket = "",
    .label = "",
    .shortlabel = "",
   #ifdef LIBREAUDIO_PLUGINS_ANAGRAM
    .name = "Blend",
   #else
    .name = "Dry / Wet",
   #endif
    .symbol = kCommonParameterSymbols[kCommonParameterDryWet],
    .tooltip = "",
    .unit = "%",
    .scalePoints = nullptr,
    .init = 50.0,
    .min = 0.0,
    .max = 100.0,
    .step = 0.1,
    .accentcolor = 0,
    .scalePointCount = 0,
    .isBoolean = false,
    .isEasy = false,
    .isEnumerator = false,
    .isDynamic = false,
    .isInteger = false,
    .isLogarithmic = false,
    .isOutput = false,
    .isTrigger = false,
};
#endif

// --------------------------------------------------------------------------------------------------------------------

inline void initCommonParameterValuesToDefault(float values[kCommonParameterCount])
{
    for (uint32_t i = 0; i < kCommonParameterCount; ++i)
    {
        switch (static_cast<CommonParameters>(i))
        {
        case kCommonParameterBypass:
        case kCommonParameterReset:
            values[i] = 0.f;
            break;
       #if LIBREAUDIO_WANT_DRYWET
        case kCommonParameterDryWet:
            values[i] = kCommonDryWetParameter.init;
       #endif
            break;
        case kCommonParameterCount:
            break;
        }
    }
}

inline constexpr const LibreAudioParameter _kFallback = {};

[[nodiscard]] inline constexpr const LibreAudioParameter& getParameter(const uint32_t index) noexcept
{
    return
       #if LIBREAUDIO_WANT_EXTRA_PROCESSOR
        index >= kParametersExtraStart ? extra::kParameters[index - kParametersExtraStart] :
       #endif
        index >= kParametersMainStart ? kFaustParameters[index - kParametersMainStart] :
       #ifdef LIBREAUDIO_PLUGINS_DESKTOP
        index >= kParametersOutputStart ? common_output::kFaustParameters[index - kParametersOutputStart + kCommonIOParameters] :
        index >= kParametersInputStart ? common_input::kFaustParameters[index - kParametersInputStart] :
       #endif
       #if LIBREAUDIO_WANT_DRYWET
        index == kCommonParameterDryWet ? kCommonDryWetParameter :
       #endif
        _kFallback;
}

[[nodiscard]] inline constexpr const char* getParameterSymbol(const uint32_t index) noexcept
{
    return getParameter(index).symbol;
}

// --------------------------------------------------------------------------------------------------------------------

/*
template<const LibreAudioParameter& param>
[[nodiscard]] inline constexpr float invlogscale(const float value) noexcept
{
    const float b = std::log(param.max / param.min) / (param.max - param.min);
    const float a = param.max / std::exp(param.max * b);
    return std::log(value / a) / b;
}

template<const LibreAudioParameter& param>
[[nodiscard]] inline constexpr float getNormalizedValue(const float value) noexcept
{
    return value >= param.max ? 1.f
        : value <= param.min ? 0.f
        : ((param.isLogarithmic ? invlogscale<param>(value) : value) - param.min) / (param.max - param.min);
}
*/

// --------------------------------------------------------------------------------------------------------------------

[[nodiscard]] inline constexpr bool isParameterOutputOrTrigger(const uint32_t index) noexcept
{
    return isParameterOutputOrTrigger(getParameter(index));
}

// --------------------------------------------------------------------------------------------------------------------

END_NAMESPACE_DISTRHO
