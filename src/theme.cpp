#include "theme.h"

#include <QDBusConnection>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QStandardPaths>
#include <cmath>
#include <initializer_list>
#include <utility>

namespace {

// Without kdeglobals: KDE Breeze Dark defaults.
const QHash<QString, QColor> &fallbackColors() {
    static const QHash<QString, QColor> colors{
        {"accent", QColor("#3daee9")},    {"background", QColor("#232629")}, {"foreground", QColor("#fcfcfc")},
        {"selection", QColor("#31363b")}, {"muted", QColor("#a1a9b1")},      {"red", QColor("#da4453")},
        {"green", QColor("#27ae60")},     {"yellow", QColor("#f67400")},     {"orange", QColor("#f67400")},
        {"blue", QColor("#3daee9")},      {"magenta", QColor("#9b59b6")},    {"cyan", QColor("#1abc9c")},
    };
    return colors;
}

QString defaultKdeglobalsPath() {
    const QString configDir = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation);
    return (configDir.isEmpty() ? QDir::homePath() + "/.config" : configDir) + "/kdeglobals";
}

QColor parseKdeColor(const QString &raw) {
    const QString value = raw.trimmed();
    if (value.isEmpty())
        return {};
    if (value.startsWith('#')) {
        const QColor color(value);
        return color.isValid() ? color : QColor();
    }
    const QStringList parts = value.split(',');
    if (parts.size() != 3 && parts.size() != 4)
        return {};
    int channels[4]{0, 0, 0, 255};
    for (int i = 0; i < parts.size(); ++i) {
        bool ok = false;
        const int v = parts[i].trimmed().toInt(&ok);
        if (!ok || v < 0 || v > 255)
            return {};
        channels[i] = v;
    }
    return QColor(channels[0], channels[1], channels[2], channels[3]);
}

double luminance(const QColor &c) {
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    return .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
}

} // namespace

Theme::Theme(const QString &kdeglobalsPath, QObject *parent)
    : QObject(parent),
      m_configFile(kdeglobalsPath.isEmpty() ? defaultKdeglobalsPath() : kdeglobalsPath),
      m_usingDefaultConfig(kdeglobalsPath.isEmpty()) {
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    if (m_usingDefaultConfig) {
        if (qGuiApp)
            connect(qGuiApp, &QGuiApplication::paletteChanged, this, &Theme::onDesktopSettingChanged);

        // KDE Plasma notifies running apps over D-Bus when System Settings
        // applies a new color scheme or accent color.
        auto bus = QDBusConnection::sessionBus();
        bus.connect(QString(), QStringLiteral("/KGlobalSettings"),
                    QStringLiteral("org.kde.KGlobalSettings"), QStringLiteral("notifyChange"),
                    this, SLOT(onDesktopSettingChanged()));
        bus.connect(QStringLiteral("org.freedesktop.portal.Desktop"),
                    QStringLiteral("/org/freedesktop/portal/desktop"),
                    QStringLiteral("org.freedesktop.portal.Settings"), QStringLiteral("SettingChanged"),
                    this, SLOT(onDesktopSettingChanged()));
    }

    reload();
}

Theme::~Theme() {
    if (m_usingDefaultConfig) {
        auto bus = QDBusConnection::sessionBus();
        bus.disconnect(QString(), QStringLiteral("/KGlobalSettings"),
                       QStringLiteral("org.kde.KGlobalSettings"), QStringLiteral("notifyChange"),
                       this, SLOT(onDesktopSettingChanged()));
        bus.disconnect(QStringLiteral("org.freedesktop.portal.Desktop"),
                       QStringLiteral("/org/freedesktop/portal/desktop"),
                       QStringLiteral("org.freedesktop.portal.Settings"), QStringLiteral("SettingChanged"),
                       this, SLOT(onDesktopSettingChanged()));
    }
}

void Theme::onDesktopSettingChanged() {
    m_debounce.start();
}

// Parses KDE's kdeglobals INI color sections (`R,G,B`, `R,G,B,A`, or `#rrggbb`)
// and determines light/dark mode from the resolved window background.
Theme::Palette Theme::readThemeColors(const QString &path) {
    Palette palette;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return palette;

    QHash<QString, QHash<QString, QString>> sections;
    QString currentSection;
    while (!file.atEnd()) {
        const QString line = QString::fromUtf8(file.readLine()).trimmed();
        if (line.isEmpty() || line.startsWith('#') || line.startsWith(';'))
            continue;
        if (line.startsWith('[') && line.endsWith(']')) {
            currentSection = line.mid(1, line.size() - 2).trimmed();
            continue;
        }
        const qsizetype eq = line.indexOf('=');
        if (eq <= 0 || currentSection.isEmpty())
            continue;
        const QString key = line.left(eq).trimmed();
        const QString value = line.mid(eq + 1).trimmed();
        sections[currentSection].insert(key, value);
    }

    auto pick = [&](std::initializer_list<std::pair<const char *, const char *>> candidates) -> QColor {
        for (const auto &[section, key] : candidates) {
            const auto secIt = sections.constFind(QLatin1String(section));
            if (secIt == sections.constEnd())
                continue;
            const auto valIt = secIt->constFind(QLatin1String(key));
            if (valIt == secIt->constEnd())
                continue;
            const QColor color = parseKdeColor(*valIt);
            if (color.isValid())
                return color;
        }
        return {};
    };

    auto assign = [&](const char *name, std::initializer_list<std::pair<const char *, const char *>> candidates) {
        const QColor color = pick(candidates);
        if (color.isValid())
            palette.colors.insert(QLatin1String(name), color);
    };

    assign("background", {{"Colors:Window", "BackgroundNormal"}, {"Colors:View", "BackgroundNormal"}});
    assign("foreground", {{"Colors:Window", "ForegroundNormal"}, {"Colors:View", "ForegroundNormal"}});
    assign("accent", {{"General", "AccentColor"},
                      {"Colors:Selection", "BackgroundNormal"},
                      {"Colors:View", "DecorationFocus"}});
    // Spin uses `selection` for subtle borders and active list row backgrounds,
    // so map it to KDE's alternate surface rather than the bright highlight color.
    assign("selection", {{"Colors:Window", "BackgroundAlternate"},
                         {"Colors:Button", "BackgroundNormal"},
                         {"Colors:View", "BackgroundAlternate"}});
    assign("muted", {{"Colors:Window", "ForegroundInactive"}, {"Colors:View", "ForegroundInactive"}});
    assign("red", {{"Colors:Window", "ForegroundNegative"}, {"Colors:View", "ForegroundNegative"}});
    assign("green", {{"Colors:Window", "ForegroundPositive"}, {"Colors:View", "ForegroundPositive"}});
    assign("yellow", {{"Colors:Window", "ForegroundNeutral"}, {"Colors:View", "ForegroundNeutral"}});
    assign("orange", {{"Colors:Window", "ForegroundNeutral"}, {"Colors:View", "ForegroundNeutral"}});
    assign("blue", {{"Colors:View", "DecorationFocus"}, {"Colors:Selection", "BackgroundNormal"}});
    assign("magenta", {{"Colors:Window", "ForegroundVisited"}, {"Colors:View", "ForegroundVisited"}});
    assign("cyan", {{"Colors:Window", "ForegroundLink"}, {"Colors:View", "ForegroundLink"}});

    if (palette.colors.contains("background")) {
        const QColor background = palette.colors.value("background");
        palette.light = background.red() + background.green() + background.blue() > 382;
    }
    return palette;
}

QColor Theme::color(const QString &key) const {
    if (const auto it = m_colors.constFind(key); it != m_colors.constEnd())
        return *it;
    return fallbackColors().value(key, fallbackColors().value("foreground"));
}

QVariantMap Theme::colors() const {
    QVariantMap colors;
    for (auto it = fallbackColors().begin(); it != fallbackColors().end(); ++it)
        colors.insert(it.key(), it.value());
    for (auto it = m_colors.begin(); it != m_colors.end(); ++it)
        colors.insert(it.key(), it.value());
    return colors;
}

// Black or white, whichever reads on the accent (WCAG relative luminance).
QColor Theme::accentForeground() const {
    return luminance(accent()) > .179 ? QColor("black") : QColor("white");
}

void Theme::reload() {
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // KConfig updates kdeglobals atomically by renaming a temp file into place,
    // which drops the old inode watch; watch its parent directory and re-arm.
    QString directory = QFileInfo(m_configFile).absolutePath();
    QString ancestor = directory;
    while (!QFileInfo::exists(ancestor) && ancestor != "/")
        ancestor = QFileInfo(ancestor).absolutePath();
    QStringList candidates{ancestor, directory, m_configFile};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    const Palette palette = readThemeColors(m_configFile);
    const bool light = palette.colors.contains("background") ? palette.light : false;
    if (palette.colors != m_colors || light != m_light) {
        m_colors = palette.colors;
        m_light = light;
        emit changed();
    }
}
