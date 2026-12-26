// spin — Play audiobooks and music with a spinning vinyl disc.

#include <QApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QUrl>

#include "backend.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    // QApplication is required by KDE's org.kde.desktop Quick Controls style
    // (qqc2-desktop-style), matching Elisa and other KDE Plasma apps.
    QApplication app(argc, argv);
    app.setApplicationName("spin");
    app.setApplicationDisplayName("Spin");
    app.setApplicationVersion("0.1.0");

    // Matches the window to spin.desktop, so the compositor (Wayland app_id)
    // and the launcher pick up the installed icon. The compiled-in copy covers
    // a run from build/, and needs qt6-svg's icon engine.
    app.setDesktopFileName("spin");
    app.setWindowIcon(QIcon::fromTheme("spin", QIcon(":/spin.svg")));

    // Prefer KDE's native desktop style (qqc2-desktop-style) unless overridden.
    if (qEnvironmentVariableIsEmpty("QT_QUICK_CONTROLS_STYLE"))
        QQuickStyle::setStyle("org.kde.desktop");
    QQuickStyle::setFallbackStyle("Basic");

    // Installed before anything is translated, and every qsTr() binding is
    // re-evaluated when the KDE language changes.
    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Backend backend;

    const QStringList args = app.arguments().mid(1);
    QStringList openArgs;
    for (const QString &arg : args) {
        if (!arg.startsWith('-'))
            openArgs.append(arg);
    }

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("backend", &backend);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;

    if (!openArgs.isEmpty())
        backend.openPaths(openArgs, true);

    return app.exec();
}
