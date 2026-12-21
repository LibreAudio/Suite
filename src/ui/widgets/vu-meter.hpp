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
        BaseWidget::setId(kParametersMainStart + kParameterIndex);
        BaseWidget::updateSize(false);
    }

private:
    [[nodiscard]] static constexpr float getNormalizedValue(const float value) noexcept
    {
        return kParameter.isLogarithmic
            ? linear2exp2((value - kParameter.min) / (kParameter.max - kParameter.min))
            : (value - kParameter.min) / (kParameter.max - kParameter.min);
    }

    [[nodiscard]] float getNormalizedValue() const noexcept
    {
        const float value = this->fInterface->getParameterValue(kParametersMainStart + kParameterIndex);
        return getNormalizedValue(value);
    }

    void onNanoDisplay() final
    {
        const VUMeterMetrics<R> m { this };

        const float halfwidth = m.width * 0.5f;
        const float margin = m.border + m.margin * 2;
       #ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
        const float radius = m.width - margin * 2 - m.arc.fontSize;
        #else
        const float radius = m.width - margin * 2 - m.arc.fontSize * 1.5f;
       #endif

        const float cx = halfwidth;
        const float cy = radius + margin * 2;
        const float extraRad = ((m.width / m.height) / (100.f / R::height) - 1.f) * 0.1f;

        // std::function<Point<float>(float, float, float*)>
        const auto pointAt = [=](const float value, const float r, float* anglePtr = nullptr)
        {
            const float angle = -kArcAngleRad + extraRad + value * ((kArcAngleRad - value * extraRad) * 2);
            if (anglePtr != nullptr)
                *anglePtr = angle;
            return Point<float>(cx + std::sin(angle) * r, cy - std::cos(angle) * r);
        };

       #ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
        if (isRenderingWidgetsBackground()) {
       #endif

        BaseWidget::onNanoDisplay();

        // ------------------------------------------------------------------------------------------------------------
        // arc

        // same color for entire arc, ticks and font
        BaseWidget::fillColor(R::Arc::color);
        BaseWidget::strokeColor(R::Arc::color);

        // main arc, square-shaped
        BaseWidget::beginPath();
        BaseWidget::moveTo(pointAt(0.f, radius - m.arc.height * 0.75f));
        BaseWidget::lineTo(pointAt(0.f, radius));
        BaseWidget::arc(cx, cy, radius, deg2rad(-120.f) + extraRad, deg2rad(-60.f) - extraRad, BaseWidget::CW);
        BaseWidget::moveTo(pointAt(1.f, radius));
        BaseWidget::lineTo(pointAt(1.f, radius - m.arc.height * 0.75f));
        BaseWidget::lineCap(BaseWidget::SQUARE);
        BaseWidget::strokeWidth(1.5f * m.arc.width);
        BaseWidget::stroke();

        // everything else is rounded
        BaseWidget::lineCap(BaseWidget::ROUND);
        BaseWidget::strokeWidth(m.arc.width);

        // only support known ticks
        if constexpr (d_isEqual(kParameter.min, -20.f) && d_isEqual(kParameter.max, 3.f))
        {
            char strbuf[24];
            float angle;

            for (float v : {  -9.f,  -3.f, })
            {
                v = getNormalizedValue(v);

                BaseWidget::beginPath();
                BaseWidget::moveTo(pointAt(v, radius, &angle));
                BaseWidget::lineTo(pointAt(v, radius - m.arc.height));
                BaseWidget::stroke();
            }

            // bigger tick for 0
            const float v0 = getNormalizedValue(0.f);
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
            BaseWidget::translate(pointAt(v0, radius + m.border, &angle));
            BaseWidget::rotate(angle);
            BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
            BaseWidget::text(0, 0, "0", nullptr);
            BaseWidget::restore();

            for (float v : { -20.f, -9.f, -3.f, 3.f })
            {
                if (v < 0.f)
                    std::snprintf(strbuf, sizeof(strbuf), "%d ", static_cast<int>(v));
                else
                    std::snprintf(strbuf, sizeof(strbuf), "+%d", static_cast<int>(v));

                v = getNormalizedValue(v);

                BaseWidget::save();
                BaseWidget::beginPath();
                BaseWidget::translate(pointAt(v, radius + m.border, &angle));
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

            // ticks with labels
            BaseWidget::fontFace("regular");
            BaseWidget::fontSize(m.arc.fontSize);
            BaseWidget::textLetterSpacing(m.arc.letterSpacing);

            for (float v : { 0.f, 50.f, 100.f })
            {
                std::snprintf(strbuf, sizeof(strbuf), "%.0f%%", v);
                v = getNormalizedValue(v);
                p = pointAt(v, radius, &angle);

                BaseWidget::beginPath();
                BaseWidget::moveTo(p);
                BaseWidget::lineTo(pointAt(v, radius - m.arc.height));
                BaseWidget::stroke();

                BaseWidget::save();
                BaseWidget::beginPath();
                BaseWidget::translate(p);
                BaseWidget::rotate(angle);
                BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
                BaseWidget::text(0, 0, strbuf, nullptr);
                BaseWidget::restore();
            }
        }

       #ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
        }
       #endif

        // ------------------------------------------------------------------------------------------------------------
        // name (bounds)

        Rectangle<float> bounds;

        if constexpr (d_isNotZero(R::Name::color.alpha))
        {
            BaseWidget::beginPath();
            BaseWidget::fontFace("regular");
            BaseWidget::fontSize(m.name.fontSize);
            BaseWidget::textLetterSpacing(m.name.letterSpacing);
            BaseWidget::textAlign(BaseWidget::ALIGN_CENTER | BaseWidget::ALIGN_BOTTOM);
            BaseWidget::textBounds(halfwidth, m.height - margin, kParameter.name, nullptr, bounds);
        }
        else
        {
            bounds.setY(m.height - margin * 3);
        }

        // ------------------------------------------------------------------------------------------------------------
        // needle

       #ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
        if (isRenderingWidgetsControl()) {
       #endif

        {
            const float normalizedValue = getNormalizedValue();
            const Point<float> p = pointAt(normalizedValue, radius - bounds.getY() + bounds.getHeight() * 0.5f);

            BaseWidget::beginPath();
            BaseWidget::moveTo(p);
            BaseWidget::lineTo(pointAt(normalizedValue, radius + margin * 0.5f));
            BaseWidget::strokePaint(BaseWidget::linearGradient(pointAt(normalizedValue, radius - margin),
                                                               p,
                                                               R::color,
                                                               R::color.withAlpha(0.f)));
            BaseWidget::strokeWidth(m.arc.width);
            BaseWidget::stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // name

        if constexpr (d_isNotZero(R::Name::color.alpha))
        {
            BaseWidget::beginPath();
            BaseWidget::fillColor(R::Name::color);
            BaseWidget::text(halfwidth, m.height - margin, kParameter.name, nullptr);
        }

       #ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
        }
       #endif
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
