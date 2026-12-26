#include "backend.h"

#include <QAudioOutput>
#include <QCollator>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRandomGenerator>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <algorithm>
#include <cmath>

#include "portalfilepicker.h"

namespace {

const QList<double> &speedSteps() {
    static const QList<double> steps{0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0};
    return steps;
}

const QList<int> &sleepPresets() {
    static const QList<int> presets{0, 15, 30, 45, 60};
    return presets;
}

const QSet<QString> &supportedExtensions() {
    static const QSet<QString> exts{
        "mp3",  "flac", "m4a",  "m4b",  "m4p",  "aac",  "ogg",  "oga",  "opus", "wav",
        "wma",  "aiff", "aif",  "aifc", "alac", "ape",  "wv",   "mka",  "mkv",  "webm",
        "ac3",  "eac3", "dts",  "caf",  "amr",  "awb",  "mp2",  "mp1",  "mpc",  "spx",
        "tta",  "ra",   "ram",  "dsf",  "dff",  "3gp",  "3g2",  "w64",  "rf64", "snd",
        "au",   "voc",  "gsm",
    };
    return exts;
}

QString tagValue(const QJsonObject &tags, const QStringList &keys) {
    for (const QString &wanted : keys) {
        for (auto it = tags.begin(); it != tags.end(); ++it) {
            if (it.key().compare(wanted, Qt::CaseInsensitive) == 0) {
                const QString value = it.value().toString().trimmed();
                if (!value.isEmpty())
                    return value;
            }
        }
    }
    return {};
}

qint64 secondsStringToMs(const QJsonValue &value) {
    bool ok = false;
    double seconds = 0.0;
    if (value.isString())
        seconds = value.toString().toDouble(&ok);
    else if (value.isDouble()) {
        seconds = value.toDouble();
        ok = true;
    }
    if (!ok || !std::isfinite(seconds) || seconds < 0)
        return 0;
    return static_cast<qint64>(std::llround(seconds * 1000.0));
}

} // namespace

// ---------------------------------------------------------------------------
// TrackModel
// ---------------------------------------------------------------------------

int TrackModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_tracks.size();
}

QVariant TrackModel::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_tracks.size())
        return {};
    const Track &track = m_tracks[index.row()];
    switch (role) {
    case PathRole: return track.path;
    case TitleRole: return track.title;
    case ArtistRole: return track.artist;
    case AlbumRole: return track.album;
    case FormatRole: return track.format;
    case DurationMsRole: return track.durationMs;
    case CoverUrlRole: return track.coverUrl;
    case ChapterCountRole: return track.chapters.size();
    case IsCurrentRole: return index.row() == m_currentIndex;
    default: return {};
    }
}

QHash<int, QByteArray> TrackModel::roleNames() const {
    return {
        {PathRole, "path"},
        {TitleRole, "title"},
        {ArtistRole, "artist"},
        {AlbumRole, "album"},
        {FormatRole, "format"},
        {DurationMsRole, "durationMs"},
        {CoverUrlRole, "coverUrl"},
        {ChapterCountRole, "chapterCount"},
        {IsCurrentRole, "isCurrent"},
    };
}

void TrackModel::setCurrentIndex(int index) {
    if (index < -1 || index >= m_tracks.size() || index == m_currentIndex)
        return;
    const int old = m_currentIndex;
    m_currentIndex = index;
    if (old >= 0 && old < m_tracks.size()) {
        const QModelIndex modelIndex = createIndex(old, 0);
        emit dataChanged(modelIndex, modelIndex, {IsCurrentRole});
    }
    if (m_currentIndex >= 0) {
        const QModelIndex modelIndex = createIndex(m_currentIndex, 0);
        emit dataChanged(modelIndex, modelIndex, {IsCurrentRole});
    }
}

int TrackModel::appendTrack(const Track &track) {
    const int row = m_tracks.size();
    beginInsertRows(QModelIndex(), row, row);
    m_tracks.append(track);
    endInsertRows();
    return row;
}

void TrackModel::removeAt(int index) {
    if (index < 0 || index >= m_tracks.size())
        return;
    beginRemoveRows(QModelIndex(), index, index);
    m_tracks.removeAt(index);
    endRemoveRows();
    if (m_currentIndex == index)
        m_currentIndex = -1;
    else if (m_currentIndex > index)
        --m_currentIndex;
}

void TrackModel::clear() {
    if (m_tracks.isEmpty())
        return;
    beginResetModel();
    m_tracks.clear();
    m_currentIndex = -1;
    endResetModel();
}

void TrackModel::notifyTrackChanged(int index) {
    if (index < 0 || index >= m_tracks.size())
        return;
    const QModelIndex modelIndex = createIndex(index, 0);
    emit dataChanged(modelIndex, modelIndex);
}

int TrackModel::indexOfPath(const QString &path) const {
    for (int i = 0; i < m_tracks.size(); ++i) {
        if (m_tracks[i].path == path)
            return i;
    }
    return -1;
}

// ---------------------------------------------------------------------------
// ChapterModel
// ---------------------------------------------------------------------------

int ChapterModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_chapters.size();
}

QVariant ChapterModel::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_chapters.size())
        return {};
    const Chapter &chapter = m_chapters[index.row()];
    switch (role) {
    case TitleRole: return chapter.title;
    case StartMsRole: return chapter.startMs;
    case EndMsRole: return chapter.endMs;
    case IsCurrentRole: return index.row() == m_currentIndex;
    default: return {};
    }
}

QHash<int, QByteArray> ChapterModel::roleNames() const {
    return {
        {TitleRole, "title"},
        {StartMsRole, "startMs"},
        {EndMsRole, "endMs"},
        {IsCurrentRole, "isCurrent"},
    };
}

void ChapterModel::setChapters(const QList<Chapter> &chapters) {
    beginResetModel();
    m_chapters = chapters;
    m_currentIndex = chapters.isEmpty() ? -1 : 0;
    endResetModel();
}

void ChapterModel::setCurrentIndex(int index) {
    if (index < -1 || index >= m_chapters.size() || index == m_currentIndex)
        return;
    const int old = m_currentIndex;
    m_currentIndex = index;
    if (old >= 0 && old < m_chapters.size()) {
        const QModelIndex modelIndex = createIndex(old, 0);
        emit dataChanged(modelIndex, modelIndex, {IsCurrentRole});
    }
    if (m_currentIndex >= 0) {
        const QModelIndex modelIndex = createIndex(m_currentIndex, 0);
        emit dataChanged(modelIndex, modelIndex, {IsCurrentRole});
    }
}

// ---------------------------------------------------------------------------
// Backend
// ---------------------------------------------------------------------------

Backend::Backend(const QString &stateFile, FilePicker *picker, bool enableAudio,
                 const QString &coverCacheDir, QObject *parent)
    : QObject(parent),
      m_stateFile(stateFile.isEmpty()
                      ? QDir::homePath() + "/.local/state/spin/state.json"
                      : stateFile),
      m_coverCacheDir(coverCacheDir.isEmpty()
                          ? QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
                                + "/covers"
                          : coverCacheDir),
      m_enableAudio(enableAudio),
      m_picker(picker ? picker : new PortalFilePicker(this)) {
    connect(m_picker, &FilePicker::filesSelected, this,
            [this](const QList<QUrl> &urls) { openUrls(urls, true); });
    connect(m_picker, &FilePicker::folderSelected, this,
            [this](const QUrl &url) { openUrls({url}, true); });
    connect(m_picker, &FilePicker::failed, this, &Backend::setError);

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(4000);
    connect(&m_saveTimer, &QTimer::timeout, this, &Backend::saveState);

    m_sleepTimer.setInterval(1000);
    connect(&m_sleepTimer, &QTimer::timeout, this, [this] {
        if (m_sleepRemainingSeconds <= 1) {
            m_sleepRemainingSeconds = 0;
            m_sleepPresetMinutes = 0;
            m_sleepTimer.stop();
            pause();
            emit sleepTimerChanged();
            return;
        }
        --m_sleepRemainingSeconds;
        emit sleepTimerChanged();
    });

    loadState();
}

Backend::~Backend() {
    saveState();
    for (QProcess *proc : m_activeProcesses) {
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->kill();
            proc->waitForFinished(500);
        }
    }
}

int Backend::audiobookCount() const {
    int count = 0;
    for (const Track &track : m_tracks.items()) {
        if (track.isAudiobook)
            ++count;
    }
    return count;
}

QVariantList Backend::bookshelf() const {
    QList<int> bookIndices;
    const auto &items = m_tracks.items();
    for (int i = 0; i < items.size(); ++i) {
        if (items[i].isAudiobook)
            bookIndices.append(i);
    }

    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(bookIndices.begin(), bookIndices.end(), [&](int a, int b) {
        const int cmp = collator.compare(items[a].title, items[b].title);
        return cmp != 0 ? cmp < 0 : a < b;
    });

    QVariantList result;
    result.reserve(bookIndices.size());
    for (int idx : bookIndices) {
        const Track &track = items[idx];
        const bool isCurrent = (idx == currentIndex());
        const qint64 posMs = isCurrent ? m_positionMs : m_positions.value(track.path, 0);

        // Sort chapters chronologically by startMs.
        QList<int> chOrder;
        chOrder.reserve(track.chapters.size());
        for (int c = 0; c < track.chapters.size(); ++c)
            chOrder.append(c);
        std::stable_sort(chOrder.begin(), chOrder.end(), [&](int a, int b) {
            return track.chapters[a].startMs < track.chapters[b].startMs;
        });

        QVariantList chapterList;
        chapterList.reserve(chOrder.size());
        for (int chIdx : chOrder) {
            const Chapter &ch = track.chapters[chIdx];
            const bool chCurrent = isCurrent && (chIdx == m_chapters.currentIndex());
            chapterList.append(QVariantMap{
                {"index", chIdx},
                {"title", ch.title},
                {"startMs", static_cast<double>(ch.startMs)},
                {"endMs", static_cast<double>(ch.endMs)},
                {"isCurrent", chCurrent},
            });
        }

        result.append(QVariantMap{
            {"trackIndex", idx},
            {"path", track.path},
            {"title", track.title},
            {"artist", track.artist},
            {"coverUrl", track.coverUrl},
            {"durationMs", static_cast<double>(track.durationMs)},
            {"positionMs", static_cast<double>(posMs)},
            {"isCurrent", isCurrent},
            {"chapterCount", chapterList.size()},
            {"chapters", chapterList},
        });
    }
    return result;
}

QString Backend::currentTitle() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).title : QString();
}

QString Backend::currentArtist() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).artist : QString();
}

QString Backend::currentAlbum() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).album : QString();
}

QString Backend::currentFormat() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).format : QString();
}

QString Backend::currentGenre() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).genre : QString();
}

bool Backend::currentIsAudiobook() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).isAudiobook : false;
}

QString Backend::currentPath() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).path : QString();
}

QString Backend::currentCoverUrl() const {
    return hasTrack() ? m_tracks.itemAt(currentIndex()).coverUrl : QString();
}

QString Backend::currentChapterTitle() const {
    const int idx = m_chapters.currentIndex();
    if (idx < 0 || idx >= m_chapters.rowCount())
        return {};
    return m_chapters.items()[idx].title;
}

qint64 Backend::currentChapterStartMs() const {
    const int idx = m_chapters.currentIndex();
    if (idx < 0 || idx >= m_chapters.rowCount())
        return 0;
    return m_chapters.items()[idx].startMs;
}

qint64 Backend::currentChapterEndMs() const {
    const int idx = m_chapters.currentIndex();
    if (idx < 0 || idx >= m_chapters.rowCount())
        return 0;
    const Chapter &ch = m_chapters.items()[idx];
    if (ch.endMs > ch.startMs)
        return ch.endMs;
    if (idx + 1 < m_chapters.rowCount())
        return m_chapters.items()[idx + 1].startMs;
    return m_durationMs;
}

void Backend::refreshCurrentCoverColors() {
    const QString url = currentCoverUrl();
    if (url == m_coverColorsUrl)
        return;
    m_coverColorsUrl = url;
    if (url.isEmpty()) {
        m_coverColors = {};
        return;
    }
    const QUrl parsed(url);
    const QString localPath = parsed.isLocalFile() ? parsed.toLocalFile() : url;
    m_coverColors = extractCoverColors(localPath);
}

void Backend::ensurePlayer() {
    if (!m_enableAudio || m_player)
        return;

    m_audioOutput = std::make_unique<QAudioOutput>();
    m_audioOutput->setVolume(static_cast<float>(m_volume));
    m_audioOutput->setMuted(m_muted);

    m_player = std::make_unique<QMediaPlayer>();
    m_player->setAudioOutput(m_audioOutput.get());
    m_player->setPlaybackRate(m_speed);

    connect(m_player.get(), &QMediaPlayer::positionChanged, this, [this](qint64 pos) {
        if (m_pendingSeekMs >= 0)
            return;
        if (pos == m_positionMs)
            return;
        m_positionMs = pos;
        emit positionChanged();
        updateCurrentChapter();
        if (hasTrack()) {
            m_positions.insert(currentPath(), m_positionMs);
            scheduleStateSave();
        }
    });

    connect(m_player.get(), &QMediaPlayer::durationChanged, this, [this](qint64 dur) {
        if (dur <= 0)
            return;
        m_durationMs = dur;
        emit durationChanged();
        if (hasTrack() && m_tracks.itemAt(currentIndex()).durationMs <= 0) {
            m_tracks.itemAt(currentIndex()).durationMs = dur;
            m_tracks.notifyTrackChanged(currentIndex());
        }
    });

    connect(m_player.get(), &QMediaPlayer::playbackStateChanged, this,
            [this](QMediaPlayer::PlaybackState state) {
                const bool isPlaying = state == QMediaPlayer::PlayingState;
                if (isPlaying != m_playing) {
                    m_playing = isPlaying;
                    emit playbackStateChanged();
                }
            });

    connect(m_player.get(), &QMediaPlayer::mediaStatusChanged, this,
            [this](QMediaPlayer::MediaStatus status) {
                if ((status == QMediaPlayer::LoadedMedia || status == QMediaPlayer::BufferedMedia)
                    && m_pendingSeekMs >= 0) {
                    const qint64 target = m_pendingSeekMs;
                    m_pendingSeekMs = -1;
                    m_player->setPosition(target);
                    m_positionMs = target;
                    emit positionChanged();
                    updateCurrentChapter();
                } else if (status == QMediaPlayer::EndOfMedia) {
                    handleEndOfMedia();
                }
            });

    connect(m_player.get(), &QMediaPlayer::errorOccurred, this,
            [this](QMediaPlayer::Error error, const QString &message) {
                if (error == QMediaPlayer::NoError)
                    return;
                m_pendingSeekMs = -1;
                setError(QStringLiteral("playback_error"), message);
            });
}

void Backend::openFilesDialog() {
    clearError();
    m_picker->openAudioFiles();
}

void Backend::openFolderDialog() {
    clearError();
    m_picker->openFolder();
}

void Backend::openUrls(const QList<QUrl> &urls, bool autoplay) {
    QStringList paths;
    for (const QUrl &url : urls) {
        if (url.isLocalFile())
            paths.append(url.toLocalFile());
    }
    openPaths(paths, autoplay);
}

void Backend::openPaths(const QStringList &paths, bool autoplay) {
    clearError();
    const QStringList files = collectAudioFiles(paths);
    if (files.isEmpty()) {
        if (!paths.isEmpty())
            setError(QStringLiteral("no_audio_found"));
        return;
    }

    auto recordRecent = [](QStringList &list, const QString &path) {
        const QString abs = QFileInfo(path).absoluteFilePath();
        if (abs.isEmpty())
            return false;
        const bool alreadyFirst = !list.isEmpty() && list.first() == abs;
        if (alreadyFirst)
            return false;
        list.removeAll(abs);
        list.prepend(abs);
        while (list.size() > 10)
            list.removeLast();
        return true;
    };

    bool hasDirectory = false;
    bool recentsDirty = false;
    for (const QString &raw : paths) {
        const QFileInfo info(raw);
        if (!info.exists())
            continue;
        if (info.isDir()) {
            hasDirectory = true;
            if (recordRecent(m_recentFolders, info.absoluteFilePath()))
                recentsDirty = true;
        } else if (info.isFile() && isSupportedAudioFile(info.absoluteFilePath())) {
            if (recordRecent(m_recentFiles, info.absoluteFilePath()))
                recentsDirty = true;
        }
    }

    // Loading a new folder replaces the current shelf/queue so old audiobooks
    // don't linger; saved resume positions in m_positions remain intact.
    if (hasDirectory && trackCount() > 0) {
        if (m_player)
            m_player->stop();
        m_tracks.clear();
        m_chapters.setChapters({});
        m_playing = false;
        m_positionMs = 0;
        m_durationMs = 0;
        m_pendingSeekMs = -1;
        refreshCurrentCoverColors();
    }

    int firstAddedOrMatched = -1;
    for (const QString &file : files) {
        const QString canonical = QFileInfo(file).absoluteFilePath();
        int idx = m_tracks.indexOfPath(canonical);
        if (idx < 0) {
            Track track;
            track.path = canonical;
            track.title = formatDisplayTitle(canonical);
            track.format = QFileInfo(canonical).suffix().toUpper();
            track.isAudiobook = isAudiobookTrack(canonical, track.format, {}, 0, 0);
            const QString sidecar = findSidecarCover(canonical);
            if (!sidecar.isEmpty())
                track.coverUrl = QUrl::fromLocalFile(sidecar).toString();
            idx = m_tracks.appendTrack(track);
            enqueueProbe(canonical);
        }
        if (firstAddedOrMatched < 0)
            firstAddedOrMatched = idx;
    }

    if (recentsDirty)
        emit recentsChanged();
    emit tracksChanged();
    emit bookshelfChanged();
    if (firstAddedOrMatched >= 0)
        selectTrack(firstAddedOrMatched, autoplay);
    saveState();
}

void Backend::openRecentFile(const QString &path) {
    if (!QFileInfo::exists(path)) {
        if (m_recentFiles.removeAll(path) > 0) {
            emit recentsChanged();
            saveState();
        }
        setError(QStringLiteral("no_audio_found"));
        return;
    }
    openPaths({path}, true);
}

void Backend::openRecentFolder(const QString &path) {
    if (!QFileInfo(path).isDir()) {
        if (m_recentFolders.removeAll(path) > 0) {
            emit recentsChanged();
            saveState();
        }
        setError(QStringLiteral("no_audio_found"));
        return;
    }
    openPaths({path}, true);
}

void Backend::clearRecentFiles() {
    if (m_recentFiles.isEmpty())
        return;
    m_recentFiles.clear();
    emit recentsChanged();
    scheduleStateSave();
}

void Backend::clearRecentFolders() {
    if (m_recentFolders.isEmpty())
        return;
    m_recentFolders.clear();
    emit recentsChanged();
    scheduleStateSave();
}

void Backend::clearError() {
    if (m_errorCode.isEmpty() && m_errorDetail.isEmpty())
        return;
    m_errorCode.clear();
    m_errorDetail.clear();
    emit errorChanged();
}

void Backend::setError(const QString &code, const QString &detail) {
    m_errorCode = code;
    m_errorDetail = detail;
    emit errorChanged();
}

void Backend::playPause() {
    if (!hasTrack()) {
        if (trackCount() > 0)
            selectTrack(0, true);
        return;
    }
    if (m_playing)
        pause();
    else
        play();
}

void Backend::play() {
    if (!hasTrack())
        return;
    clearError();
    if (m_enableAudio) {
        ensurePlayer();
        if (m_player->source().isEmpty())
            loadCurrentTrack(true, true);
        else
            m_player->play();
    } else if (!m_playing) {
        m_playing = true;
        emit playbackStateChanged();
    }
}

void Backend::pause() {
    if (m_enableAudio && m_player)
        m_player->pause();
    if (m_playing) {
        m_playing = false;
        emit playbackStateChanged();
    }
    if (hasTrack()) {
        m_positions.insert(currentPath(), m_positionMs);
        saveState();
    }
}

void Backend::stop() {
    if (m_enableAudio && m_player)
        m_player->stop();
    const bool wasPlaying = m_playing;
    m_playing = false;
    m_positionMs = 0;
    m_pendingSeekMs = -1;
    if (wasPlaying)
        emit playbackStateChanged();
    emit positionChanged();
    updateCurrentChapter();
}

void Backend::selectTrack(int index, bool autoplay) {
    if (index < 0 || index >= trackCount())
        return;
    if (hasTrack())
        m_positions.insert(currentPath(), m_positionMs);

    clearError();
    m_tracks.setCurrentIndex(index);
    const Track &track = m_tracks.itemAt(index);
    m_chapters.setChapters(track.chapters);
    m_durationMs = track.durationMs;
    refreshCurrentCoverColors();
    emit currentTrackChanged();
    emit chaptersChanged();
    emit currentChapterChanged();
    emit bookshelfChanged();
    emit durationChanged();

    loadCurrentTrack(autoplay, true);
    saveState();
}

void Backend::loadCurrentTrack(bool autoplay, bool restoreSavedPosition) {
    if (!hasTrack())
        return;
    const Track &track = m_tracks.itemAt(currentIndex());
    const qint64 saved = (restoreSavedPosition && m_rememberPosition)
                             ? m_positions.value(track.path, 0)
                             : 0;
    const qint64 resumeAt =
        (track.durationMs > 2000 && saved >= track.durationMs - 2000) ? 0 : saved;

    m_positionMs = resumeAt;
    m_pendingSeekMs = -1;
    emit positionChanged();
    updateCurrentChapter();

    if (m_enableAudio) {
        ensurePlayer();
        m_player->setSource(QUrl::fromLocalFile(track.path));
        m_player->setPlaybackRate(m_speed);
        if (resumeAt > 0)
            m_pendingSeekMs = resumeAt;
        if (autoplay)
            m_player->play();
        else
            m_player->pause();
    } else {
        const bool wasPlaying = m_playing;
        m_playing = autoplay;
        if (wasPlaying != m_playing)
            emit playbackStateChanged();
    }
}

void Backend::removeTrack(int index) {
    if (index < 0 || index >= trackCount())
        return;
    const bool removingCurrent = (index == currentIndex());
    const bool wasPlaying = m_playing;
    m_tracks.removeAt(index);
    emit tracksChanged();
    emit bookshelfChanged();

    if (removingCurrent) {
        if (trackCount() == 0) {
            if (m_player)
                m_player->stop();
            m_playing = false;
            m_positionMs = 0;
            m_durationMs = 0;
            m_pendingSeekMs = -1;
            m_chapters.setChapters({});
            refreshCurrentCoverColors();
            emit currentTrackChanged();
            emit chaptersChanged();
            emit currentChapterChanged();
            emit playbackStateChanged();
            emit positionChanged();
            emit durationChanged();
        } else {
            const int next = std::min(index, trackCount() - 1);
            selectTrack(next, wasPlaying);
        }
    }
    saveState();
}

void Backend::clearQueue() {
    if (trackCount() == 0)
        return;
    if (m_player)
        m_player->stop();
    m_tracks.clear();
    m_chapters.setChapters({});
    m_playing = false;
    m_positionMs = 0;
    m_durationMs = 0;
    m_pendingSeekMs = -1;
    refreshCurrentCoverColors();
    emit tracksChanged();
    emit bookshelfChanged();
    emit currentTrackChanged();
    emit chaptersChanged();
    emit currentChapterChanged();
    emit playbackStateChanged();
    emit positionChanged();
    emit durationChanged();
    saveState();
}

void Backend::nextTrack() {
    if (trackCount() == 0)
        return;
    int next = -1;
    if (m_shuffle && trackCount() > 1) {
        next = pickNextShuffleIndex();
    } else if (currentIndex() + 1 < trackCount()) {
        next = currentIndex() + 1;
    } else if (m_repeatMode == RepeatAll) {
        next = 0;
    }
    if (next >= 0)
        selectTrack(next, true);
}

void Backend::previousTrack() {
    if (trackCount() == 0)
        return;
    // Restart the current track if more than 3 seconds have played.
    if (m_positionMs > 3000) {
        seekTo(0);
        return;
    }
    int prev = currentIndex() - 1;
    if (prev < 0)
        prev = m_repeatMode == RepeatAll ? trackCount() - 1 : 0;
    selectTrack(prev, true);
}

void Backend::handleEndOfMedia() {
    if (hasTrack())
        m_positions.remove(currentPath());

    if (m_repeatMode == RepeatOne && hasTrack()) {
        loadCurrentTrack(true, false);
        saveState();
        return;
    }

    int next = -1;
    if (m_shuffle && trackCount() > 1) {
        next = pickNextShuffleIndex();
    } else if (currentIndex() + 1 < trackCount()) {
        next = currentIndex() + 1;
    } else if (m_repeatMode == RepeatAll && trackCount() > 0) {
        next = 0;
    }

    if (next >= 0) {
        selectTrack(next, true);
    } else {
        m_playing = false;
        m_positionMs = 0;
        emit playbackStateChanged();
        emit positionChanged();
        updateCurrentChapter();
        saveState();
    }
}

int Backend::pickNextShuffleIndex() const {
    if (trackCount() <= 1)
        return 0;
    int candidate = currentIndex();
    while (candidate == currentIndex())
        candidate = QRandomGenerator::global()->bounded(trackCount());
    return candidate;
}

void Backend::seekTo(qint64 ms) {
    if (!hasTrack())
        return;
    const qint64 maxMs = m_durationMs > 0 ? m_durationMs : ms;
    const qint64 clamped = std::clamp<qint64>(ms, 0, std::max<qint64>(0, maxMs));
    m_positionMs = clamped;
    if (m_enableAudio && m_player) {
        if (m_player->mediaStatus() == QMediaPlayer::LoadingMedia)
            m_pendingSeekMs = clamped;
        else
            m_player->setPosition(clamped);
    }
    emit positionChanged();
    updateCurrentChapter();
    m_positions.insert(currentPath(), m_positionMs);
    scheduleStateSave();
}

void Backend::seekBy(qint64 deltaMs) {
    seekTo(m_positionMs + deltaMs);
}

void Backend::jumpToChapter(int index) {
    if (index < 0 || index >= m_chapters.rowCount())
        return;
    seekTo(m_chapters.items()[index].startMs);
}

void Backend::playBookChapter(int trackIndex, int chapterIndex) {
    if (trackIndex < 0 || trackIndex >= trackCount())
        return;
    const Track &track = m_tracks.itemAt(trackIndex);
    if (chapterIndex < 0 || chapterIndex >= track.chapters.size()) {
        selectTrack(trackIndex, true);
        return;
    }
    const qint64 targetMs = track.chapters[chapterIndex].startMs;
    if (trackIndex != currentIndex()) {
        selectTrack(trackIndex, true);
        seekTo(targetMs);
    } else {
        seekTo(targetMs);
        play();
    }
}

void Backend::nextChapter() {
    if (m_chapters.rowCount() == 0) {
        nextTrack();
        return;
    }
    const int next = m_chapters.currentIndex() + 1;
    if (next < m_chapters.rowCount())
        jumpToChapter(next);
}

void Backend::previousChapter() {
    if (m_chapters.rowCount() == 0) {
        previousTrack();
        return;
    }
    const int cur = m_chapters.currentIndex();
    if (cur >= 0 && m_positionMs - m_chapters.items()[cur].startMs > 3000) {
        jumpToChapter(cur);
    } else if (cur > 0) {
        jumpToChapter(cur - 1);
    } else {
        jumpToChapter(0);
    }
}

void Backend::updateCurrentChapter() {
    const auto &items = m_chapters.items();
    if (items.isEmpty()) {
        if (m_chapters.currentIndex() != -1) {
            m_chapters.setCurrentIndex(-1);
            emit currentChapterChanged();
        }
        return;
    }
    int found = 0;
    for (int i = 0; i < items.size(); ++i) {
        if (m_positionMs >= items[i].startMs)
            found = i;
        else
            break;
    }
    if (found != m_chapters.currentIndex()) {
        m_chapters.setCurrentIndex(found);
        emit currentChapterChanged();
        emit bookshelfChanged();
    }
}

void Backend::setVolume(double volume) {
    const double clamped = std::clamp(volume, 0.0, 1.0);
    if (std::abs(clamped - m_volume) < 0.0001 && (!m_muted || clamped == 0.0))
        return;
    m_volume = clamped;
    if (clamped > 0.0 && m_muted)
        m_muted = false;
    if (m_audioOutput) {
        m_audioOutput->setVolume(static_cast<float>(m_volume));
        m_audioOutput->setMuted(m_muted);
    }
    emit volumeChanged();
    scheduleStateSave();
}

void Backend::adjustVolume(double delta) {
    setVolume(m_volume + delta);
}

void Backend::toggleMute() {
    m_muted = !m_muted;
    if (m_audioOutput)
        m_audioOutput->setMuted(m_muted);
    emit volumeChanged();
    scheduleStateSave();
}

void Backend::setSpeed(double speed) {
    const double clamped = std::clamp(speed, 0.5, 3.0);
    if (std::abs(clamped - m_speed) < 0.001)
        return;
    m_speed = clamped;
    if (m_player)
        m_player->setPlaybackRate(m_speed);
    emit speedChanged();
    scheduleStateSave();
}

void Backend::stepSpeed(int direction) {
    const auto &steps = speedSteps();
    int closest = 0;
    double bestDiff = 100.0;
    for (int i = 0; i < steps.size(); ++i) {
        const double diff = std::abs(steps[i] - m_speed);
        if (diff < bestDiff) {
            bestDiff = diff;
            closest = i;
        }
    }
    const int target = std::clamp(closest + direction, 0,
                                  static_cast<int>(steps.size()) - 1);
    setSpeed(steps[target]);
}

void Backend::resetSpeed() {
    setSpeed(1.0);
}

void Backend::cycleRepeat() {
    m_repeatMode = (m_repeatMode + 1) % 3;
    emit modeChanged();
    scheduleStateSave();
}

void Backend::toggleShuffle() {
    m_shuffle = !m_shuffle;
    emit modeChanged();
    scheduleStateSave();
}

void Backend::setLayoutMode(int mode) {
    const int clamped = std::clamp(mode, static_cast<int>(LayoutAuto), static_cast<int>(LayoutBook));
    if (clamped == m_layoutMode)
        return;
    m_layoutMode = clamped;
    emit settingsChanged();
    scheduleStateSave();
}

void Backend::setMatchCoverColors(bool enabled) {
    if (enabled == m_matchCoverColors)
        return;
    m_matchCoverColors = enabled;
    emit settingsChanged();
    scheduleStateSave();
}

void Backend::setRememberPosition(bool enabled) {
    if (enabled == m_rememberPosition)
        return;
    m_rememberPosition = enabled;
    emit settingsChanged();
    scheduleStateSave();
}

void Backend::cycleSleepTimer() {
    const auto &presets = sleepPresets();
    int idx = presets.indexOf(m_sleepPresetMinutes);
    idx = (idx + 1) % presets.size();
    m_sleepPresetMinutes = presets[idx];
    m_sleepRemainingSeconds = m_sleepPresetMinutes * 60;
    if (m_sleepRemainingSeconds > 0)
        m_sleepTimer.start();
    else
        m_sleepTimer.stop();
    emit sleepTimerChanged();
}

void Backend::scheduleStateSave() {
    m_saveTimer.start();
}

void Backend::saveState() {
    m_saveTimer.stop();
    if (m_stateFile.isEmpty())
        return;

    const QFileInfo info(m_stateFile);
    QDir().mkpath(info.absolutePath());

    QJsonObject positions;
    for (auto it = m_positions.constBegin(); it != m_positions.constEnd(); ++it) {
        if (it.value() > 0)
            positions.insert(it.key(), static_cast<double>(it.value()));
    }

    QJsonArray queue;
    for (const Track &track : m_tracks.items())
        queue.append(track.path);

    QJsonArray recentFilesJson;
    for (const QString &f : m_recentFiles)
        recentFilesJson.append(f);

    QJsonArray recentFoldersJson;
    for (const QString &d : m_recentFolders)
        recentFoldersJson.append(d);

    QJsonObject root{
        {"volume", m_volume},
        {"muted", m_muted},
        {"speed", m_speed},
        {"repeatMode", m_repeatMode},
        {"shuffle", m_shuffle},
        {"layoutMode", m_layoutMode},
        {"matchCoverColors", m_matchCoverColors},
        {"rememberPosition", m_rememberPosition},
        {"positions", positions},
        {"queue", queue},
        {"recentFiles", recentFilesJson},
        {"recentFolders", recentFoldersJson},
        {"currentPath", currentPath()},
    };

    QSaveFile file(m_stateFile);
    // Fail loudly if the directory cannot hold a temp file rather than
    // truncating and rewriting the state file in place.
    file.setDirectWriteFallback(false);
    if (!file.open(QIODevice::WriteOnly))
        return;
    file.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
    file.commit();
}

void Backend::loadState() {
    QFile file(m_stateFile);
    if (!file.open(QIODevice::ReadOnly))
        return;

    const QJsonObject root = QJsonDocument::fromJson(file.readAll()).object();
    if (root.contains("volume"))
        m_volume = std::clamp(root.value("volume").toDouble(0.8), 0.0, 1.0);
    if (root.contains("muted"))
        m_muted = root.value("muted").toBool(false);
    if (root.contains("speed"))
        m_speed = std::clamp(root.value("speed").toDouble(1.0), 0.5, 3.0);
    if (root.contains("repeatMode"))
        m_repeatMode = std::clamp(root.value("repeatMode").toInt(RepeatOff), 0, 2);
    if (root.contains("shuffle"))
        m_shuffle = root.value("shuffle").toBool(false);
    if (root.contains("layoutMode"))
        m_layoutMode = std::clamp(root.value("layoutMode").toInt(LayoutAuto),
                                  static_cast<int>(LayoutAuto), static_cast<int>(LayoutBook));
    if (root.contains("matchCoverColors"))
        m_matchCoverColors = root.value("matchCoverColors").toBool(true);
    if (root.contains("rememberPosition"))
        m_rememberPosition = root.value("rememberPosition").toBool(true);

    const QJsonObject positions = root.value("positions").toObject();
    for (auto it = positions.begin(); it != positions.end(); ++it) {
        const qint64 ms = static_cast<qint64>(it.value().toDouble(0));
        if (ms > 0)
            m_positions.insert(it.key(), ms);
    }

    const QJsonArray queue = root.value("queue").toArray();
    for (const QJsonValue &val : queue) {
        const QString path = val.toString();
        if (!QFileInfo::exists(path) || !isSupportedAudioFile(path))
            continue;
        Track track;
        track.path = path;
        track.title = formatDisplayTitle(path);
        track.format = QFileInfo(path).suffix().toUpper();
        track.isAudiobook = isAudiobookTrack(path, track.format, {}, 0, 0);
        const QString sidecar = findSidecarCover(path);
        if (!sidecar.isEmpty())
            track.coverUrl = QUrl::fromLocalFile(sidecar).toString();
        m_tracks.appendTrack(track);
        enqueueProbe(path);
    }

    const QJsonArray recentFilesJson = root.value("recentFiles").toArray();
    for (const QJsonValue &val : recentFilesJson) {
        const QString path = val.toString();
        if (QFileInfo::exists(path) && isSupportedAudioFile(path)
            && !m_recentFiles.contains(path) && m_recentFiles.size() < 10) {
            m_recentFiles.append(path);
        }
    }

    const QJsonArray recentFoldersJson = root.value("recentFolders").toArray();
    for (const QJsonValue &val : recentFoldersJson) {
        const QString path = val.toString();
        if (QFileInfo(path).isDir() && !m_recentFolders.contains(path)
            && m_recentFolders.size() < 10) {
            m_recentFolders.append(path);
        }
    }

    const QString lastPath = root.value("currentPath").toString();
    int restoreIdx = m_tracks.indexOfPath(lastPath);
    if (restoreIdx < 0 && trackCount() > 0)
        restoreIdx = 0;
    if (restoreIdx >= 0) {
        m_tracks.setCurrentIndex(restoreIdx);
        m_positionMs = m_rememberPosition ? m_positions.value(currentPath(), 0) : 0;
        refreshCurrentCoverColors();
    }
}

void Backend::enqueueProbe(const QString &path) {
    if (m_probeQueue.contains(path))
        return;
    m_probeQueue.enqueue(path);
    startNextProbe();
}

void Backend::startNextProbe() {
    while (m_activeProbes < 2 && !m_probeQueue.isEmpty()) {
        const QString path = m_probeQueue.dequeue();
        if (m_tracks.indexOfPath(path) < 0)
            continue;

        const QString ffprobe = QStandardPaths::findExecutable("ffprobe");
        if (ffprobe.isEmpty()) {
            setError(QStringLiteral("ffprobe_missing"));
            return;
        }

        auto *proc = new QProcess(this);
        m_activeProcesses.append(proc);
        ++m_activeProbes;

        connect(proc, &QProcess::finished, this,
                [this, proc, path](int exitCode, QProcess::ExitStatus status) {
                    const QByteArray output = proc->readAllStandardOutput();
                    m_activeProcesses.removeOne(proc);
                    proc->deleteLater();
                    --m_activeProbes;

                    const int idx = m_tracks.indexOfPath(path);
                    if (exitCode == 0 && status == QProcess::NormalExit && idx >= 0) {
                        const ProbeResult result = parseProbeJson(output, path);
                        Track &track = m_tracks.itemAt(idx);
                        if (!result.title.isEmpty())
                            track.title = result.title;
                        track.artist = result.artist;
                        track.album = result.album;
                        track.genre = result.genre;
                        if (!result.format.isEmpty())
                            track.format = result.format;
                        if (result.durationMs > 0)
                            track.durationMs = result.durationMs;
                        track.coverStreamIndex = result.coverStreamIndex;
                        track.hasEmbeddedCover = result.hasEmbeddedCover;
                        track.chapters = result.chapters;
                        track.isAudiobook = isAudiobookTrack(
                            track.path, track.format, track.genre, track.durationMs,
                            track.chapters.size());
                        track.probed = true;
                        m_tracks.notifyTrackChanged(idx);

                        if (idx == currentIndex()) {
                            if (result.durationMs > 0 && m_durationMs <= 0) {
                                m_durationMs = result.durationMs;
                                emit durationChanged();
                            }
                            m_chapters.setChapters(track.chapters);
                            refreshCurrentCoverColors();
                            emit currentTrackChanged();
                            emit chaptersChanged();
                            emit currentChapterChanged();
                            updateCurrentChapter();
                        }
                        emit bookshelfChanged();

                        if (result.hasEmbeddedCover)
                            startCoverExtraction(path);
                    }
                    startNextProbe();
                });

        connect(proc, &QProcess::errorOccurred, this, [this, proc](QProcess::ProcessError) {
            if (proc->state() != QProcess::NotRunning)
                return;
            m_activeProcesses.removeOne(proc);
            proc->deleteLater();
            --m_activeProbes;
            startNextProbe();
        });

        proc->start(ffprobe, {"-v", "quiet", "-print_format", "json", "-show_format",
                              "-show_streams", "-show_chapters", path});
    }
}

QString Backend::coverCachePathFor(const QString &path, bool preserveAspect) const {
    const QFileInfo info(path);
    const QByteArray key = QStringLiteral("%1|%2|%3|%4")
                               .arg(info.absoluteFilePath())
                               .arg(info.size())
                               .arg(info.lastModified().toMSecsSinceEpoch())
                               .arg(preserveAspect ? QStringLiteral("book") : QStringLiteral("sq"))
                               .toUtf8();
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex());
    return m_coverCacheDir + "/" + hash + ".jpg";
}

void Backend::startCoverExtraction(const QString &path) {
    const int initialIdx = m_tracks.indexOfPath(path);
    if (initialIdx < 0)
        return;
    const Track &initialTrack = m_tracks.itemAt(initialIdx);
    const bool preserveAspect = initialTrack.isAudiobook;
    const int streamIdx = initialTrack.coverStreamIndex;
    const QString outPath = coverCachePathFor(path, preserveAspect);

    if (QFileInfo::exists(outPath)) {
        if (QFileInfo(outPath).size() > 0) {
            m_tracks.itemAt(initialIdx).coverUrl = QUrl::fromLocalFile(outPath).toString();
            m_tracks.notifyTrackChanged(initialIdx);
            if (initialIdx == currentIndex()) {
                refreshCurrentCoverColors();
                emit currentTrackChanged();
            }
            emit bookshelfChanged();
            return;
        }
        QFile::remove(outPath);
    }

    const QString ffmpeg = QStandardPaths::findExecutable("ffmpeg");
    if (ffmpeg.isEmpty())
        return;

    QDir().mkpath(m_coverCacheDir);
    auto *proc = new QProcess(this);
    m_activeProcesses.append(proc);

    connect(proc, &QProcess::finished, this,
            [this, proc, path, outPath](int exitCode, QProcess::ExitStatus status) {
                m_activeProcesses.removeOne(proc);
                proc->deleteLater();
                if (exitCode == 0 && status == QProcess::NormalExit
                    && QFileInfo(outPath).size() > 0) {
                    const int idx = m_tracks.indexOfPath(path);
                    if (idx >= 0) {
                        m_tracks.itemAt(idx).coverUrl = QUrl::fromLocalFile(outPath).toString();
                        m_tracks.notifyTrackChanged(idx);
                        if (idx == currentIndex()) {
                            refreshCurrentCoverColors();
                            emit currentTrackChanged();
                        }
                        emit bookshelfChanged();
                    }
                } else {
                    QFile::remove(outPath);
                }
            });

    const QString mapArg = streamIdx >= 0
                               ? QStringLiteral("0:%1").arg(streamIdx)
                               : QStringLiteral("0:v:0");
    // Preserve full cover aspect ratio for audiobooks; square-crop for vinyl labels.
    // -update 1 is required by FFmpeg 7+ for writing a single image to a fixed filename,
    // and format=yuvj420p guarantees PNG/RGBA/grayscale covers encode cleanly to JPEG.
    const QString scaleFilter = preserveAspect
                                    ? QStringLiteral("scale='min(720,iw)':-2,format=yuvj420p")
                                    : QStringLiteral("scale=512:512:force_original_aspect_ratio=increase,crop=512:512,format=yuvj420p");
    proc->start(ffmpeg, {"-y", "-v", "quiet", "-i", path, "-map", mapArg,
                         "-frames:v", "1", "-update", "1", "-q:v", "2",
                         "-vf", scaleFilter, outPath});
}

// ---------------------------------------------------------------------------
// Static helpers
// ---------------------------------------------------------------------------

bool Backend::isSupportedAudioFile(const QString &path) {
    const QString suffix = QFileInfo(path).suffix().toLower();
    return supportedExtensions().contains(suffix);
}

bool Backend::isAudiobookTrack(const QString &path, const QString &format,
                               const QString &genre, qint64 durationMs, int chapterCount) {
    const QString fmt = format.isEmpty() ? QFileInfo(path).suffix().toUpper() : format.toUpper();
    if (fmt == "M4B" || fmt == "AAX" || fmt == "AA")
        return true;

    const QString g = genre.toLower();
    if (g.contains("audiobook") || g.contains("audio book") || g.contains("spoken")
        || g.contains("books & spoken")) {
        return true;
    }

    if (chapterCount >= 2)
        return true;

    const QString lowerPath = path.toLower();
    if (lowerPath.contains("/audiobooks/") || lowerPath.contains("/audio books/")
        || lowerPath.contains("/audiobook/")) {
        return true;
    }

    // Long-form single files (45+ minutes) are treated as audiobooks too.
    if (durationMs >= 45LL * 60LL * 1000LL)
        return true;

    return false;
}

Backend::CoverColors Backend::extractCoverColors(const QString &coverPath) {
    CoverColors result;
    if (coverPath.isEmpty())
        return result;

    QImage image(coverPath);
    if (image.isNull())
        return result;

    const QImage small = image.convertToFormat(QImage::Format_ARGB32)
                             .scaled(32, 32, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);

    double avgR = 0.0, avgG = 0.0, avgB = 0.0, avgCount = 0.0;
    double accR = 0.0, accG = 0.0, accB = 0.0, accWeight = 0.0;

    for (int y = 0; y < small.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const QColor c = QColor::fromRgba(line[x]);
            if (c.alpha() < 128)
                continue;
            const double r = c.redF();
            const double g = c.greenF();
            const double b = c.blueF();
            avgR += r;
            avgG += g;
            avgB += b;
            avgCount += 1.0;

            const float sat = c.hslSaturationF();
            const float light = c.lightnessF();
            if (sat >= 0.20f && light >= 0.14f && light <= 0.86f) {
                const double lightWeight = std::max(0.15, 1.0 - std::abs(light - 0.52) * 1.4);
                const double weight = sat * lightWeight;
                accR += r * weight;
                accG += g * weight;
                accB += b * weight;
                accWeight += weight;
            }
        }
    }

    if (avgCount <= 0.0)
        return result;

    const QColor avg = QColor::fromRgbF(
        static_cast<float>(avgR / avgCount),
        static_cast<float>(avgG / avgCount),
        static_cast<float>(avgB / avgCount));

    QColor accent = accWeight > 0.0
                        ? QColor::fromRgbF(static_cast<float>(accR / accWeight),
                                           static_cast<float>(accG / accWeight),
                                           static_cast<float>(accB / accWeight))
                        : avg;

    // Keep the accent readable and rich on both light and dark surfaces.
    float ah = accent.hslHueF();
    float as = accent.hslSaturationF();
    float al = accent.lightnessF();
    if (ah < 0.0f)
        ah = 0.0f;
    as = std::clamp(as, 0.28f, 0.85f);
    al = std::clamp(al, 0.42f, 0.68f);
    result.accent = QColor::fromHslF(ah, as, al);

    // Rich deep tint derived from the cover's average tone for the ambient stage.
    float bh = avg.hslHueF();
    if (bh < 0.0f)
        bh = ah;
    const float bs = std::clamp(avg.hslSaturationF() * 0.65f, 0.10f, 0.50f);
    result.backdrop = QColor::fromHslF(bh, bs, 0.20f);
    result.valid = true;
    return result;
}

QStringList Backend::collectAudioFiles(const QStringList &paths) {
    QStringList collected;
    QSet<QString> seen;
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);

    for (const QString &raw : paths) {
        const QFileInfo info(raw);
        if (!info.exists())
            continue;
        if (info.isFile()) {
            const QString abs = info.absoluteFilePath();
            if (isSupportedAudioFile(abs) && !seen.contains(abs)) {
                seen.insert(abs);
                collected.append(abs);
            }
        } else if (info.isDir()) {
            QStringList dirFiles;
            QDirIterator it(info.absoluteFilePath(), QDir::Files,
                            QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QString file = it.next();
                if (isSupportedAudioFile(file))
                    dirFiles.append(QFileInfo(file).absoluteFilePath());
            }
            std::sort(dirFiles.begin(), dirFiles.end(), collator);
            for (const QString &file : dirFiles) {
                if (!seen.contains(file)) {
                    seen.insert(file);
                    collected.append(file);
                }
            }
        }
    }
    return collected;
}

QString Backend::formatDisplayTitle(const QString &filePath) {
    QString name = QFileInfo(filePath).completeBaseName();
    name.replace('_', ' ');
    return name.trimmed();
}

QString Backend::findSidecarCover(const QString &filePath) {
    const QFileInfo info(filePath);
    const QDir dir = info.dir();
    const QStringList stems{
        info.completeBaseName(),
        "cover",
        "folder",
        "front",
        "front_cover",
        "coverpage",
        "book",
        "poster",
        "artwork",
        "album",
    };
    const QSet<QString> exts{"jpg", "jpeg", "png", "webp"};
    const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::Readable);
    for (const QString &stem : stems) {
        for (const QFileInfo &entry : entries) {
            if (entry.completeBaseName().compare(stem, Qt::CaseInsensitive) == 0
                && exts.contains(entry.suffix().toLower())
                && entry.size() > 0) {
                return entry.absoluteFilePath();
            }
        }
    }
    return {};
}

Backend::ProbeResult Backend::parseProbeJson(const QByteArray &json, const QString &filePath) {
    ProbeResult result;
    const QJsonObject root = QJsonDocument::fromJson(json).object();
    const QJsonObject format = root.value("format").toObject();
    const QJsonObject tags = format.value("tags").toObject();

    result.title = tagValue(tags, {"title"});
    result.artist = tagValue(tags, {"artist", "album_artist", "author", "composer"});
    result.album = tagValue(tags, {"album"});
    result.genre = tagValue(tags, {"genre"});
    result.format = QFileInfo(filePath).suffix().toUpper();
    result.durationMs = secondsStringToMs(format.value("duration"));

    const QJsonArray streams = root.value("streams").toArray();
    for (int i = 0; i < streams.size(); ++i) {
        const QJsonObject stream = streams[i].toObject();
        const int streamIdx = stream.value("index").toInt(i);
        if (stream.value("disposition").toObject().value("attached_pic").toInt() == 1) {
            result.hasEmbeddedCover = true;
            result.coverStreamIndex = streamIdx;
            break;
        }
        const QString codecType = stream.value("codec_type").toString();
        const QString codecName = stream.value("codec_name").toString().toLower();
        if (codecType == "video"
            && (codecName == "mjpeg" || codecName == "jpg" || codecName == "jpeg"
                || codecName == "png" || codecName == "webp" || codecName == "bmp"
                || codecName == "gif")) {
            if (!result.hasEmbeddedCover) {
                result.hasEmbeddedCover = true;
                result.coverStreamIndex = streamIdx;
            }
        }
    }

    const QJsonArray chapters = root.value("chapters").toArray();
    for (int i = 0; i < chapters.size(); ++i) {
        const QJsonObject ch = chapters[i].toObject();
        Chapter entry;
        entry.startMs = secondsStringToMs(ch.value("start_time"));
        entry.endMs = secondsStringToMs(ch.value("end_time"));
        entry.title = tagValue(ch.value("tags").toObject(), {"title"});
        if (entry.title.isEmpty())
            entry.title = QStringLiteral("Chapter %1").arg(i + 1);
        result.chapters.append(entry);
    }

    std::stable_sort(result.chapters.begin(), result.chapters.end(),
                     [](const Chapter &a, const Chapter &b) {
                         return a.startMs < b.startMs;
                     });

    return result;
}
