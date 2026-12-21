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

#include "extra/Sleep.hpp"

#include <filesystem>

#define STB_IMAGE_WRITE_IMPLEMENTATION
#include "stb_image_write.h"

using namespace LibreAudio;

// --------------------------------------------------------------------------------------------------------------------

enum ButtonId {
    kButtonLeft = kWidgetIdsStart,
    kButtonClose,
    kButtonPage,
    kButtonDelete,
    kButtonSwap,
    kButtonMoreSettings,
    kWidgetSignet,
    kWidgetName,
    kButtonCount
};

// --------------------------------------------------------------------------------------------------------------------

static enum RenderStep {
    kRenderFull,
    kRenderBackground,
    kRenderButtonStart,
    kRenderButtonEnd = kButtonCount - kButtonLeft,
    kRenderWidgetsBackground,
    kRenderWidgetsBackgroundScenes,
    kRenderWidgetsControl,
} gRenderStep = kRenderFull;

static bool isRendering(const RenderStep step) noexcept
{
    return gRenderStep == kRenderFull || gRenderStep == step;
}

static bool isRendering(const ButtonId button) noexcept
{
    return gRenderStep == kRenderFull || gRenderStep == kRenderButtonStart + button - kWidgetIdsStart;
}

// --------------------------------------------------------------------------------------------------------------------
// used elsewhere

bool LibreAudio::isRenderingWidgetsBackground()
{
    return isRendering(kRenderWidgetsBackground) || isRendering(kRenderWidgetsBackgroundScenes);
}

bool LibreAudio::isRenderingWidgetsBackgroundScenes()
{
    return isRendering(kRenderWidgetsBackgroundScenes);
}

bool LibreAudio::isRenderingWidgetsControl()
{
    return isRendering(kRenderWidgetsControl);
}

// --------------------------------------------------------------------------------------------------------------------

template<uint _width>
struct AnagramButtonReference : Reference::Widgets::TopBarButton {
    static constexpr const uint borderRadius = 5;
    static constexpr const uint width = _width;
    static constexpr const uint height = 50;
};

template<uint width>
class AnagramButtonWidget : public LabReferenceButtonWidget<AnagramButtonReference<width>, kCornerBoth>,
                            private IdleCallback,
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

        BaseWidget::addIdleCallback(this);
        BaseWidget::updateSize(false);
    }

protected:
    void onNanoDisplay() override
    {
        if (! isRendering(static_cast<ButtonId>(BaseWidget::getId())))
            return;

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

    void idleCallback() override
    {
        if (const bool checked = this->fInterface->isButtonChecked(BaseWidget::getId()); BaseWidget::isChecked() != checked)
        {
            BaseWidget::setChecked(checked, false);
            BaseWidget::repaint();
        }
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

    const std::array<std::shared_ptr<LabWidget>, 10> fWidgets = {
        addWidget<AnagramButtonWidget<85>>("Left.png", kButtonLeft),
        addWidget<AnagramButtonWidget<85>>("Cancel.png", kButtonClose),
        addWidget<SignetWidget<AnagramSignetReference>>(kWidgetSignet),
        addWidget<PluginNameWidget<AnagramPluginNameReference>>(kWidgetName),
        addSpacer(),
        addWidget<AnagramButtonWidget<100>>("Swap.png", kButtonPage),
        addSpacer(),
        addWidget<AnagramButtonWidget<50>>("Delete.png", kButtonDelete),
        addWidget<AnagramButtonWidget<50>>("Swap.png", kButtonSwap),
        addWidget<AnagramButtonWidget<50>>("MoreSettings.png", kButtonMoreSettings),
    };

    void onNanoDisplay() override
    {
        if (! isRendering(kRenderBackground))
            return;

        BaseWidget::onNanoDisplay();
    }

public:
    const std::shared_ptr<LabWidget> getWidgetWithId(const uint32_t id) const noexcept
    {
        for (const std::shared_ptr<LabWidget>& widget : fWidgets)
        {
            if (widget->getId() == id)
                return widget;
        }

        return {};
    }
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
    RenderStep fRenderStep = kRenderFull;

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

    const std::shared_ptr<LabWidget> getWidgetWithId(const uint32_t id) const noexcept
    {
        for (const std::shared_ptr<LabWidget>& widget : fWidgets)
        {
            if (widget->getId() == id)
                return widget;
        }

        return {};
    }

private:
    void idleCallback() override
    {
        if (const bool on2ndPage = fInterface->isButtonChecked(kButtonPage); f2ndPage != on2ndPage)
        {
            f2ndPage = on2ndPage;
            updateVisibility();
        }
        if (fRenderStep != gRenderStep)
        {
            fRenderStep = gRenderStep;
            updateVisibility();
        }
        repaint();
    }

    void onNanoDisplay() override
    {
        if (! isRendering(kRenderBackground))
            return;

        BaseWidget::onNanoDisplay();
    }

    void updateVisibility()
    {
        if (gRenderStep == kRenderBackground)
        {
            for (uint32_t i = 0, j = 0; i < 6; ++i, j += 3)
            {
                fWidgets[j]->hide();
                fWidgets[j + 1]->hide();
            }
            return;
        }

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

public:
    const std::shared_ptr<AnagramTopBar>& getTopBarWidget() const noexcept
    {
        return fTopBar;
    }

private:
    const NanoImage fBackgroundImage {
        NanoVG::createImageFromFile(LIBREAUDIO_SRC_DIR "/../../resources/anagram/waves.png", 0)
    };

    void onNanoDisplay() final
    {
        if (! isRendering(kRenderBackground))
            return;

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

class AnagramScreenshotWidget : TopLevelWidget
{
    const std::unique_ptr<uint8_t[]> _pixelsFlip { new uint8_t[1424 * 4] };
    const std::unique_ptr<uint8_t[]> _pixelsFull { new uint8_t[1424 * 280 * 4] };
    uint8_t* const pixelsFlip = _pixelsFlip.get();
    uint8_t* const pixelsFull = _pixelsFull.get();

    String fNextFilename;
    Rectangle<uint> fNextRect;

    using TopLevelWidget::TopLevelWidget;

public:
    void onDisplay() override
    {
        if (fNextFilename.isEmpty())
            return;

        const String filename(fNextFilename.getAndReleaseBuffer(), false);

        const uint width = fNextRect.getWidth();
        const uint depth = fNextRect.getX() == 0 ? 3 : 4;
        const uint stride = width * depth;

        // glReadBuffer(GL_BACK);
        glReadBuffer(GL_FRONT);
        glReadPixels(fNextRect.getX(),
                     0,
                     width,
                     280,
                     depth == 3 ? GL_RGB : GL_RGBA,
                     GL_UNSIGNED_BYTE,
                     pixelsFull);

        for (uint y = 0; y < 140; ++y)
        {
            const uint flipY = 280 - y - 1;
            std::memcpy(pixelsFlip, &pixelsFull[y * stride], stride);
            std::memmove(&pixelsFull[y * stride], &pixelsFull[flipY * stride], stride);
            std::memcpy(&pixelsFull[flipY * stride], pixelsFlip, stride);
        }

        if (const uint y = fNextRect.getY())
        {
        }

        const uint height = fNextRect.getHeight();

        stbi_write_png(filename, width, height, depth, pixelsFull + (fNextRect.getY() * stride), stride);
    }

    void screenshot(const char* const filename,
                    const uint x = 0,
                    const uint y = 0,
                    const uint width = 1424,
                    const uint height = 280)
    {
        getApp().idle();
        d_msleep(10);
        getApp().idle();
        d_msleep(10);
        fNextFilename = filename;
        fNextRect = {x, y, width, height};
        getApp().idle();
    }
};

// --------------------------------------------------------------------------------------------------------------------

class AnagramWindow : public Window,
                      private IdleCallback,
                      private LabUIWidgetInterface
{
    double fScaleFactor = getScaleFactor();
    const Window::ScopedGraphicsContext fContext { *this };
    std::shared_ptr<AnagramRootWidget> fRootWidget;

public:
    AnagramWindow(Application& app, const bool dump)
        : Window(app)
    {
        if (dump)
            fScaleFactor = 1.0;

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

    const std::shared_ptr<AnagramRootWidget>& getRootWidget() const noexcept
    {
        return fRootWidget;
    }

    void checkButton(const ButtonId button, const bool checked = true)
    {
        fButtonsClicked[button - kWidgetIdsStart] = checked;
    }

    void set2ndPage(bool s)
    {
        fButtonsClicked[kButtonPage - kWidgetIdsStart] = s;
    }

    void setParamValue(const FaustParameterIndex index, const float value)
    {
        fParameterValues[kParametersMainStart + index] = value;
    }

private:
    float fParameterValues[kParametersCount];

    void idleCallback() override
    {
        if (getApp().isQuitting())
        {
            removeIdleCallback(this);
            std::exit(0);
        }
        return;

        fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] += 0.1f;
        fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] += 0.1f;

        if (fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] > kFaustParameters[kFaustParameterDeess_meter].max)
            fParameterValues[kParametersMainStart + kFaustParameterDeess_meter] = kFaustParameters[kFaustParameterDeess_meter].min;

        if (fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] > kFaustParameters[kFaustParameterDuck_meter].max)
            fParameterValues[kParametersMainStart + kFaustParameterDuck_meter] = kFaustParameters[kFaustParameterDuck_meter].min;
    }

    [[nodiscard]] uint32_t getParameterCount() const noexcept override
    {
        return kParametersCount;
    }

    [[nodiscard]] const char* getParameterSymbol(uint32_t index) const noexcept override
    {
        return ::getParameterSymbol(index);
    }

    [[nodiscard]] float getParameterValue(uint32_t index) const noexcept override
    {
        return fParameterValues[index];
    }

    [[nodiscard]] uint32_t getPresetCount() const noexcept override
    {
        return 0;
    }

    [[nodiscard]] const char* getPresetTitle(uint32_t index) const noexcept override
    {
        return nullptr;
    }

    [[nodiscard]] const char* getPresetSubtitle(uint32_t index) const noexcept override
    {
        return nullptr;
    }

    [[nodiscard]] const float* getPresetValues(uint32_t index) const noexcept override
    {
        return nullptr;
    }

    void parameterControlPressed(uint32_t index) override {}
    void parameterControlReleased(uint32_t index) override {}
    void parameterControlModified(uint32_t index, float value) override
    {
        fParameterValues[index] = value;
    }

    void openMenu(const Rectangle<uint>& area,
                  const Color& color,
                  uint32_t id,
                  const std::vector<const char*>& items) override {}
    void openTextInput(LabWidget* widget,
                       const char* text,
                       const Rectangle<int>& area,
                       const Color& textColor,
                       const Color& highlightColor,
                       uint borderRadius,
                       uint fontSize,
                       bool isNumber) override {}

    void setActiveWidget(LabWidget* widget) override {}
    void setCursor(LabWidget* widget, MouseCursor cursor) override {}

    bool fButtonsClicked[kButtonCount - kWidgetIdsStart] = {};

    void buttonClicked(uint32_t id) override
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount,);
        fButtonsClicked[id - kWidgetIdsStart] = !fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] bool isButtonEnabled(uint32_t id) const noexcept override
    {
        return true;
    }

    [[nodiscard]] bool isButtonChecked(uint32_t id) const noexcept override
    {
        DISTRHO_SAFE_ASSERT_RETURN(id >= kWidgetIdsStart && id < kButtonCount, false);
        return fButtonsClicked[id - kWidgetIdsStart];
    }

    [[nodiscard]] double getInterfaceSampleRate() const noexcept override
    {
        return 48000.0;
    }

    [[nodiscard]] float getInterfaceScaleFactor() const noexcept override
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
    const bool dump = argc >= 2 && std::strcmp(argv[1], "dump") == 0;

    Application app(argc, argv);
    AnagramWindow win(app, dump);

    win.show();

    if (dump)
    {
        AnagramScreenshotWidget scr(win);

        const std::shared_ptr<AnagramRootWidget> root = win.getRootWidget();
        const std::shared_ptr<AnagramTopBar> topBar = root->getTopBarWidget();
        const std::shared_ptr<AnagramMainArea> mainArea = root->getMainAreaWidget();
        const std::shared_ptr<LabWidget> signet = topBar->getWidgetWithId(kWidgetSignet);
        const std::shared_ptr<LabWidget> name = topBar->getWidgetWithId(kWidgetName);
        char filename[0xfff];
        char filename1[0xff];
        char filename2[0xff];

        gRenderStep = kRenderBackground;
        for (double t = app.getTime(); app.getTime() - t < 0.1;)
        {
            app.idle();
            d_msleep(10);
        }

        std::filesystem::create_directory("_assets");

        signet->hide();
        name->hide();
        scr.screenshot("_assets/top-bar.png", 0, 0, 1424, 60);

        win.set2ndPage(false);
        scr.screenshot("_assets/background-1.png", 0, 60, 1424, 220);
        win.set2ndPage(true);
        scr.screenshot("_assets/background-2.png", 0, 60, 1424, 220);
        std::system("montage _assets/background-{1,2}.png -background none -tile 2x1 -geometry +0+0 _assets/background.png");
        std::filesystem::remove("_assets/background-1.png");
        std::filesystem::remove("_assets/background-2.png");

        gRenderStep = kRenderButtonStart;
        signet->show();
        name->show();
        scr.screenshot("_assets/block-name.png",
                       signet->getAbsoluteX(),
                       AnagramTopBarReference::margin,
                       name->getWidth() + (name->getAbsoluteX() - signet->getAbsoluteX()),
                       AnagramTopBarReference::height - AnagramTopBarReference::margin * 2);

        for (ButtonId b : { kButtonLeft, kButtonClose, kButtonDelete, kButtonSwap, kButtonMoreSettings })
        {
            const std::shared_ptr<LabWidget> widget = topBar->getWidgetWithId(b);
            DISTRHO_SAFE_ASSERT_CONTINUE(widget != nullptr);
            const Rectangle<uint> r = widget->getConstrainedAbsoluteArea();

            const char* label;
            switch (b)
            {
            case kButtonLeft:
                label = "left";
                break;
            case kButtonClose:
                label = "close";
                break;
            case kButtonDelete:
                label = "delete";
                break;
            case kButtonSwap:
                label = "swap";
                break;
            case kButtonMoreSettings:
                label = "more";
                break;
            default:
                continue;
            }

            gRenderStep = static_cast<RenderStep>(kRenderButtonStart + b - kWidgetIdsStart);
            std::snprintf(filename1, sizeof(filename1), "_assets/button-%s-1.png", label);
            scr.screenshot(filename1, r.getX(), r.getY(), r.getWidth(), r.getHeight());
            win.checkButton(b);
            std::snprintf(filename2, sizeof(filename), "_assets/button-%s-2.png", label);
            scr.screenshot(filename2, r.getX(), r.getY(), r.getWidth(), r.getHeight());

            std::snprintf(filename,
                          sizeof(filename),
                          "montage _assets/button-%s-{1,2}.png -background none -tile 2x1 -geometry +0+0 _assets/button-%s.png",
                          label,
                          label);
            std::system(filename);
            std::filesystem::remove(filename1);
            std::filesystem::remove(filename2);
        }

        const auto renderParam = [&](FaustParameterIndex i)
        {
            const std::shared_ptr<LabWidget> widget = mainArea->getWidgetWithId(kParametersMainStart + i);
            DISTRHO_SAFE_ASSERT_RETURN(widget != nullptr,);
            const Rectangle<uint> r = widget->getConstrainedAbsoluteArea();
            const uint x = r.getX();
            const uint y = r.getY();
            const uint w = r.getWidth();
            const uint h = r.getHeight();

            const uint parwh = std::max(w, h);
            const uint pary = y - (parwh - h) / 2;

            const LibreAudioParameter& param = kFaustParameters[i];

            gRenderStep = kRenderWidgetsBackground;
            std::snprintf(filename, sizeof(filename), "_assets/param-%s-bg.png", param.symbol);
            scr.screenshot(filename,
                           x - 7,
                           y - 7,
                           w + 14,
                           h + 14);

            gRenderStep = kRenderWidgetsBackgroundScenes;
            std::snprintf(filename, sizeof(filename), "_assets/param-%s-bg-scenes.png", param.symbol);
            scr.screenshot(filename,
                           x - 7,
                           y - 7,
                           w + 14,
                           h + 14);

            gRenderStep = kRenderWidgetsControl;

            if (param.isInteger && ! param.isLogarithmic)
            {
                const int step = param.max - param.min >= 200.f ? 2 : 1;
                int j = 0;
                for (int v = d_roundToInt(param.min); v <= d_roundToInt(param.max); v += step, ++j)
                {
                    win.setParamValue(i, v);
                    std::snprintf(filename, sizeof(filename), "_assets/param-%s-control-%03d.png", param.symbol, j + 1);
                    scr.screenshot(filename, x, pary, parwh, parwh);
                }

                std::snprintf(filename,
                              sizeof(filename),
                              "montage _assets/param-%s-control-[0-9][0-9][0-9].png -background none -tile 1x%d -geometry +0+0 _assets/param-%s-control.png",
                              param.symbol,
                              j,
                              param.symbol);
                std::system(filename);

                j = 0;
                for (int v = d_roundToInt(param.min); v <= d_roundToInt(param.max); v += step, ++j)
                {
                    std::snprintf(filename, sizeof(filename), "_assets/param-%s-control-%03d.png", param.symbol, j + 1);
                    std::filesystem::remove(filename);
                }
            }
            else
            {
                for (int j = 0; j < 101; ++j)
                {
                    win.setParamValue(i, param.min + (param.max - param.min) * (static_cast<float>(j) / 100.f));
                    std::snprintf(filename, sizeof(filename), "_assets/param-%s-control-%03d.png", param.symbol, j + 1);
                    scr.screenshot(filename, x, pary, parwh, parwh);
                }

                std::snprintf(filename,
                              sizeof(filename),
                              "montage _assets/param-%s-control-[0-9][0-9][0-9].png -background none -tile 1x101 -geometry +0+0 _assets/param-%s-control.png",
                              param.symbol,
                              param.symbol);
                std::system(filename);

                for (int j = 0; j < 101; ++j)
                {
                    std::snprintf(filename, sizeof(filename), "_assets/param-%s-control-%03d.png", param.symbol, j + 1);
                    std::filesystem::remove(filename);
                }
            }
        };

        win.set2ndPage(false);
        for (FaustParameterIndex i : { kFaustParameterMacro_size,
                                       kFaustParameterMacro_tone,
                                       kFaustParameterMacro_diffusion,
                                       kFaustParameterMacro_modulation,
                                       kFaustParameterEr_tail,
                                       kFaustParameterDrywet })
            renderParam(i);

        win.set2ndPage(true);
        for (FaustParameterIndex i : { kFaustParameterDeess_amount,
                                       kFaustParameterDeess_meter,
                                       kFaustParameterDuck_amount,
                                       kFaustParameterDuck_meter,
                                       kFaustParameterLowcut,
                                       kFaustParameterHighcut })
            renderParam(i);

        // app.exec();

        app.quit();
        return 0;
    }

    app.exec();
    return 0;
}

// --------------------------------------------------------------------------------------------------------------------
