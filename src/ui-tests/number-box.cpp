// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#include "containers/container.hpp"
#include "containers/root.hpp"
#include "widgets/number-box.hpp"

using namespace LibreAudio;

// --------------------------------------------------------------------------------------------------------------------

template <class W>
using TestWrapperWidget = StaticContainerWidget<Reference::Zero, Horizontal, Expanding, W>;

// --------------------------------------------------------------------------------------------------------------------

class TestRootWidget final : public RootBaseWidget,
                             private LabUIWidgetInterface
{
    static constexpr const uint32_t kButtonCount = kWidgetIdsStart + 4;

    float fParameterValues[kFaustParameterCount];

    const std::shared_ptr<LabWidget> w {
        addWidget<TestWrapperWidget<NumberBoxWidget<kFaustParameterTestFloat>>, Expanding>()
    };

public:
    TestRootWidget(Window& window)
        : RootBaseWidget(window, this)
    {
        initCommonParameterValuesToDefault(fParameterValues);

        for (uint32_t i = 0; i < kFaustParameterCount; ++i)
            fParameterValues[kParametersMainStart + i] = kFaustParameters[i].init;

        updateScaleFactorAndSize();
    }

private:
    [[nodiscard]] uint32_t getParameterCount() const noexcept final
    {
        return kParametersCount;
    }

    [[nodiscard]] const char* getParameterSymbol(uint32_t index) const noexcept final
    {
        return ::getParameterSymbol(index);
    }

    [[nodiscard]] float getParameterValue(uint32_t index) const noexcept final
    {
        return fParameterValues[index];
    }

    [[nodiscard]] uint32_t getPresetCount() const noexcept final
    {
        return 0;
    }

    [[nodiscard]] const char* getPresetTitle(uint32_t index) const noexcept final
    {
        return nullptr;
    }

    [[nodiscard]] const char* getPresetSubtitle(uint32_t index) const noexcept final
    {
        return nullptr;
    }

    [[nodiscard]] const float* getPresetValues(uint32_t index) const noexcept final
    {
        return nullptr;
    }

    void parameterControlPressed(uint32_t index) final {}
    void parameterControlReleased(uint32_t index) final {}
    void parameterControlModified(uint32_t index, float value) final
    {
        fParameterValues[index] = value;
    }

    void openMenu(const Rectangle<uint>& area,
                  const Color& color,
                  uint32_t id,
                  const std::vector<const char*>& items) final {}
    void openTextInput(LabWidget* widget,
                       const char* text,
                       const Rectangle<int>& area,
                       const Color& textColor,
                       const Color& highlightColor,
                       uint borderRadius,
                       uint fontSize,
                       bool isNumber) final {}

    void setActiveWidget(LabWidget* widget) final {}
    void setCursor(LabWidget* widget, MouseCursor cursor) final {}

    bool fButtonsClicked[kButtonCount - kWidgetIdsStart] = {};

    void buttonClicked(uint32_t id) final
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount,);
        fButtonsClicked[id - kWidgetIdsStart] = !fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] bool isButtonEnabled(uint32_t id) const noexcept final
    {
        return true;
    }

    [[nodiscard]] bool isButtonChecked(uint32_t id) const noexcept final
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount, false);
        return fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] double getInterfaceSampleRate() const noexcept final
    {
        return 48000.0;
    }

    [[nodiscard]] float getInterfaceScaleFactor() const noexcept final
    {
        return fScaleFactor;
    }
};

// --------------------------------------------------------------------------------------------------------------------

class TestWindow : public Window
{
    const Window::ScopedGraphicsContext fContext { *this };
    const std::shared_ptr<RootBaseWidget> fRootWidget { new TestRootWidget(*this) };

public:
    TestWindow(Application& app)
        : Window(app)
    {
        // setSize(d_roundToUnsignedInt(1424 * fScaleFactor), d_roundToUnsignedInt(280 * fScaleFactor));
        // setResizable(true);
        setTitle("Test UI");
    }

    void onScaleFactorChanged(const double scaleFactor) final
    {
        fRootWidget->updateScaleFactor(scaleFactor);
    }
};

// --------------------------------------------------------------------------------------------------------------------

int main(int argc, char* argv[])
{
    Application app(argc, argv);
    TestWindow win(app);

    win.show();
    app.exec();
    return 0;
}

// --------------------------------------------------------------------------------------------------------------------
