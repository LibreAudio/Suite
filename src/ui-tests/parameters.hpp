// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "LibreAudioParameter.hpp"

#include <array>
#include <cstdint>

enum FaustParameterIndex : uint16_t {
    kFaustParameterTestBoolean,
    kFaustParameterTestInteger,
    kFaustParameterTestFloat,
    kFaustParameterGainReduction,
    kFaustParameterCount
};

inline constexpr const std::array<LibreAudioParameter, kFaustParameterCount> kFaustParameters = {
{
    // kFaustParameterTestBoolean
    {
        .bracket = "",
        .label = "",
        .shortlabel = "",
        .name = "Boolean",
        .symbol = "boolean",
        .tooltip = "",
        .unit = "",
        .scalePoints = nullptr,
        .init = 0.0,
        .min = 0.0,
        .max = 1.0,
        .step = 1.0,
        .accentcolor = 0,
        .scalePointCount = 0,
        .isBoolean = true,
        .isEasy = false,
        .isEnumerator = false,
        .isDynamic = false,
        .isInteger = false,
        .isLogarithmic = false,
        .isOutput = false,
        .isTrigger = false,
    },
    // kFaustParameterTestBoolean
    {
        .bracket = "",
        .label = "",
        .shortlabel = "",
        .name = "Integer",
        .symbol = "integer",
        .tooltip = "",
        .unit = "",
        .scalePoints = nullptr,
        .init = 0.0,
        .min = 0.0,
        .max = 10.0,
        .step = 1.0,
        .accentcolor = 0,
        .scalePointCount = 0,
        .isBoolean = false,
        .isEasy = false,
        .isEnumerator = false,
        .isDynamic = false,
        .isInteger = true,
        .isLogarithmic = false,
        .isOutput = false,
        .isTrigger = false,
    },
    // kFaustParameterTestFloat
    {
        .bracket = "",
        .label = "",
        .shortlabel = "",
        .name = "Float",
        .symbol = "float",
        .tooltip = "",
        .unit = "",
        .scalePoints = nullptr,
        .init = 0.0,
        .min = 0.0,
        .max = 1.0,
        .step = 0.01,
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
    },
    // kFaustParameterGainReduction
    {
        .bracket = "",
        .label = "",
        .shortlabel = "",
        .name = "Gain Reduct.",
        .symbol = "GainReduction",
        .tooltip = "",
        .unit = "dB",
        .scalePoints = nullptr,
        .init = 0.0,
        .min = -20.0,
        .max = 3.0,
        .step = 0.01,
        .accentcolor = 0,
        .scalePointCount = 0,
        .isBoolean = false,
        .isEasy = false,
        .isEnumerator = false,
        .isDynamic = false,
        .isInteger = false,
        .isLogarithmic = false,
        .isOutput = true,
        .isTrigger = false,
    },
}};
