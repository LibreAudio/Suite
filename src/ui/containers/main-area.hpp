// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "central-area.hpp"
#include "../widgets/io-meter.hpp"

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

template<class CentralAreaWidget = CentralAreaWidget<>>
class MainAreaContainerWidget : public LabReferenceContainerWidget<Reference::MainArea, Horizontal>
{
    using BaseWidget = LabReferenceContainerWidget<Reference::MainArea, Horizontal>;
    using BaseWidget::BaseWidget;

public:
    using CentralArea = CentralAreaWidget;

    [[nodiscard]] Point<int> getCentralAreaAbsolutePos() const noexcept
    {
        return fCentralArea->getAbsolutePos();
    }

    [[nodiscard]] Size<uint> getCentralAreaSize() const noexcept
    {
        return fCentralArea->getSize();
    }

    [[nodiscard]] float getCentralAreaBorderRadius() const noexcept
    {
        return fCentralArea->getBorderRadius();
    }

    const std::shared_ptr<CentralAreaWidget> getCentralAreaWidget() const noexcept
    {
        return fCentralArea;
    }

private:
    const std::shared_ptr<LabWidget> fInputMeter = addWidget<GainMeterWidget<Input>>();
    const std::shared_ptr<CentralAreaWidget> fCentralArea = addWidget<CentralAreaWidget, Expanding>();
    const std::shared_ptr<LabWidget> fOutputMeter = addWidget<GainMeterWidget<Output>>();
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
