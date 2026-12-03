// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "../_lab/base.hpp"
#include "../_lab/metrics.hpp"

#include "../reference.hpp"

#include "LibreAudioParameters.hpp"
#include "LibreAudioUtils.hpp"

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

class GlassWidget final : public LabReferenceWidget<Reference::Widgets::Grid>,
                          public GraphInterface
{
    using R = Reference::Widgets::Grid;
    using BaseWidget = LabReferenceWidget<R>;

    static_assert(R::width == 0, "grid must have 0 width, size is adjusted by its parent");
    static_assert(R::height == 0, "grid must have 0 height, size is adjusted by its parent");

public:
    explicit GlassWidget(LabWidget* const parent)
        : BaseWidget(parent)
    {
    }

    void setBorderRadius(float) override
    {
    }

    void setRange(float, float, float) override
    {
    }

private:
    void onNanoDisplay() final
    {
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */

START_NAMESPACE_DGL

// --------------------------------------------------------------------------------------------------------------------

template<>
inline constexpr bool isEmptyWidget<LibreAudio::GlassWidget>()
{
    return true;
}

// --------------------------------------------------------------------------------------------------------------------

END_NAMESPACE_DGL
