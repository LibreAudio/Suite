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

struct GlassReference : Reference::Zero {
    static constexpr const uint border = 1;
    static constexpr const uint borderRadius = 5;
};

class GlassWidget final : public LabReferenceWidget<GlassReference>,
                          public LabWidget::FramebufferCallback
{
    using R = GlassReference;
    using BaseWidget = LabReferenceWidget<R>;

    static_assert(R::width == 0, "grid must have 0 width, size is adjusted by its parent");
    static_assert(R::height == 0, "grid must have 0 height, size is adjusted by its parent");

public:
    explicit GlassWidget(LabWidget* const parent)
        : BaseWidget(parent, this)
    {
    }

private:
    void onNanoDisplay() final
    {
        const LabMetrics<R> m { this };

        // vertical strip
        beginPath();
        moveTo(m.width * 0.6f, 0.f);
        lineTo(m.width * 0.7f, 0.f);
        lineTo(m.width * 0.55f, m.height);
        lineTo(m.width * 0.45f, m.height);
        closePath();
        fillPaint(linearGradient(0, 0, 0, m.height, Color(1.f, 1.f, 1.f, 0.015f), Color(1.f, 1.f, 1.f, 0.005f)));
        fill();

        // top-area
        // TODO draw with arcs instead of relying on framebuffer
        if (const NanoImage fbimg = createImageFromFramebuffer(); fbimg.isValid())
        {
            beginPath();
            roundedRect(m.border, m.border, m.width, m.height, m.borderRadius);
            fillPaint(imagePattern(0, 0, m.width, m.height, 0, fbimg, 1.0f));
            fill();
        }

        // draw border
        beginPath();
        borderRoundedRect(0.f, 0.f, m.width, m.height, m.border, m.borderRadius);
        strokePaint(linearGradient(0, 0, 0, m.height, Color(1.f, 1.f, 1.f, 0.22f), Color(1.f, 1.f, 1.f, 0.045f)));
        strokeWidth(m.border);
        stroke();

        // border-top highlight
        const float cy = m.border * 1.5f;
        beginPath();
        moveTo(m.borderRadius, cy);
        lineTo(m.width - m.borderRadius * 2, cy);
        strokePaint(radialGradient(m.width * 0.5f, cy, m.width * 0.125f, m.width * 0.5f, Color(1.f, 1.f, 1.f, 0.3f), Color(1.f, 1.f, 1.f, 0.f)));
        strokeWidth(m.border);
        stroke();
    }

    void onNanoFramebufferDisplay() final
    {
        const LabMetrics<R> m { this };

        // top-area
        beginPath();
        moveTo(0, 0);
        lineTo(0, m.height * 0.45f);
        quadTo(m.width * 0.4f, m.height * 0.25f, m.width, m.height * 0.26f);
        lineTo(m.width, 0);
        closePath();
        fillPaint(linearGradient(0, 0, 0, m.height * 0.45f, Color(1.f, 1.f, 1.f, 0.09f), Color(1.f, 1.f, 1.f, 0.015f)));
        fill();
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
