#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QProcess>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QtTest>

#include "backend.h"
#include "filepicker.h"
#include "theme.h"
#include "translator.h"

namespace {

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

class FakeFilePicker : public FilePicker {
    Q_OBJECT

public:
    explicit FakeFilePicker(QObject *parent = nullptr) : FilePicker(parent) {}

    void openAudioFiles() override { ++filesDialogCount; }
    void openFolder() override { ++folderDialogCount; }

    int filesDialogCount = 0;
    int folderDialogCount = 0;
};

// The window's item with this objectName. What a Repeater, ListView or Loader
// makes isn't a QObject child of the window, so findChild never finds it; walk
// the items instead. Popups aren't items: find those with findChild.
QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

// A hyprctl that answers with response.json beside it and counts its calls.
QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

// The placeholders in a text, sorted: %1 to %99, and the count (%n, %Ln).
QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

// Every text the sources hand to qsTr() or tr(), and whether a call passes it
// a count. It walks the code a token at a time, so a string never hides a
// comment or the other way round, C++'s adjacent literals join, and QML's
// single quotes count. A text that isn't a literal can't be in a catalog.
QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                // The arguments after the text, to the call's closing parenthesis.
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

} // namespace

class SpinTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() { QQuickStyle::setStyle("Material"); }

    void supportedFormatsAndNaturalFolderOrder() {
        QVERIFY(Backend::isSupportedAudioFile("/music/song.mp3"));
        QVERIFY(Backend::isSupportedAudioFile("/books/dune.m4b"));
        QVERIFY(Backend::isSupportedAudioFile("/music/album.FLAC"));
        QVERIFY(Backend::isSupportedAudioFile("/music/track.opus"));
        QVERIFY(Backend::isSupportedAudioFile("/music/track.ape"));
        QVERIFY(Backend::isSupportedAudioFile("/music/track.wv"));
        QVERIFY(Backend::isSupportedAudioFile("/music/track.dsf"));
        QVERIFY(!Backend::isSupportedAudioFile("/books/notes.txt"));

        QTemporaryDir dir;
        QVERIFY(write(dir.filePath("Chapter 10.mp3"), "x"));
        QVERIFY(write(dir.filePath("Chapter 2.mp3"), "x"));
        QVERIFY(write(dir.filePath("Chapter 1.m4b"), "x"));
        QVERIFY(write(dir.filePath("cover.jpg"), "x"));

        const QStringList files = Backend::collectAudioFiles({dir.path()});
        QCOMPARE(files.size(), 3);
        QVERIFY(files[0].endsWith("Chapter 1.m4b"));
        QVERIFY(files[1].endsWith("Chapter 2.mp3"));
        QVERIFY(files[2].endsWith("Chapter 10.mp3"));
        QCOMPARE(QFileInfo(Backend::findSidecarCover(files[0])).fileName(), QString("cover.jpg"));
    }

    void parseProbeJsonReadsMetadataCoverAndChapters() {
        const QByteArray json = R"({
            "streams": [
                { "codec_type": "audio", "codec_name": "aac" },
                { "codec_type": "video", "codec_name": "mjpeg", "disposition": { "attached_pic": 1 } }
            ],
            "format": {
                "duration": "125.5",
                "tags": {
                    "TITLE": "The Hobbit",
                    "ARTIST": "J.R.R. Tolkien",
                    "album": "Unabridged"
                }
            },
            "chapters": [
                { "start_time": "0.0", "end_time": "60.0", "tags": { "title": "An Unexpected Party" } },
                { "start_time": "60.0", "end_time": "125.5", "tags": {} }
            ]
        })";

        const auto result = Backend::parseProbeJson(json, "/books/hobbit.m4b");
        QCOMPARE(result.title, QString("The Hobbit"));
        QCOMPARE(result.artist, QString("J.R.R. Tolkien"));
        QCOMPARE(result.album, QString("Unabridged"));
        QCOMPARE(result.format, QString("M4B"));
        QCOMPARE(result.durationMs, 125500LL);
        QVERIFY(result.hasEmbeddedCover);
        QCOMPARE(result.chapters.size(), 2);
        QCOMPARE(result.chapters[0].title, QString("An Unexpected Party"));
        QCOMPARE(result.chapters[0].startMs, 0LL);
        QCOMPARE(result.chapters[1].title, QString("Chapter 2"));
        QCOMPARE(result.chapters[1].startMs, 60000LL);
    }

    void backendControlsQueueSpeedVolumeAndModes() {
        QTemporaryDir dir;
        FakeFilePicker picker;
        const QString f1 = dir.filePath("01_intro.mp3");
        const QString f2 = dir.filePath("02_main.flac");
        QVERIFY(write(f1, "a"));
        QVERIFY(write(f2, "b"));

        Backend backend(dir.filePath("state.json"), &picker, false, dir.filePath("covers"));
        backend.openFilesDialog();
        backend.openFolderDialog();
        QCOMPARE(picker.filesDialogCount, 1);
        QCOMPARE(picker.folderDialogCount, 1);

        backend.openPaths({f1, f2}, true);
        QCOMPARE(backend.trackCount(), 2);
        QCOMPARE(backend.currentIndex(), 0);
        QVERIFY(backend.playing());
        QCOMPARE(backend.currentTitle(), QString("01 intro"));
        QCOMPARE(backend.currentFormat(), QString("MP3"));

        backend.playPause();
        QVERIFY(!backend.playing());
        backend.playPause();
        QVERIFY(backend.playing());

        backend.seekTo(5000);
        QCOMPARE(backend.positionMs(), 5000LL);
        // Pressing previous when > 3s in restarts the current track.
        backend.previousTrack();
        QCOMPARE(backend.currentIndex(), 0);
        QCOMPARE(backend.positionMs(), 0LL);

        backend.nextTrack();
        QCOMPARE(backend.currentIndex(), 1);
        QCOMPARE(backend.currentFormat(), QString("FLAC"));

        backend.stepSpeed(1);
        QCOMPARE(backend.speed(), 1.25);
        backend.stepSpeed(-2);
        QCOMPARE(backend.speed(), 0.75);
        backend.resetSpeed();
        QCOMPARE(backend.speed(), 1.0);

        backend.setVolume(0.5);
        QCOMPARE(backend.volume(), 0.5);
        backend.adjustVolume(0.8);
        QCOMPARE(backend.volume(), 1.0);
        backend.toggleMute();
        QVERIFY(backend.muted());
        backend.toggleMute();
        QVERIFY(!backend.muted());

        QCOMPARE(backend.repeatMode(), static_cast<int>(Backend::RepeatOff));
        backend.cycleRepeat();
        QCOMPARE(backend.repeatMode(), static_cast<int>(Backend::RepeatAll));
        backend.cycleRepeat();
        QCOMPARE(backend.repeatMode(), static_cast<int>(Backend::RepeatOne));
        backend.toggleShuffle();
        QVERIFY(backend.shuffle());

        backend.cycleSleepTimer();
        QCOMPARE(backend.sleepPresetMinutes(), 15);
        QCOMPARE(backend.sleepRemainingSeconds(), 900);

        backend.removeTrack(0);
        QCOMPARE(backend.trackCount(), 1);
        QCOMPARE(backend.currentIndex(), 0);
        backend.clearQueue();
        QCOMPARE(backend.trackCount(), 0);
        QVERIFY(!backend.hasTrack());
    }

    void backendPersistsAndResumesAudiobookState() {
        QTemporaryDir dir;
        const QString stateFile = dir.filePath("state.json");
        const QString book = dir.filePath("novel.m4b");
        QVERIFY(write(book, "audio"));

        {
            FakeFilePicker picker;
            Backend first(stateFile, &picker, false, dir.filePath("covers"));
            first.openPaths({book}, true);
            first.seekTo(42000);
            first.setSpeed(1.5);
            first.setVolume(0.65);
            first.cycleRepeat();
            first.toggleShuffle();
            first.saveState();
        }

        FakeFilePicker picker;
        Backend second(stateFile, &picker, false, dir.filePath("covers"));
        QCOMPARE(second.trackCount(), 1);
        QCOMPARE(second.currentPath(), QFileInfo(book).absoluteFilePath());
        QCOMPARE(second.positionMs(), 42000LL);
        QCOMPARE(second.savedPositionFor(QFileInfo(book).absoluteFilePath()), 42000LL);
        QCOMPARE(second.speed(), 1.5);
        QCOMPARE(second.volume(), 0.65);
        QCOMPARE(second.repeatMode(), static_cast<int>(Backend::RepeatAll));
        QVERIFY(second.shuffle());
    }

    void backendProbesRealAudioMetadata() {
        const QString ffmpeg = QStandardPaths::findExecutable("ffmpeg");
        const QString ffprobe = QStandardPaths::findExecutable("ffprobe");
        QVERIFY2(!ffmpeg.isEmpty() && !ffprobe.isEmpty(), "ffmpeg and ffprobe are required");

        QTemporaryDir dir;
        const QString track = dir.filePath("sample.flac");
        QProcess gen;
        gen.start(ffmpeg, {"-y", "-v", "quiet", "-f", "lavfi", "-i",
                           "sine=frequency=440:duration=2", "-metadata", "title=Midnight Spin",
                           "-metadata", "artist=Test Artist", "-metadata", "album=Test Record",
                           track});
        QVERIFY(gen.waitForFinished(10000));
        QCOMPARE(gen.exitCode(), 0);

        FakeFilePicker picker;
        Backend backend(dir.filePath("state.json"), &picker, false, dir.filePath("covers"));
        backend.openPaths({track}, false);
        QTRY_COMPARE_WITH_TIMEOUT(backend.currentTitle(), QString("Midnight Spin"), 5000);
        QCOMPARE(backend.currentArtist(), QString("Test Artist"));
        QCOMPARE(backend.currentAlbum(), QString("Test Record"));
        QVERIFY(backend.durationMs() >= 1900 && backend.durationMs() <= 2100);
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language");
        QCoreApplication::installTranslator(&translator);
        Theme theme(dir.path());
        FakeFilePicker picker;
        Backend backend(dir.filePath("state.json"), &picker, false, dir.filePath("covers"));

        QQmlApplicationEngine engine;
        QStringList warnings;
        connect(&engine, &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("backend", &backend);
        engine.load(QUrl("qrc:/Main.qml"));
        QVERIFY(!engine.rootObjects().isEmpty());
        auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        window->requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(window));

        auto *emptyState = item(window->contentItem(), "emptyState");
        QVERIFY(emptyState);
        QVERIFY(emptyState->isVisible());

        // Highlighted open button caption reads on the accent.
        auto *openBtn = item(window->contentItem(), "emptyOpenButton");
        QVERIFY(openBtn);
        QCOMPARE(openBtn->property("contentItem").value<QQuickItem *>()->property("color").value<QColor>(),
                 theme.accentForeground());

        // Load a track and drive playback, speed, drawer, and help via keyboard.
        const QString song = dir.filePath("midnight_groove.mp3");
        QVERIFY(write(song, "data"));
        backend.openPaths({song}, false);
        QVERIFY(!emptyState->isVisible());
        QVERIFY(!backend.playing());

        QTest::keyClick(window, Qt::Key_Space);
        QVERIFY(backend.playing());
        QTest::keyClick(window, Qt::Key_Space);
        QVERIFY(!backend.playing());

        QTest::keyClick(window, Qt::Key_BracketRight);
        QCOMPARE(backend.speed(), 1.25);

        QTest::keyClick(window, Qt::Key_L);
        QTRY_VERIFY(window->property("drawerOpen").toBool());
        QCOMPARE(window->property("drawerTab").toInt(), 0);

        QTest::keyClick(window, Qt::Key_C);
        QCOMPARE(window->property("drawerTab").toInt(), 1);

        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!window->property("drawerOpen").toBool());

        auto *help = window->findChild<QObject *>("help");
        QVERIFY(help);
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }
};

QTEST_MAIN(SpinTests)
#include "spin_tests.moc"
