#include "gpu_visualizer.h"
#include "audio_analyzer.h"

#include <QMutexLocker>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QRunnable>
#include <QSGNode>
#include <QSGTexture>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>

namespace {

inline quint8 toByte(float v) {
    const float clamped = std::clamp(v, 0.0f, 1.0f);
    return static_cast<quint8>(std::lround(clamped * 255.0f));
}

} // namespace

class GpuVisualizerItem::TextureProvider : public QSGTextureProvider {
public:
    ~TextureProvider() override = default;

    QSGTexture *texture() const override {
        return m_texture.get();
    }

    void setTexture(QSGTexture *tex) {
        if (m_texture.get() == tex)
            return;
        m_texture.reset(tex);
        emit textureChanged();
    }

private:
    std::unique_ptr<QSGTexture> m_texture;
};

namespace {

class ProviderCleanupJob : public QRunnable {
public:
    explicit ProviderCleanupJob(QSGTextureProvider *provider) : m_provider(provider) {}
    void run() override { delete m_provider; }

private:
    QSGTextureProvider *m_provider = nullptr;
};

} // namespace

GpuVisualizerItem::GpuVisualizerItem(QQuickItem *parent)
    : QQuickItem(parent),
      m_textureImage(kTexWidth, kTexHeight, QImage::Format_RGBA8888) {
    setFlag(ItemHasContents, true);
    resetTextureToSilent();
}

GpuVisualizerItem::~GpuVisualizerItem() {
    if (m_provider) {
        if (QQuickWindow *win = window()) {
            win->scheduleRenderJob(new ProviderCleanupJob(m_provider),
                                   QQuickWindow::BeforeSynchronizingStage);
        } else {
            delete m_provider;
        }
        m_provider = nullptr;
    }
}

void GpuVisualizerItem::componentComplete() {
    QQuickItem::componentComplete();
    // Auto-bind to root QML context `analyzer` when neither `analyzer` nor `source`
    // was explicitly bound (avoids QML `analyzer: analyzer` self-shadowing).
    if (!m_analyzer) {
        if (QQmlContext *ctx = QQmlEngine::contextForObject(this)) {
            QObject *ctxObj = ctx->contextProperty(QStringLiteral("analyzer")).value<QObject *>();
            if (ctxObj)
                setAnalyzer(ctxObj);
        }
    }
    if (m_analyzer && m_active) {
        packTextureFromAnalyzer();
        update();
    }
}

QObject *GpuVisualizerItem::analyzer() const {
    return m_analyzer.data();
}

void GpuVisualizerItem::setAnalyzer(QObject *analyzerObj) {
    auto *typed = qobject_cast<AudioAnalyzer *>(analyzerObj);
    if (m_analyzer == typed)
        return;

    if (m_analyzer)
        disconnect(m_analyzer, nullptr, this, nullptr);

    m_analyzer = typed;
    m_hasSeededSlow = false;
    m_slowBands.fill(0.0f);
    m_prevBands.fill(0.0f);
    m_slowPeaks.fill(0.0f);

    if (m_analyzer) {
        connect(m_analyzer, &AudioAnalyzer::frameUpdated, this, &GpuVisualizerItem::onAnalyzerFrame);
        connect(m_analyzer, &AudioAnalyzer::demoModeChanged, this, [this] {
            m_hasSeededSlow = false;
            onAnalyzerFrame();
        });
        connect(m_analyzer, &AudioAnalyzer::sensitivityChanged, this,
                &GpuVisualizerItem::onAnalyzerFrame);
        packTextureFromAnalyzer();
    } else {
        resetTextureToSilent();
        m_hasSignal = false;
        m_bassEnergy = 0.0;
        m_midEnergy = 0.0;
        m_stereoCorrelation = 0.0;
        m_stereoWidth = 0.0;
    }

    emit analyzerChanged();
    emit frameUpdated();
    if (m_active)
        update();
}

void GpuVisualizerItem::setBassDepth(double v) {
    const double clamped = std::clamp(v, 0.0, 1.5);
    if (std::abs(m_bassDepth - clamped) < 1e-4)
        return;
    m_bassDepth = clamped;
    emit dspChanged();
    if (m_analyzer && m_active) {
        packTextureFromAnalyzer();
        update();
    } else {
        m_pendingPack = true;
    }
}

void GpuVisualizerItem::setSpatialXtc(double v) {
    const double clamped = std::clamp(v, 0.0, 1.0);
    if (std::abs(m_spatialXtc - clamped) < 1e-4)
        return;
    m_spatialXtc = clamped;
    emit dspChanged();
    if (m_analyzer && m_active) {
        packTextureFromAnalyzer();
        update();
    } else {
        m_pendingPack = true;
    }
}

void GpuVisualizerItem::setSensitivity(double v) {
    const double clamped = std::clamp(v, 0.25, 3.0);
    if (std::abs(m_sensitivity - clamped) < 1e-4)
        return;
    m_sensitivity = clamped;
    emit dspChanged();
    if (m_analyzer && m_active) {
        packTextureFromAnalyzer();
        update();
    } else {
        m_pendingPack = true;
    }
}

void GpuVisualizerItem::setBypassed(bool v) {
    if (m_bypassed == v)
        return;
    m_bypassed = v;
    emit dspChanged();
    if (m_analyzer && m_active) {
        packTextureFromAnalyzer();
        update();
    } else {
        m_pendingPack = true;
    }
}

void GpuVisualizerItem::setActive(bool v) {
    if (m_active == v)
        return;
    m_active = v;
    emit activeChanged();
    if (m_active && (m_pendingPack || m_analyzer)) {
        m_pendingPack = false;
        packTextureFromAnalyzer();
        update();
    }
}

float GpuVisualizerItem::shapeBand(int bandIndex, float rawValue) const {
    if (rawValue <= 0.0f)
        return 0.0f;
    float shaped = rawValue * static_cast<float>(m_sensitivity);
    if (!m_bypassed) {
        // Gentle low-end visual reflection of live Bass Depth across 24..200 Hz.
        const float u = static_cast<float>(bandIndex) / static_cast<float>(kTexWidth - 1);
        const float bassMask = std::max(0.0f, 1.0f - u / 0.34f);
        shaped *= (1.0f + static_cast<float>(m_bassDepth - 1.0) * 0.24f * bassMask * bassMask);
    }
    return std::clamp(shaped, 0.0f, 1.0f);
}

void GpuVisualizerItem::resetTextureToSilent() {
    QMutexLocker lock(&m_imageMutex);
    for (int y = 0; y < kTexHeight; ++y) {
        uchar *row = m_textureImage.scanLine(y);
        for (int x = 0; x < kTexWidth; ++x) {
            uchar *px = row + x * 4;
            if (y == 3) {
                // Lissajous origin (0, 0) maps to (128, 128).
                px[0] = 128;
                px[1] = 128;
                px[2] = 0;
                px[3] = 255;
            } else {
                px[0] = 0;
                px[1] = 0;
                px[2] = 0;
                px[3] = 255;
            }
        }
    }
    m_textureDirty = true;
}

void GpuVisualizerItem::packTextureFromAnalyzer() {
    if (!m_analyzer) {
        resetTextureToSilent();
        return;
    }

    const auto &avgBands = m_analyzer->bands();
    const auto &leftBands = m_analyzer->leftBands();
    const auto &rightBands = m_analyzer->rightBands();
    const auto &peakCaps = m_analyzer->peakCaps();
    const auto &lissajous = m_analyzer->lissajousPoints();

    const bool signalNow = m_analyzer->hasSignal() || m_analyzer->demoMode();
    std::array<float, kTexWidth> shapedAvg{};
    std::array<float, kTexWidth> shapedLeft{};
    std::array<float, kTexWidth> shapedRight{};
    std::array<float, kTexWidth> shapedPeak{};

    float energySum = 0.0f;
    for (int i = 0; i < kTexWidth; ++i) {
        shapedAvg[i] = shapeBand(i, avgBands[i]);
        shapedLeft[i] = shapeBand(i, leftBands[i]);
        shapedRight[i] = shapeBand(i, rightBands[i]);
        shapedPeak[i] = std::max(shapedAvg[i], shapeBand(i, peakCaps[i]));
        energySum += shapedAvg[i];
    }

    // On first active frame (including deterministic single-frame QA renders), seed the slow
    // velvet aurora envelope with a lightly smoothed version of the spectrum so Frame 1 is lush.
    if (!m_hasSeededSlow && energySum > 0.05f) {
        for (int i = 0; i < kTexWidth; ++i) {
            const float lo = shapedAvg[std::max(0, i - 1)];
            const float hi = shapedAvg[std::min(kTexWidth - 1, i + 1)];
            m_slowBands[i] = std::clamp(0.25f * lo + 0.50f * shapedAvg[i] + 0.25f * hi, 0.0f, 1.0f);
            m_prevBands[i] = shapedAvg[i] * 0.86f;
            m_slowPeaks[i] = shapedPeak[i];
        }
        m_hasSeededSlow = true;
    } else {
        for (int i = 0; i < kTexWidth; ++i) {
            const float cur = shapedAvg[i];
            m_slowBands[i] = (cur > m_slowBands[i])
                                 ? (0.34f * cur + 0.66f * m_slowBands[i])
                                 : (0.14f * cur + 0.86f * m_slowBands[i]);
            m_slowPeaks[i] = (shapedPeak[i] > m_slowPeaks[i])
                                 ? shapedPeak[i]
                                 : (0.16f * shapedPeak[i] + 0.84f * m_slowPeaks[i]);
        }
    }

    {
        QMutexLocker lock(&m_imageMutex);
        uchar *row0 = m_textureImage.scanLine(0);
        uchar *row1 = m_textureImage.scanLine(1);
        uchar *row2 = m_textureImage.scanLine(2);
        uchar *row3 = m_textureImage.scanLine(3);

        const float xtcSpread = 1.0f + static_cast<float>(m_spatialXtc) * 0.18f;

        for (int i = 0; i < kTexWidth; ++i) {
            const float spark = std::clamp((shapedAvg[i] - m_prevBands[i]) * 3.5f, 0.0f, 1.0f);
            const float stereoDiff = std::clamp(std::abs(shapedRight[i] - shapedLeft[i]) * 2.5f, 0.0f, 1.0f);
            m_prevBands[i] = shapedAvg[i];

            // Row 0: R = leftBands, G = avgBands, B = slowVelvetEnvelope, A = 255
            uchar *p0 = row0 + i * 4;
            p0[0] = toByte(shapedLeft[i]);
            p0[1] = toByte(shapedAvg[i]);
            p0[2] = toByte(m_slowBands[i]);
            p0[3] = 255;

            // Row 1: R = rightBands, G = stereoDiff, B = leftBands, A = 255
            uchar *p1 = row1 + i * 4;
            p1[0] = toByte(shapedRight[i]);
            p1[1] = toByte(stereoDiff);
            p1[2] = toByte(shapedLeft[i]);
            p1[3] = 255;

            // Row 2: R = peakCaps, G = transientSpark, B = slowPeak, A = 255
            uchar *p2 = row2 + i * 4;
            p2[0] = toByte(shapedPeak[i]);
            p2[1] = toByte(spark);
            p2[2] = toByte(m_slowPeaks[i]);
            p2[3] = 255;

            // Row 3: 64 time-ordered Lissajous points subsampled cleanly from 128-point trace.
            const int lIdx = std::min(AudioAnalyzer::kLissajousCount - 1, i * 2);
            const QPointF pt = lissajous[lIdx];
            const float lx = std::clamp(static_cast<float>(pt.x()) * (m_bypassed ? 1.0f : xtcSpread),
                                        -1.0f, 1.0f);
            const float ly = std::clamp(static_cast<float>(pt.y()), -1.0f, 1.0f);
            const float lRad = std::clamp(std::hypot(lx, ly), 0.0f, 1.0f);

            uchar *p3 = row3 + i * 4;
            p3[0] = toByte(lx * 0.5f + 0.5f);
            p3[1] = toByte(ly * 0.5f + 0.5f);
            p3[2] = toByte(lRad);
            p3[3] = 255;
        }
        m_textureDirty = true;
    }

    m_frameSerial = m_analyzer->frameSerial();
    m_hasSignal = signalNow;
    m_bassEnergy = m_analyzer->bassEnergy();
    m_midEnergy = m_analyzer->midEnergy();
    m_stereoCorrelation = m_analyzer->stereoCorrelation();
    m_stereoWidth = m_analyzer->stereoWidth();
}

void GpuVisualizerItem::onAnalyzerFrame() {
    if (!m_active || !isVisible()) {
        m_pendingPack = true;
        return;
    }
    packTextureFromAnalyzer();
    emit frameUpdated();
    update();
}

QImage GpuVisualizerItem::debugTextureSnapshot() const {
    QMutexLocker lock(&m_imageMutex);
    return m_textureImage.copy();
}

void GpuVisualizerItem::uploadImageToProvider(QQuickWindow *win) const {
    if (!win || !m_provider)
        return;

    QImage localCopy;
    {
        QMutexLocker lock(&m_imageMutex);
        if (!m_textureDirty && m_provider->texture() != nullptr)
            return;
        localCopy = m_textureImage;
        m_textureDirty = false;
    }

    QSGTexture *tex = win->createTextureFromImage(localCopy, QQuickWindow::TextureIsOpaque);
    if (!tex)
        return;
    tex->setFiltering(QSGTexture::Linear);
    tex->setHorizontalWrapMode(QSGTexture::ClampToEdge);
    tex->setVerticalWrapMode(QSGTexture::ClampToEdge);
    m_provider->setTexture(tex);
}

QSGTextureProvider *GpuVisualizerItem::textureProvider() const {
    if (!m_provider)
        m_provider = new TextureProvider();
    // Guarantee non-null texture immediately on Frame 1 even if ShaderEffect binds before
    // our updatePaintNode() runs (eliminates single-frame black offscreen grabs!).
    if (!m_provider->texture()) {
        if (QQuickWindow *win = window())
            uploadImageToProvider(win);
    }
    return m_provider;
}

QSGNode *GpuVisualizerItem::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) {
    if (!oldNode)
        oldNode = new QSGNode(); // Empty container node: 0 triangles, 0 draw calls!

    if (!m_provider)
        m_provider = new TextureProvider();

    if (QQuickWindow *win = window())
        uploadImageToProvider(win);

    return oldNode;
}

void GpuVisualizerItem::invalidateSceneGraph() {
    delete m_provider;
    m_provider = nullptr;
    m_textureDirty = true;
}

void GpuVisualizerItem::releaseResources() {
    if (m_provider) {
        if (QQuickWindow *win = window()) {
            win->scheduleRenderJob(new ProviderCleanupJob(m_provider),
                                   QQuickWindow::BeforeSynchronizingStage);
        } else {
            delete m_provider;
        }
        m_provider = nullptr;
        m_textureDirty = true;
    }
}

void GpuVisualizerItem::itemChange(ItemChange change, const ItemChangeData &value) {
    if (change == ItemSceneChange) {
        if (m_connectedWindow) {
            disconnect(m_connectedWindow, &QQuickWindow::sceneGraphInvalidated, this,
                       &GpuVisualizerItem::invalidateSceneGraph);
        }
        m_connectedWindow = value.window;
        if (m_connectedWindow) {
            connect(m_connectedWindow, &QQuickWindow::sceneGraphInvalidated, this,
                    &GpuVisualizerItem::invalidateSceneGraph, Qt::DirectConnection);
            m_textureDirty = true;
        }
    } else if (change == ItemVisibleHasChanged && value.boolValue) {
        if (m_active && (m_pendingPack || m_analyzer)) {
            m_pendingPack = false;
            packTextureFromAnalyzer();
            emit frameUpdated();
            update();
        }
    }
    QQuickItem::itemChange(change, value);
}
