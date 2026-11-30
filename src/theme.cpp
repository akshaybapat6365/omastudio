// Theme watching follows Omacut (MIT, David Heinemeier Hansson).
#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QStandardPaths>
#include <cmath>

namespace {

QString blendHex(const QString &aHex, const QString &bHex, double t) {
    const QColor a(aHex);
    const QColor b(bHex);
    if (!a.isValid())
        return b.isValid() ? b.name() : aHex;
    if (!b.isValid())
        return a.name();
    const double u = 1.0 - t;
    const int r = qBound(0, static_cast<int>(std::lround(a.red() * u + b.red() * t)), 255);
    const int g = qBound(0, static_cast<int>(std::lround(a.green() * u + b.green() * t)), 255);
    const int bl = qBound(0, static_cast<int>(std::lround(a.blue() * u + b.blue() * t)), 255);
    return QColor(r, g, bl).name();
}

} // namespace

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + QStringLiteral("/.local/state/omarchy/current")
                                      : directory) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl asynchronously rather than blocking GUI.
    m_hyprctl = !hyprctl.isEmpty()
                    ? hyprctl
                    : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                          ? QStandardPaths::findExecutable(QStringLiteral("hyprctl"))
                          : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this,
            [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this,
            [this](int code, QProcess::ExitStatus status) {
                m_roundingTimeout.stop();
                const auto value =
                    QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput())
                        .object()
                        .value(QStringLiteral("int"));
                if (code != 0 || status != QProcess::NormalExit || !value.isDouble() ||
                    value.toInt(-1) < 0)
                    return;
                if (value.toInt() != m_radius) {
                    m_radius = value.toInt();
                    emit changed();
                }
            });
    // Calm 4s poll in live GUI; 1s when an explicit test hyprctl mock is injected.
    m_roundingPoll.setInterval(hyprctl.isEmpty() ? 4000 : 1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    m_roundingPoll.stop();
    m_roundingTimeout.stop();
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(100); // Destructor-only bounded cleanup
    }
}

void Theme::setWindowActive(bool active) {
    if (m_windowActive == active)
        return;
    m_windowActive = active;
    if (m_hyprctl.isEmpty())
        return;
    if (m_windowActive) {
        if (!m_roundingPoll.isActive())
            m_roundingPoll.start();
        refreshRounding();
    } else {
        m_roundingPoll.stop();
    }
}

void Theme::refreshRounding() {
    if (!m_windowActive || m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl,
                            {QStringLiteral("-j"), QStringLiteral("getoption"),
                             QStringLiteral("decoration:rounding")});
    m_roundingTimeout.start();
}

QString Theme::readColorKey(const QString &content, const QString &key, const QString &fallback) {
    const QRegularExpression expression(
        QStringLiteral(R"re(^\s*%1\s*=\s*["'](#[0-9a-fA-F]{6})["'])re")
            .arg(QRegularExpression::escape(key)),
        QRegularExpression::MultilineOption);
    const auto match = expression.match(content);
    return match.hasMatch() ? match.captured(1) : fallback;
}

QString Theme::readAccent(const QString &path) {
    QFile file(path);
    if (file.open(QIODevice::ReadOnly)) {
        return readColorKey(QString::fromUtf8(file.readAll()), QStringLiteral("accent"),
                            QStringLiteral("#FFD60A"));
    }
    return QStringLiteral("#FFD60A");
}

// Black or white, whichever reads on the accent (WCAG relative luminance).
QString Theme::accentForeground() const {
    const QColor c(m_accent);
    auto linear = [](double v) {
        return v <= 0.04045 ? v / 12.92 : std::pow((v + 0.055) / 1.055, 2.4);
    };
    const double luminance =
        0.2126 * linear(c.redF()) + 0.7152 * linear(c.greenF()) + 0.0722 * linear(c.blueF());
    return luminance > 0.179 ? QStringLiteral("black") : QStringLiteral("white");
}

void Theme::reload() {
    refreshRounding();
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change.
    QString ancestor = m_directory;
    while (!QFileInfo::exists(ancestor) && ancestor != QLatin1String("/"))
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + QStringLiteral("/theme"),
                           m_directory + QStringLiteral("/theme/colors.toml")};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    QString accent = QStringLiteral("#FFD60A");
    QString background = QStringLiteral("#0d0b0a");
    QString surface = QStringLiteral("#171412");
    QString surfaceElevated = QStringLiteral("#221d1a");
    QString border = QStringLiteral("#322a26");
    QString foreground = QStringLiteral("#e9ebd7");
    QString muted = QStringLiteral("#8b837e");
    QString green = QStringLiteral("#7ea84c");
    QString yellow = QStringLiteral("#c9a638");
    QString red = QStringLiteral("#c95a3c");

    QFile file(m_directory + QStringLiteral("/theme/colors.toml"));
    if (file.open(QIODevice::ReadOnly)) {
        const QString content = QString::fromUtf8(file.readAll());
        accent = readColorKey(content, QStringLiteral("accent"), accent);
        background = readColorKey(content, QStringLiteral("background"), background);

        const QString lighter = readColorKey(
            content, QStringLiteral("surface_elevated"),
            readColorKey(content, QStringLiteral("lighter_background"),
                         readColorKey(content, QStringLiteral("selection"))));
        if (!lighter.isEmpty())
            surfaceElevated = lighter;

        const QString explicitSurface = readColorKey(content, QStringLiteral("surface"));
        if (!explicitSurface.isEmpty()) {
            surface = explicitSurface;
        } else if (!lighter.isEmpty()) {
            surface = blendHex(background, surfaceElevated, 0.48);
        }

        foreground = readColorKey(content, QStringLiteral("foreground"),
                                  readColorKey(content, QStringLiteral("light_foreground"), foreground));
        muted = readColorKey(content, QStringLiteral("muted"), muted);

        const QString explicitBorder = readColorKey(content, QStringLiteral("border"));
        if (!explicitBorder.isEmpty()) {
            border = explicitBorder;
        } else if (!lighter.isEmpty()) {
            border = blendHex(surfaceElevated, muted, 0.28);
        }

        green = readColorKey(content, QStringLiteral("green"), green);
        yellow = readColorKey(content, QStringLiteral("yellow"), yellow);
        red = readColorKey(content, QStringLiteral("red"), red);
    }

    const bool dirty = (accent != m_accent) || (background != m_background) ||
                       (surface != m_surface) || (surfaceElevated != m_surfaceElevated) ||
                       (border != m_border) || (foreground != m_foreground) || (muted != m_muted) ||
                       (green != m_green) || (yellow != m_yellow) || (red != m_red);
    if (dirty) {
        m_accent = accent;
        m_background = background;
        m_surface = surface;
        m_surfaceElevated = surfaceElevated;
        m_border = border;
        m_foreground = foreground;
        m_muted = muted;
        m_green = green;
        m_yellow = yellow;
        m_red = red;
        emit changed();
    }
}
