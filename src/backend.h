#pragma once

#include <QAbstractListModel>
#include <QColor>
#include <QHash>
#include <QList>
#include <QMediaPlayer>
#include <QObject>
#include <QProcess>
#include <QQueue>
#include <QTimer>
#include <QUrl>
#include <memory>

class QAudioOutput;
class FilePicker;

struct Chapter {
    QString title;
    qint64 startMs = 0;
    qint64 endMs = 0;
};

struct Track {
    QString path;
    QString title;
    QString artist;
    QString album;
    QString format;
    QString genre;
    QString coverUrl;
    qint64 durationMs = 0;
    int coverStreamIndex = -1;
    bool hasEmbeddedCover = false;
    bool isAudiobook = false;
    bool probed = false;
    QList<Chapter> chapters;
};

class TrackModel : public QAbstractListModel {
    Q_OBJECT

public:
    enum Role {
        PathRole = Qt::UserRole + 1,
        TitleRole,
        ArtistRole,
        AlbumRole,
        FormatRole,
        DurationMsRole,
        CoverUrlRole,
        ChapterCountRole,
        IsCurrentRole,
    };

    explicit TrackModel(QObject *parent = nullptr) : QAbstractListModel(parent) {}

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    const QList<Track> &items() const { return m_tracks; }
    Track &itemAt(int index) { return m_tracks[index]; }
    const Track &itemAt(int index) const { return m_tracks[index]; }
    int currentIndex() const { return m_currentIndex; }

    void setCurrentIndex(int index);
    int appendTrack(const Track &track);
    void removeAt(int index);
    void clear();
    void notifyTrackChanged(int index);
    int indexOfPath(const QString &path) const;

private:
    QList<Track> m_tracks;
    int m_currentIndex = -1;
};

class ChapterModel : public QAbstractListModel {
    Q_OBJECT

public:
    enum Role {
        TitleRole = Qt::UserRole + 1,
        StartMsRole,
        EndMsRole,
        IsCurrentRole,
    };

    explicit ChapterModel(QObject *parent = nullptr) : QAbstractListModel(parent) {}

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    const QList<Chapter> &items() const { return m_chapters; }
    int currentIndex() const { return m_currentIndex; }

    void setChapters(const QList<Chapter> &chapters);
    void setCurrentIndex(int index);

private:
    QList<Chapter> m_chapters;
    int m_currentIndex = -1;
};

class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(TrackModel *tracks READ tracks CONSTANT)
    Q_PROPERTY(ChapterModel *chapters READ chapters CONSTANT)
    Q_PROPERTY(int trackCount READ trackCount NOTIFY tracksChanged)
    Q_PROPERTY(int audiobookCount READ audiobookCount NOTIFY bookshelfChanged)
    Q_PROPERTY(QVariantList bookshelf READ bookshelf NOTIFY bookshelfChanged)
    Q_PROPERTY(QStringList recentFiles READ recentFiles NOTIFY recentsChanged)
    Q_PROPERTY(QStringList recentFolders READ recentFolders NOTIFY recentsChanged)
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY currentTrackChanged)
    Q_PROPERTY(bool hasTrack READ hasTrack NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentTitle READ currentTitle NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentArtist READ currentArtist NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentAlbum READ currentAlbum NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentFormat READ currentFormat NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentGenre READ currentGenre NOTIFY currentTrackChanged)
    Q_PROPERTY(bool currentIsAudiobook READ currentIsAudiobook NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentPath READ currentPath NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentCoverUrl READ currentCoverUrl NOTIFY currentTrackChanged)
    Q_PROPERTY(bool hasCoverColors READ hasCoverColors NOTIFY currentTrackChanged)
    Q_PROPERTY(QColor coverAccent READ coverAccent NOTIFY currentTrackChanged)
    Q_PROPERTY(QColor coverBackdrop READ coverBackdrop NOTIFY currentTrackChanged)
    Q_PROPERTY(QString currentChapterTitle READ currentChapterTitle NOTIFY currentChapterChanged)
    Q_PROPERTY(qint64 currentChapterStartMs READ currentChapterStartMs NOTIFY currentChapterChanged)
    Q_PROPERTY(qint64 currentChapterEndMs READ currentChapterEndMs NOTIFY currentChapterChanged)
    Q_PROPERTY(int currentChapterIndex READ currentChapterIndex NOTIFY currentChapterChanged)
    Q_PROPERTY(int chapterCount READ chapterCount NOTIFY chaptersChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playbackStateChanged)
    Q_PROPERTY(qint64 positionMs READ positionMs NOTIFY positionChanged)
    Q_PROPERTY(qint64 durationMs READ durationMs NOTIFY durationChanged)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY volumeChanged)
    Q_PROPERTY(double speed READ speed NOTIFY speedChanged)
    Q_PROPERTY(int repeatMode READ repeatMode NOTIFY modeChanged)
    Q_PROPERTY(bool shuffle READ shuffle NOTIFY modeChanged)
    Q_PROPERTY(int layoutMode READ layoutMode WRITE setLayoutMode NOTIFY settingsChanged)
    Q_PROPERTY(bool matchCoverColors READ matchCoverColors WRITE setMatchCoverColors NOTIFY settingsChanged)
    Q_PROPERTY(bool rememberPosition READ rememberPosition WRITE setRememberPosition NOTIFY settingsChanged)
    Q_PROPERTY(int sleepRemainingSeconds READ sleepRemainingSeconds NOTIFY sleepTimerChanged)
    Q_PROPERTY(int sleepPresetMinutes READ sleepPresetMinutes NOTIFY sleepTimerChanged)
    Q_PROPERTY(QString errorCode READ errorCode NOTIFY errorChanged)
    Q_PROPERTY(QString errorDetail READ errorDetail NOTIFY errorChanged)

public:
    enum RepeatMode {
        RepeatOff = 0,
        RepeatAll = 1,
        RepeatOne = 2,
    };
    Q_ENUM(RepeatMode)

    enum LayoutMode {
        LayoutAuto = 0,
        LayoutVinyl = 1,
        LayoutBook = 2,
    };
    Q_ENUM(LayoutMode)

    struct ProbeResult {
        QString title;
        QString artist;
        QString album;
        QString format;
        QString genre;
        qint64 durationMs = 0;
        int coverStreamIndex = -1;
        bool hasEmbeddedCover = false;
        QList<Chapter> chapters;
    };

    struct CoverColors {
        QColor accent;
        QColor backdrop;
        bool valid = false;
    };

    explicit Backend(const QString &stateFile = {}, FilePicker *picker = nullptr,
                     bool enableAudio = true, const QString &coverCacheDir = {},
                     QObject *parent = nullptr);
    ~Backend() override;

    TrackModel *tracks() { return &m_tracks; }
    ChapterModel *chapters() { return &m_chapters; }

    int trackCount() const { return m_tracks.rowCount(); }
    int audiobookCount() const;
    QVariantList bookshelf() const;
    QStringList recentFiles() const { return m_recentFiles; }
    QStringList recentFolders() const { return m_recentFolders; }
    int currentIndex() const { return m_tracks.currentIndex(); }
    bool hasTrack() const { return currentIndex() >= 0 && currentIndex() < m_tracks.rowCount(); }
    QString currentTitle() const;
    QString currentArtist() const;
    QString currentAlbum() const;
    QString currentFormat() const;
    QString currentGenre() const;
    bool currentIsAudiobook() const;
    QString currentPath() const;
    QString currentCoverUrl() const;
    bool hasCoverColors() const { return m_coverColors.valid; }
    QColor coverAccent() const { return m_coverColors.accent; }
    QColor coverBackdrop() const { return m_coverColors.backdrop; }
    QString currentChapterTitle() const;
    qint64 currentChapterStartMs() const;
    qint64 currentChapterEndMs() const;
    int currentChapterIndex() const { return m_chapters.currentIndex(); }
    int chapterCount() const { return m_chapters.rowCount(); }
    bool playing() const { return m_playing; }
    qint64 positionMs() const { return m_positionMs; }
    qint64 durationMs() const { return m_durationMs; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    double speed() const { return m_speed; }
    int repeatMode() const { return m_repeatMode; }
    bool shuffle() const { return m_shuffle; }
    int layoutMode() const { return m_layoutMode; }
    bool matchCoverColors() const { return m_matchCoverColors; }
    bool rememberPosition() const { return m_rememberPosition; }
    int sleepRemainingSeconds() const { return m_sleepRemainingSeconds; }
    int sleepPresetMinutes() const { return m_sleepPresetMinutes; }
    QString errorCode() const { return m_errorCode; }
    QString errorDetail() const { return m_errorDetail; }

    qint64 savedPositionFor(const QString &path) const { return m_positions.value(path, 0); }

    Q_INVOKABLE void openFilesDialog();
    Q_INVOKABLE void openFolderDialog();
    Q_INVOKABLE void openUrls(const QList<QUrl> &urls, bool autoplay = true);
    Q_INVOKABLE void openPaths(const QStringList &paths, bool autoplay = true);
    Q_INVOKABLE void openRecentFile(const QString &path);
    Q_INVOKABLE void openRecentFolder(const QString &path);
    Q_INVOKABLE void clearRecentFiles();
    Q_INVOKABLE void clearRecentFolders();
    Q_INVOKABLE void clearError();

    Q_INVOKABLE void playPause();
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void selectTrack(int index, bool autoplay = true);
    Q_INVOKABLE void removeTrack(int index);
    Q_INVOKABLE void clearQueue();
    Q_INVOKABLE void nextTrack();
    Q_INVOKABLE void previousTrack();

    Q_INVOKABLE void seekTo(qint64 ms);
    Q_INVOKABLE void seekBy(qint64 deltaMs);
    Q_INVOKABLE void jumpToChapter(int index);
    Q_INVOKABLE void playBookChapter(int trackIndex, int chapterIndex);
    Q_INVOKABLE void nextChapter();
    Q_INVOKABLE void previousChapter();

    Q_INVOKABLE void setVolume(double volume);
    Q_INVOKABLE void adjustVolume(double delta);
    Q_INVOKABLE void toggleMute();

    Q_INVOKABLE void setSpeed(double speed);
    Q_INVOKABLE void stepSpeed(int direction);
    Q_INVOKABLE void resetSpeed();

    Q_INVOKABLE void cycleRepeat();
    Q_INVOKABLE void toggleShuffle();
    Q_INVOKABLE void setLayoutMode(int mode);
    Q_INVOKABLE void setMatchCoverColors(bool enabled);
    Q_INVOKABLE void setRememberPosition(bool enabled);
    Q_INVOKABLE void cycleSleepTimer();

    Q_INVOKABLE void saveState();

    static bool isSupportedAudioFile(const QString &path);
    static bool isAudiobookTrack(const QString &path, const QString &format,
                                 const QString &genre, qint64 durationMs, int chapterCount);
    static CoverColors extractCoverColors(const QString &coverPath);
    static QStringList collectAudioFiles(const QStringList &paths);
    static ProbeResult parseProbeJson(const QByteArray &json, const QString &filePath);
    static QString findSidecarCover(const QString &filePath);
    static QString formatDisplayTitle(const QString &filePath);

signals:
    void tracksChanged();
    void bookshelfChanged();
    void recentsChanged();
    void currentTrackChanged();
    void chaptersChanged();
    void currentChapterChanged();
    void playbackStateChanged();
    void positionChanged();
    void durationChanged();
    void volumeChanged();
    void speedChanged();
    void modeChanged();
    void settingsChanged();
    void sleepTimerChanged();
    void errorChanged();

private:
    void ensurePlayer();
    void loadCurrentTrack(bool autoplay, bool restoreSavedPosition = true);
    void refreshCurrentCoverColors();
    void updateCurrentChapter();
    void handleEndOfMedia();
    void setError(const QString &code, const QString &detail = {});
    void loadState();
    void scheduleStateSave();
    void enqueueProbe(const QString &path);
    void startNextProbe();
    void startCoverExtraction(const QString &path);
    QString coverCachePathFor(const QString &path, bool preserveAspect) const;
    int pickNextShuffleIndex() const;

    QString m_stateFile;
    QString m_coverCacheDir;
    bool m_enableAudio = true;
    FilePicker *m_picker = nullptr;

    TrackModel m_tracks;
    ChapterModel m_chapters;

    std::unique_ptr<QMediaPlayer> m_player;
    std::unique_ptr<QAudioOutput> m_audioOutput;

    bool m_playing = false;
    qint64 m_positionMs = 0;
    qint64 m_durationMs = 0;
    qint64 m_pendingSeekMs = -1;
    double m_volume = 0.8;
    bool m_muted = false;
    double m_speed = 1.0;
    int m_repeatMode = RepeatOff;
    bool m_shuffle = false;
    int m_layoutMode = LayoutAuto;
    bool m_matchCoverColors = true;
    bool m_rememberPosition = true;
    int m_sleepPresetMinutes = 0;
    int m_sleepRemainingSeconds = 0;
    QString m_errorCode;
    QString m_errorDetail;
    CoverColors m_coverColors;
    QString m_coverColorsUrl;

    QHash<QString, qint64> m_positions;
    QStringList m_recentFiles;
    QStringList m_recentFolders;
    QTimer m_saveTimer;
    QTimer m_sleepTimer;

    QQueue<QString> m_probeQueue;
    int m_activeProbes = 0;
    QList<QProcess *> m_activeProcesses;
};
