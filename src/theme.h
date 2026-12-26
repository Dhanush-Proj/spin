#pragma once

#include <QColor>
#include <QFileSystemWatcher>
#include <QHash>
#include <QObject>
#include <QTimer>
#include <QVariantMap>

// Follows the KDE Plasma color scheme and accent color live from kdeglobals.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QColor accent READ accent NOTIFY changed)
    Q_PROPERTY(QColor accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(QColor background READ background NOTIFY changed)
    Q_PROPERTY(QColor foreground READ foreground NOTIFY changed)
    Q_PROPERTY(QVariantMap colors READ colors NOTIFY changed)
    Q_PROPERTY(bool light READ light NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)

public:
    // Tests pass a temp kdeglobals path to stay isolated from the desktop session.
    explicit Theme(const QString &kdeglobalsPath = {}, QObject *parent = nullptr);
    ~Theme() override;

    QColor accent() const { return color("accent"); }
    QColor accentForeground() const;
    QColor background() const { return color("background"); }
    QColor foreground() const { return color("foreground"); }
    QVariantMap colors() const;
    bool light() const { return m_light; }
    int radius() const { return m_radius; }

    struct Palette {
        QHash<QString, QColor> colors;
        bool light = false;
    };
    static Palette readThemeColors(const QString &path);

signals:
    void changed();

private slots:
    void onDesktopSettingChanged();

private:
    QColor color(const QString &key) const;
    void reload();

    QString m_configFile;
    bool m_usingDefaultConfig = false;
    QHash<QString, QColor> m_colors;
    bool m_light = false;
    int m_radius = 4;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
};
