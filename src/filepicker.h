// Abstract file picker interface adapted from Omacut (MIT, David Heinemeier Hansson).
#pragma once

#include <QList>
#include <QObject>
#include <QUrl>

class FilePicker : public QObject {
    Q_OBJECT

public:
    explicit FilePicker(QObject *parent = nullptr) : QObject(parent) {}
    virtual ~FilePicker() = default;

    virtual void openAudioFiles() = 0;
    virtual void openFolder() = 0;

signals:
    void filesSelected(const QList<QUrl> &urls);
    void folderSelected(const QUrl &url);
    void failed(const QString &code, const QString &detail = {});
};
