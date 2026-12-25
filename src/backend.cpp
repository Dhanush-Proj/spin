#include "backend.h"

#include <QAudioOutput>
#include <QCollator>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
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

    int firstAddedOrMatched = -1;
    for (const QString &file : files) {
        const QString canonical = QFileInfo(file).absoluteFilePath();
        int idx = m_tracks.indexOfPath(canonical);
        if (idx < 0) {
            Track track;
            track.path = canonical;
            track.title = formatDisplayTitle(canonical);
            track.format = QFileInfo(canonical).suffix().toUpper();
            const QString sidecar = findSidecarCover(canonical);
            if (!sidecar.isEmpty())
                track.coverUrl = QUrl::fromLocalFile(sidecar).toString();
            idx = m_tracks.appendTrack(track);
            enqueueProbe(canonical);
        }
        if (firstAddedOrMatched < 0)
            firstAddedOrMatched = idx;
    }

    emit tracksChanged();
    if (firstAddedOrMatched >= 0)
        selectTrack(firstAddedOrMatched, autoplay);
    saveState();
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
    emit currentTrackChanged();
    emit chaptersChanged();
    emit currentChapterChanged();
    emit durationChanged();

    loadCurrentTrack(autoplay, true);
    saveState();
}

void Backend::loadCurrentTrack(bool autoplay, bool restoreSavedPosition) {
    if (!hasTrack())
        return;
    const Track &track = m_tracks.itemAt(currentIndex());
    const qint64 saved = restoreSavedPosition ? m_positions.value(track.path, 0) : 0;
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

    if (removingCurrent) {
        if (trackCount() == 0) {
            if (m_player)
                m_player->stop();
            m_playing = false;
            m_positionMs = 0;
            m_durationMs = 0;
            m_pendingSeekMs = -1;
            m_chapters.setChapters({});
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
    emit tracksChanged();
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

    QJsonObject root{
        {"volume", m_volume},
        {"muted", m_muted},
        {"speed", m_speed},
        {"repeatMode", m_repeatMode},
        {"shuffle", m_shuffle},
        {"positions", positions},
        {"queue", queue},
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
        const QString sidecar = findSidecarCover(path);
        if (!sidecar.isEmpty())
            track.coverUrl = QUrl::fromLocalFile(sidecar).toString();
        m_tracks.appendTrack(track);
        enqueueProbe(path);
    }

    const QString lastPath = root.value("currentPath").toString();
    int restoreIdx = m_tracks.indexOfPath(lastPath);
    if (restoreIdx < 0 && trackCount() > 0)
        restoreIdx = 0;
    if (restoreIdx >= 0) {
        m_tracks.setCurrentIndex(restoreIdx);
        m_positionMs = m_positions.value(currentPath(), 0);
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
                        if (!result.format.isEmpty())
                            track.format = result.format;
                        if (result.durationMs > 0)
                            track.durationMs = result.durationMs;
                        track.hasEmbeddedCover = result.hasEmbeddedCover;
                        track.chapters = result.chapters;
                        track.probed = true;
                        m_tracks.notifyTrackChanged(idx);

                        if (idx == currentIndex()) {
                            if (result.durationMs > 0 && m_durationMs <= 0) {
                                m_durationMs = result.durationMs;
                                emit durationChanged();
                            }
                            m_chapters.setChapters(track.chapters);
                            emit currentTrackChanged();
                            emit chaptersChanged();
                            emit currentChapterChanged();
                            updateCurrentChapter();
                        }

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

QString Backend::coverCachePathFor(const QString &path) const {
    const QFileInfo info(path);
    const QByteArray key = QStringLiteral("%1|%2|%3")
                               .arg(info.absoluteFilePath())
                               .arg(info.size())
                               .arg(info.lastModified().toMSecsSinceEpoch())
                               .toUtf8();
    const QString hash = QString::fromLatin1(
        QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex());
    return m_coverCacheDir + "/" + hash + ".jpg";
}

void Backend::startCoverExtraction(const QString &path) {
    const QString outPath = coverCachePathFor(path);
    if (QFileInfo::exists(outPath)) {
        const int idx = m_tracks.indexOfPath(path);
        if (idx >= 0) {
            m_tracks.itemAt(idx).coverUrl = QUrl::fromLocalFile(outPath).toString();
            m_tracks.notifyTrackChanged(idx);
            if (idx == currentIndex())
                emit currentTrackChanged();
        }
        return;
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
                if (exitCode == 0 && status == QProcess::NormalExit && QFileInfo::exists(outPath)) {
                    const int idx = m_tracks.indexOfPath(path);
                    if (idx >= 0) {
                        m_tracks.itemAt(idx).coverUrl = QUrl::fromLocalFile(outPath).toString();
                        m_tracks.notifyTrackChanged(idx);
                        if (idx == currentIndex())
                            emit currentTrackChanged();
                    }
                }
            });

    proc->start(ffmpeg, {"-y", "-v", "quiet", "-i", path, "-map", "0:v:0", "-frames:v", "1",
                         "-vf", "scale=512:512:force_original_aspect_ratio=increase,crop=512:512",
                         outPath});
}

// ---------------------------------------------------------------------------
// Static helpers
// ---------------------------------------------------------------------------

bool Backend::isSupportedAudioFile(const QString &path) {
    const QString suffix = QFileInfo(path).suffix().toLower();
    return supportedExtensions().contains(suffix);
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
    const QStringList names{
        info.completeBaseName() + ".jpg",
        info.completeBaseName() + ".png",
        "cover.jpg",
        "cover.png",
        "folder.jpg",
        "folder.png",
        "front.jpg",
        "front.png",
        "album.jpg",
        "album.png",
    };
    for (const QString &name : names) {
        const QString candidate = dir.filePath(name);
        if (QFileInfo::exists(candidate))
            return QFileInfo(candidate).absoluteFilePath();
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
    result.format = QFileInfo(filePath).suffix().toUpper();
    result.durationMs = secondsStringToMs(format.value("duration"));

    const QJsonArray streams = root.value("streams").toArray();
    for (const QJsonValue &val : streams) {
        const QJsonObject stream = val.toObject();
        if (stream.value("disposition").toObject().value("attached_pic").toInt() == 1) {
            result.hasEmbeddedCover = true;
            break;
        }
        const QString codecType = stream.value("codec_type").toString();
        const QString codecName = stream.value("codec_name").toString().toLower();
        if (codecType == "video"
            && (codecName == "mjpeg" || codecName == "png" || codecName == "webp"
                || codecName == "bmp")) {
            result.hasEmbeddedCover = true;
            break;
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

    return result;
}
