// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "las-resources.h"

#include "../base.hpp"
#include "../reference.hpp"
#include "../widgets/shader.hpp"
#include "../_lab/root.hpp"

#include <list>

START_NAMESPACE_DISTRHO
class LibreAudioBaseUI;
END_NAMESPACE_DISTRHO

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

class RootBaseWidget : public LabReferenceRootWidget<Reference::Window, Vertical>,
                       protected IdleCallback
{
    using BaseWidget = LabReferenceRootWidget<Reference::Window, Vertical>;

public:
    RootBaseWidget(Window& window, LabUIWidgetInterface* const iface)
        : BaseWidget(window, iface)
    {
        createFontFromMemory("regular",
                             FONTS_INTER_18PT_REGULAR_TTF_DATA,
                             FONTS_INTER_18PT_REGULAR_TTF_LEN,
                             false);
        createFontFromMemory("mono",
                             FONTS_SPLINESANSMONO_REGULAR_TTF_DATA,
                             FONTS_SPLINESANSMONO_REGULAR_TTF_LEN,
                             false);
        createFontFromMemory("title_light",
                             FONTS_CHILLAX_LIGHT_TTF_DATA,
                             FONTS_CHILLAX_LIGHT_TTF_LEN,
                             false);
        createFontFromMemory("title_medium",
                             FONTS_CHILLAX_MEDIUM_TTF_DATA,
                             FONTS_CHILLAX_MEDIUM_TTF_LEN,
                             false);
        createFontFromMemory("title_regular",
                             FONTS_CHILLAX_REGULAR_TTF_DATA,
                             FONTS_CHILLAX_REGULAR_TTF_LEN,
                             false);

        addIdleCallback(this);
    }

    void enableShaders(const std::list<std::shared_ptr<ShaderWidgetInterface>>& shaders)
    {
        fShaders = shaders;
        updateSize(false);
    }

protected:
    std::list<std::shared_ptr<ShaderWidgetInterface>> fShaders;

    friend class DISTRHO_NAMESPACE::LibreAudioBaseUI;

    void idleCallback() override
    {
        const Page page = getCurrentPage(fInterface);
        if (fLastPage == page)
            return;
        fLastPage = page;

        updateSize(true);
    }

private:
    Page fLastPage = kPageEasy;
};

// --------------------------------------------------------------------------------------------------------------------

template <class TopBar, class MainArea>
class RootWidget : public RootBaseWidget
{
public:
    using MainAreaWidget = MainArea;

    RootWidget(Window& window, LabUIWidgetInterface* const iface)
        : RootBaseWidget(window, iface) {}

    const std::shared_ptr<MainArea>& getMainAreaWidget() const noexcept
    {
        return fMainArea;
    }

protected:
    std::shared_ptr<TopBar> fTopBar = addWidget<TopBar>();
    std::shared_ptr<MainArea> fMainArea = addWidget<MainArea, Expanding>();

    void updateSize(const bool updateChildren) override
    {
        RootBaseWidget::updateSize(updateChildren);

        const Point<int> pos = fMainArea->getCentralAreaAbsolutePos();
        const Size<uint> size = fMainArea->getCentralAreaSize();
        const float borderRadius = fMainArea->getCentralAreaBorderRadius();

        for (const std::shared_ptr<ShaderWidgetInterface>& sw : fShaders)
        {
            sw->setAbsolutePos(pos);
            sw->setSize(size);
            sw->setBorderRadius(borderRadius);
        }
    }
};

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
