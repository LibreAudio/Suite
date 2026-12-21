// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "../_lab/base.hpp"
#include "../_lab/metrics.hpp"

#include "../reference.hpp"

#include "DistrhoPluginInfo.h"

#include <cctype>

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

template<class R = Reference::Widgets::PluginName>
class PluginNameWidget final : public LabReferenceWidget<R>
{
    using BaseWidget = LabReferenceWidget<R>;

    char fName[sizeof(DISTRHO_PLUGIN_NAME) - 3];

public:
    PluginNameWidget(LabWidget* const parent, const uint id = 0)
        : BaseWidget(parent)
    {
        std::memcpy(fName, _constexpr_DISTRHO_PLUGIN_NAME + 3, sizeof(DISTRHO_PLUGIN_NAME) - 3);
        fName[sizeof(DISTRHO_PLUGIN_NAME) - 4] = '\0';

        for (uint i = 0; i < sizeof(DISTRHO_PLUGIN_NAME) - 3; ++i)
            fName[i] = std::toupper(fName[i]);

        BaseWidget::setId(id);
        updateSize(false);
    }

private:
    void onNanoDisplay() final
    {
        const LabMetrics<R> m { this };

        BaseWidget::onNanoDisplay();

        BaseWidget::fillColor(R::color);
        BaseWidget::fontFace("title_regular");
        BaseWidget::fontSize(m.fontSize);
        BaseWidget::textAlign(BaseWidget::ALIGN_LEFT | BaseWidget::ALIGN_MIDDLE);
        BaseWidget::textLetterSpacing(m.letterSpacing);
        BaseWidget::text(0, m.height * 0.5f, fName);
    }

    void updateSize(const bool updateChildren) final
    {
        const LabMetrics<R> m { this };
        const float borderAndMarginSize = (m.border + m.margin) * 2;

        Rectangle<float> bounds;
        BaseWidget::fontSize(m.fontSize);
        BaseWidget::textAlign(BaseWidget::ALIGN_LEFT | BaseWidget::ALIGN_TOP);
        BaseWidget::textLetterSpacing(m.letterSpacing);
        BaseWidget::textBounds(0, 0, fName, nullptr, bounds);
        BaseWidget::setWidth(bounds.getWidth() + borderAndMarginSize);

        BaseWidget::updateSize(updateChildren);
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
