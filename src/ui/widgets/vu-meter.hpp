// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "../_lab/button.hpp"
#include "../_lab/metrics.hpp"

#include "../reference.hpp"

#include "LibreAudioParameters.hpp"

#include <functional>

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

template<class R>
struct VUMeterMetrics : LabMetrics<R> {
    using LabMetrics<R>::LabMetrics;

    const LabMetricsWidth<R, typename R::Arc> arc { *this };
    const LabMetricsFontSize<R, typename R::Name> name { *this };
};

// --------------------------------------------------------------------------------------------------------------------

template<FaustParameterIndex kParameterIndex>
class VUMeterWidget : public LabReferenceWidget<Reference::Widgets::VUMeter<>>
{
    static constexpr const LibreAudioParameter kParameter = kFaustParameters[kParameterIndex];
    static_assert(kParameter.isOutput, "vu-meter parameter must be output");

    static constexpr const float kArcAngle = 30.f;
    static constexpr const float kArcAngleRad = deg2rad(30.f);

public:
    using R = Reference::Widgets::VUMeter<>;
    using BaseWidget = LabReferenceWidget<R>;

    explicit VUMeterWidget(LabWidget* const parent)
        : BaseWidget(parent)
    {
        BaseWidget::updateSize(false);
    }

private:
    [[nodiscard]] static constexpr float getNormalizedValue(const float value) noexcept
    {
        return linear2exp3((value - kParameter.min) / (kParameter.max - kParameter.min));
    }

    [[nodiscard]] float getNormalizedValue() const noexcept
    {
        const float value = fInterface->getParameterValue(kParametersMainStart + kParameterIndex);
        return ::getNormalizedValue<kParameter>(value);
    }

    void onNanoDisplay() final
    {
        BaseWidget::onNanoDisplay();

        const VUMeterMetrics<R> m { this };

        const float halfwidth = m.width * 0.5f;
        const float margin = m.border + m.margin;
        const float radius = m.width - margin * 2;

        const float cx = halfwidth;
        const float cy = m.width;
        const float extraRad = ((m.width / m.height) / (100.f / R::height) - 1.f) * 0.1f;

        const std::function<Point<float>(float, float)> pointAt = [=](const float value, const float r) {
            const float angle = -kArcAngleRad + extraRad + value * ((kArcAngleRad - value * extraRad) * 2);
            return Point<float>(cx + std::sin(angle) * r, cy - std::cos(angle) * r);
        };

        // ------------------------------------------------------------------------------------------------------------
        // arc

        // same color for entire arc, ticks and font
        fillColor(R::Arc::color);
        strokeColor(R::Arc::color);

        // main arc, square-shaped
        beginPath();
        arc(cx, cy, radius, degToRad(-120.f) + extraRad, degToRad(-60.f) - extraRad, CW);
        lineCap(SQUARE);
        strokeWidth(1.5f * m.s);
        stroke();

        // everything else is rounded, minimum stroke width
        lineCap(ROUND);
        strokeWidth(m.s);

        // side ticks
        beginPath();
        moveTo(pointAt(0.f, radius - m.arc.width));
        lineTo(pointAt(0.f, radius));
        stroke();

        beginPath();
        moveTo(pointAt(1.f, radius));
        lineTo(pointAt(1.f, radius - m.arc.width));
        stroke();

        // only support known ticks
        if constexpr (d_isEqual(kParameter.min, -20.f) && d_isEqual(kParameter.max, 3.f))
        {
            for (float v : { -10.f, -7.f, -5.f, -3.f, -2.f, -1.f, 1.f, 2.f })
            {
                v = getNormalizedValue(v);
                beginPath();
                moveTo(pointAt(v, radius));
                lineTo(pointAt(v, radius - m.arc.width));
                stroke();
            }

            // bigger tick for 0
            const float v = getNormalizedValue(0.f);
            beginPath();
            moveTo(pointAt(v, radius));
            lineTo(pointAt(v, radius - m.arc.width * 2.f));
            stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // name (bounds)

        Rectangle<float> bounds;

        beginPath();
        fontFace("regular");
        fontSize(m.name.fontSize);
        textLetterSpacing(m.name.letterSpacing);
        textAlign(ALIGN_CENTER | ALIGN_BOTTOM);
        textBounds(halfwidth, m.height - margin, kParameter.name, nullptr, bounds);

        // ------------------------------------------------------------------------------------------------------------
        // needle

        {
            const float normalizedValue = getNormalizedValue();

            beginPath();
            moveTo(pointAt(normalizedValue, radius - bounds.getY() + bounds.getHeight()));
            lineTo(pointAt(normalizedValue, radius + m.arc.width));
            strokeColor(R::color);
            strokeWidth(m.s);
            stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // name

        beginPath();
        fillColor(R::Name::color);
        text(halfwidth, m.height - margin, kParameter.name, nullptr);
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
