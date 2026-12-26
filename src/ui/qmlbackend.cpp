// SPDX-License-Identifier: GPL-3.0-or-later

#include "ui/qmlbackend.h"
#include <qjsondocument.h>
#include <qjsonobject.h>

#ifndef FK_SERVER_ONLY
#include <QCoreApplication>
#include <QNetworkAccessManager>
#include <QNetworkDatagram>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QDnsLookup>

#include <QHash>
#include <QPointer>
#include <QSaveFile>
#include <QSslError>
#include <QTimer>

#include <QDir>
#include <QCryptographicHash>
#include <QFileInfo>
#include <QProcess>
#include <QStandardPaths>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif

#include <QClipboard>
#include <QMessageBox>
#include <QAbstractButton>
#include <QLibrary>
#include <QtConcurrent>
#endif

#include "ui/soloudplayer.h"

#include <cstdlib>
#include "server/server.h"
#include "client/client.h"
#include "client/clientplayer.h"
#include "client/replayer.h"
#include "core/util.h"
#include "core/c-wrapper.h"
#include "network/router.h"

QmlBackend *Backend = nullptr;

// 静默 FFmpeg 刷屏的日志（仅保留 error 级别），定义见文件末尾
static void silenceFfmpegLogs();

QmlBackend::QmlBackend(QObject *parent) : QObject(parent) {
  Backend = this;
  m_quickStartMode = QStringLiteral("");
#ifndef FK_SERVER_ONLY
  // 尽早静默 FFmpeg 的控制台刷屏日志（Input #0, mov,mp4...）
  silenceFfmpegLogs();
  engine = nullptr;
  replayer = nullptr;
  udpSocket = new QUdpSocket(this);
  udpSocket->bind(0);
  connect(udpSocket, &QUdpSocket::readyRead,
          this, &QmlBackend::readPendingDatagrams);
  connect(this, &QmlBackend::dialog, this, &QmlBackend::showDialog);
  // 事件循环退出前正确关闭 SoLoud 音频后端（停音/释放缓存/关设备）
  connect(qApp, &QCoreApplication::aboutToQuit, [] {
    SoloudPlayer::shutdown();
  });
#endif
}

QmlBackend::~QmlBackend() {
  SoloudPlayer::shutdown();
  Backend = nullptr;
}

void QmlBackend::cd(const QString &path) { QDir::setCurrent(path); }

QStringList QmlBackend::ls(const QString &dir) {
  QString d = dir;
#ifdef Q_OS_WIN
  if (d.startsWith("file:///"))
    d.replace(0, 8, "file://");
#endif
  return QDir(QUrl(d).path())
      .entryList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot);
}

QString QmlBackend::pwd() { return QDir::currentPath(); }

bool QmlBackend::exists(const QString &file) {
  QString s = file;
#ifdef Q_OS_WIN
  if (s.startsWith("file:///"))
    s.replace(0, 8, "file://");
#endif
  return QFile::exists(QUrl(s).path());
}

bool QmlBackend::isDir(const QString &file) {
  return QFileInfo(QUrl(file).path()).isDir();
}

QJsonObject QmlBackend::readJsonObjectFromFile(const QString &file) {
  QJsonObject jsonObject;
  QString s = file;

#ifdef Q_OS_WIN
  if (s.startsWith("file:///"))
    s.replace(0, 8, "file://");
#endif

  // Open the file
  QFile jsonFile(QUrl(s).path());
  if (!jsonFile.open(QIODevice::ReadOnly)) {
    qWarning() << "Failed to open file:" << file;
    return jsonObject; // Return empty object on failure
  }

  // Read the file content
  QByteArray jsonData = jsonFile.readAll();
  jsonFile.close();

  // Parse the JSON data
  QJsonParseError parseError;
  QJsonDocument jsonDoc = QJsonDocument::fromJson(jsonData, &parseError);

  if (parseError.error != QJsonParseError::NoError) {
    qWarning() << "Failed to parse JSON:" << parseError.errorString();
    return jsonObject; // Return empty object on parse error
  }

  if (!jsonDoc.isObject()) {
    qWarning() << "JSON document is not an object";
    return jsonObject; // Return empty object if not a JSON object
  }

  return jsonDoc.object();
}

namespace {

QString assetsRootPath() {
  return QDir::currentPath() + QStringLiteral("/assets");
}

// 将 path 解析为 assets 目录内的绝对路径，若越界或非法则返回空串
QString resolveAssetsPath(const QString &path) {
  QString p = path;
#ifdef Q_OS_WIN
  if (p.startsWith("file:///"))
    p.replace(0, 8, "file://");
#endif
  p = QUrl(p).path();
  if (p.isEmpty())
    return QString();

  const QString root = QDir::cleanPath(assetsRootPath());
  const QString abs = QDir::cleanPath(QDir(root).absoluteFilePath(p));
  if (abs != root && !abs.startsWith(root + QLatin1Char('/')))
    return QString();
  return abs;
}

} // namespace

QString QmlBackend::readFileFromAssets(const QString &path) {
  const QString abs = resolveAssetsPath(path);
  if (abs.isEmpty()) {
    qWarning() << "Assets path out of bounds:" << path;
    return QString();
  }

  QFile f(abs);
  if (!f.open(QIODevice::ReadOnly)) {
    qWarning() << "Failed to open assets file for reading:" << abs;
    return QString();
  }
  return QString::fromUtf8(f.readAll());
}

bool QmlBackend::writeFileToAssets(const QString &path, const QString &content) {
  const QString abs = resolveAssetsPath(path);
  if (abs.isEmpty()) {
    qWarning() << "Assets path out of bounds:" << path;
    return false;
  }

  if (!QDir().mkpath(QFileInfo(abs).absolutePath())) {
    qWarning() << "Failed to create parent directory:" << abs;
    return false;
  }

  QFile f(abs);
  if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
    qWarning() << "Failed to open assets file for writing:" << abs;
    return false;
  }
  f.write(content.toUtf8());
  f.close();
  return true;
}

bool QmlBackend::existsInAssets(const QString &path) {
  const QString abs = resolveAssetsPath(path);
  return !abs.isEmpty() && QFile::exists(abs);
}

bool QmlBackend::removeFileFromAssets(const QString &path) {
  const QString abs = resolveAssetsPath(path);
  if (abs.isEmpty()) {
    qWarning() << "Assets path out of bounds:" << path;
    return false;
  }
  return QFile::remove(abs);
}

#ifndef FK_SERVER_ONLY

QQmlApplicationEngine *QmlBackend::getEngine() const { return engine; }

void QmlBackend::setEngine(QQmlApplicationEngine *engine) {
  this->engine = engine;
}

void QmlBackend::clearQmlCache() {
  if (engine) {
    engine->clearComponentCache();
  }
}

void QmlBackend::startServer(ushort port) {
  if (!ServerInstance) {
    Server *server = new Server(nullptr);

    if (!server->listen(QHostAddress::Any, port)) {
      server->deleteLater();
      emit notifyUI("ErrorMsg", tr("Cannot start server!"));
    }
  }
}

static ClientPlayer dummyPlayer(0, nullptr);

void QmlBackend::joinServer(QString address, ushort port) {
  if (ClientInstance != nullptr)
    return;

  auto future = QtConcurrent::run([] {
    QThread::currentThread()->setObjectName("Pool");

    auto ret = new Client;
    ret->moveToThread(qApp->thread());
    return ret;
  });
  QFutureWatcher<Client *> watcher;
  watcher.setFuture(future);

  QEventLoop loop;
  connect(&watcher, &QFutureWatcher<Client *>::finished, &loop, &QEventLoop::quit);
  loop.exec();

  auto client = future.result();
  client->setParent(this);
  connect(client, &Client::notifyUI, this, &QmlBackend::notifyUI);
  engine->rootContext()->setContextProperty("ClientInstance", client);
  engine->rootContext()->setContextProperty("Self", client->getSelf());
  connect(client, &Client::destroyed, this, [=, this] {
    engine->rootContext()->setContextProperty("Self", &dummyPlayer);
    engine->rootContext()->setContextProperty("ClientInstance", nullptr);
  });
  connect(client, &Client::error_message, this, [=, this](const QString &msg) {
    if (replayer) {
      emit replayerShutdown();
    }
    client->deleteLater();
    emit notifyUI("ErrorMsg", msg);
    emit notifyUI("BackToStart", "[]");
  });
  connect(client, &Client::self_changed, this, [=, this] {
    engine->rootContext()->setContextProperty("Self", client->getSelf());
  });
  connect(client, &Client::toast_message, this, &QmlBackend::showToast);

  /*
  QString addr = "127.0.0.1";
  ushort port = 9527u;

  if (address.contains(QChar(':'))) {
    QStringList texts = address.split(QChar(':'));
    addr = texts.value(0);
    port = texts.value(1).toUShort();
  } else {
    addr = address;
    // SRV解析查询
    QDnsLookup *dns = new QDnsLookup(QDnsLookup::SRV, "_freekill._tcp." + addr);
    QEventLoop eventLoop;
    // 阻塞的SRV解析查询回调
    connect(dns, &QDnsLookup::finished,[&eventLoop](void){
        eventLoop.quit();
    });
    dns->lookup();
    eventLoop.exec();
    if (dns->error() == QDnsLookup::NoError) { // SRV解析成功
      const auto records = dns->serviceRecords();
      const QDnsServiceRecord &record = records.first();
      QHostInfo host = QHostInfo::fromName(record.target());
      if (host.error() == QHostInfo::NoError) { // 主机解析成功
          addr = host.addresses().first().toString();
          port = record.port();
      }
    }
  }
  */

  client->connectToHost(address, port);
}

void QmlBackend::quitLobby(bool close) {
  if (ClientInstance)
    delete ClientInstance;
  // if (ServerInstance && close)
  //   ServerInstance->deleteLater();
}

QString QmlBackend::translate(const QString &src) {
  if (!ClientInstance)
    return src;

  auto L = ClientInstance->getLua();
  auto bytes = src.toUtf8();
  return L->call("Translate", { bytes }).toString();
}

QVariant QmlBackend::callLuaFunction(const QString &func_name,
                                    QVariantList params) {
  if (!ClientInstance) return QVariantMap();

  auto L = ClientInstance->getLua();
  return L->call(func_name, params);
}

QVariant QmlBackend::evalLuaExp(const QString &lua) {
  if (!ClientInstance) return QVariantMap();

  auto L = ClientInstance->getLua();
  return L->eval(lua);
}

static QString touchAndRead(const QString &fname, QString init_conf) {
  QFile conf(fname);
  if (!conf.exists()) {
    if (!conf.open(QIODevice::WriteOnly)) return init_conf;
    conf.write(init_conf.toUtf8());
    conf.close();
    return init_conf;
  }
  if (!conf.open(QIODevice::ReadOnly)) return init_conf;
  auto ret = conf.readAll();
  conf.close();
  return ret;
}

QString QmlBackend::getPublicServerList() {
  // TODO: Download new JSON via http
  return touchAndRead("server-list.json", "[]");
}

QString QmlBackend::loadConf() {
  return touchAndRead("freekill.client.config.json", "{}");
}

QString QmlBackend::loadTips() {
  return touchAndRead("waiting_tips.txt", "转啊~ 转啊~");
}

void QmlBackend::saveConf(const QString &conf) {
  QFile c("freekill.client.config.json");
  if (!c.open(QIODevice::WriteOnly)) return;
  c.write(conf.toUtf8());
  c.close();
}

namespace {

constexpr int kAssetIdleTimeoutMs = 30000;
constexpr int kAssetMaxRetries = 3;
constexpr int kAssetRetryDelaysMs[kAssetMaxRetries] = {1000, 2000, 4000};

QString assetDownloadTr(const char *text) {
  return QCoreApplication::translate("QmlBackend", text);
}

QString timeoutError() {
  return assetDownloadTr("Timeout: no data received for 30 seconds");
}

bool isSkinAssetPath(const QString &absPath) {
  const QString root = QDir::cleanPath(assetsRootPath()) + QLatin1Char('/');
  const QString normalized = QDir::cleanPath(absPath);
  if (!normalized.startsWith(root, Qt::CaseInsensitive)) return false;
  const QString relative = normalized.mid(root.size());
  return relative.startsWith(QStringLiteral("lunarltk/skel/"), Qt::CaseInsensitive)
      || relative.startsWith(QStringLiteral("lunarltk/skins/"), Qt::CaseInsensitive);
}

bool isRetryableServerStatus(int status) {
  switch (status) {
  case 408: // Request Timeout
  case 425: // Too Early
  case 429: // Too Many Requests
  case 500:
  case 502:
  case 503:
  case 504:
    return true;
  default:
    return false;
  }
}

bool isTransientNetworkError(QNetworkReply::NetworkError error) {
  switch (error) {
  case QNetworkReply::ConnectionRefusedError:
  case QNetworkReply::RemoteHostClosedError:
  case QNetworkReply::HostNotFoundError:
  case QNetworkReply::TimeoutError:
  case QNetworkReply::OperationCanceledError:
  case QNetworkReply::TemporaryNetworkFailureError:
  case QNetworkReply::NetworkSessionFailedError:
  case QNetworkReply::UnknownNetworkError:
  case QNetworkReply::ProxyConnectionRefusedError:
  case QNetworkReply::ProxyConnectionClosedError:
  case QNetworkReply::ProxyNotFoundError:
  case QNetworkReply::ProxyTimeoutError:
  case QNetworkReply::ContentReSendError:
    return true;
  default:
    return false;
  }
}

QString httpErrorText(int status, const QString &reason) {
  QString text = QStringLiteral("HTTP %1").arg(status);
  const QString trimmed = reason.trimmed();
  if (!trimmed.isEmpty()) text += QLatin1Char(' ') + trimmed;
  return text;
}

} // namespace

class AssetDownloadTask;

class AssetDownloadManager final : public QObject {
public:
  explicit AssetDownloadManager(QmlBackend *backend);
  ~AssetDownloadManager() override;

  void download(const QUrl &url, const QString &absPath,
                const QString &signalPath);
  void forget(const QString &absPath, AssetDownloadTask *task);

  QNetworkAccessManager *network() const { return m_network; }
  QmlBackend *backend() const { return m_backend; }

private:
  QmlBackend *m_backend;
  QNetworkAccessManager *m_network;
  QHash<QString, AssetDownloadTask *> m_tasks;
};

class AssetDownloadTask final : public QObject {
public:
  AssetDownloadTask(AssetDownloadManager *manager, const QUrl &url,
                    const QString &absPath, const QString &signalPath)
      : QObject(manager), m_manager(manager), m_url(url), m_absPath(absPath),
        m_signalPath(signalPath), m_idleTimer(new QTimer(this)),
        m_retryTimer(new QTimer(this)) {
    m_idleTimer->setSingleShot(true);
    m_retryTimer->setSingleShot(true);
    connect(m_idleTimer, &QTimer::timeout, this,
            &AssetDownloadTask::onIdleTimeout);
    connect(m_retryTimer, &QTimer::timeout, this,
            &AssetDownloadTask::startAttempt);
  }

  ~AssetDownloadTask() override { cancelSilently(); }

  void start() { startAttempt(); }

  // 用于管理器析构或正常收尾后的清理；不发送完成通知。
  void cancelSilently() {
    if (m_finished) return;
    m_finished = true;
    m_idleTimer->stop();
    m_retryTimer->stop();
    discardReply(true);
  }

private:
  void startAttempt() {
    if (m_finished) return;
    ++m_attempt;
    m_tlsFailed = false;

    QNetworkRequest request(m_url);
    request.setHeader(QNetworkRequest::UserAgentHeader,
                      QStringLiteral("FreeKill Asset Download"));
    request.setTransferTimeout(kAssetIdleTimeoutMs);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                         QNetworkRequest::NoLessSafeRedirectPolicy);
    if (isSkinAssetPath(m_absPath)) {
      // QNetworkRequest 的 HTTP/1.1 开关同时作用于 HTTPS，TLS 与证书校验保持不变。
      request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
      request.setAttribute(QNetworkRequest::Http2CleartextAllowedAttribute, false);
    }

    QNetworkReply *reply = m_manager->network()->get(request);
    m_reply = reply;
    connect(reply, &QNetworkReply::metaDataChanged, this, [this, reply]() {
      if (!m_finished && m_reply == reply) resetIdleTimer();
    });
    connect(reply, &QNetworkReply::encrypted, this, [this, reply]() {
      if (!m_finished && m_reply == reply) resetIdleTimer();
    });
    connect(reply, &QNetworkReply::readyRead, this, [this, reply]() {
      if (!m_finished && m_reply == reply) resetIdleTimer();
    });
    connect(reply, &QNetworkReply::sslErrors, this, [this, reply](
                const QList<QSslError> &) {
      if (!m_finished && m_reply == reply) m_tlsFailed = true;
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
      onReplyFinished(reply);
    });

    if (reply->isFinished()) {
      onReplyFinished(reply);
      return;
    }
    resetIdleTimer();
  }

  void resetIdleTimer() {
    if (!m_finished && m_reply) m_idleTimer->start(kAssetIdleTimeoutMs);
  }

  void discardReply(bool abortRequest) {
    if (!m_reply) return;
    QNetworkReply *reply = m_reply.data();
    m_reply.clear();
    m_idleTimer->stop();
    QObject::disconnect(reply, nullptr, this, nullptr);
    if (abortRequest && reply->isRunning()) reply->abort();
    reply->deleteLater();
  }

  void onIdleTimeout() {
    if (m_finished || !m_reply) return;
    discardReply(true);
    handleFailure(timeoutError(), true);
  }

  QString saveReply(QNetworkReply *reply) {
    const QByteArray data = reply->readAll();
    const qint64 expected = static_cast<qint64>(data.size());
    if (expected <= 0) {
      return assetDownloadTr("Empty response");
    }
    const QByteArray encoding =
        reply->rawHeader("Content-Encoding").trimmed().toLower();
    if (encoding.isEmpty() || encoding == "identity") {
      const QVariant contentLengthAttr =
          reply->header(QNetworkRequest::ContentLengthHeader);
      bool hasContentLength = false;
      const qint64 contentLength = contentLengthAttr.toLongLong(&hasContentLength);
      if (hasContentLength && contentLength > 0 && expected != contentLength) {
        return assetDownloadTr("Incomplete download");
      }
    }
    if (!QDir().mkpath(QFileInfo(m_absPath).absolutePath())) {
      return assetDownloadTr("Failed to create directory");
    }

    QSaveFile file(m_absPath);
    if (!file.open(QIODevice::WriteOnly)) {
      const QString detail = file.errorString();
      return detail.isEmpty()
          ? assetDownloadTr("Failed to open file for writing")
          : assetDownloadTr("Failed to open file for writing") + ": " + detail;
    }

    qint64 written = 0;
    while (written < expected) {
      const qint64 n = file.write(data.constData() + written, expected - written);
      if (n <= 0) {
        file.cancelWriting();
        return assetDownloadTr("Failed to write file");
      }
      written += n;
    }
    if (written != expected) {
      file.cancelWriting();
      return assetDownloadTr("Failed to write file");
    }
    if (!file.commit()) {
      const QString detail = file.errorString();
      return detail.isEmpty()
          ? assetDownloadTr("Failed to save file")
          : assetDownloadTr("Failed to save file") + ": " + detail;
    }
    return QString();
  }

  void onReplyFinished(QNetworkReply *reply) {
    if (m_finished || m_reply != reply) return;
    m_idleTimer->stop();
    m_reply.clear();

    const auto error = reply->error();
    const int status = reply->attribute(
        QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const bool tlsFailed = m_tlsFailed || error == QNetworkReply::SslHandshakeFailedError;

    if (error == QNetworkReply::NoError && status < 400) {
      const QString writeError = saveReply(reply);
      reply->deleteLater();
      if (writeError.isEmpty()) finalize(true, QString());
      else finalize(false, writeError);
      return;
    }

    QString errorText;
    bool retryable = false;
    if (tlsFailed) {
      const QString detail = reply->errorString();
      errorText = assetDownloadTr("TLS verification failed");
      if (!detail.isEmpty()) errorText += ": " + detail;
    } else if (status >= 400) {
      const QString reason = reply->attribute(
          QNetworkRequest::HttpReasonPhraseAttribute).toString();
      errorText = httpErrorText(status, reason);
      retryable = isRetryableServerStatus(status);
    } else if (error == QNetworkReply::TimeoutError
               || error == QNetworkReply::OperationCanceledError) {
      errorText = timeoutError();
      retryable = true;
    } else {
      errorText = reply->errorString();
      if (errorText.isEmpty()) errorText = assetDownloadTr("Download failed");
      retryable = isTransientNetworkError(error);
    }

    reply->deleteLater();
    handleFailure(errorText, retryable);
  }

  void handleFailure(const QString &errorText, bool retryable) {
    if (m_finished) return;
    if (retryable && m_attempt <= kAssetMaxRetries) {
      m_retryTimer->start(kAssetRetryDelaysMs[m_attempt - 1]);
      return;
    }
    finalize(false, errorText);
  }

  void finalize(bool ok, const QString &errorText) {
    if (m_finished) return;
    m_finished = true;
    m_idleTimer->stop();
    m_retryTimer->stop();
    discardReply(true);
    m_manager->forget(m_absPath, this);
    if (QmlBackend *backend = m_manager->backend()) {
      emit backend->assetsDownloadFinished(ok, m_signalPath, errorText);
    }
    deleteLater();
  }

  AssetDownloadManager *m_manager;
  QUrl m_url;
  QString m_absPath;
  QString m_signalPath;
  QPointer<QNetworkReply> m_reply;
  QTimer *m_idleTimer;
  QTimer *m_retryTimer;
  int m_attempt = 0;
  bool m_finished = false;
  bool m_tlsFailed = false;
};

AssetDownloadManager::AssetDownloadManager(QmlBackend *backend)
    : QObject(backend), m_backend(backend),
      m_network(new QNetworkAccessManager(this)) {
  m_network->setTransferTimeout(kAssetIdleTimeoutMs);
}

AssetDownloadManager::~AssetDownloadManager() {
  const auto tasks = m_tasks;
  m_tasks.clear();
  for (AssetDownloadTask *task : tasks) {
    if (task) task->cancelSilently();
  }
}

void AssetDownloadManager::download(const QUrl &url, const QString &absPath,
                                    const QString &signalPath) {
  if (m_tasks.contains(absPath)) {
    qWarning() << "Download already active for:" << signalPath;
    return;
  }
  auto *task = new AssetDownloadTask(this, url, absPath, signalPath);
  m_tasks.insert(absPath, task);
  task->start();
}

void AssetDownloadManager::forget(const QString &absPath,
                                  AssetDownloadTask *task) {
  if (m_tasks.value(absPath) == task) m_tasks.remove(absPath);
}

void QmlBackend::downloadFileToAssets(const QString &url,
                                      const QString &path) {
  const QString abs = resolveAssetsPath(path);
  if (abs.isEmpty()) {
    qWarning() << "Assets path out of bounds:" << path;
    emit assetsDownloadFinished(false, path, tr("Invalid path"));
    return;
  }

  if (!m_assetDownloads) m_assetDownloads = new AssetDownloadManager(this);
  m_assetDownloads->download(QUrl(url), abs, path);
}

#if defined(Q_OS_LINUX)
static QString shQuote(const QString &s) {
  QString r = s;
  r.replace('\'', QStringLiteral("'\\''"));
  return QStringLiteral("'") + r + QStringLiteral("'");
}
#endif

qint64 QmlBackend::installTime() const {
#ifdef Q_OS_ANDROID
  return QJniObject::callStaticMethod<jlong>(
      "org/notify/FreeKill/Helper", "GetInstallTime", "()J");
#else
  const QFileInfo fi(QCoreApplication::applicationFilePath());
  return fi.exists() ? fi.lastModified().toMSecsSinceEpoch() : 0;
#endif
}

QString QmlBackend::installKind() const {
#ifdef Q_OS_ANDROID
  return QStringLiteral("android");
#elif defined(Q_OS_IOS)
  // iOS 只能侧载安装，客户端不做应用内覆盖更新
  return QStringLiteral("ios");
#elif defined(Q_OS_LINUX) || defined(Q_OS_WIN)
  // 便携版：程序目录下有 Fk/
  if (QDir(QCoreApplication::applicationDirPath() + QStringLiteral("/Fk")).exists())
    return QStringLiteral("portable");
  #ifdef Q_OS_LINUX
  if (!QStandardPaths::findExecutable(QStringLiteral("pacman")).isEmpty())
    return QStringLiteral("pacman");
  if (!QStandardPaths::findExecutable(QStringLiteral("dpkg")).isEmpty())
    return QStringLiteral("dpkg");
  #endif
  return QStringLiteral("unknown");
#else
  return QStringLiteral("unknown");
#endif
}

static bool verifyDownloadedFile(const QString &path, const QString &algo,
                                 const QString &want, qint64 expectedSize,
                                 QString *err) {
  QFile f(path);
  if (!f.open(QIODevice::ReadOnly)) {
    *err = QObject::tr("无法读取下载文件");
    return false;
  }
  if (expectedSize >= 0 && f.size() != expectedSize) {
    *err = QObject::tr("文件大小不一致");
    return false;
  }
  if (algo.isEmpty() || want.isEmpty()) return true;

  QCryptographicHash::Algorithm a;
  const QString al = algo.toLower();
  if (al == QLatin1String("sha256")) a = QCryptographicHash::Sha256;
  else if (al == QLatin1String("sha512")) a = QCryptographicHash::Sha512;
  else if (al == QLatin1String("sha1")) a = QCryptographicHash::Sha1;
  else if (al == QLatin1String("md5")) a = QCryptographicHash::Md5;
  else return true;

  QCryptographicHash h(a);
  if (!h.addData(&f)) {
    *err = QObject::tr("计算校验值失败");
    return false;
  }
  const QString got = QString::fromLatin1(h.result().toHex());
  if (got.compare(want, Qt::CaseInsensitive) != 0) {
    *err = QObject::tr("文件校验失败");
    return false;
  }
  return true;
}

static QString updateFilePathFor(const QString &fileName) {
  // 只保留文件名，避免路径穿越
  const QString safeName = QFileInfo(fileName).fileName();
  return QDir(QDir::current().filePath(QStringLiteral("updates")))
      .filePath(safeName);
}

QString QmlBackend::updateFilePath(const QString &fileName) const {
  return updateFilePathFor(fileName);
}

bool QmlBackend::verifyUpdateFile(const QString &fileName,
                                  const QString &hashAlgo,
                                  const QString &hashValue,
                                  qint64 expectedSize) const {
  // 远端没有提供任何校验信息时，无法确认本地文件是否就是远端那份
  if (hashValue.isEmpty() && expectedSize < 0) return false;

  const QString path = updateFilePathFor(fileName);
  if (!QFile::exists(path)) return false;

  QString err;
  return verifyDownloadedFile(path, hashAlgo, hashValue, expectedSize, &err);
}

void QmlBackend::downloadUpdate(const QString &url, const QString &fileName,
                                const QString &hashAlgo,
                                const QString &hashValue,
                                qint64 expectedSize) {
  const QString dirPath = QDir::current().filePath(QStringLiteral("updates"));
  QDir().mkpath(dirPath);
  const QString abs = updateFilePathFor(fileName);

  auto *out = new QFile(abs);
  if (!out->open(QIODevice::WriteOnly | QIODevice::Truncate)) {
    emit updateDownloadFinished(false, abs,
                                tr("Failed to open file for writing"));
    delete out;
    return;
  }

  auto *manager = new QNetworkAccessManager(this);
  QNetworkRequest request{QUrl(url)};
  request.setHeader(QNetworkRequest::UserAgentHeader,
                    QStringLiteral("FreeKill Update"));
  auto *reply = manager->get(request);

  // 分块落盘，避免大文件（APK/压缩包）整个读进内存
  connect(reply, &QNetworkReply::readyRead, out,
          [reply, out]() { out->write(reply->readAll()); });

  connect(reply, &QNetworkReply::downloadProgress, this,
          [this](qint64 received, qint64 total) {
            emit updateDownloadProgress(received, total);
          });

  connect(reply, &QNetworkReply::finished, this, [=, this]() {
    if (reply->error() != QNetworkReply::NoError) {
      const QString err = reply->errorString();
      qWarning() << "Update download failed:" << err;
      out->close();
      out->remove();
      emit updateDownloadFinished(false, abs, err);
    } else {
      out->write(reply->readAll());
      out->close();
      QString verr;
      if (!verifyDownloadedFile(abs, hashAlgo, hashValue, expectedSize, &verr)) {
        QFile::remove(abs);
        emit updateDownloadFinished(false, abs, verr);
      } else {
        emit updateDownloadFinished(true, abs, QString());
      }
    }
    out->deleteLater();
    reply->deleteLater();
    manager->deleteLater();
  });
}

bool QmlBackend::installUpdate(const QString &path) {
  const QString archive = QFileInfo(path).absoluteFilePath();
  const QString appDir = QCoreApplication::applicationDirPath();
  const QString updatesDir = QDir::current().filePath(QStringLiteral("updates"));
  QDir().mkpath(updatesDir);

#ifdef Q_OS_ANDROID
  // 交给系统安装器（需要 FileProvider，见 android/ 目录）
  QJniObject::callStaticMethod<void>(
      "org/notify/FreeKill/Helper", "InstallApk", "(Ljava/lang/String;)V",
      QJniObject::fromString(archive).object<jstring>());
  return true;

#elif defined(Q_OS_LINUX)
  if (!archive.endsWith(QStringLiteral(".tar.gz"), Qt::CaseInsensitive))
    return false;
  // 仅支持便携版（目录下有 Fk/）；deb/pkg 安装请退回浏览器下载
  if (!QDir(appDir + QStringLiteral("/Fk")).exists()) return false;

  const QString stage = QDir(updatesDir).filePath(QStringLiteral("stage"));
  // 扩展包启用状态存在 packages.db，覆盖安装前先备份、安装后还原
  const QString dbPath = appDir + QStringLiteral("/packages/packages.db");
  const QString dbBackup =
      QDir(updatesDir).filePath(QStringLiteral("packages.db.bak"));
  const QString bin =
      QFileInfo(QCoreApplication::applicationFilePath()).fileName();
  const QString script =
      QDir(updatesDir).filePath(QStringLiteral("apply-update.sh"));
  QFile f(script);
  if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;

  QByteArray sh;
  const QString relaunch = QStringLiteral("cd ") + shQuote(appDir)
      + QStringLiteral(" && exec ")
      + shQuote(appDir + QStringLiteral("/") + bin);
  sh += "#!/bin/sh\n";
  sh += "while kill -0 " + QByteArray::number(QCoreApplication::applicationPid())
      + " 2>/dev/null; do sleep 0.3; done\n";
  sh += "if [ -f " + shQuote(dbPath).toUtf8() + " ]; then cp -f "
      + shQuote(dbPath).toUtf8() + " " + shQuote(dbBackup).toUtf8() + "; fi\n";
  sh += "rm -rf " + shQuote(stage).toUtf8() + "\n";
  sh += "mkdir -p " + shQuote(stage).toUtf8() + "\n";
  sh += "tar -xzf " + shQuote(archive).toUtf8() + " -C "
      + shQuote(stage).toUtf8() + " --strip-components=1 || { "
      + relaunch.toUtf8() + "; }\n";
  // tls 插件每次都由安装包完整提供：包内带 tls 时先清掉旧的，避免历次覆盖升级残留的旧版后端与新版混装，让 Qt 退回 cert-only。
  // 便携包里 Qt 插件统一在 lib/plugins（见 qt.conf 的 Plugins 设置），tls 后端位于 lib/plugins/tls。
  sh += "if [ -d " + shQuote(stage + QStringLiteral("/lib/plugins/tls")).toUtf8()
      + " ]; then rm -rf " + shQuote(appDir + QStringLiteral("/lib/plugins/tls")).toUtf8()
      + "; fi\n";
  sh += "cp -a " + shQuote(stage + QStringLiteral("/.")).toUtf8() + " "
      + shQuote(appDir + QStringLiteral("/")).toUtf8() + "\n";
  sh += "copied=$?\n";
  sh += "if [ -f " + shQuote(dbBackup).toUtf8() + " ]; then cp -f "
      + shQuote(dbBackup).toUtf8() + " " + shQuote(dbPath).toUtf8()
      + "; rm -f " + shQuote(dbBackup).toUtf8() + "; fi\n";
  sh += "rm -rf " + shQuote(stage).toUtf8() + "\n";
  // 覆盖成功后删除已使用的压缩包，失败时保留以便重试
  sh += "if [ $copied -eq 0 ]; then rm -f " + shQuote(archive).toUtf8()
      + "; fi\n";
  sh += relaunch.toUtf8() + "\n";
  f.write(sh);
  f.close();
  f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner
                   | QFileDevice::ExeOwner);
  return QProcess::startDetached(QStringLiteral("/bin/sh"), {script});

#elif defined(Q_OS_WIN)
  const bool isZip =
      archive.endsWith(QStringLiteral(".zip"), Qt::CaseInsensitive);
  const bool is7z =
      archive.endsWith(QStringLiteral(".7z"), Qt::CaseInsensitive);
  if (!isZip && !is7z) return false;
  if (!QDir(appDir + QStringLiteral("/Fk")).exists()) return false;

  // zip 交给 .NET 解压，7z 才依赖外部 7-Zip；
  // 不做 cmd 批处理，避免中文安装路径在代码页转换时被破坏。
  QString extractor;
  if (is7z) {
    extractor = QStandardPaths::findExecutable(QStringLiteral("7z"));
    if (extractor.isEmpty()) {
      const QStringList candidates = {
        QStringLiteral("C:/Program Files/7-Zip/7z.exe"),
        QStringLiteral("C:/Program Files (x86)/7-Zip/7z.exe"),
      };
      for (const auto &c : candidates) {
        if (QFile::exists(c)) {
          extractor = c;
          break;
        }
      }
    }
    if (extractor.isEmpty()) return false;
  }

  const QString stage = QDir(updatesDir).filePath(QStringLiteral("stage"));
  const QString bin =
      QFileInfo(QCoreApplication::applicationFilePath()).fileName();
  const QString script =
      QDir(updatesDir).filePath(QStringLiteral("apply-update.ps1"));
  QFile f(script);
  if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;

  auto psQuote = [](const QString &s) {
    QString r = s;
    r.replace(QLatin1Char('\''), QStringLiteral("''"));
    return QStringLiteral("'") + r + QStringLiteral("'");
  };

  QString ps;
  ps += QStringLiteral(
      "# FreeKill 自动更新：等待主进程退出后覆盖到程序根目录并重启\n");
  ps += QStringLiteral("$ErrorActionPreference = 'Stop'\n");
  ps += QStringLiteral("while (Get-Process -Id ")
      + QString::number(QCoreApplication::applicationPid())
      + QStringLiteral(" -ErrorAction SilentlyContinue) "
                       "{ Start-Sleep -Milliseconds 300 }\n");
  ps += QStringLiteral("$appDir = ") + psQuote(appDir) + QStringLiteral("\n");
  ps += QStringLiteral("$archive = ") + psQuote(archive)
      + QStringLiteral("\n");
  ps += QStringLiteral("$stage = ") + psQuote(stage) + QStringLiteral("\n");
  ps += QStringLiteral("$log = ")
      + psQuote(QDir(updatesDir).filePath(QStringLiteral("apply-update.log")))
      + QStringLiteral("\n");
  // 扩展包启用状态在 packages.db 中，覆盖安装前备份、之后还原
  ps += QStringLiteral(
      "$dbPath = Join-Path $appDir 'packages\\packages.db'\n");
  ps += QStringLiteral(
      "$dbBackup = Join-Path $env:TEMP "
      "('fk-packages-' + [guid]::NewGuid().ToString('N') + '.db')\n");
  ps += QStringLiteral("$hadDb = Test-Path -LiteralPath $dbPath\n");
  ps += QStringLiteral(
      "if ($hadDb) { Copy-Item -LiteralPath $dbPath "
      "-Destination $dbBackup -Force }\n");
  ps += QStringLiteral("$ok = $false\n");
  ps += QStringLiteral("try {\n");
  if (isZip) {
    // zip 直接按条目写入程序根目录：压缩包若只有一层顶层目录
    // （FreeKill-release/），解压时去掉该层，内容直接落到根目录。
    // 注意条目分隔符可能是 / 也可能是 \（Windows 自带 Compress-Archive 就是 \）。
    ps += QStringLiteral(
        "  Add-Type -AssemblyName System.IO.Compression.FileSystem\n");
    ps += QStringLiteral(
        "  $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)\n");
    ps += QStringLiteral("  try {\n");
    ps += QStringLiteral("    $seps = [char[]]@('/', '\\')\n");
    ps += QStringLiteral("    $top = @{}\n");
    ps += QStringLiteral("    $rootFiles = $false\n");
    ps += QStringLiteral("    foreach ($e in $zip.Entries) {\n");
    ps += QStringLiteral("      $n = $e.FullName\n");
    ps += QStringLiteral(
        "      if ($null -eq $n -or $n.Length -eq 0 -or "
        "$seps -contains $n[$n.Length - 1]) { continue }\n");
    ps += QStringLiteral("      $i = $n.IndexOfAny($seps)\n");
    ps += QStringLiteral(
        "      if ($i -lt 0) { $rootFiles = $true; break }\n");
    ps += QStringLiteral("      $top[$n.Substring(0, $i)] = $true\n");
    ps += QStringLiteral("    }\n");
    ps += QStringLiteral("    $prefixLen = 0\n");
    ps += QStringLiteral(
        "    if (-not $rootFiles -and $top.Count -eq 1) "
        "{ $prefixLen = @($top.Keys)[0].Length + 1 }\n");
    ps += QStringLiteral("    $tlsCleaned = $false\n");
    ps += QStringLiteral("    foreach ($e in $zip.Entries) {\n");
    ps += QStringLiteral("      $n = $e.FullName\n");
    ps += QStringLiteral(
        "      if ($null -eq $n -or $n.Length -eq 0 -or "
        "$seps -contains $n[$n.Length - 1]) { continue }\n");
    ps += QStringLiteral("      if ($prefixLen -gt 0) {\n");
    ps += QStringLiteral(
        "        if ($n.Length -le $prefixLen) { continue }\n");
    ps += QStringLiteral("        $n = $n.Substring($prefixLen)\n");
    ps += QStringLiteral("      }\n");
    ps += QStringLiteral("      if (-not $n) { continue }\n");
    // tls 插件每次都由安装包完整提供：包内确实带 tls 时先清掉旧的， 避免历次覆盖升级残留的旧版后端与新版混装，让 Qt 退回 cert-only。
    ps += QStringLiteral(
        "      if (-not $tlsCleaned -and ($n.StartsWith('tls/') -or "
        "$n.StartsWith('tls\\'))) {\n");
    ps += QStringLiteral(
        "        Remove-Item -LiteralPath (Join-Path $appDir 'tls') "
        "-Recurse -Force -ErrorAction SilentlyContinue\n");
    ps += QStringLiteral("        $tlsCleaned = $true\n");
    ps += QStringLiteral("      }\n");
    ps += QStringLiteral("      $dest = Join-Path $appDir $n\n");
    ps += QStringLiteral("      $dir = Split-Path -Parent $dest\n");
    ps += QStringLiteral(
        "      if ($dir -and -not (Test-Path -LiteralPath $dir)) "
        "{ New-Item -ItemType Directory -Path $dir -Force | Out-Null }\n");
    ps += QStringLiteral(
        "      [System.IO.Compression.ZipFileExtensions]::ExtractToFile"
        "($e, $dest, $true)\n");
    ps += QStringLiteral("    }\n");
    ps += QStringLiteral("  } finally { $zip.Dispose() }\n");
  } else {
    ps += QStringLiteral(
        "  if (Test-Path -LiteralPath $stage) "
        "{ Remove-Item -LiteralPath $stage -Recurse -Force }\n");
    ps += QStringLiteral(
        "  New-Item -ItemType Directory -Path $stage -Force | Out-Null\n");
    ps += QStringLiteral("  & ") + psQuote(extractor)
        + QStringLiteral(" x -y ('-o' + $stage) $archive | Out-Null\n");
    ps += QStringLiteral(
        "  if ($LASTEXITCODE -ne 0) { throw \"7z failed: $LASTEXITCODE\" }\n");
    // 7z 无内置解压能力：先解到临时目录，再把顶层目录内容覆盖到根目录
    ps += QStringLiteral("  $src = $stage\n");
    ps += QStringLiteral(
        "  $items = @(Get-ChildItem -LiteralPath $stage -Force)\n");
    ps += QStringLiteral(
        "  if ($items.Count -eq 1 -and $items[0].PSIsContainer) "
        "{ $src = $items[0].FullName }\n");
    // 同 zip 分支：包内带 tls 时先清掉旧插件，避免版本混装
    ps += QStringLiteral(
        "  if (Test-Path -LiteralPath (Join-Path $src 'tls')) "
        "{ Remove-Item -LiteralPath (Join-Path $appDir 'tls') -Recurse "
        "-Force -ErrorAction SilentlyContinue }\n");
    ps += QStringLiteral(
        "  & robocopy $src $appDir /E /IS /IT /R:1 /W:1 "
        "/NFL /NDL /NJH /NJS /NP | Out-Null\n");
    ps += QStringLiteral(
        "  if ($LASTEXITCODE -ge 8) "
        "{ throw \"robocopy failed: $LASTEXITCODE\" }\n");
  }
  ps += QStringLiteral("  $ok = $true\n");
  ps += QStringLiteral("} catch {\n");
  ps += QStringLiteral(
      "  ($_ | Out-String) | Out-File -LiteralPath $log "
      "-Encoding utf8 -Append\n");
  ps += QStringLiteral("} finally {\n");
  ps += QStringLiteral(
      "  if ($hadDb -and (Test-Path -LiteralPath $dbBackup)) {\n");
  ps += QStringLiteral(
      "    Copy-Item -LiteralPath $dbBackup -Destination $dbPath "
      "-Force -ErrorAction SilentlyContinue\n");
  ps += QStringLiteral(
      "    Remove-Item -LiteralPath $dbBackup -Force "
      "-ErrorAction SilentlyContinue\n");
  ps += QStringLiteral("  }\n");
  ps += QStringLiteral(
      "  if (Test-Path -LiteralPath $stage) "
      "{ Remove-Item -LiteralPath $stage -Recurse -Force "
      "-ErrorAction SilentlyContinue }\n");
  // 只在覆盖成功后删除下载的安装包，失败时保留以便重试
  ps += QStringLiteral(
      "  if ($ok) { Remove-Item -LiteralPath $archive -Force "
      "-ErrorAction SilentlyContinue }\n");
  ps += QStringLiteral("}\n");
  ps += QStringLiteral("Start-Process -FilePath (Join-Path $appDir ")
      + psQuote(bin) + QStringLiteral(") -WorkingDirectory ")
      + psQuote(QDir::currentPath()) + QStringLiteral("\n");

  // PowerShell 需要 UTF-8 BOM 才能正确解析含中文的脚本内容
  f.write(QByteArray::fromHex("EFBBBF") + ps.toUtf8());
  f.close();
  return QProcess::startDetached(
      QStringLiteral("powershell.exe"),
      {QStringLiteral("-NoProfile"), QStringLiteral("-ExecutionPolicy"),
       QStringLiteral("Bypass"), QStringLiteral("-WindowStyle"),
       QStringLiteral("Hidden"), QStringLiteral("-File"), script});

#else
  Q_UNUSED(archive);
  Q_UNUSED(appDir);
  Q_UNUSED(updatesDir);
  return false;
#endif
}

// 静默 FFmpeg 刷屏的日志（仅保留 error 级别）
static void silenceFfmpegLogs() {
  // AV_LOG_ERROR = 16，屏蔽 warning/info/debug
  const QStringList candidates = {
#ifdef Q_OS_WIN
    QStringLiteral("avutil-59"), QStringLiteral("avutil-58"),
    QStringLiteral("avutil-57"),
#else
    QStringLiteral("avutil"),
#endif
  };
  for (const auto &name : candidates) {
    QLibrary lib(name);
    if (!lib.load()) continue;
    using AvLogSetLevel = void (*)(int);
    auto setLevel =
        reinterpret_cast<AvLogSetLevel>(lib.resolve("av_log_set_level"));
    if (setLevel) {
      setLevel(16);
      return;
    }
  }
}

// 音频播放池大小
static constexpr int kSoundPoolSize = 12;

void QmlBackend::playSound(const QString &name, int index) {
  QString fname(name);
  if (index == -1) {
    int i = 1;
    while (true) {
      if (!QFile::exists(name + QString::number(i) + ".mp3")) {
        i--;
        break;
      }
      i++;
    }

    index = i == 0 ? 0 : (QRandomGenerator::global()->generate()) % i + 1;
  }
  if (index != 0)
    fname = fname + QString::number(index) + ".mp3";
  else
    fname = fname + ".mp3";

  if (!QFile::exists(fname))
    return;

#ifdef Q_OS_ANDROID
  QJniObject::callStaticMethod<void>("org/notify/FreeKill/Helper", "PlaySound",
      "(Ljava/lang/String;F)V", QJniObject::fromString(fname).object<jstring>(),
      (float)(m_volume / 100));
#else
  // 用 SoLoud 播放（dr_mp3 解 mp3 / wav），低延迟、支持并发、无 Qt ffmpeg 解码开销。
  SoloudPlayer::init();
  SoloudPlayer::playFile(fname, float(m_volume / 100.0));
#endif
}

void QmlBackend::copyToClipboard(const QString &s) {
  QGuiApplication::clipboard()->setText(s);
}

QString QmlBackend::readClipboard() {
  return QGuiApplication::clipboard()->text();
}

void QmlBackend::detectServer() {
  static const char *ask_str = "fkDetectServer";
  udpSocket->writeDatagram(ask_str,
      strlen(ask_str),
      QHostAddress::Broadcast,
      9527);
}

void QmlBackend::getServerInfo(const QString &address, ushort port) {
  QString addr = address;
  // ushort port = 9527u;
  static const char *ask_str = "fkGetDetail,";

  QByteArray ask(ask_str);
  ask.append(address.toLatin1());
  ask.append(QString(",%1").arg(port).toUtf8());

  if (QHostAddress(addr).isNull()) { // 不是ip？考虑解析域名
    QHostInfo::lookupHost(addr, this, [=, this](const QHostInfo &host) {
      if (host.error() == QHostInfo::NoError) {
        udpSocket->writeDatagram(ask, ask.size(),
            host.addresses().first(), port);
      }
      else if (host.error() == QHostInfo::HostNotFound
        && !address.contains(QChar(':'))){ // 直接解析主机失败，尝试获取其SRV记录
        QDnsLookup* dns = new QDnsLookup(QDnsLookup::SRV, "_freekill._tcp." + addr);
        // SRV解析回调
        connect(dns, &QDnsLookup::finished, this, [=, this]() {
          if (dns->error() != QDnsLookup::NoError) {
            return;
          }
          // SRV解析成功，再次进行解析主机
          const auto records = dns->serviceRecords();
          if (records.isEmpty()) {
            return;
          }
          const QDnsServiceRecord &record = records.first();
          // 获取到真实端口
          QHostInfo::lookupHost(record.target(), [=, this](const QHostInfo &host) {
            if (host.error() == QHostInfo::NoError) {
              // 获取到真实地址
              udpSocket->writeDatagram(ask, ask.size(),
                host.addresses().first(), record.port());
            }
          });
        });
        // SRV解析查询
        dns->lookup();
      }
    });
  } else {
    udpSocket->writeDatagram(ask, ask.size(),
        QHostAddress(addr), port);
  }
}

void QmlBackend::readPendingDatagrams() {
  while (udpSocket->hasPendingDatagrams()) {
    QNetworkDatagram datagram = udpSocket->receiveDatagram();
    if (datagram.isValid()) {
      auto data = datagram.data();
      auto addr = datagram.senderAddress();
      // auto port = datagram.senderPort();

      if (data == "me") {
        emit notifyUI("ServerDetected", addr.toString());
      } else {
        auto arr = QJsonDocument::fromJson(data).array();
        emit notifyUI("GetServerDetail", JsonArray2Bytes(arr));
      }
    }
  }
}

void QmlBackend::showDialog(const QString &type, const QString &text, const QString &orig) {
  //static const QString title = tr("FreeKill") + " v" + FK_VERSION;
  QMessageBox *box = nullptr;
  if (type == "critical") {
    box = new QMessageBox(QMessageBox::Critical, text, text, QMessageBox::Ok);
    connect(box, &QMessageBox::buttonClicked, box, &QObject::deleteLater);
  } else if (type == "info") {
    box = new QMessageBox(QMessageBox::Information, text, text, QMessageBox::Ok);
    connect(box, &QMessageBox::buttonClicked, box, &QObject::deleteLater);
  } else if (type == "warning") {
    box = new QMessageBox(QMessageBox::Warning, text, text, QMessageBox::Ok);
    connect(box, &QMessageBox::buttonClicked, box, &QObject::deleteLater);
  }

  if (box) {
    if (!orig.isEmpty()) {
      auto bytes = orig.toLocal8Bit().prepend("help: ");
      if (tr(bytes) != bytes) box->setInformativeText(tr(bytes));
    }
    box->setWindowModality(Qt::NonModal);
    box->show();
  }
}

void QmlBackend::askFixResource() {
#if defined(Q_OS_ANDROID) || defined(Q_OS_LINUX) || defined(Q_OS_IOS)
  auto box = new QMessageBox(QMessageBox::Question, tr("fix resource"),
      tr("help: fix resource"), QMessageBox::Ok | QMessageBox::Cancel);
  connect(box, &QMessageBox::accepted, box, []() {
#ifdef Q_OS_IOS
      // iOS 用资源修订标记判断是否需要重铺，没有 fk_ver 这个判据
      QFile::remove(".ios-installed-revision");
#else
      QFile::remove("fk_ver");
#endif
      qApp->exit(); });
  connect(box, &QMessageBox::finished, box, &QObject::deleteLater);
  box->setWindowModality(Qt::NonModal);
  box->show();
#endif
}

void QmlBackend::removeRecord(const QString &fname) {
  QFile::remove("recording/" + fname);
}

#ifdef Q_OS_ANDROID
int QmlBackend::requestFileImport(const QString &purpose) {
  static int nextId = 0;
  const int id = ++nextId;
  const auto activity = QNativeInterface::QAndroidApplication::context();
  if (!activity.isValid() || !QNativeInterface::QAndroidApplication::isActivityContext())
    return 0;
  QJniObject::callStaticMethod<void>("org/notify/FreeKill/FileImportActivity", "open",
      "(Landroid/app/Activity;ILjava/lang/String;)V", activity.object(), jint(id),
      QJniObject::fromString(purpose).object<jstring>());
  return id;
}

extern "C" JNIEXPORT void JNICALL Java_org_notify_FreeKill_FileImportActivity_result(
    JNIEnv *, jclass, jint id, jstring path, jstring error) {
  const QString file = QJniObject(path).toString();
  const QString message = QJniObject(error).toString();
  const QString url = file.isEmpty() ? QString() : QUrl::fromLocalFile(file).toString();
  QMetaObject::invokeMethod(QCoreApplication::instance(), [id, url, message] {
    if (Backend) emit Backend->fileImportFinished(id, url, message);
  }, Qt::QueuedConnection);
}
#endif

bool QmlBackend::playRecord(const QString &fname) {
  auto replayer = new Replayer(this, fname);
  if (!replayer->isValid()) {
    delete replayer;
    return false;
  }
  setReplayer(replayer);
  connect(replayer, &Replayer::destroyed, this, [=, this] {
    setReplayer(nullptr);
  });
  replayer->start();
  return true;
}

void QmlBackend::playBlobRecord(int id) {
  auto replayer = new Replayer(this, id);
  setReplayer(replayer);
  connect(replayer, &Replayer::destroyed, this, [=, this] {
    setReplayer(nullptr);
  });
  replayer->start();
}

QString QmlBackend::saveBlobRecordToFile(int id) {
  auto result = ClientInstance->database().select(QString(
    "SELECT hex(recording) as r FROM myGameRecordings WHERE id = %1;").arg(id));
  auto raw = QByteArray::fromHex(result[0]["r"].toLatin1());
  auto data = qUncompress(raw);
  auto arr = QCborValue::fromCbor(data).toArray();
  auto fileName = arr[1].toByteArray();
  ClientInstance->saveRecord(data, fileName);
  return fileName;
}

void QmlBackend::reviewGameOverScene(int id) {
  auto result = ClientInstance->database().select(QString(
    "SELECT hex(room_data) as r FROM myGameRoomData WHERE id = %1;").arg(id));
  auto raw = QByteArray::fromHex(result[0]["r"].toLatin1());
  auto data = qUncompress(raw);
  ClientInstance->callLua("Observe", data);
}

Replayer *QmlBackend::getReplayer() const {
  return replayer;
}

void QmlBackend::setReplayer(Replayer *rep) {
  auto r = replayer;
  if (r) {
    r->disconnect(this);
    disconnect(r);
  }
  replayer = rep;
  if (rep) {
    connect(rep, &Replayer::duration_set, this, [this](int sec) {
        this->notifyUI("ReplayerDurationSet", QString::number(sec));
        });
    connect(rep, &Replayer::elasped, this, [this](int sec) {
        this->notifyUI("ReplayerElapsedChange", QString::number(sec));
        });
    connect(rep, &Replayer::speed_changed, this, [this](qreal speed) {
        this->notifyUI("ReplayerSpeedChange", QString::number(speed));
        });
    connect(this, &QmlBackend::replayerToggle, rep, &Replayer::toggle);
    connect(this, &QmlBackend::replayerSlowDown, rep, &Replayer::slowDown);
    connect(this, &QmlBackend::replayerSpeedUp, rep, &Replayer::speedUp);
    connect(this, &QmlBackend::replayerUniform, rep, &Replayer::uniform);
    connect(this, &QmlBackend::replayerShutdown, rep, &Replayer::shutdown);
  }
}

void QmlBackend::controlReplayer(QString type) {
  if (type == "toggle") {
    emit replayerToggle();
  } else if (type == "speedup") {
    emit replayerSpeedUp();
  } else if (type == "slowdown") {
    emit replayerSlowDown();
  } else if (type == "uniform") {
    emit replayerUniform();
  } else if (type == "shutdown") {
    emit replayerShutdown();
  }
}

QJsonObject QmlBackend::getRequestData() const {
  auto obj = QJsonObject();
  auto router = ClientInstance->getRouter();
  obj["id"] = router->getRequestId();
  obj["timeout"] = router->getTimeout();
  auto timestamp = router->getRequestTimestamp();
  // 因为timestamp是服务器发来的时间，如果自己比服务器的时钟快的话，那么就得加上这个差值才行
  timestamp += ClientInstance->getServerLag();
  obj["timestamp"] = timestamp;
  return obj;
}

#endif
