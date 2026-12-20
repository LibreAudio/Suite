// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#include "containers/container.hpp"
#include "containers/root.hpp"
#include "widgets/number-box.hpp"
#include "widgets/vu-meter.hpp"

using namespace LibreAudio;

// change this!
// using WidgetToTest = NumberBoxWidget<kFaustParameterTestFloat>;
using WidgetToTest = VUMeterWidget<kFaustParameterGainReduction>;

// --------------------------------------------------------------------------------------------------------------------

static constexpr const uint kWindowMargin = (Reference::Window::border + Reference::Window::margin) * 2;
static constexpr const float kInitialScale = 8.f;
static constexpr const float kInitialWidth = (kWindowMargin + (WidgetToTest::R::width ?: 60)) * kInitialScale;
static constexpr const float kInitialHeight = (kWindowMargin + WidgetToTest::R::height) * kInitialScale;

template <class W>
using TestWrapperWidget = StaticContainerWidget<Reference::Zero, Horizontal, Expanding, W>;

// --------------------------------------------------------------------------------------------------------------------

class TestRootWidget final : public RootBaseWidget,
                             private LabUIWidgetInterface
{
    static constexpr const uint32_t kButtonCount = kWidgetIdsStart + 4;

    float fParameterValues[kParametersCount];

    const std::shared_ptr<LabWidget> w {
        addWidget<TestWrapperWidget<WidgetToTest>, Expanding>()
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
    void idleCallback() override
    {
        RootBaseWidget::idleCallback();

        fParameterValues[kParametersMainStart + kFaustParameterGainReduction] += kFaustParameters[kFaustParameterGainReduction].step * 10.f;

        if (fParameterValues[kParametersMainStart + kFaustParameterGainReduction] > kFaustParameters[kFaustParameterGainReduction].max)
            fParameterValues[kParametersMainStart + kFaustParameterGainReduction] = kFaustParameters[kFaustParameterGainReduction].min;

        repaint();
    }

    bool onMouse(const LabWidget::MouseEvent& ev) final
    {
        if (RootBaseWidget::onMouse(ev))
            return true;

        if (ev.press)
            fMoveGrid = !fMoveGrid;

        return true;
    }

    bool fMoveGrid = true;
    float fLastOffset = 0;

    void onNanoDisplay() final
    {
        const uint w = getWidth();
        const uint h = getHeight();

        static constexpr const float kLight = 0.8f;
        static constexpr const float kDark = 0.2f;
        static constexpr const float kSquareSize = 5;

        save();
        scale(fScaleFactor, fScaleFactor);

        beginPath();
        rect(0, 0, w, h);
        fillColor(kLight, kLight, kLight);
        fill();

        const float offset = fLastOffset = fMoveGrid ? std::fmod(getTime() * 0.5, 1.0) * kSquareSize * 2 : fLastOffset;

        for (float x = -kSquareSize * 2 + offset; x < w; x += kSquareSize * 2)
        {
            for (float y = -kSquareSize + offset; y < h; y += kSquareSize * 2)
            {
                beginPath();
                rect(x, y, kSquareSize, kSquareSize);
                fillColor(kDark, kDark, kDark);
                fill();
            }
        }

        for (float x = -kSquareSize + offset; x < w; x += kSquareSize * 2)
        {
            for (float y = -kSquareSize * 2 + offset; y < h; y += kSquareSize * 2)
            {
                beginPath();
                rect(x, y, kSquareSize, kSquareSize);
                fillColor(kDark, kDark, kDark);
                fill();
            }
        }

        beginPath();
        rect(0, 0, w, h);
        fillPaint(boxGradient(0,
                              0,
                              w / fScaleFactor,
                              h / fScaleFactor,
                              kSquareSize,
                              kSquareSize,
                              Color(0.f, 0.f, 0.f, 0.f),
                              Color(0.f, 0.f, 0.f, 1.f)));
        fill();

        restore();
    }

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
        return std::min(getWidth() / kInitialWidth * kInitialScale, getHeight() / kInitialHeight * kInitialScale);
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
        const double scaleFactor = getScaleFactor();
        setSize(d_roundToUnsignedInt(kInitialWidth * scaleFactor), d_roundToUnsignedInt(kInitialHeight * scaleFactor));
        setResizable(true);
        setTitle("Test UI");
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
