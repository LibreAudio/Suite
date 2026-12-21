// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#pragma once

#include "_lab/base.hpp"
#include "_lab/interface.hpp"

namespace LibreAudio {

// --------------------------------------------------------------------------------------------------------------------

enum Page : uint8_t {
    kPageAbout,
    kPageEasy,
    kPageExpert,
    kPageSettings,
};

// invalid enum used for forced-init
inline constexpr const Page kPageInit = static_cast<Page>(-1);

enum WidgetIds : uint32_t {
    kWidgetAbout = kWidgetIdsStart,
    kWidgetEasy,
    kWidgetExpert,
    kWidgetMenu,
    kWidgetPower,
    kWidgetPresetA,
    kWidgetPresetB,
    kWidgetPresetC,
    kWidgetPresetD,
    kWidgetRedo,
    kWidgetSnapshotCopy,
    kWidgetSnapshotSlotA,
    kWidgetSnapshotSlotB,
    kWidgetSnapshotSlotC,
    kWidgetSnapshotSlotD,
    kWidgetUndo,
};

inline constexpr const char* WidgetIds2Str(const WidgetIds id) noexcept
{
    switch (id)
    {
    case kWidgetAbout:
        return "about";
    case kWidgetEasy:
        return "easy";
    case kWidgetExpert:
        return "expert";
    case kWidgetMenu:
        return "menu";
    case kWidgetPower:
        return "power";
    case kWidgetPresetA:
        return "preset-a";
    case kWidgetPresetB:
        return "preset-b";
    case kWidgetPresetC:
        return "preset-c";
    case kWidgetPresetD:
        return "preset-d";
    case kWidgetRedo:
        return "redo";
    case kWidgetSnapshotCopy:
        return "snapshot-copy";
    case kWidgetSnapshotSlotA:
        return "snapshot-slot-a";
    case kWidgetSnapshotSlotB:
        return "snapshot-slot-b";
    case kWidgetSnapshotSlotC:
        return "snapshot-slot-c";
    case kWidgetSnapshotSlotD:
        return "snapshot-slot-d";
    case kWidgetUndo:
        return "undo";
    }

    return "";
}

inline Page getCurrentPage(const LabUIWidgetInterface* const iface) noexcept
{
    if (iface->isButtonEnabled(kWidgetEasy) && iface->isButtonChecked(kWidgetEasy))
        return kPageEasy;
    if (iface->isButtonEnabled(kWidgetExpert) && iface->isButtonChecked(kWidgetExpert))
        return kPageExpert;
    if (iface->isButtonEnabled(kWidgetMenu) && iface->isButtonChecked(kWidgetMenu))
        return kPageSettings;
    if (iface->isButtonEnabled(kWidgetAbout) && iface->isButtonChecked(kWidgetAbout))
        return kPageAbout;

    // fallback
    return kPageEasy;
}

class GraphInterface
{
public:
    virtual ~GraphInterface() = default;
    virtual void setBorderRadius(float radius) = 0;
    virtual void setRange(float min, float start, float max) = 0;
};

// --------------------------------------------------------------------------------------------------------------------

#ifdef LIBREAUDIO_ANAGRAM_TEST_WINDOW
bool isRenderingWidgetsBackground();
bool isRenderingWidgetsBackgroundScenes();
bool isRenderingWidgetsControl();
#define LIBREAUDIO_RENDER_BACKGROUND_START if (isRenderingWidgetsBackground()) {
#define LIBREAUDIO_RENDER_BACKGROUND_SCENES if (isRenderingWidgetsBackgroundScenes())
#define LIBREAUDIO_RENDER_CONTROLS_START if (isRenderingWidgetsControl()) {
#define LIBREAUDIO_RENDER_BLOCK_END }
#else
#define LIBREAUDIO_RENDER_BACKGROUND_START
#define LIBREAUDIO_RENDER_BACKGROUND_SCENES if constexpr (false)
#define LIBREAUDIO_RENDER_CONTROLS_START
#define LIBREAUDIO_RENDER_BLOCK_END
#endif

// --------------------------------------------------------------------------------------------------------------------

} /* namespace LibreAudio */
