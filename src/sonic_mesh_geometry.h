#pragma once

#include <QByteArray>
#include <QColor>
#include <QObject>
#include <QPointer>
#include <QQuick3DGeometry>
#include <QVector3D>

#include <array>
#include <cstdint>

class AudioAnalyzer;

// Real-time 60 fps native GPU procedural 3D audio-spectrum geometry for QtQuick3D.
//
// Builds a 64 frequency-column x 36 time-history-row mesh (2,304 vertices,
// 4,410 triangles in solid mode, or 4,508 clean quad-lattice line segments in
// holographic wireframe mode) with interleaved Position (vec3) + Normal (vec3)
// + Color (vec4) attributes using pre-allocated buffers (zero heap allocations
// per frame).
//
// Supports two sculptural 3D forms:
//   0 = 3D Frequency Terrain (scrolling bass-to-treble alpine wave landscape)
//   1 = 3D Radial Ripple Basin (concentric stereo cymatics resonance basin)
class SonicMeshGeometry : public QQuick3DGeometry {
    Q_OBJECT

    Q_PROPERTY(QObject *analyzer READ analyzer WRITE setAnalyzer NOTIFY analyzerChanged)
    Q_PROPERTY(QColor primaryColor READ primaryColor WRITE setPrimaryColor NOTIFY colorsChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor WRITE setSecondaryColor NOTIFY colorsChanged)
    Q_PROPERTY(QColor highlightColor READ highlightColor WRITE setHighlightColor NOTIFY colorsChanged)
    Q_PROPERTY(QColor surfaceColor READ surfaceColor WRITE setSurfaceColor NOTIFY colorsChanged)
    Q_PROPERTY(double sensitivity READ sensitivity WRITE setSensitivity NOTIFY sensitivityChanged)
    Q_PROPERTY(int meshStyle READ meshStyle WRITE setMeshStyle NOTIFY meshStyleChanged)
    Q_PROPERTY(bool wireframe READ wireframe WRITE setWireframe NOTIFY wireframeChanged)
    Q_PROPERTY(bool bypassed READ bypassed WRITE setBypassed NOTIFY bypassedChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

    Q_PROPERTY(int columns READ columns CONSTANT)
    Q_PROPERTY(int rows READ rows CONSTANT)
    Q_PROPERTY(int vertexCount READ vertexCount CONSTANT)
    Q_PROPERTY(int triangleCount READ triangleCount CONSTANT)

public:
    enum MeshStyle {
        FrequencyTerrain = 0,
        RadialRippleBasin = 1
    };
    Q_ENUM(MeshStyle)

    static constexpr int kCols = 64;
    static constexpr int kRows = 36;
    static constexpr int kVertexCount = kCols * kRows;
    static constexpr int kTriangleCount = (kCols - 1) * (kRows - 1) * 2;
    static constexpr int kIndexCount = kTriangleCount * 3;
    // Clean quad-lattice wireframe (horizontal frequency ridges + vertical time ribs).
    static constexpr int kWireSegmentCount = kRows * (kCols - 1) + kCols * (kRows - 1);
    static constexpr int kWireIndexCount = kWireSegmentCount * 2;

    explicit SonicMeshGeometry(QQuick3DObject *parent = nullptr);
    ~SonicMeshGeometry() override = default;

    QObject *analyzer() const;
    void setAnalyzer(QObject *analyzerObj);

    QColor primaryColor() const { return m_primaryColor; }
    void setPrimaryColor(const QColor &color);

    QColor secondaryColor() const { return m_secondaryColor; }
    void setSecondaryColor(const QColor &color);

    QColor highlightColor() const { return m_highlightColor; }
    void setHighlightColor(const QColor &color);

    QColor surfaceColor() const { return m_surfaceColor; }
    void setSurfaceColor(const QColor &color);

    double sensitivity() const { return m_sensitivity; }
    void setSensitivity(double value);

    int meshStyle() const { return m_meshStyle; }
    void setMeshStyle(int style);

    bool wireframe() const { return m_wireframe; }
    void setWireframe(bool wireframe);

    bool bypassed() const { return m_bypassed; }
    void setBypassed(bool bypassed);

    bool active() const { return m_active; }
    void setActive(bool active);

    int columns() const { return kCols; }
    int rows() const { return kRows; }
    int vertexCount() const { return kVertexCount; }
    int triangleCount() const { return kTriangleCount; }

    // Populates all 36 time-history rows with a rich, deterministic musical
    // multi-ridge landscape so frame 1 (and offscreen QA captures) immediately
    // display a lush 3D terrain without waiting for 36 live frames.
    Q_INVOKABLE void seedDemoHistory();

    // Copies history buffers directly from another SonicMeshGeometry so a
    // Solid + Grid wireframe overlay stays 100% frame-locked with zero drift.
    Q_INVOKABLE void syncHistoryFrom(QObject *otherObj);

    // Advances one frame directly from the attached AudioAnalyzer (useful for tests).
    Q_INVOKABLE void pushFrame();

signals:
    void analyzerChanged();
    void colorsChanged();
    void sensitivityChanged();
    void meshStyleChanged();
    void wireframeChanged();
    void bypassedChanged();
    void activeChanged();

private slots:
    void onAnalyzerFrame();
    void onAnalyzerDemoModeChanged();

private:
    struct Vertex {
        float px, py, pz;
        float nx, ny, nz;
        float r, g, b, a;
    };
    static_assert(sizeof(Vertex) == 40, "SonicMeshGeometry::Vertex must stay tightly packed (40 bytes)");

    void initStaticBuffers();
    void applyTopology();
    void ingestLiveBands(const std::array<float, kCols> &left,
                         const std::array<float, kCols> &right);
    void rebuildVertices();
    void rebuildTerrainVertices();
    void rebuildRippleVertices();
    void paintVertexColor(Vertex &v, float heightNorm, float stereoBias,
                          int col, int row, bool radial) const;

    QPointer<AudioAnalyzer> m_analyzer;
    QColor m_primaryColor = QColor(QStringLiteral("#38BDF8"));
    QColor m_secondaryColor = QColor(QStringLiteral("#A78BFA"));
    QColor m_highlightColor = QColor(QStringLiteral("#5EEAD4"));
    QColor m_surfaceColor = QColor(QStringLiteral("#060914"));

    double m_sensitivity = 1.0;
    int m_meshStyle = FrequencyTerrain;
    bool m_wireframe = false;
    bool m_bypassed = false;
    bool m_active = true;
    bool m_dirty = false;
    uint64_t m_lastFrameSerial = 0;
    float m_ripplePhase = 0.0f;

    // Pre-allocated member buffers (zero per-frame heap allocations).
    std::array<float, kRows * kCols> m_history{};
    std::array<float, kRows * kCols> m_stereoHistory{};
    std::array<float, kCols> m_smoothedRow{};
    std::array<float, kCols> m_smoothedStereo{};
    std::array<Vertex, kVertexCount> m_vertices{};
    QByteArray m_initialVertexBuffer;
    QByteArray m_triIndexBuffer;
    QByteArray m_wireIndexBuffer;
};
