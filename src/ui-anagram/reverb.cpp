// Libre Audio Suite
// Copyright (C) 2026 Filipe Coelho <falktx@falktx.com>
// SPDX-License-Identifier: GPL-3.0-or-later

#define LIBREAUDIO_ANAGRAM_TEST_WINDOW
#include "_lab/base.hpp"
#include "_lab/button.hpp"
#include "bot/signet.hpp"
// #include "containers/container.hpp"
#include "containers/root.hpp"
#include "widgets/number-box.hpp"
#include "widgets/plugin-name.hpp"
#include "widgets/vu-meter.hpp"

#include "reverb-parameters.hpp"

using namespace LibreAudio;

// --------------------------------------------------------------------------------------------------------------------

enum ButtonId {
    kButtonLeft = kWidgetIdsStart,
    kButtonPage,
    kButtonDelete,
    kButtonSwap,
    kButtonMoreSettings,
    kButtonCount
};

template<uint _width>
struct AnagramButtonReference : Reference::Widgets::TopBarButton {
    static constexpr const uint borderRadius = 5;
    static constexpr const uint width = _width;
    static constexpr const uint height = 50;
};

template<uint width>
class AnagramButtonWidget : public LabReferenceButtonWidget<AnagramButtonReference<width>, kCornerBoth>,
                            private ButtonEventHandler::Callback
{
    using R = AnagramButtonReference<width>;
    using BaseWidget = LabReferenceButtonWidget<R, kCornerBoth>;

    const NanoImage fImage;

public:
    explicit AnagramButtonWidget(LabWidget* const parent, const char* const filename, const ButtonId id)
        : BaseWidget(parent, id),
          fImage(BaseWidget::createImageFromFile(String(LIBREAUDIO_SRC_DIR "/../../resources/anagram/") + filename, 0))
    {
        if (id == kButtonPage)
        {
            BaseWidget::setCallback(this);
            BaseWidget::setCheckable(true);
        }

        BaseWidget::updateSize(false);
    }

protected:
    void onNanoDisplay() override
    {
        const float w = BaseWidget::getWidth();
        const float h = BaseWidget::getHeight();

        BaseWidget::save();

        if (BaseWidget::isActive() || BaseWidget::isChecked())
        {
            BaseWidget::template drawReferenceBackground<R, R::backgroundColor〡checked, kCornerBoth>();
            BaseWidget::globalTint(R::color〡checked);
        }
        else
        {
            BaseWidget::template drawReferenceBackground<R, R::backgroundColor, kCornerBoth>();
        }

        BaseWidget::template drawReferenceBorder<R, R::borderColor>();

        const float imgsize = 30.f * this->fScaleFactor;
        const float x = (w - imgsize) * 0.5f;
        const float y = (h - imgsize) * 0.5f;

        BaseWidget::beginPath();
        BaseWidget::rect(x,  y, imgsize, imgsize);
        BaseWidget::fillPaint(BaseWidget::imagePattern(x,
                                                       y,
                                                       imgsize,
                                                       imgsize,
                                                       0.f,
                                                       fImage,
                                                       1.f));
        BaseWidget::fill();

        BaseWidget::restore();
    }

private:
    void buttonClicked(SubWidget* widget, int) override
    {
        this->fInterface->buttonClicked(widget->getId());
    }
};

// --------------------------------------------------------------------------------------------------------------------

struct AnagramPluginNameReference : Reference::Zero {
    static constexpr const Color color = Reference::Colors::acc1;
    static constexpr const float fontSize = 56.f;
};

struct AnagramSignetReference : Reference::Zero {
    static constexpr const uint height = 40;
};

struct AnagramTopBarReference : Reference::Zero {
    static constexpr const uint height = 60;
    static constexpr const uint margin = 5;
    static constexpr const uint padding = 20;
};

class AnagramTopBar : public LabReferenceContainerWidget<AnagramTopBarReference, Horizontal>
{
    using R = AnagramTopBarReference;
    using BaseWidget = LabReferenceContainerWidget<R, Horizontal>;
    using BaseWidget::BaseWidget;

    const std::array<std::shared_ptr<LabWidget>, 10> fWidgetsLeft = {
        addWidget<AnagramButtonWidget<85>>("Left.png", kButtonLeft),
        addWidget<SignetWidget<AnagramSignetReference>>(),
        addWidget<PluginNameWidget<AnagramPluginNameReference>>(),
        addSpacer(),
        addWidget<AnagramButtonWidget<100>>("Swap.png", kButtonPage),
        addSpacer(),
        addWidget<AnagramButtonWidget<50>>("Delete.png", kButtonDelete),
        addWidget<AnagramButtonWidget<50>>("Swap.png", kButtonSwap),
        addWidget<AnagramButtonWidget<50>>("MoreSettings.png", kButtonMoreSettings),
    };
};

// --------------------------------------------------------------------------------------------------------------------

struct AnagramMainAreaReference : Reference::Zero {
    static constexpr const uint margin = 28;
    // static constexpr const uint padding = 57;
};

class AnagramMainArea : public LabReferenceContainerWidget<AnagramMainAreaReference, Horizontal>,
                        private IdleCallback
{
    using BaseWidget = LabReferenceContainerWidget<AnagramMainAreaReference, Horizontal>;
    using BaseWidget::BaseWidget;

    std::vector<std::shared_ptr<LabWidget>> fWidgets;
    bool f2ndPage = false;

public:
    AnagramMainArea(LabTopLevelWidget* const parent)
        : BaseWidget(parent)
    {
        addIdleCallback(this);

        d_stdout("LIBREAUDIO_SRC_DIR is %s", LIBREAUDIO_SRC_DIR);
        fWidgets.reserve(6 * 3);
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterMacro_size>>());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterDeess_amount>>());
        fWidgets.emplace_back(addSpacer());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterMacro_tone>>());
        fWidgets.emplace_back(addWidget<VUMeterWidget<kFaustParameterDeess_meter>>());
        fWidgets.emplace_back(addSpacer());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterMacro_diffusion>>());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterDuck_amount>>());
        fWidgets.emplace_back(addSpacer());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterMacro_modulation>>());
        fWidgets.emplace_back(addWidget<VUMeterWidget<kFaustParameterDuck_meter>>());
        fWidgets.emplace_back(addSpacer());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterEr_tail>>());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterLowcut>>());
        fWidgets.emplace_back(addSpacer());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterDrywet>>());
        fWidgets.emplace_back(addWidget<NumberBoxWidget<kFaustParameterHighcut>>());

        updateVisibility();
    }

    [[nodiscard]] Point<int> getCentralAreaAbsolutePos() const noexcept
    {
        return getAbsolutePos();
    }

    [[nodiscard]] Size<uint> getCentralAreaSize() const noexcept
    {
        return getSize();
    }

    [[nodiscard]] float getCentralAreaBorderRadius() const noexcept
    {
        return getBorderRadius();
    }

private:
    void idleCallback() override
    {
        if (const bool on2ndPage = fInterface->isButtonChecked(kButtonPage); f2ndPage != on2ndPage)
        {
            f2ndPage = on2ndPage;
            updateVisibility();
        }
        repaint();
    }

    void updateVisibility()
    {
        const uint32_t on = f2ndPage ? 1 : 0;
        const uint32_t off = f2ndPage ? 0 : 1;

        for (uint32_t i = 0, j = 0; i < 6; ++i, j += 3)
        {
            fWidgets[j + off]->hide();
            fWidgets[j + on]->show();
        }

        updateSize(true);
    }
};

// --------------------------------------------------------------------------------------------------------------------

class AnagramRootWidget : public RootWidget<AnagramTopBar, AnagramMainArea>
{
    using BaseWidget = RootWidget<AnagramTopBar, AnagramMainArea>;
    using BaseWidget::BaseWidget;

private:
    const NanoImage fBackgroundImage {
        NanoVG::createImageFromFile(LIBREAUDIO_SRC_DIR "/../../resources/anagram/waves.png", 0)
    };

    void onNanoDisplay() final
    {
        const float w = getWidth();
        const float h = getHeight();
        const bool on2ndPage = fInterface->isButtonChecked(kButtonPage);

        beginPath();
        rect(0.f, 0.f, w, h);
        fillPaint(linearGradient(0.f, 0.f, 0.f, h, Color(0x10, 0x10, 0x1b), Color(0x07, 0x07, 0x0d)));
        fill();
        fillPaint(imagePattern(on2ndPage ? -w : 0.f, 0.f, w * 2.f, h, 0.f, fBackgroundImage, 1.f));
        fill();
    }
};

// --------------------------------------------------------------------------------------------------------------------

class AnagramWindow : public Window,
                      private IdleCallback,
                      private LabUIWidgetInterface
{
    double fScaleFactor = getScaleFactor();
    const Window::ScopedGraphicsContext fContext { *this };
    std::shared_ptr<RootBaseWidget> fRootWidget;

public:
    AnagramWindow(Application& app)
        : Window(app)
    {
        initCommonParameterValuesToDefault(fParameterValues);

        for (uint32_t i = 0; i < kFaustParameterCount; ++i)
            fParameterValues[kParametersMainStart + i] = kFaustParameters[i].init;

        fRootWidget.reset(new AnagramRootWidget(*this, this));
        fRootWidget->updateScaleFactorAndSize();

        setSize(d_roundToUnsignedInt(1424 * fScaleFactor), d_roundToUnsignedInt(280 * fScaleFactor));
        // setResizable(true);
        setTitle("Anagram Test UI");

        addIdleCallback(this);
    }

private:
    float fParameterValues[kParametersCount];

    void idleCallback() override
    {
        fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] += 0.1f;
        fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] += 0.1f;

        if (fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] > kFaustParameters[kFaustParameterDeess_meter].max)
            fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] = kFaustParameters[kFaustParameterDeess_meter].min;

        if (fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] > kFaustParameters[kFaustParameterDuck_meter].max)
            fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] = kFaustParameters[kFaustParameterDuck_meter].min;
    }

    [[nodiscard]] uint32_t getParameterCount() const noexcept
    {
        return kParametersCount;
    }

    [[nodiscard]] const char* getParameterSymbol(uint32_t index) const noexcept
    {
        return ::getParameterSymbol(index);
    }

    [[nodiscard]] float getParameterValue(uint32_t index) const noexcept
    {
        return fParameterValues[index];
    }

    [[nodiscard]] uint32_t getPresetCount() const noexcept
    {
        return 0;
    }

    [[nodiscard]] const char* getPresetTitle(uint32_t index) const noexcept
    {
        return nullptr;
    }

    [[nodiscard]] const char* getPresetSubtitle(uint32_t index) const noexcept
    {
        return nullptr;
    }

    [[nodiscard]] const float* getPresetValues(uint32_t index) const noexcept
    {
        return nullptr;
    }

    void parameterControlPressed(uint32_t index) {}
    void parameterControlReleased(uint32_t index) {}
    void parameterControlModified(uint32_t index, float value)
    {
        fParameterValues[index] = value;
    }

    void openMenu(const Rectangle<uint>& area,
                  const Color& color,
                  uint32_t id,
                  const std::vector<const char*>& items) {}
    void openTextInput(LabWidget* widget,
                       const char* text,
                       const Rectangle<int>& area,
                       const Color& textColor,
                       const Color& highlightColor,
                       uint borderRadius,
                       uint fontSize,
                       bool isNumber) {}

    void setActiveWidget(LabWidget* widget) {}
    void setCursor(LabWidget* widget, MouseCursor cursor) {}

    bool fButtonsClicked[kButtonCount - kWidgetIdsStart] = {};

    void buttonClicked(uint32_t id)
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount,);
        fButtonsClicked[id - kWidgetIdsStart] = !fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] bool isButtonEnabled(uint32_t id) const noexcept
    {
        return true;
    }

    [[nodiscard]] bool isButtonChecked(uint32_t id) const noexcept
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount, false);
        return fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] double getInterfaceSampleRate() const noexcept
    {
        return 48000.0;
    }

    [[nodiscard]] float getInterfaceScaleFactor() const noexcept
    {
        return fScaleFactor;
    }

    void onScaleFactorChanged(const double scaleFactor) final
    {
        fScaleFactor = scaleFactor;
        fRootWidget->updateScaleFactorAndSize();
    }
};

// --------------------------------------------------------------------------------------------------------------------

int main(int argc, char* argv[])
{
    Application app(argc, argv);
    AnagramWindow win(app);

    win.show();
    app.exec();
    return 0;
}

// --------------------------------------------------------------------------------------------------------------------
