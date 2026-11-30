#pragma once

#include <QColor>
#include <QElapsedTimer>
#include <QJsonObject>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

class Theme;

// Self-contained In-App Appearance & Customization Engine for Studio Audio (`omastudio v2.0.0`).
// Provides 22 built-in curated palettes (Studio Originals, Classic Presets, and optional
// Omarchy System Sync), an 8-mode mathematical Color Harmony Generator, 9 per-token color
// overrides, an independent 3-stop Visualizer Gradient Engine, 6 real-time non-destructive
// color grading sliders, live WCAG 2.1 contrast scoring, surface/material/backdrop/3D/layout
// controls, named Blueprints, JSON import/export, and 50-step Undo/Redo.
class ThemeCatalog : public QObject {
    Q_OBJECT

    // Palette catalog & resolved active theme
    Q_PROPERTY(QVariantList themes READ themes NOTIFY themesChanged)
    Q_PROPERTY(QVariantMap activeTheme READ activeTheme NOTIFY activeThemeChanged)
    Q_PROPERTY(int themeCount READ themeCount NOTIFY themesChanged)

    // Theme selection & Color Harmony Generator
    Q_PROPERTY(QString selectedThemeId READ selectedThemeId WRITE setSelectedThemeId NOTIFY styleChanged)
    Q_PROPERTY(QString seedColor READ seedColor WRITE setSeedColor NOTIFY styleChanged)
    Q_PROPERTY(int harmonyMode READ harmonyMode WRITE setHarmonyMode NOTIFY styleChanged)
    Q_PROPERTY(int darkModeOverride READ darkModeOverride WRITE setDarkModeOverride NOTIFY styleChanged)

    // Per-token color overrides ("" = inherit from preset or harmony)
    Q_PROPERTY(QString customBg READ customBg WRITE setCustomBg NOTIFY styleChanged)
    Q_PROPERTY(QString customSurface READ customSurface WRITE setCustomSurface NOTIFY styleChanged)
    Q_PROPERTY(QString customSurfaceElevated READ customSurfaceElevated WRITE setCustomSurfaceElevated NOTIFY styleChanged)
    Q_PROPERTY(QString customBorder READ customBorder WRITE setCustomBorder NOTIFY styleChanged)
    Q_PROPERTY(QString customFg READ customFg WRITE setCustomFg NOTIFY styleChanged)
    Q_PROPERTY(QString customMuted READ customMuted WRITE setCustomMuted NOTIFY styleChanged)
    Q_PROPERTY(QString customPrimary READ customPrimary WRITE setCustomPrimary NOTIFY styleChanged)
    Q_PROPERTY(QString customSecondary READ customSecondary WRITE setCustomSecondary NOTIFY styleChanged)
    Q_PROPERTY(QString customHighlight READ customHighlight WRITE setCustomHighlight NOTIFY styleChanged)

    // Independent Visualizer Gradient Engine
    Q_PROPERTY(int vizPaletteMode READ vizPaletteMode WRITE setVizPaletteMode NOTIFY styleChanged)
    Q_PROPERTY(QString vizLowColor READ vizLowColor WRITE setVizLowColor NOTIFY styleChanged)
    Q_PROPERTY(QString vizMidColor READ vizMidColor WRITE setVizMidColor NOTIFY styleChanged)
    Q_PROPERTY(QString vizHighColor READ vizHighColor WRITE setVizHighColor NOTIFY styleChanged)

    // 6 Real-Time Non-Destructive Color Grading Sliders
    Q_PROPERTY(double gradeHueShift READ gradeHueShift WRITE setGradeHueShift NOTIFY styleChanged)
    Q_PROPERTY(double gradeVibrance READ gradeVibrance WRITE setGradeVibrance NOTIFY styleChanged)
    Q_PROPERTY(double gradeContrast READ gradeContrast WRITE setGradeContrast NOTIFY styleChanged)
    Q_PROPERTY(double gradeTemperature READ gradeTemperature WRITE setGradeTemperature NOTIFY styleChanged)
    Q_PROPERTY(double gradeShadows READ gradeShadows WRITE setGradeShadows NOTIFY styleChanged)
    Q_PROPERTY(double gradeHighlights READ gradeHighlights WRITE setGradeHighlights NOTIFY styleChanged)

    // Real-Time WCAG 2.1 Contrast Checker
    Q_PROPERTY(double textContrastRatio READ textContrastRatio NOTIFY activeThemeChanged)
    Q_PROPERTY(QString textContrastGrade READ textContrastGrade NOTIFY activeThemeChanged)
    Q_PROPERTY(double accentContrastRatio READ accentContrastRatio NOTIFY activeThemeChanged)
    Q_PROPERTY(QString accentContrastGrade READ accentContrastGrade NOTIFY activeThemeChanged)

    // Surface & Material Controls
    Q_PROPERTY(int materialPreset READ materialPreset WRITE setMaterialPreset NOTIFY styleChanged)
    Q_PROPERTY(double glassOpacity READ glassOpacity WRITE setGlassOpacity NOTIFY styleChanged)
    Q_PROPERTY(double borderStrength READ borderStrength WRITE setBorderStrength NOTIFY styleChanged)
    Q_PROPERTY(int cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY styleChanged)
    Q_PROPERTY(double glowIntensity READ glowIntensity WRITE setGlowIntensity NOTIFY styleChanged)

    // Backdrop & Motion Controls
    Q_PROPERTY(int backdropMode READ backdropMode WRITE setBackdropMode NOTIFY styleChanged)
    Q_PROPERTY(double ambientSpeed READ ambientSpeed WRITE setAmbientSpeed NOTIFY styleChanged)
    Q_PROPERTY(double backdropIntensity READ backdropIntensity WRITE setBackdropIntensity NOTIFY styleChanged)
    Q_PROPERTY(bool ecoMode READ ecoMode WRITE setEcoMode NOTIFY styleChanged)

    // 3D & Visualizer Controls
    Q_PROPERTY(double vizSensitivity READ vizSensitivity WRITE setVizSensitivity NOTIFY styleChanged)
    Q_PROPERTY(int viz3dStyle READ viz3dStyle WRITE setViz3dStyle NOTIFY styleChanged)
    Q_PROPERTY(bool viz3dAutoOrbit READ viz3dAutoOrbit WRITE setViz3dAutoOrbit NOTIFY styleChanged)
    Q_PROPERTY(double viz3dBloom READ viz3dBloom WRITE setViz3dBloom NOTIFY styleChanged)
    Q_PROPERTY(double viz3dElevation READ viz3dElevation WRITE setViz3dElevation NOTIFY styleChanged)
    Q_PROPERTY(int vizBarDensity READ vizBarDensity WRITE setVizBarDensity NOTIFY styleChanged)

    // Typography & Layout Controls
    Q_PROPERTY(int uiDensity READ uiDensity WRITE setUiDensity NOTIFY styleChanged)
    Q_PROPERTY(double fontScale READ fontScale WRITE setFontScale NOTIFY styleChanged)
    Q_PROPERTY(int panelPosition READ panelPosition WRITE setPanelPosition NOTIFY styleChanged)
    Q_PROPERTY(bool showFpsPill READ showFpsPill WRITE setShowFpsPill NOTIFY styleChanged)
    Q_PROPERTY(bool showGridLines READ showGridLines WRITE setShowGridLines NOTIFY styleChanged)
    Q_PROPERTY(bool showMeterReadouts READ showMeterReadouts WRITE setShowMeterReadouts NOTIFY styleChanged)
    Q_PROPERTY(bool compactHeader READ compactHeader WRITE setCompactHeader NOTIFY styleChanged)

    // Blueprints & 50-step Undo/Redo History
    Q_PROPERTY(QVariantList blueprints READ blueprints NOTIFY blueprintsChanged)
    Q_PROPERTY(bool canUndo READ canUndo NOTIFY historyChanged)
    Q_PROPERTY(bool canRedo READ canRedo NOTIFY historyChanged)
    Q_PROPERTY(int undoCount READ undoCount NOTIFY historyChanged)
    Q_PROPERTY(int redoCount READ redoCount NOTIFY historyChanged)

public:
    struct Options {
        QString configDir;
        QString omarchyCurrentDir;
        bool debounceSave = true;
    };

    struct StyleState {
        QString selectedThemeId = QStringLiteral("obsidian-aurora");
        QString seedColor = QStringLiteral("#38BDF8");
        int harmonyMode = 0;       // 0=Preset, 1=Mono, 2=Analogous, 3=Comp, 4=Triadic, 5=Split-Comp, 6=Pastel, 7=Neon
        int darkModeOverride = -1; // -1=Auto, 0=Force Light, 1=Force Dark

        QString customBg;
        QString customSurface;
        QString customSurfaceElevated;
        QString customBorder;
        QString customFg;
        QString customMuted;
        QString customPrimary;
        QString customSecondary;
        QString customHighlight;

        int vizPaletteMode = 0; // 0=Follow Theme, 1=Custom 3-Stop, 2=Thermal, 3=Prism, 4=Cyber, 5=Mono OLED
        QString vizLowColor = QStringLiteral("#38BDF8");
        QString vizMidColor = QStringLiteral("#A78BFA");
        QString vizHighColor = QStringLiteral("#5EEAD4");

        double gradeHueShift = 0.0;
        double gradeVibrance = 0.0;
        double gradeContrast = 0.0;
        double gradeTemperature = 0.0;
        double gradeShadows = 0.0;
        double gradeHighlights = 0.0;

        int materialPreset = 0; // 0=Frosted Glass, 1=Obsidian Matte, 2=OLED Pure Black, 3=Brushed Slate, 4=Soft Studio
        double glassOpacity = 0.78;
        double borderStrength = 1.0;
        int cornerRadius = 14;
        double glowIntensity = 1.0;

        int backdropMode = 0; // 0=Aurora Shader, 1=Studio Spotlight, 2=Tech Grid, 3=Pure Solid
        double ambientSpeed = 1.0;
        double backdropIntensity = 1.0;
        bool ecoMode = false;

        double vizSensitivity = 1.0;
        int viz3dStyle = 0; // 0=Lit Solid, 1=Holo Wireframe, 2=Solid + Grid
        bool viz3dAutoOrbit = true;
        double viz3dBloom = 1.0;
        double viz3dElevation = 28.0;
        int vizBarDensity = 48;

        int uiDensity = 1; // 0=Compact, 1=Comfortable, 2=Spacious
        double fontScale = 1.0;
        int panelPosition = 0; // 0=Right, 1=Left
        bool showFpsPill = true;
        bool showGridLines = true;
        bool showMeterReadouts = true;
        bool compactHeader = false;

        bool operator==(const StyleState &o) const;
        bool operator!=(const StyleState &o) const { return !(*this == o); }
    };

    explicit ThemeCatalog(Theme *liveTheme = nullptr, QObject *parent = nullptr);
    explicit ThemeCatalog(const Options &options, Theme *liveTheme = nullptr,
                          QObject *parent = nullptr);
    ~ThemeCatalog() override;

    // Catalog & WCAG getters
    QVariantList themes() const { return m_themes; }
    QVariantMap activeTheme() const { return m_activeTheme; }
    int themeCount() const { return m_themes.size(); }

    double textContrastRatio() const { return m_textContrastRatio; }
    QString textContrastGrade() const { return m_textContrastGrade; }
    double accentContrastRatio() const { return m_accentContrastRatio; }
    QString accentContrastGrade() const { return m_accentContrastGrade; }

    // Style property getters
    QString selectedThemeId() const { return m_state.selectedThemeId; }
    QString seedColor() const { return m_state.seedColor; }
    int harmonyMode() const { return m_state.harmonyMode; }
    int darkModeOverride() const { return m_state.darkModeOverride; }

    QString customBg() const { return m_state.customBg; }
    QString customSurface() const { return m_state.customSurface; }
    QString customSurfaceElevated() const { return m_state.customSurfaceElevated; }
    QString customBorder() const { return m_state.customBorder; }
    QString customFg() const { return m_state.customFg; }
    QString customMuted() const { return m_state.customMuted; }
    QString customPrimary() const { return m_state.customPrimary; }
    QString customSecondary() const { return m_state.customSecondary; }
    QString customHighlight() const { return m_state.customHighlight; }

    int vizPaletteMode() const { return m_state.vizPaletteMode; }
    QString vizLowColor() const { return m_state.vizLowColor; }
    QString vizMidColor() const { return m_state.vizMidColor; }
    QString vizHighColor() const { return m_state.vizHighColor; }

    double gradeHueShift() const { return m_state.gradeHueShift; }
    double gradeVibrance() const { return m_state.gradeVibrance; }
    double gradeContrast() const { return m_state.gradeContrast; }
    double gradeTemperature() const { return m_state.gradeTemperature; }
    double gradeShadows() const { return m_state.gradeShadows; }
    double gradeHighlights() const { return m_state.gradeHighlights; }

    int materialPreset() const { return m_state.materialPreset; }
    double glassOpacity() const { return m_state.glassOpacity; }
    double borderStrength() const { return m_state.borderStrength; }
    int cornerRadius() const { return m_state.cornerRadius; }
    double glowIntensity() const { return m_state.glowIntensity; }

    int backdropMode() const { return m_state.backdropMode; }
    double ambientSpeed() const { return m_state.ambientSpeed; }
    double backdropIntensity() const { return m_state.backdropIntensity; }
    bool ecoMode() const { return m_state.ecoMode; }

    double vizSensitivity() const { return m_state.vizSensitivity; }
    int viz3dStyle() const { return m_state.viz3dStyle; }
    bool viz3dAutoOrbit() const { return m_state.viz3dAutoOrbit; }
    double viz3dBloom() const { return m_state.viz3dBloom; }
    double viz3dElevation() const { return m_state.viz3dElevation; }
    int vizBarDensity() const { return m_state.vizBarDensity; }

    int uiDensity() const { return m_state.uiDensity; }
    double fontScale() const { return m_state.fontScale; }
    int panelPosition() const { return m_state.panelPosition; }
    bool showFpsPill() const { return m_state.showFpsPill; }
    bool showGridLines() const { return m_state.showGridLines; }
    bool showMeterReadouts() const { return m_state.showMeterReadouts; }
    bool compactHeader() const { return m_state.compactHeader; }

    // Blueprints & history getters
    QVariantList blueprints() const { return m_blueprints; }
    bool canUndo() const { return !m_undoStack.isEmpty(); }
    bool canRedo() const { return !m_redoStack.isEmpty(); }
    int undoCount() const { return m_undoStack.size(); }
    int redoCount() const { return m_redoStack.size(); }

    // Style property setters
    void setSelectedThemeId(const QString &id);
    void setSeedColor(const QString &hex);
    void setHarmonyMode(int mode);
    void setDarkModeOverride(int overrideMode);

    void setCustomBg(const QString &hex);
    void setCustomSurface(const QString &hex);
    void setCustomSurfaceElevated(const QString &hex);
    void setCustomBorder(const QString &hex);
    void setCustomFg(const QString &hex);
    void setCustomMuted(const QString &hex);
    void setCustomPrimary(const QString &hex);
    void setCustomSecondary(const QString &hex);
    void setCustomHighlight(const QString &hex);

    void setVizPaletteMode(int mode);
    void setVizLowColor(const QString &hex);
    void setVizMidColor(const QString &hex);
    void setVizHighColor(const QString &hex);

    void setGradeHueShift(double degrees);
    void setGradeVibrance(double amount);
    void setGradeContrast(double amount);
    void setGradeTemperature(double amount);
    void setGradeShadows(double amount);
    void setGradeHighlights(double amount);

    void setMaterialPreset(int preset);
    void setGlassOpacity(double opacity);
    void setBorderStrength(double strength);
    void setCornerRadius(int radius);
    void setGlowIntensity(double intensity);

    void setBackdropMode(int mode);
    void setAmbientSpeed(double speed);
    void setBackdropIntensity(double intensity);
    void setEcoMode(bool eco);

    void setVizSensitivity(double sensitivity);
    void setViz3dStyle(int style);
    void setViz3dAutoOrbit(bool autoOrbit);
    void setViz3dBloom(double bloom);
    void setViz3dElevation(double elevation);
    void setVizBarDensity(int density);

    void setUiDensity(int density);
    void setFontScale(double scale);
    void setPanelPosition(int position);
    void setShowFpsPill(bool show);
    void setShowGridLines(bool show);
    void setShowMeterReadouts(bool show);
    void setCompactHeader(bool compact);

    // Invokable actions for QML
    Q_INVOKABLE bool selectTheme(const QString &id);
    Q_INVOKABLE void cycleFeaturedTheme();
    Q_INVOKABLE void generateFromSeed(const QString &hex, int harmonyMode,
                                      int darkModeOverride = -1);
    Q_INVOKABLE void randomizeHarmony();
    Q_INVOKABLE void setTokenColor(const QString &role, const QString &hex);
    Q_INVOKABLE void resetCustomColors();
    Q_INVOKABLE void resetColorGrading();
    Q_INVOKABLE void resetVisualStyle();

    // Blueprints, JSON Import/Export & Undo/Redo
    Q_INVOKABLE QString saveBlueprint(const QString &name);
    Q_INVOKABLE bool loadBlueprint(const QString &id);
    Q_INVOKABLE bool deleteBlueprint(const QString &id);
    Q_INVOKABLE QString duplicateBlueprint(const QString &id);
    Q_INVOKABLE QString exportStyleJson() const;
    Q_INVOKABLE bool importStyleJson(const QString &json);
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    Q_INVOKABLE void saveNow();

    // Pure color-science helpers exposed for unit tests
    static QVariantMap generateHarmonyPalette(const QColor &seed, int harmonyMode, bool isDark);
    static QVariantMap parseOmarchySystemColors(const QString &content);
    static double relativeLuminance(const QColor &color);
    static double contrastRatio(const QColor &a, const QColor &b);
    static QString contrastGrade(double ratio);

signals:
    void themesChanged();
    void activeThemeChanged();
    void styleChanged();
    void blueprintsChanged();
    void historyChanged();

private:
    void init();
    void buildThemeList();
    void refreshLiveThemeEntry();
    void rebuildActiveTheme();
    void applyState(const StyleState &next, bool recordUndo, const QString &coalesceKey);
    void pushUndoSnapshot(const QString &coalesceKey);

    void loadStyleFromDisk();
    void scheduleSave();
    bool writeStyleToDisk();
    void loadBlueprintsFromDisk();
    QString blueprintsDir() const;

    QVariantMap findThemeEntry(const QString &id) const;
    QVariantMap buildLiveThemeEntry() const;
    static QVariantList buildCuratedPalettes();
    static QJsonObject stateToJson(const StyleState &st);
    static StyleState stateFromJson(const QJsonObject &obj, const StyleState &base);

    Options m_opt;
    QPointer<Theme> m_liveTheme;
    QTimer m_saveDebounce;
    bool m_saveDirty = false;

    StyleState m_state;
    QVariantList m_themes;
    QVariantMap m_activeTheme;
    QVariantList m_blueprints;

    double m_textContrastRatio = 15.0;
    QString m_textContrastGrade = QStringLiteral("AAA");
    double m_accentContrastRatio = 7.5;
    QString m_accentContrastGrade = QStringLiteral("AAA");

    QVector<StyleState> m_undoStack;
    QVector<StyleState> m_redoStack;
    QString m_lastUndoKey;
    QElapsedTimer m_lastUndoTimer;
};
