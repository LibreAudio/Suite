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
    static constexpr const uint margin = 1;
};

class GlassWidget final : public LabReferenceWidget<GlassReference>
{
    using R = GlassReference;
    using BaseWidget = LabReferenceWidget<R>;
    using BaseWidget::BaseWidget;

    static_assert(R::width == 0, "grid must have 0 width, size is adjusted by its parent");
    static_assert(R::height == 0, "grid must have 0 height, size is adjusted by its parent");

public:
    [[nodiscard]] Rectangle<uint> getArea() const noexcept
    {
        const LabMetrics<R> m { this };

        const uint width = getWidth();
        const uint height = getHeight();
        const uint size = std::min(width, height);
        const uint margin = m.border + m.margin;

        return Rectangle<uint>(margin + width > size ? (width - size) / 2 : 0,
                               margin + height > size ? (height - size) / 2 : 0,
                               size - margin * 2,
                               size - margin * 2);
    }

private:
    void onNanoDisplay() final
    {
        const LabMetrics<R> m { this };

        const float size = std::min(m.width, m.height);

        save();
        translate((m.width - size) * 0.5f, (m.height - size) * 0.5f);

        // vertical strip
        beginPath();
        moveTo(size * 0.6f, 0.f);
        lineTo(size * 0.7f, 0.f);
        lineTo(size * 0.55f, size);
        lineTo(size * 0.45f, size);
        closePath();
        fillPaint(linearGradient(0, 0, 0, size, Color(1.f, 1.f, 1.f, 0.015f), Color(1.f, 1.f, 1.f, 0.005f)));
        fill();

        // top-area
        beginPath();
        moveTo(m.borderRadius, 0);
        arcTo(0, 0, 0, m.borderRadius, m.borderRadius);
        lineTo(0, size * 0.45f);
        quadTo(size * 0.4f, size * 0.25f, size, size * 0.26f);
        lineTo(size, m.borderRadius);
        arcTo(size, 0, size - m.borderRadius, 0, m.borderRadius);
        closePath();
        fillPaint(linearGradient(0, 0, 0, size * 0.45f, Color(1.f, 1.f, 1.f, 0.09f), Color(1.f, 1.f, 1.f, 0.015f)));
        fill();

        // draw border
        beginPath();
        borderRoundedRect(0.f, 0.f, size, size, m.border, m.borderRadius);
        strokePaint(linearGradient(0, 0, 0, size, Color(1.f, 1.f, 1.f, 0.22f), Color(1.f, 1.f, 1.f, 0.022f)));
        strokeWidth(m.border);
        stroke();

        // border-top highlight
        const float cy = m.border * 1.f;
        beginPath();
        moveTo(m.borderRadius, cy);
        lineTo(size - m.borderRadius * 2, cy);
        strokePaint(radialGradient(size * 0.5f, cy, size * 0.125f, size * 0.5f, Color(1.f, 1.f, 1.f, 0.3f), Color(1.f, 1.f, 1.f, 0.f)));
        strokeWidth(m.border);
        stroke();

        restore();
    }

    // void updateSize(const bool updateChildren) final
    // {
    //     setWidth(getHeight());
    // }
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
