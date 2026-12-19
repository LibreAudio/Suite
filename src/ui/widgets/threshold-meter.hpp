// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "../_lab/parameter.hpp"

#include "../reference.hpp"

#include "LibreAudioParameters.hpp"

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

template<class R>
struct ThresholdMeterMetrics : LabMetrics<R> {
    using LabMetrics<R>::LabMetrics;

    const LabMetricsBorder<R, typename R::Meter> meter { *this };
    const LabMetricsWidth<R, typename R::Slider> slider { *this };
    const LabMetricsHeight<R, typename R::Tick> tick { *this };
    const LabMetricsWidth<R, typename R::Track> track { *this };
};

// --------------------------------------------------------------------------------------------------------------------

inline constexpr const char kEmptyText[] = {};

template<class R,
         class BaseWidget,
         FaustParameterIndex kLeftMeterIndex,
         FaustParameterIndex kRightMeterIndex,
         const char kTitle[] = kEmptyText,
         FaustParameterIndex kMidSideIndex = kFaustParameterCount>
class ThresholdMeterBaseWidget : public BaseWidget,
                                 private std::conditional_t<std::is_base_of_v<IdleCallback, BaseWidget>, Unused, IdleCallback>
{
public:
    explicit ThresholdMeterBaseWidget(LabWidget* const parent)
        : BaseWidget(parent)
    {
        if constexpr (! std::is_base_of_v<IdleCallback, BaseWidget>)
            BaseWidget::addIdleCallback(this);
    }

    explicit ThresholdMeterBaseWidget(LabWidget* const parent, const uint32_t id)
        : BaseWidget(parent, id) {}

protected:
    static constexpr const LibreAudioParameter& kParameterMeterL = kFaustParameters[kLeftMeterIndex];
    static constexpr const LibreAudioParameter& kParameterMeterR = kFaustParameters[kRightMeterIndex];

    static constexpr const bool kHasLabels = d_isNotZero(R::fontSize);
    static constexpr const bool kIsGR = kParameterMeterL.min < 0.f
        && kParameterMeterL.max >= 0.f
        && kParameterMeterL.symbol[0] == 'g'
        && kParameterMeterL.symbol[1] == 'r';
    static constexpr const float kTickStep = (kParameterMeterL.max - kParameterMeterL.min) > 24.f ? 12.f : 3.f;
    static constexpr const float kNullValue = kIsGR ? 0.f : kParameterMeterL.min;

    static_assert(kParameterMeterL.max == kParameterMeterR.max, "meter L vs R max mismatch");
    static_assert(kParameterMeterL.min == kParameterMeterR.min, "meter L vs R min mismatch");

    void idleCallback() override
    {
        if (const float valueL = std::clamp(this->fInterface->getParameterValue(kParametersMainStart + kLeftMeterIndex),
                                            kParameterMeterL.min,
                                            kParameterMeterL.max); d_isNotEqual(fMeterValueL, valueL))
        {
            fMeterValueL = valueL;
            BaseWidget::repaint();
        }

        if (const float valueR = std::clamp(this->fInterface->getParameterValue(kParametersMainStart + kRightMeterIndex),
                                            kParameterMeterR.min,
                                            kParameterMeterR.max); d_isNotEqual(fMeterValueR, valueR))
        {
            fMeterValueR = valueR;
            BaseWidget::repaint();
        }

        if constexpr (kMidSideIndex != kFaustParameterCount)
        {
            if (const bool midSide = d_isNotZero(this->fInterface->getParameterValue(kParametersMainStart + kMidSideIndex));
                fMidSideActive != midSide)
            {
                fMidSideActive = midSide;
                BaseWidget::repaint();
            }
        }

        if constexpr (std::is_base_of_v<IdleCallback, BaseWidget>)
            BaseWidget::idleCallback();
    }

    void updateSize(const bool updateChildren) override
    {
        BaseWidget::template updateReferenceSize<R>();
        BaseWidget::updateSize(updateChildren);
    }

private:
    float fMeterValueL = kParameterMeterL.min;
    float fMeterValueR = kParameterMeterR.min;
    std::conditional_t<kMidSideIndex != kFaustParameterCount, bool, Unused> fMidSideActive = {};

    [[nodiscard]] float meterLevelToHeight(const float db, const float height) noexcept
    {
        const float normalized = 1.f - d_clamp((db - kParameterMeterL.min) / (kParameterMeterL.max - kParameterMeterL.min), 0.f, 1.f);
        // const float normalized = 1.f - d_clamp(std::pow(10.f, db * 0.05f), 0.f, 1.f);
        return d_roundToIntPositive(height * normalized);
    }

    void onNanoDisplay() final
    {
        const ThresholdMeterMetrics<R> m { this };

        const float mw = (m.border + m.margin + m.track.width) * 2;
        const float mh = m.height - (m.border + m.margin) * 2 - (kHasLabels ? m.fontSize * 3 : 0);
        const float mx = kHasLabels ? (m.width - mw) * 0.5f : m.width - mw - m.border - m.margin;
        const float my = (m.height - mh) * 0.5f;

        const float tx = mx + m.meter.border;
        const float ty = my + m.meter.border;
        const float tw1 = m.track.width - 1.5f * this->fScaleFactor;
        const float tw2 = mw - m.meter.border * 2;
        const float th = mh - m.meter.border * 2;

        char label[16];

        // ------------------------------------------------------------------------------------------------------------
        // draw background

        BaseWidget::template drawReferenceBackground<R>();

        // ------------------------------------------------------------------------------------------------------------
        // meter area

        // background
        BaseWidget::beginPath();

        if constexpr (R::Meter::borderRadius != 0)
            BaseWidget::roundedRect(mx, my, mw, mh, m.meter.borderRadius);
        else
            BaseWidget::rect(mx, my, mw, mh);

        BaseWidget::fillColor(R::Meter::backgroundColor);
        BaseWidget::fill();

        // meter tracks
        BaseWidget::beginPath();

        if constexpr (R::Meter::borderRadius != 0)
            BaseWidget::roundedRect(tx, ty, tw2, th, m.meter.borderRadius);
        else
            BaseWidget::rect(tx, ty, tw2, th);

        if (d_isNotEqual(fMeterValueL, kNullValue))
        {
            float ly, vh;

            if constexpr (kIsGR)
            {
                const float cy = meterLevelToHeight(0, th);

                if (fMeterValueL > 0.f)
                {
                    vh = d_roundToIntPositive(cy * fMeterValueL / kParameterMeterL.max);
                    ly = ty + cy - vh;
                }
                else
                {
                    vh = d_roundToIntPositive((th - cy) * (fMeterValueL / kParameterMeterL.min));
                    ly = ty + cy;
                }
            }
            else
            {
                const float vy = meterLevelToHeight(fMeterValueL, th);
                vh = th - vy;
                ly = ty + vy;
            }

            BaseWidget::save();
            BaseWidget::scissor(tx, ly, tw1, vh);
            BaseWidget::fillPaint(BaseWidget::linearGradient(0, ly, 0, ly + vh, R::Track::colorGradientStart, R::Track::colorGradientStop));
            BaseWidget::fill();
            BaseWidget::restore();
        }

        if (d_isNotEqual(fMeterValueR, kNullValue))
        {
            float ly, vh;

            if constexpr (kIsGR)
            {
                const float cy = meterLevelToHeight(0, th);

                if (fMeterValueR > 0.f)
                {
                    vh = d_roundToIntPositive(cy * fMeterValueR / kParameterMeterR.max);
                    ly = ty + cy - vh;
                }
                else
                {
                    vh = d_roundToIntPositive((th - cy) * (fMeterValueR / kParameterMeterR.min));
                    ly = ty + cy;
                }
            }
            else
            {
                const float vy = meterLevelToHeight(fMeterValueR, th);
                vh = th - vy;
                ly = ty + vy;
            }

            BaseWidget::save();
            BaseWidget::scissor(tx + tw2 - tw1, ly, tw1, vh);
            BaseWidget::fillPaint(BaseWidget::linearGradient(0, ly, 0, ly + vh, R::Track::colorGradientStart, R::Track::colorGradientStop));
            BaseWidget::fill();
            BaseWidget::restore();
        }

        // ------------------------------------------------------------------------------------------------------------
        // slider

        if constexpr (std::is_base_of_v<KnobEventHandler, BaseWidget>)
        {
            const float slx = kHasLabels ? mx + mw + m.padding : mx - m.slider.width - m.padding;
            const float sly = ty + meterLevelToHeight(BaseWidget::getValue(), th);

            // triangle
            BaseWidget::beginPath();
            if constexpr (kHasLabels)
            {
                BaseWidget::moveTo(slx, sly);
                BaseWidget::lineTo(slx + m.slider.width, sly - m.slider.width * 0.5f);
                BaseWidget::lineTo(slx + m.slider.width, sly + m.slider.width * 0.5f);
            }
            else
            {
                BaseWidget::moveTo(slx, sly - (m.slider.width - m.padding) * 0.5f);
                BaseWidget::lineTo(slx + m.slider.width - m.padding, sly);
                BaseWidget::lineTo(slx, sly + (m.slider.width - m.padding) * 0.5f);
            }
            BaseWidget::closePath();
            BaseWidget::fillColor(R::Slider::color);
            BaseWidget::fill();

            // line
            BaseWidget::beginPath();
            BaseWidget::moveTo(mx, sly);
            BaseWidget::lineTo(mx + mw, sly);
            BaseWidget::strokeColor(R::Slider::color);
            BaseWidget::strokeWidth(1 * this->fScaleFactor);
            BaseWidget::stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // draw ticks

        if constexpr (kHasLabels)
        {
            BaseWidget::fillColor(R::color);
            BaseWidget::fontFace("mono");
            BaseWidget::fontSize(m.fontSize);
            BaseWidget::textLetterSpacing(m.letterSpacing);
        }

        BaseWidget::strokeColor(R::Tick::color);
        BaseWidget::strokeWidth(m.tick.height);

        [[maybe_unused]] bool isFirst = true;
        for (float tick = kParameterMeterL.min; tick <= kParameterMeterL.max; tick += kTickStep)
        {
            const float ly = ty + meterLevelToHeight(tick, th);

            BaseWidget::beginPath();

            if constexpr (kHasLabels)
            {
                if (isFirst)
                    std::snprintf(label,
                                sizeof(label),
                                "%c%d",
                                tick > 0.f ? '+' : '-',
                                std::abs(d_roundToInt(tick)));
                else if (d_isZero(tick))
                    std::strncpy(label, "0", sizeof(label));
                else
                    std::snprintf(label, sizeof(label), "%c%d", tick > 0.f ? '+' : '-', std::abs(d_roundToInt(tick)));
                label[sizeof(label) - 1] = '\0';
                isFirst = false;

                BaseWidget::textAlign(BaseWidget::ALIGN_MIDDLE | BaseWidget::ALIGN_RIGHT);
                BaseWidget::text(mx - m.fontSize * 0.5f, ly, label);
                BaseWidget::fill();
            }

            if (d_isEqual(tick, kParameterMeterL.min) || d_isEqual(tick, kParameterMeterL.max))
                continue;

            BaseWidget::moveTo(tx, ly);
            BaseWidget::lineTo(tx + tw2, ly);
            BaseWidget::stroke();
        }

        // ------------------------------------------------------------------------------------------------------------
        // labels

        if constexpr (kHasLabels)
        {
            const char* label1 = "L";
            const char* label2 = "R";

            BaseWidget::beginPath();

            BaseWidget::fontFace("regular");
            BaseWidget::textAlign(BaseWidget::ALIGN_TOP | BaseWidget::ALIGN_CENTER);
            BaseWidget::text(m.width * 0.5f, m.border + m.margin, kTitle);
            BaseWidget::fill();

            BaseWidget::textAlign(BaseWidget::ALIGN_BOTTOM | BaseWidget::ALIGN_CENTER);
            if constexpr (kMidSideIndex != kFaustParameterCount)
            {
                if (fMidSideActive)
                {
                    label1 = "M";
                    label2 = "S";
                }
            }
            BaseWidget::text(m.width * 0.5f - mw * 0.25f, m.height - m.border - m.margin, label1);
            BaseWidget::fill();
            BaseWidget::text(m.width * 0.5f + mw * 0.25f, m.height - m.border - m.margin, label2);
            BaseWidget::fill();
        }

        // ------------------------------------------------------------------------------------------------------------
        // draw border

        BaseWidget::beginPath();

        if constexpr (R::Meter::borderRadius != 0)
            BaseWidget::roundedRect(mx, my, mw, mh, m.meter.borderRadius);
        else
            BaseWidget::rect(mx, my, mw, mh);

        // inset shading
        // FIXME define sizes elsewhere
        BaseWidget::fillPaint(BaseWidget::linearGradient(0, my, 0, my + 4 * BaseWidget::fScaleFactor, R::Meter::insetShadingColor, Reference::Colors::transparent));
        BaseWidget::fill();

        // border
        if constexpr (R::Meter::border != 0)
        {
            BaseWidget::strokeColor(R::backgroundColor);
            BaseWidget::strokeWidth(m.meter.border * 0.5f);
            BaseWidget::stroke();
        }

        BaseWidget::template drawReferenceBorder<R>();
    }
};

// --------------------------------------------------------------------------------------------------------------------

template<FaustParameterIndex kLeftMeterIndex,
         FaustParameterIndex kRightMeterIndex,
         class R = Reference::Widgets::ThresholdMeter<>,
         const char kTitle[] = kEmptyText,
         FaustParameterIndex kMidSideIndex = kFaustParameterCount>
class MeterWidget final : public ThresholdMeterBaseWidget<R, LabWidget, kLeftMeterIndex, kRightMeterIndex, kTitle, kMidSideIndex>
{
    using BaseWidget = ThresholdMeterBaseWidget<R, LabWidget, kLeftMeterIndex, kRightMeterIndex, kTitle, kMidSideIndex>;

public:
    MeterWidget(LabWidget* const parent)
        : BaseWidget(parent)
    {
        BaseWidget::setId(kParametersMainStart + kLeftMeterIndex);
        BaseWidget::setName(BaseWidget::kParameterMeterL.name);
        BaseWidget::updateSize(false);
    }
};

// --------------------------------------------------------------------------------------------------------------------

template<FaustParameterIndex kParameterIndex,
         FaustParameterIndex kLeftMeterIndex,
         FaustParameterIndex kRightMeterIndex,
         class R = Reference::Widgets::ThresholdMeter<>,
         const char kTitle[] = kEmptyText,
         FaustParameterIndex kMidSideIndex = kFaustParameterCount>
class ThresholdMeterWidget final : public ThresholdMeterBaseWidget<R, LabParameterWidget, kLeftMeterIndex, kRightMeterIndex, kTitle, kMidSideIndex>
{
    using BaseWidget = ThresholdMeterBaseWidget<R, LabParameterWidget, kLeftMeterIndex, kRightMeterIndex, kTitle, kMidSideIndex>;

    static constexpr const LibreAudioParameter& kParameterSlider = kFaustParameters[kParameterIndex];

    static_assert(kParameterSlider.max <= BaseWidget::kParameterMeterL.max, "gain vs meter max mismatch");
    static_assert(kParameterSlider.min >= BaseWidget::kParameterMeterL.min, "gain vs meter min mismatch");

public:
    ThresholdMeterWidget(LabWidget* const parent)
        : BaseWidget(parent, kParametersMainStart + kParameterIndex)
    {
        BaseWidget::setActiveCursor(R::cursor);
        BaseWidget::setName(kParameterSlider.name);
        BaseWidget::setDefault(kParameterSlider.init);
        BaseWidget::setRange(kParameterSlider.min, kParameterSlider.max);
        BaseWidget::setStep(kParameterSlider.step);
        BaseWidget::setUsingLogScale(kParameterSlider.isLogarithmic);
        BaseWidget::setValue(kParameterSlider.init, false);
        BaseWidget::updateSize(false);
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
