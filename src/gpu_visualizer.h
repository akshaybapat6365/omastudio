#pragma once

#include <QImage>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QSGTextureProvider>

#include <array>
#include <cstdint>

class AudioAnalyzer;
class QQuickWindow;

// Ultra-lightweight Qt 6 RHI GPU texture provider (`OmaStudio 1.0` -> `GpuVisualizerItem`).
//
// Reads zero-copy `std::array<float, 64>` and `std::array<QPointF, 128>` buffers
// directly from `AudioAnalyzer` and packs them into a tiny 64x4 RGBA8888 texture
// (1,024 bytes total — 1,500x smaller than CPU QPainter frame uploads!).
//
// Texture layout (all alpha bytes = 255 to guarantee zero premultiplied-alpha distortion):
//   Row 0 (v = 0.125): R = leftBands,   G = avgBands,    B = slowVelvetEnvelope, A = 255
//   Row 1 (v = 0.375): R = rightBands,  G = stereoDiff,  B = leftBands,          A = 255
//   Row 2 (v = 0.625): R = peakCaps,    G = sparkDelta,  B = peakSlow,           A = 255
//   Row 3 (v = 0.875): R = lissajous.x, G = lissajous.y, B = lissajousRadius,    A = 255
//
// Consumed directly by QML `ShaderEffect` items (`aurora_spectrum.frag.qsb`,
// `oled_bars.frag.qsb`, `vectorscope.frag.qsb`, and the Live RTA behind `FirCurveItem`).
class GpuVisualizerItem : public QQuickItem {
    Q_OBJECT

    Q_PROPERTY(QObject *analyzer READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QObject *source READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)

    Q_PROPERTY(double bassDepth READ bassDepth WRITE setBassDepth NOTIFY dspChanged)
    Q_PROPERTY(double spatialXtc READ spatialXtc WRITE setSpatialXtc NOTIFY dspChanged)
    Q_PROPERTY(double sensitivity READ sensitivity WRITE setSensitivity NOTIFY dspChanged)
    Q_PROPERTY(bool bypassed READ bypassed WRITE setBypassed NOTIFY dspChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

    Q_PROPERTY(quint64 frameSerial READ frameSerial NOTIFY frameUpdated)
    Q_PROPERTY(bool hasSignal READ hasSignal NOTIFY frameUpdated)
    Q_PROPERTY(double bassEnergy READ bassEnergy NOTIFY frameUpdated)
    Q_PROPERTY(double midEnergy READ midEnergy NOTIFY frameUpdated)
    Q_PROPERTY(double stereoCorrelation READ stereoCorrelation NOTIFY frameUpdated)
    Q_PROPERTY(double stereoWidth READ stereoWidth NOTIFY frameUpdated)

public:
    static constexpr int kTexWidth = 64;
    static constexpr int kTexHeight = 4;

    explicit GpuVisualizerItem(QQuickItem *parent = nullptr);
    ~GpuVisualizerItem() override;

    QObject *analyzer() const;
    void setAnalyzer(QObject *analyzerObj);

    double bassDepth() const { return m_bassDepth; }
    void setBassDepth(double v);

    double spatialXtc() const { return m_spatialXtc; }
    void setSpatialXtc(double v);

    // Extra visual multiplier (default 1.0; AudioAnalyzer already applies global vizSensitivity).
    double sensitivity() const { return m_sensitivity; }
    void setSensitivity(double v);

    bool bypassed() const { return m_bypassed; }
    void setBypassed(bool v);

    bool active() const { return m_active; }
    void setActive(bool v);

    quint64 frameSerial() const { return m_frameSerial; }
    bool hasSignal() const { return m_hasSignal; }
    double bassEnergy() const { return m_bassEnergy; }
    double midEnergy() const { return m_midEnergy; }
    double stereoCorrelation() const { return m_stereoCorrelation; }
    double stereoWidth() const { return m_stereoWidth; }

    bool isTextureProvider() const override { return true; }
    QSGTextureProvider *textureProvider() const override;

    void componentComplete() override;

    // Thread-safe snapshot of the packed 64x4 RGBA8888 texture for unit tests.
    QImage debugTextureSnapshot() const;

signals:
    void analyzerChanged();
    void dspChanged();
    void activeChanged();
    void frameUpdated();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void releaseResources() override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private slots:
    void onAnalyzerFrame();
    void invalidateSceneGraph();

private:
    class TextureProvider;

    void packTextureFromAnalyzer();
    void resetTextureToSilent();
    float shapeBand(int bandIndex, float rawValue) const;
    void uploadImageToProvider(QQuickWindow *win) const;

    QPointer<AudioAnalyzer> m_analyzer;
    QPointer<QQuickWindow> m_connectedWindow;

    double m_bassDepth = 1.0;
    double m_spatialXtc = 0.28;
    double m_sensitivity = 1.0;
    bool m_bypassed = false;
    bool m_active = true;
    bool m_pendingPack = false;

    quint64 m_frameSerial = 0;
    bool m_hasSignal = false;
    double m_bassEnergy = 0.0;
    double m_midEnergy = 0.0;
    double m_stereoCorrelation = 0.0;
    double m_stereoWidth = 0.0;

    bool m_hasSeededSlow = false;
    std::array<float, kTexWidth> m_slowBands{};
    std::array<float, kTexWidth> m_prevBands{};
    std::array<float, kTexWidth> m_slowPeaks{};

    mutable QMutex m_imageMutex;
    QImage m_textureImage;
    mutable bool m_textureDirty = true;
    mutable TextureProvider *m_provider = nullptr;
};
