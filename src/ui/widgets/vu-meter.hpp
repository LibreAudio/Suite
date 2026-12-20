// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "../_lab/button.hpp"
#include "../_lab/metrics.hpp"

#include "../reference.hpp"

#include "LibreAudioParameters.hpp"
#include "LibreAudioUtils.hpp"

#include <functional>

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

template<class R>
struct VUMeterMetrics : LabMetrics<R> {
    using LabMetrics<R>::LabMetrics;

    const LabMetricsFontAndSize<R, typename R::Arc> arc { *this };
    const LabMetricsFontSize<R, typename R::Name> name { *this };
};

// --------------------------------------------------------------------------------------------------------------------

template<FaustParameterIndex kParameterIndex>
static constexpr const Color& accentColor() noexcept
{
    switch (kFaustParameters[kParameterIndex].accentcolor)
    {
    case 0: return Reference::Colors::acc1;
    case 1: return Reference::Colors::acc2;
    case 2: return Reference::Colors::acc3;
    case 3: return Reference::Colors::acc4;
    case 4: return Reference::Colors::acc5;
    case 5: return Reference::Colors::acc6;
    }

    return Reference::Colors::acc1;
}

template<FaustParameterIndex kParameterIndex, const Color& kAccentColor = accentColor<kParameterIndex>()>
class VUMeterWidget : public LabReferenceWidget<Reference::Widgets::VUMeter<kAccentColor>>
{
    static constexpr const LibreAudioParameter kParameter = kFaustParameters[kParameterIndex];
    static_assert(kParameter.isOutput, "vu-meter parameter must be output");

    static constexpr const float kArcAngle = 30.f;
    static constexpr const float kArcAngleRad = deg2rad(30.f);

public:
    using R = Reference::Widgets::VUMeter<kAccentColor>;
    using BaseWidget = LabReferenceWidget<R>;

    explicit VUMeterWidget(LabWidget* const parent)
        : BaseWidget(parent)
    {
        BaseWidget::updateSize(false);
    }

private:
    [[nodiscard]] static constexpr float getNormalizedValue(const float value) noexcept
    {
        return kParameter.isLogarithmic
            ? linear2exp3((value - kParameter.min) / (kParameter.max - kParameter.min))
            : (value - kParameter.min) / (kParameter.max - kParameter.min);
    }

    [[nodiscard]] float getNormalizedValue() const noexcept
    {
        const float value = this->fInterface->getParameterValue(kParametersMainStart + kParameterIndex);
        return getNormalizedValue(value);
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

        // std::function<Point<float>(float, float, float*)>
        const auto pointAt = [=](const float value, const float r, float* anglePtr = nullptr)
        {
            const float angle = -kArcAngleRad + extraRad + value * ((kArcAngleRad - value * extraRad) * 2);
            if (anglePtr != nullptr)
                *anglePtr = angle;
            return Point<float>(cx + std::sin(angle) * r, cy - std::cos(angle) * r);
        };

        // ------------------------------------------------------------------------------------------------------------
        // arc

        // same color for entire arc, ticks and font
        BaseWidget::fillColor(R::Arc::color);
        BaseWidget::strokeColor(R::Arc::color);

        // main arc, square-shaped
        BaseWidget::beginPath();
        BaseWidget::arc(cx, cy, radius, deg2rad(-120.f) + extraRad, deg2rad(-60.f) - extraRad, BaseWidget::CW);
        BaseWidget::lineCap(BaseWidget::SQUARE);
        BaseWidget::strokeWidth(1.5f * m.arc.width);
        BaseWidget::stroke();

        // everything else is rounded
        BaseWidget::lineCap(BaseWidget::ROUND);
        BaseWidget::strokeWidth(m.arc.width);

        // side ticks
        BaseWidget::beginPath();
        BaseWidget::moveTo(pointAt(0.f, radius - m.arc.height));
        BaseWidget::lineTo(pointAt(0.f, radius));
        BaseWidget::stroke();

        BaseWidget::beginPath();
        BaseWidget::moveTo(pointAt(1.f, radius));
        BaseWidget::lineTo(pointAt(1.f, radius - m.arc.height));
        BaseWidget::stroke();

        // only support known ticks
        if constexpr (d_isEqual(kParameter.min, -20.f) && d_isEqual(kParameter.max, 3.f))
        {
            char strbuf[24];
            Point<float> p;
            float angle;

            for (float v : { -10.f, -7.f, -5.f, -3.f, -2.f, -1.f, 1.f, 2.f })
            {
                v = getNormalizedValue(v);

                BaseWidget::beginPath();
                BaseWidget::moveTo(pointAt(v, radius, &angle));
                BaseWidget::lineTo(pointAt(v, radius - m.arc.height));
                BaseWidget::stroke();
            }

            // bigger tick for 0
            const float v0 = getNormalizedValue(0.f);
            p = pointAt(v0, radius, &angle);
            BaseWidget::beginPath();
            BaseWidget::moveTo(pointAt(v0, radius));
            BaseWidget::lineTo(pointAt(v0, radius - m.arc.height * 2.f));
            BaseWidget::stroke();

            // tick-value labels
            BaseWidget::fontFace("regular");
            BaseWidget::fontSize(m.arc.fontSize);
            BaseWidget::textLetterSpacing(m.arc.letterSpacing);

            BaseWidget::save();
            BaseWidget::beginPath();
            BaseWidget::translate(p.getX(), p.getY());
            BaseWidget::rotate(angle);
            BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
            BaseWidget::text(0, 0, "0", nullptr);
            BaseWidget::restore();

            for (float v : { -10.f, -5.f, -2.f, 2.f })
            {
                std::snprintf(strbuf, sizeof(strbuf), "%c%d ", v < 0.f ? '-' : '+', std::abs(static_cast<int>(v)));
                v = getNormalizedValue(v);
                p = pointAt(v, radius, &angle);

                BaseWidget::save();
                BaseWidget::beginPath();
                BaseWidget::translate(p.getX(), p.getY());
                BaseWidget::rotate(angle);
                BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
                BaseWidget::text(0, 0, strbuf, nullptr);
                BaseWidget::restore();
            }
        }

        else if constexpr (d_isEqual(kParameter.min, 0.f) && d_isEqual(kParameter.max, 100.f))
        {
            char strbuf[24];
            Point<float> p;
            float angle;

            BaseWidget::fontFace("regular");
            BaseWidget::fontSize(m.arc.fontSize);
            BaseWidget::textLetterSpacing(m.arc.letterSpacing);

            for (int v : { 25, 50, 75 })
            {
                const float vf = getNormalizedValue(v);
                std::snprintf(strbuf, sizeof(strbuf), "%d%%", v);
                p = pointAt(vf, radius, &angle);

                BaseWidget::beginPath();
                BaseWidget::moveTo(p);
                BaseWidget::lineTo(pointAt(vf, radius - m.arc.height));
                BaseWidget::stroke();

                BaseWidget::save();
                BaseWidget::beginPath();
                BaseWidget::translate(p.getX(), p.getY());
                BaseWidget::rotate(angle);
                BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
                BaseWidget::text(0, 0, strbuf, nullptr);
                BaseWidget::restore();
            }
        }

        // ------------------------------------------------------------------------------------------------------------
        // name (bounds)

        Rectangle<float> bounds;

        BaseWidget::beginPath();
        BaseWidget::fontFace("regular");
        BaseWidget::fontSize(m.name.fontSize);
        BaseWidget::textLetterSpacing(m.name.letterSpacing);
        BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
        BaseWidget::textBounds(halfwidth, m.height - margin, kParameter.name, nullptr, bounds);

        // ------------------------------------------------------------------------------------------------------------
        // needle

        {
            const float normalizedValue = getNormalizedValue();

            BaseWidget::beginPath();
            BaseWidget::moveTo(pointAt(normalizedValue, radius - bounds.getY() + bounds.getHeight()));
            BaseWidget::lineTo(pointAt(normalizedValue, radius + margin * 0.5f));
            BaseWidget::strokeColor(R::color);
            BaseWidget::strokeWidth(m.arc.width);
            BaseWidget::stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // name

        BaseWidget::beginPath();
        BaseWidget::fillColor(R::Name::color);
        BaseWidget::text(halfwidth, m.height - margin, kParameter.name, nullptr);
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
