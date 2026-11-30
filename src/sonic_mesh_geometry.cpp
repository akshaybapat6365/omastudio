#include "sonic_mesh_geometry.h"
#include "audio_analyzer.h"

#include <algorithm>
#include <cmath>
#include <cstddef>
#include <cstring>

namespace {

constexpr float kPi = 3.14159265358979323846f;
constexpr float kTwoPi = 2.0f * kPi;

// Terrain spatial dimensions (QtQuick3D world units).
constexpr float kTerrainWidth = 330.0f;
constexpr float kTerrainDepth = 236.0f;
constexpr float kTerrainMaxHeight = 72.0f;

// Radial ripple basin dimensions.
constexpr float kBasinInnerRadius = 6.0f;
constexpr float kBasinOuterRadius = 148.0f;
constexpr float kBasinMaxHeight = 64.0f;

inline float clampf(float v, float lo, float hi) {
    return std::max(lo, std::min(hi, v));
}

inline float smoothstep(float edge0, float edge1, float x) {
    if (edge1 <= edge0)
        return x < edge0 ? 0.0f : 1.0f;
    const float t = clampf((x - edge0) / (edge1 - edge0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}

inline float srgbToLinear(float c) {
    const float clamped = clampf(c, 0.0f, 1.0f);
    return (clamped <= 0.04045f)
               ? (clamped / 12.92f)
               : std::pow((clamped + 0.055f) / 1.055f, 2.4f);
}

struct LinearRgb {
    float r = 0.0f;
    float g = 0.0f;
    float b = 0.0f;
};

inline LinearRgb toLinearRgb(const QColor &color) {
    const QColor c = color.isValid() ? color : QColor(QStringLiteral("#38BDF8"));
    return {
        srgbToLinear(static_cast<float>(c.redF())),
        srgbToLinear(static_cast<float>(c.greenF())),
        srgbToLinear(static_cast<float>(c.blueF()))
    };
}

inline LinearRgb mixLinear(const LinearRgb &a, const LinearRgb &b, float t) {
    const float u = clampf(t, 0.0f, 1.0f);
    const float inv = 1.0f - u;
    return {
        a.r * inv + b.r * u,
        a.g * inv + b.g * u,
        a.b * inv + b.b * u
    };
}

// Perceptual bass-to-treble sculpting curve so sub-bass rolls warmly,
// vocal/harmonic mids carve sculpted peaks, and upper treble shimmers crisply.
inline float perceptualSculpt(int col, int cols) {
    const float u = static_cast<float>(col) / static_cast<float>(cols - 1);
    const float bassRoll = 1.10f * std::exp(-((u - 0.14f) * (u - 0.14f)) / 0.025f);
    const float midPeak = 0.24f * std::exp(-((u - 0.46f) * (u - 0.46f)) / 0.045f);
    const float airSparkle = 0.18f * std::exp(-((u - 0.80f) * (u - 0.80f)) / 0.032f);
    return 0.88f + bassRoll * 0.24f + midPeak + airSparkle;
}

inline QVector3D safeNormalize(const QVector3D &v) {
    const float lenSq = v.x() * v.x() + v.y() * v.y() + v.z() * v.z();
    if (lenSq < 1e-10f)
        return QVector3D(0.0f, 1.0f, 0.0f);
    const float invLen = 1.0f / std::sqrt(lenSq);
    return QVector3D(v.x() * invLen, v.y() * invLen, v.z() * invLen);
}

} // namespace

SonicMeshGeometry::SonicMeshGeometry(QQuick3DObject *parent)
    : QQuick3DGeometry(parent) {
    initStaticBuffers();
    seedDemoHistory();
}

void SonicMeshGeometry::initStaticBuffers() {
    clear();

    constexpr int kVertexBytes = kVertexCount * static_cast<int>(sizeof(Vertex));
    constexpr int kTriIndexBytes = kIndexCount * static_cast<int>(sizeof(quint16));
    constexpr int kWireIndexBytes = kWireIndexCount * static_cast<int>(sizeof(quint16));

    m_initialVertexBuffer.resize(kVertexBytes);
    std::memset(m_initialVertexBuffer.data(), 0, static_cast<size_t>(kVertexBytes));

    // Pre-build triangle index buffer once (4,410 CCW triangles).
    m_triIndexBuffer.resize(kTriIndexBytes);
    auto *triIndices = reinterpret_cast<quint16 *>(m_triIndexBuffer.data());
    int ptr = 0;
    for (int r = 0; r < kRows - 1; ++r) {
        for (int c = 0; c < kCols - 1; ++c) {
            const quint16 i00 = static_cast<quint16>(r * kCols + c);
            const quint16 i10 = static_cast<quint16>(r * kCols + c + 1);
            const quint16 i01 = static_cast<quint16>((r + 1) * kCols + c);
            const quint16 i11 = static_cast<quint16>((r + 1) * kCols + c + 1);

            // Counter-clockwise winding viewed from +Y looking down onto XZ plane.
            triIndices[ptr++] = i00;
            triIndices[ptr++] = i10;
            triIndices[ptr++] = i11;

            triIndices[ptr++] = i00;
            triIndices[ptr++] = i11;
            triIndices[ptr++] = i01;
        }
    }

    // Pre-build clean quad-lattice wireframe index buffer once (4,508 segments, zero diagonal clutter).
    m_wireIndexBuffer.resize(kWireIndexBytes);
    auto *wireIndices = reinterpret_cast<quint16 *>(m_wireIndexBuffer.data());
    int wptr = 0;
    // Horizontal frequency wave contour lines.
    for (int r = 0; r < kRows; ++r) {
        for (int c = 0; c < kCols - 1; ++c) {
            wireIndices[wptr++] = static_cast<quint16>(r * kCols + c);
            wireIndices[wptr++] = static_cast<quint16>(r * kCols + c + 1);
        }
    }
    // Longitudinal time-history stream lines.
    for (int c = 0; c < kCols; ++c) {
        for (int r = 0; r < kRows - 1; ++r) {
            wireIndices[wptr++] = static_cast<quint16>(r * kCols + c);
            wireIndices[wptr++] = static_cast<quint16>((r + 1) * kCols + c);
        }
    }

    setStride(static_cast<int>(sizeof(Vertex)));
    addAttribute(Attribute::PositionSemantic, static_cast<int>(offsetof(Vertex, px)), Attribute::F32Type);
    addAttribute(Attribute::NormalSemantic, static_cast<int>(offsetof(Vertex, nx)), Attribute::F32Type);
    addAttribute(Attribute::ColorSemantic, static_cast<int>(offsetof(Vertex, r)), Attribute::F32Type);
    addAttribute(Attribute::IndexSemantic, 0, Attribute::U16Type);

    setVertexData(m_initialVertexBuffer);
    applyTopology();
    setBounds(QVector3D(-185.0f, -15.0f, -160.0f), QVector3D(185.0f, 130.0f, 160.0f));
}

void SonicMeshGeometry::applyTopology() {
    if (m_wireframe) {
        setPrimitiveType(QQuick3DGeometry::PrimitiveType::Lines);
        setIndexData(m_wireIndexBuffer);
    } else {
        setPrimitiveType(QQuick3DGeometry::PrimitiveType::Triangles);
        setIndexData(m_triIndexBuffer);
    }
}

QObject *SonicMeshGeometry::analyzer() const {
    return m_analyzer.data();
}

void SonicMeshGeometry::setAnalyzer(QObject *analyzerObj) {
    auto *next = qobject_cast<AudioAnalyzer *>(analyzerObj);
    if (m_analyzer.data() == next)
        return;

    if (m_analyzer)
        disconnect(m_analyzer, nullptr, this, nullptr);

    m_analyzer = next;
    m_lastFrameSerial = 0;

    if (m_analyzer) {
        connect(m_analyzer, &AudioAnalyzer::frameUpdated,
                this, &SonicMeshGeometry::onAnalyzerFrame);
        connect(m_analyzer, &AudioAnalyzer::demoModeChanged,
                this, &SonicMeshGeometry::onAnalyzerDemoModeChanged);

        // If the analyzer already has a frozen demo or live frame ready
        // (e.g. offscreen QA capture), seed a full landscape leading into it.
        if (m_analyzer->demoMode() || m_analyzer->hasSignal()) {
            seedDemoHistory();
            m_lastFrameSerial = m_analyzer->frameSerial();
        }
    }

    emit analyzerChanged();
}

void SonicMeshGeometry::setPrimaryColor(const QColor &color) {
    if (!color.isValid() || m_primaryColor == color)
        return;
    m_primaryColor = color;
    emit colorsChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setSecondaryColor(const QColor &color) {
    if (!color.isValid() || m_secondaryColor == color)
        return;
    m_secondaryColor = color;
    emit colorsChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setHighlightColor(const QColor &color) {
    if (!color.isValid() || m_highlightColor == color)
        return;
    m_highlightColor = color;
    emit colorsChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setSurfaceColor(const QColor &color) {
    if (!color.isValid() || m_surfaceColor == color)
        return;
    m_surfaceColor = color;
    emit colorsChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setSensitivity(double value) {
    const double clamped = std::clamp(value, 0.25, 2.5);
    if (std::abs(m_sensitivity - clamped) < 1e-4)
        return;
    m_sensitivity = clamped;
    emit sensitivityChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setMeshStyle(int style) {
    const int normalized = (style == RadialRippleBasin) ? RadialRippleBasin : FrequencyTerrain;
    if (m_meshStyle == normalized)
        return;
    m_meshStyle = normalized;
    emit meshStyleChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setWireframe(bool wireframe) {
    if (m_wireframe == wireframe)
        return;
    m_wireframe = wireframe;
    applyTopology();
    emit wireframeChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setBypassed(bool bypassed) {
    if (m_bypassed == bypassed)
        return;
    m_bypassed = bypassed;
    emit bypassedChanged();
    rebuildVertices();
}

void SonicMeshGeometry::setActive(bool active) {
    if (m_active == active)
        return;
    m_active = active;
    emit activeChanged();
    if (m_active && m_dirty) {
        m_dirty = false;
        rebuildVertices();
    }
}

void SonicMeshGeometry::seedDemoHistory() {
    // Sculpt a rich, musical 36-row scrolling harmonic terrain so frame 1
    // immediately showcases dramatic rolling sub-bass foothills, twin vocal/harmonic
    // alpine crests, and crystalline treble ridges receding into the horizon.
    const bool hasAnalyzerBands = m_analyzer && (m_analyzer->hasSignal() || m_analyzer->demoMode());
    const auto *liveLeft = hasAnalyzerBands ? &m_analyzer->leftBands() : nullptr;
    const auto *liveRight = hasAnalyzerBands ? &m_analyzer->rightBands() : nullptr;

    for (int r = 0; r < kRows; ++r) {
        const float rt = static_cast<float>(r) / static_cast<float>(kRows - 1);
        const float timeWave = rt * 4.4f;

        for (int c = 0; c < kCols; ++c) {
            const float u = static_cast<float>(c) / static_cast<float>(kCols - 1);

            const float subCenter = 0.13f + 0.032f * std::sin(timeWave * 1.15f + 0.4f);
            const float subAmp = 0.72f + 0.20f * std::sin(timeWave * 1.70f + 0.3f);
            const float sub = subAmp * std::exp(-((u - subCenter) * (u - subCenter)) / 0.0085f);

            const float lowMidCenter = 0.32f + 0.045f * std::cos(timeWave * 0.92f + 0.7f);
            const float lowMidAmp = 0.68f + 0.24f * std::sin(timeWave * 1.35f + 1.5f);
            const float lowMid = lowMidAmp * std::exp(-((u - lowMidCenter) * (u - lowMidCenter)) / 0.0110f);

            const float presenceCenter = 0.54f + 0.055f * std::sin(timeWave * 1.28f + 2.2f);
            const float presenceAmp = 0.78f + 0.22f * std::cos(timeWave * 1.85f + 0.6f);
            const float presence = presenceAmp * std::exp(-((u - presenceCenter) * (u - presenceCenter)) / 0.0095f);

            const float airCenter = 0.76f + 0.042f * std::cos(timeWave * 1.55f + 1.1f);
            const float airAmp = 0.56f + 0.22f * std::sin(timeWave * 2.10f + 2.8f);
            const float air = airAmp * std::exp(-((u - airCenter) * (u - airCenter)) / 0.0075f);

            const float harmonicRipple =
                0.08f * (0.5f + 0.5f * std::sin(u * 22.0f - timeWave * 2.1f))
                + 0.05f * (0.5f + 0.5f * std::cos(u * 13.0f + timeWave * 1.6f));

            float h = clampf(0.06f + sub + lowMid * 0.92f + presence * 0.96f + air * 0.84f + harmonicRipple,
                             0.03f, 1.05f);
            float stereo = 0.45f * std::sin(u * 9.0f + timeWave * 1.3f);

            // Blend front 6 rows smoothly into live analyzer bands when present.
            if (liveLeft && liveRight && r < 6) {
                const float l = clampf((*liveLeft)[static_cast<size_t>(c)], 0.0f, 1.25f);
                const float ri = clampf((*liveRight)[static_cast<size_t>(c)], 0.0f, 1.25f);
                const float liveEnergy = 0.62f * std::max(l, ri) + 0.38f * 0.5f * (l + ri);
                if (liveEnergy > 0.01f) {
                    const float blend = (1.0f - static_cast<float>(r) / 6.0f) * 0.72f;
                    h = h * (1.0f - blend) + clampf(liveEnergy * 1.08f, 0.04f, 1.15f) * blend;
                    stereo = stereo * (1.0f - blend) + clampf(ri - l, -1.0f, 1.0f) * blend;
                }
            }

            m_history[static_cast<size_t>(r * kCols + c)] = h;
            m_stereoHistory[static_cast<size_t>(r * kCols + c)] = stereo;
        }
    }

    m_ripplePhase = 0.65f;
    rebuildVertices();
}

void SonicMeshGeometry::syncHistoryFrom(QObject *otherObj) {
    const auto *other = qobject_cast<const SonicMeshGeometry *>(otherObj);
    if (!other || other == this)
        return;
    m_history = other->m_history;
    m_stereoHistory = other->m_stereoHistory;
    m_ripplePhase = other->m_ripplePhase;
    m_lastFrameSerial = other->m_lastFrameSerial;
    m_dirty = false;
    rebuildVertices();
}

void SonicMeshGeometry::pushFrame() {
    onAnalyzerFrame();
}

void SonicMeshGeometry::onAnalyzerDemoModeChanged() {
    if (!m_analyzer)
        return;
    if (m_analyzer->demoMode())
        seedDemoHistory();
}

void SonicMeshGeometry::onAnalyzerFrame() {
    if (!m_analyzer)
        return;

    const uint64_t serial = m_analyzer->frameSerial();
    if (serial != 0 && serial == m_lastFrameSerial)
        return;
    m_lastFrameSerial = serial;

    if (!m_active) {
        m_dirty = true;
        return;
    }

    ingestLiveBands(m_analyzer->leftBands(), m_analyzer->rightBands());
    rebuildVertices();
}

void SonicMeshGeometry::ingestLiveBands(const std::array<float, kCols> &left,
                                        const std::array<float, kCols> &right) {
    // Shift existing history back one time row in-place (zero allocations).
    std::memmove(m_history.data() + kCols,
                 m_history.data(),
                 static_cast<size_t>((kRows - 1) * kCols) * sizeof(float));
    std::memmove(m_stereoHistory.data() + kCols,
                 m_stereoHistory.data(),
                 static_cast<size_t>((kRows - 1) * kCols) * sizeof(float));

    float peakEnergy = 0.0f;
    for (int c = 0; c < kCols; ++c) {
        const float l = clampf(left[static_cast<size_t>(c)], 0.0f, 1.4f);
        const float r = clampf(right[static_cast<size_t>(c)], 0.0f, 1.4f);
        const float combined = 0.58f * std::max(l, r) + 0.42f * 0.5f * (l + r);
        peakEnergy = std::max(peakEnergy, combined);
        m_smoothedRow[static_cast<size_t>(c)] = combined;
        m_smoothedStereo[static_cast<size_t>(c)] = clampf(r - l, -1.0f, 1.0f);
    }

    m_ripplePhase = std::fmod(m_ripplePhase + 0.085f, kTwoPi * 64.0f);

    // Horizontal 3-tap acoustic smoothing kernel [0.20, 0.60, 0.20] so peaks form
    // silky sculptural mountain ridges rather than jagged single-column spikes.
    for (int c = 0; c < kCols; ++c) {
        const int cPrev = std::max(0, c - 1);
        const int cNext = std::min(kCols - 1, c + 1);
        float energy = 0.20f * m_smoothedRow[static_cast<size_t>(cPrev)]
                     + 0.60f * m_smoothedRow[static_cast<size_t>(c)]
                     + 0.20f * m_smoothedRow[static_cast<size_t>(cNext)];

        if (peakEnergy < 0.008f) {
            const float u = static_cast<float>(c) / static_cast<float>(kCols - 1);
            energy = 0.035f + 0.025f * (0.5f + 0.5f * std::sin(u * 10.0f + m_ripplePhase * 0.45f));
        }

        const float prevFront = m_history[static_cast<size_t>(kCols + c)];
        const float eased = (energy > prevFront)
                                ? (prevFront * 0.22f + energy * 0.78f)
                                : (prevFront * 0.42f + energy * 0.58f);

        m_history[static_cast<size_t>(c)] = clampf(eased, 0.0f, 1.35f);
        m_stereoHistory[static_cast<size_t>(c)] =
            0.25f * m_smoothedStereo[static_cast<size_t>(cPrev)]
            + 0.50f * m_smoothedStereo[static_cast<size_t>(c)]
            + 0.25f * m_smoothedStereo[static_cast<size_t>(cNext)];
    }
}

void SonicMeshGeometry::paintVertexColor(Vertex &v, float heightNorm, float stereoBias,
                                         int col, int row, bool radial) const {
    const LinearRgb surfLin = toLinearRgb(m_surfaceColor);
    const LinearRgb primLin = toLinearRgb(m_primaryColor);
    const LinearRgb secLin = toLinearRgb(m_secondaryColor);
    const LinearRgb hiLin = toLinearRgb(m_highlightColor);

    if (m_bypassed) {
        const float lum = (m_wireframe ? 0.14f : 0.045f) + 0.16f * clampf(heightNorm, 0.0f, 1.0f);
        v.r = lum * 0.94f;
        v.g = lum * 0.98f;
        v.b = lum * 1.05f;
        v.a = 1.0f;
        return;
    }

    const float h = clampf(heightNorm, 0.0f, 1.15f);
    // Deep velvety obsidian valley base tinted subtly with primary jewel (brighter floor in Holo Wireframe).
    const float valleyTint = m_wireframe ? 0.42f : 0.10f;
    const LinearRgb valleyColor = {
        surfLin.r * 0.35f + primLin.r * valleyTint,
        surfLin.g * 0.35f + primLin.g * valleyTint,
        surfLin.b * 0.38f + primLin.b * (valleyTint + 0.02f)
    };

    // Pronounced 3-stop jewel ramp (valley -> vizLow -> vizMid -> vizHigh) with subtle
    // left-to-right stereo harmonic shift so all three palette hues shine distinctly.
    const float freqRatio = radial
                                ? std::abs(std::sin(static_cast<float>(col) / static_cast<float>(kCols - 1) * kPi))
                                : (static_cast<float>(col) / static_cast<float>(kCols - 1));
    const LinearRgb lowStop = mixLinear(primLin, secLin, clampf(freqRatio * 0.28f + stereoBias * 0.10f, 0.0f, 0.38f));
    const LinearRgb midStop = mixLinear(secLin, primLin, clampf((1.0f - freqRatio) * 0.22f, 0.0f, 0.25f));

    LinearRgb colOut;
    if (h < 0.26f) {
        colOut = mixLinear(valleyColor, lowStop, smoothstep(0.01f, 0.26f, h));
    } else if (h < 0.64f) {
        colOut = mixLinear(lowStop, midStop, smoothstep(0.26f, 0.64f, h));
    } else {
        colOut = mixLinear(midStop, hiLin, smoothstep(0.64f, 0.98f, h));
    }

    if (!m_wireframe) {
        // Subtle holographic topographic contour sheen baked into solid vertex color.
        const bool majorCol = (col % 8 == 0);
        const bool majorRow = (row % 6 == 0);
        const float gridAccent = (majorCol ? 0.045f : 0.0f) + (majorRow ? 0.038f : 0.0f);
        if (gridAccent > 0.0f) {
            const float ridgeScale = 0.25f + 0.75f * clampf(h, 0.0f, 1.0f);
            colOut.r += (primLin.r * 0.45f + hiLin.r * 0.55f) * gridAccent * ridgeScale;
            colOut.g += (primLin.g * 0.45f + hiLin.g * 0.55f) * gridAccent * ridgeScale;
            colOut.b += (primLin.b * 0.45f + hiLin.b * 0.55f) * gridAccent * ridgeScale;
        }
    }

    // Controlled HDR crest lift so ACES bloom illuminates alpine peaks without blowing out valleys.
    const float wireLift = m_wireframe ? 1.32f : 0.92f;
    const float crestBoost = (1.0f + 0.42f * smoothstep(0.66f, 1.04f, h)) * wireLift;
    const float depthFade = radial
                                ? (1.0f - 0.26f * smoothstep(0.72f, 1.0f, static_cast<float>(row) / static_cast<float>(kRows - 1)))
                                : (1.0f - 0.32f * smoothstep(0.62f, 1.0f, static_cast<float>(row) / static_cast<float>(kRows - 1)));

    v.r = colOut.r * crestBoost * depthFade;
    v.g = colOut.g * crestBoost * depthFade;
    v.b = colOut.b * crestBoost * depthFade;
    v.a = 1.0f;
}

void SonicMeshGeometry::rebuildTerrainVertices() {
    const float sens = static_cast<float>(m_sensitivity);
    const float bypassScale = m_bypassed ? 0.14f : 1.0f;

    for (int r = 0; r < kRows; ++r) {
        const float vNorm = static_cast<float>(r) / static_cast<float>(kRows - 1);
        const float z = (0.5f - vNorm) * kTerrainDepth;

        const float frontBevel = smoothstep(0.0f, 0.065f, vNorm);
        const float backTaper = 1.0f - 0.52f * smoothstep(0.32f, 1.0f, vNorm);
        const float rowEnvelope = frontBevel * backTaper;

        for (int c = 0; c < kCols; ++c) {
            const float uNorm = static_cast<float>(c) / static_cast<float>(kCols - 1);
            const float x = (uNorm - 0.5f) * kTerrainWidth;

            const float sideTaper = smoothstep(0.0f, 0.055f, uNorm)
                                  * smoothstep(0.0f, 0.055f, 1.0f - uNorm);

            const size_t idx = static_cast<size_t>(r * kCols + c);
            const float raw = m_history[idx];
            const float sculpted = clampf(raw * sens * perceptualSculpt(c, kCols), 0.0f, 1.38f);
            const float shaped = std::pow(sculpted, 1.24f);
            const float heightNorm = clampf(shaped * rowEnvelope * sideTaper, 0.0f, 1.15f);
            const float y = heightNorm * kTerrainMaxHeight * bypassScale;

            Vertex &v = m_vertices[idx];
            v.px = x;
            v.py = y;
            v.pz = z;
            paintVertexColor(v, heightNorm, m_stereoHistory[idx], c, r, /*radial=*/false);
        }
    }

    for (int r = 0; r < kRows; ++r) {
        const int rPrev = std::max(0, r - 1);
        const int rNext = std::min(kRows - 1, r + 1);
        for (int c = 0; c < kCols; ++c) {
            const int cPrev = std::max(0, c - 1);
            const int cNext = std::min(kCols - 1, c + 1);

            const Vertex &vL = m_vertices[static_cast<size_t>(r * kCols + cPrev)];
            const Vertex &vR = m_vertices[static_cast<size_t>(r * kCols + cNext)];
            const Vertex &vF = m_vertices[static_cast<size_t>(rPrev * kCols + c)];
            const Vertex &vB = m_vertices[static_cast<size_t>(rNext * kCols + c)];

            const QVector3D tangentX(vR.px - vL.px, vR.py - vL.py, vR.pz - vL.pz);
            const QVector3D tangentZ(vB.px - vF.px, vB.py - vF.py, vB.pz - vF.pz);
            const QVector3D n = safeNormalize(QVector3D::crossProduct(tangentX, tangentZ));

            Vertex &v = m_vertices[static_cast<size_t>(r * kCols + c)];
            v.nx = n.x();
            v.ny = n.y();
            v.nz = n.z();
        }
    }

    // Push wireframe lattice gently outward along true surface normals so Solid + Grid
    // lines hover crisply over every steep slope and valley without depth occlusion.
    if (m_wireframe) {
        for (Vertex &v : m_vertices) {
            v.px += v.nx * 0.70f;
            v.py += v.ny * 0.70f;
            v.pz += v.nz * 0.70f;
        }
    }
}

void SonicMeshGeometry::rebuildRippleVertices() {
    const float sens = static_cast<float>(m_sensitivity);
    const float bypassScale = m_bypassed ? 0.14f : 1.0f;

    for (int r = 0; r < kRows; ++r) {
        const float rNorm = static_cast<float>(r) / static_cast<float>(kRows - 1);
        const float radius = kBasinInnerRadius + rNorm * (kBasinOuterRadius - kBasinInnerRadius);

        const float outerFade = smoothstep(0.0f, 0.18f, 1.0f - rNorm);
        const float standingWave = 0.55f + 0.45f * std::cos(rNorm * 5.0f * kPi - m_ripplePhase);

        for (int c = 0; c < kCols; ++c) {
            const float cNorm = static_cast<float>(c) / static_cast<float>(kCols - 1);
            const float theta = cNorm * kTwoPi;

            const float sym = (cNorm <= 0.5f) ? (cNorm * 2.0f) : ((1.0f - cNorm) * 2.0f);
            const int bandIdx = std::clamp(static_cast<int>(std::lround(sym * static_cast<float>(kCols - 1))),
                                           0, kCols - 1);

            const size_t histIdx = static_cast<size_t>(r * kCols + bandIdx);
            const float raw = m_history[histIdx];
            const float sculpted = clampf(raw * sens * perceptualSculpt(bandIdx, kCols), 0.0f, 1.35f);
            const float centerLift = 0.34f * std::exp(-rNorm * rNorm * 14.0f) * (0.5f + 0.5f * sculpted);
            const float rippleH = std::pow(sculpted, 1.18f) * (0.45f + 0.55f * standingWave);
            const float heightNorm = clampf((rippleH + centerLift) * outerFade, 0.0f, 1.15f);

            Vertex &v = m_vertices[static_cast<size_t>(r * kCols + c)];
            v.px = radius * std::cos(theta);
            v.py = heightNorm * kBasinMaxHeight * bypassScale;
            v.pz = radius * std::sin(theta);

            const float stereoBias = m_stereoHistory[histIdx] * (std::cos(theta) >= 0.0f ? 1.0f : -1.0f);
            paintVertexColor(v, heightNorm, stereoBias, c, r, /*radial=*/true);
        }
    }

    for (int r = 0; r < kRows; ++r) {
        const int rPrev = std::max(0, r - 1);
        const int rNext = std::min(kRows - 1, r + 1);
        for (int c = 0; c < kCols; ++c) {
            const int cPrev = (c == 0) ? (kCols - 2) : (c - 1);
            const int cNext = (c == kCols - 1) ? 1 : (c + 1);

            const Vertex &vPrevC = m_vertices[static_cast<size_t>(r * kCols + cPrev)];
            const Vertex &vNextC = m_vertices[static_cast<size_t>(r * kCols + cNext)];
            const Vertex &vIn = m_vertices[static_cast<size_t>(rPrev * kCols + c)];
            const Vertex &vOut = m_vertices[static_cast<size_t>(rNext * kCols + c)];

            const QVector3D tangentC(vNextC.px - vPrevC.px, vNextC.py - vPrevC.py, vNextC.pz - vPrevC.pz);
            const QVector3D tangentR(vOut.px - vIn.px, vOut.py - vIn.py, vOut.pz - vIn.pz);
            const QVector3D n = safeNormalize(QVector3D::crossProduct(tangentC, tangentR));

            Vertex &v = m_vertices[static_cast<size_t>(r * kCols + c)];
            v.nx = n.x();
            v.ny = n.y();
            v.nz = n.z();
        }
    }

    // Push wireframe lattice gently outward along true surface normals so Solid + Grid
    // lines hover crisply over every steep slope and valley without depth occlusion.
    if (m_wireframe) {
        for (Vertex &v : m_vertices) {
            v.px += v.nx * 0.70f;
            v.py += v.ny * 0.70f;
            v.pz += v.nz * 0.70f;
        }
    }
}

void SonicMeshGeometry::rebuildVertices() {
    if (m_meshStyle == RadialRippleBasin)
        rebuildRippleVertices();
    else
        rebuildTerrainVertices();

    constexpr int kVertexBytes = kVertexCount * static_cast<int>(sizeof(Vertex));
    // Zero-allocation raw view copied directly into QtQuick3DGeometry's pre-sized buffer.
    setVertexData(0, QByteArray::fromRawData(reinterpret_cast<const char *>(m_vertices.data()),
                                             kVertexBytes));
    update();
}
