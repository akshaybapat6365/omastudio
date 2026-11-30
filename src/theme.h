#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QTimer>

// Follows Omarchy's active theme palette (~/.local/state/omarchy/current/theme/colors.toml)
// and Hyprland's effective window rounding live, re-arming watches across theme switches.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QString background READ background NOTIFY changed)
    Q_PROPERTY(QString surface READ surface NOTIFY changed)
    Q_PROPERTY(QString surfaceElevated READ surfaceElevated NOTIFY changed)
    Q_PROPERTY(QString border READ border NOTIFY changed)
    Q_PROPERTY(QString foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QString muted READ muted NOTIFY changed)
    Q_PROPERTY(QString green READ green NOTIFY changed)
    Q_PROPERTY(QString yellow READ yellow NOTIFY changed)
    Q_PROPERTY(QString red READ red NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr,
                   const QString &hyprctl = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    QString background() const { return m_background; }
    QString surface() const { return m_surface; }
    QString surfaceElevated() const { return m_surfaceElevated; }
    QString border() const { return m_border; }
    QString foreground() const { return m_foreground; }
    QString muted() const { return m_muted; }
    QString green() const { return m_green; }
    QString yellow() const { return m_yellow; }
    QString red() const { return m_red; }
    int radius() const { return m_radius; }
    QString currentDirectory() const { return m_directory; }

    Q_INVOKABLE void setWindowActive(bool active);

    static QString readAccent(const QString &path);
    static QString readColorKey(const QString &content, const QString &key,
                                const QString &fallback = {});

signals:
    void changed();

private:
    void reload();
    void refreshRounding();

    QString m_directory;
    QString m_accent = QStringLiteral("#FFD60A");
    QString m_background = QStringLiteral("#0d0b0a");
    QString m_surface = QStringLiteral("#171412");
    QString m_surfaceElevated = QStringLiteral("#221d1a");
    QString m_border = QStringLiteral("#322a26");
    QString m_foreground = QStringLiteral("#e9ebd7");
    QString m_muted = QStringLiteral("#8b837e");
    QString m_green = QStringLiteral("#7ea84c");
    QString m_yellow = QStringLiteral("#c9a638");
    QString m_red = QStringLiteral("#c95a3c");
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    bool m_windowActive = true;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll;
    QTimer m_roundingTimeout;
};
