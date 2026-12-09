// SPDX-License-Identifier: GPL-3.0-or-later

#include <git2.h>
#include <git2/errors.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <QDir>
#include <QFile>
#include <QSet>
#include <QThread>
#include <QVariant>
#include "core/packman.h"
#include "core/c-wrapper.h"
#include "core/util.h"
#include "ui/qmlbackend.h"

PackMan *Pacman = nullptr;

#ifndef FK_SERVER_ONLY
// 下载发生在工作线程，不能在里面直接发 UI 通知：QML 的信号处理器是直接调用，
// 在工作线程里读写 QML 属性会破坏绑定上下文，表现为更新扩展包时闪退。
static void notifyUIOnGuiThread(const QString &command, const QVariant &data = QVariant())
{
  if (!Backend) return;
  if (QThread::currentThread() == Backend->thread()) {
    Backend->notifyUI(command, data);
  } else {
    QMetaObject::invokeMethod(Backend, [command, data]() {
      Backend->notifyUI(command, data);
    }, Qt::QueuedConnection);
  }
}
#else
static void notifyUIOnGuiThread(const QString &, const QVariant & = QVariant()) {}
#endif

static int transfer_progress_cb(const git_indexer_progress *stats, void *payload);

PackMan::PackMan(QObject *parent) : QObject(parent) {
  git_libgit2_init();
#ifdef Q_OS_ANDROID
  // 安卓关闭所有者校验
  git_libgit2_opts(GIT_OPT_SET_OWNER_VALIDATION, 0);
#endif
  db = std::make_unique<Sqlite3>("./packages/packages.db", "./packages/init.sql");

  QDir d("packages");

  // For old version
  for (auto e : QmlBackend::ls("packages")) {
    if (e.endsWith(".disabled") && d.exists(e) && !d.exists(e.chopped(9))) {
      d.rename(e, e.chopped(9));
    }
  }

  // 启动前先对齐 packages/ 目录与 packages.db，防止手动拷贝/已下载未入库的扩展被误判为“未安装”
  syncLocalPackagesToDb();

  for (auto obj : db->select("SELECT name, enabled FROM packages;")) {
    auto pack = obj["name"];
    auto enabled = obj["enabled"].toInt() == 1;

    if (!enabled) {
      disabled_packs << pack;
    }
  }

#ifdef Q_OS_ANDROID
  git_libgit2_opts(GIT_OPT_SET_SSL_CERT_LOCATIONS, NULL, "./certs");
#endif
}

PackMan::~PackMan() {
  git_libgit2_shutdown();
}

// RAII wrapper for libgit2 git_repository
struct PackMan::GitRepo {
  git_repository *repo = nullptr;

  GitRepo() noexcept = default;
  GitRepo(GitRepo &) = delete;
  GitRepo(GitRepo &&) = delete;
  ~GitRepo() { if (repo) git_repository_free(repo); }
};

QStringList PackMan::getDisabledPacks() {
  QMutexLocker lock(&m_dbMutex);
  return disabled_packs;
}

QString PackMan::getPackSummary() {
  QMutexLocker lock(&m_dbMutex);
  return db->selectJson("SELECT name, url, hash FROM packages WHERE enabled = 1;");
}

QString PackMan::getPackManifest() {
  QString json;
  {
    QMutexLocker lock(&m_dbMutex);
    json = db->selectJson("SELECT name, hash FROM packages WHERE enabled = 1;");
  }
  auto arr = QJsonDocument::fromJson(json.toUtf8()).array();

  QJsonArray ret;
  for (const auto &v : arr) {
    auto obj = v.toObject();
    const QString name = obj["name"].toString();
    // 数据库里可能残留目录已被删除或缺少 init.lua 的条目，避免误报
    const bool validDir = QDir(QString("packages/%1").arg(name)).exists()
      && (name == "freekill-core" || QFile::exists(QString("packages/%1/init.lua").arg(name)));
    if (validDir) {
      ret.append(obj);
    }
  }
  return QString::fromUtf8(QJsonDocument(ret).toJson(QJsonDocument::Compact));
}

void PackMan::loadSummary(const QString &jsonData, bool useThread, bool disableUnlisted) {
  auto f = [=, this] {
    QMutexLocker syncLock(&m_syncMutex);

    // 全量同步模式下先同步本地未入库包再禁用所有包，避免未入库残留目录导致连接旧服时死循环 MD5 失败；
    // 按需同步模式下只处理清单里的包，保留玩家自己的其它扩展包。
    if (disableUnlisted) {
      syncLocalPackagesToDb();
      QMutexLocker dbLock(&m_dbMutex);
      for (auto e : db->select("SELECT name FROM packages;")) {
        disablePack(e["name"]);
      }
    }

    // Then read conf from string
    auto doc = QJsonDocument::fromJson(jsonData.toUtf8());
    auto arr = doc.array();
    for (auto e : arr) {
      auto obj = e.toObject();
      auto name = obj["name"].toString();
      auto url = obj["url"].toString();
      auto targetHash = obj["hash"].toString();
      if (name.isEmpty()) continue;
      int err = 0;

#ifndef FK_SERVER_ONLY
      // 应该会有一个拓展包页面，提示页面目前下载哪个包了
      notifyUIOnGuiThread("SetDownloadingPackage", name);
#endif

      // 先尝试一下令DB与磁盘状态一致，再决定clone还是pull
      sanitize_package_db(name);

      bool needClone = false;
      {
        QMutexLocker dbLock(&m_dbMutex);
        needClone = db->select(
            QString("SELECT name FROM packages WHERE name='%1';").arg(name))
            .isEmpty();
      }
      if (needClone) {
        if (url.isEmpty()) {
#ifndef FK_SERVER_ONLY
          notifyUIOnGuiThread("PackageDownloadError", "Error: Empty package URL.");
#endif
          continue;
        }
        err = downloadNewPack(url);
        if (err != 0) {
#ifndef FK_SERVER_ONLY
          QString msg;
          if (err != 100) {
            auto error = git_error_last();
            msg = QString("Error: %1").arg(error ? error->message : "clone failed");
          } else {
            msg = "Workspace is dirty.";
          }
          notifyUIOnGuiThread("PackageDownloadError", msg);
#endif
          continue;
        }
      }

      enablePack(name);

      GitRepo head_repo;
      if (open(name, head_repo) != 0) {
#ifndef FK_SERVER_ONLY
        auto error = git_error_last();
        notifyUIOnGuiThread("PackageDownloadError",
                          QString("Error: %1").arg(error ? error->message : "cannot open repository"));
#endif
        continue;
      }

      QString actualHash = head(head_repo.repo);
      if (!targetHash.isEmpty() && actualHash != targetHash) {
        err = updatePackWithFallback(name, targetHash, url);
        if (err != 0) {
#ifndef FK_SERVER_ONLY
          QString msg;
          if (err != 100) {
            auto error = git_error_last();
            msg = QString("Error: %1").arg(error ? error->message : "update failed");
          } else {
            msg = "Workspace is dirty.";
          }
          notifyUIOnGuiThread("PackageDownloadError", msg);
#endif
          continue;
        }
        actualHash = targetHash;
      }

      {
        QMutexLocker dbLock(&m_dbMutex);
        db->exec(QString("UPDATE packages SET hash='%1' WHERE name='%2'")
                        .arg(actualHash)
                        .arg(name));
      }
    }
  };
  if (useThread) {
    auto thread = QThread::create(f);
    thread->start();
    connect(thread, &QThread::finished, [=]() {
      thread->deleteLater();
#ifndef FK_SERVER_ONLY
      notifyUIOnGuiThread("DownloadComplete", "");
#endif
    });
  } else {
    f();
  }
}

int PackMan::downloadNewPack(const QString &url, bool useThread) {
  static auto sql_select = QString("SELECT name FROM packages \
    WHERE name = '%1';");
  static auto sql_update = QString("INSERT INTO packages (name,url,hash,enabled) \
      VALUES ('%1','%2','%3',1);");

  auto threadFunc = [=, this] {
    GitRepo raii_repo;
    int err = clone(url, raii_repo);
    if (err < 0) {
      sanitize_package_db(extract_pack_name(url));
      return err;
    }

    auto fileName = extract_pack_name(url);
    auto h = head(raii_repo.repo);

    QMutexLocker dbLock(&m_dbMutex);
    auto result = db->select(sql_select.arg(fileName));
    if (result.isEmpty()) {
      db->exec(sql_update.arg(fileName).arg(url).arg(h));
    }

    return err;
  };
  if (useThread) {
    auto thread = QThread::create([=, this] {
      QMutexLocker syncLock(&m_syncMutex);
      threadFunc();
    });
    thread->start();
    connect(thread, &QThread::finished, [=]() {
      thread->deleteLater();
#ifndef FK_SERVER_ONLY
      notifyUIOnGuiThread("DownloadComplete", "");
#endif
    });
    return 0;
  } else {
    return threadFunc();
  }
}

void PackMan::enablePack(const QString &pack) {
  QMutexLocker dbLock(&m_dbMutex);
  db->exec(
      QString("UPDATE packages SET enabled = 1 WHERE name = '%1';").arg(pack));

  disabled_packs.removeOne(pack);
}

void PackMan::disablePack(const QString &pack) {
  if (pack == "freekill-core") {
    qWarning("Package 'freekill-core' cannot be disabled.");
    return;
  }

  QMutexLocker dbLock(&m_dbMutex);
  db->exec(
    QString("UPDATE packages SET enabled = 0 WHERE name = '%1';").arg(pack));

  if (!disabled_packs.contains(pack))
    disabled_packs << pack;
}

int PackMan::updatePack(const QString &pack, const QString &hash) {
  return updatePackWithFallback(pack, hash, QString());
}

int PackMan::updatePackWithFallback(const QString &pack, const QString &hash, const QString &fallbackUrl) {
  GitRepo raii_repo;
  int err = open(pack, raii_repo);
  if (err < 0) {
    sanitize_package_db(pack);
    return err;
  }
  auto repo = raii_repo.repo;

  // 先status 检查dirty 后面全是带--force的操作
  err = status(repo);
  if (err != 0)
    return err;

  // 检测一下是否已经存在该commit hash，不存在就pull
  err = hasCommit(repo, hash);
  if (err != 0) {
    int pullErr = pull(repo);
    // 跨服切换不同镜像/分支仓库（如 cnb 与 gitee 的 freekill-core 或扩展包）时，
    // 原 origin 可能不含目标服务器的提交；若服务器提供了 url，则通过匿名 remote 补充拉取。
    if (pullErr < 0 || hasCommit(repo, hash) != 0) {
      if (!fallbackUrl.isEmpty()) {
        git_remote *anon = nullptr;
        git_fetch_options opt;
        git_fetch_init_options(&opt, GIT_FETCH_OPTIONS_VERSION);
        opt.proxy_opts.version = 1;
        opt.callbacks.transfer_progress = transfer_progress_cb;
        if (git_remote_create_anonymous(&anon, repo, fallbackUrl.toUtf8().constData()) == 0) {
          static const char *refspecs_arr[] = {
            "+refs/heads/*:refs/remotes/fk_sync/*",
            "+refs/tags/*:refs/tags/*"
          };
          git_strarray refspecs = { const_cast<char **>(refspecs_arr), 2 };
          int fetchErr = git_remote_fetch(anon, &refspecs, &opt, NULL);
          git_remote_free(anon);
          if (fetchErr == 0 && hasCommit(repo, hash) == 0) {
            pullErr = 0;
          }
        }
      }
      if (pullErr < 0 && hasCommit(repo, hash) != 0)
        return pullErr;
    }
  }
  err = checkout(repo, hash);
  if (err < 0)
    return err;
  return 0;
}

int PackMan::upgradePack(const QString &pack) {
  GitRepo raii_repo;
  int err = open(pack, raii_repo);
  if (err < 0) {
    sanitize_package_db(pack);
    return err;
  }
  auto repo = raii_repo.repo;

  // 先status 检查dirty 后面全是带--force的操作
  err = status(repo);
  if (err != 0)
    return err;

  auto old_hash = head(repo);

  err = pull(repo);
  if (err < 0)
    return err;
  // 至此upgrade命令把包升到了FETCH_HEAD的commit
  // 我们稍微操作一下，让HEAD指向最新的master
  // 这样以后就能开新分支干活了
  err = checkout_branch(repo, "master");
  if (err < 0)
    return err;

  auto hash = head(repo);
  auto commit_range = QString("%1..%2").arg(old_hash, hash);
  generate_changelog(repo, commit_range);

  {
    QMutexLocker dbLock(&m_dbMutex);
    db->exec(QString("UPDATE packages SET hash = '%1' WHERE name = '%2';")
                    .arg(head(repo))
                    .arg(pack));
  }
  return 0;
}

void PackMan::removePack(const QString &pack) {
  {
    QMutexLocker dbLock(&m_dbMutex);
    auto result = db->select(QString("SELECT enabled FROM packages \
    WHERE name = '%1';")
                                             .arg(pack));
    if (result.isEmpty())
      return;

    db->exec(QString("DELETE FROM packages WHERE name = '%1';").arg(pack));
    disabled_packs.removeOne(pack);
  }
  QDir d(QString("packages/%1").arg(pack));
  d.removeRecursively();
}

QString PackMan::listPackages() {
  QMutexLocker dbLock(&m_dbMutex);
  return db->selectJson("SELECT * FROM packages;");
}

void PackMan::forceCheckoutMaster(const QString &pack) {
  GitRepo repo;
  int err = open(pack, repo);
  if (err < 0) {
    sanitize_package_db(pack);
    return;
  }
  checkout_branch(repo.repo, "master");
}

void PackMan::syncCommitHashToDatabase() {
  Sqlite3::QueryResult rows;
  {
    QMutexLocker dbLock(&m_dbMutex);
    rows = db->select("SELECT name FROM packages;");
  }
  for (auto e : rows) {
    auto pack = e["name"];
    GitRepo repo;
    int err = open(pack, repo);
    if (err < 0) {
      sanitize_package_db(pack);
      continue;
    }
    auto h = head(repo.repo);
    QMutexLocker dbLock(&m_dbMutex);
    db->exec(QString("UPDATE packages SET hash = '%1' WHERE name = '%2';")
             .arg(h)
             .arg(pack));
  }
}

static bool is_head_newer_than_commit(const char *repo_path, const char *commit_hash) {
  git_repository *repo = NULL;
  git_commit *given_commit = NULL;
  git_commit *head_commit = NULL;
  bool result = false;

  // 初始化 libgit2
  git_libgit2_init();

  // 打开仓库
  if (git_repository_open(&repo, repo_path) != 0) {
    // fprintf(stderr, "Could not open repository: %s\n", repo_path);
    goto cleanup;
  }

  // 解析给定的 commit
  git_oid given_oid;
  if (git_oid_fromstr(&given_oid, commit_hash) != 0) {
    // fprintf(stderr, "Invalid commit hash: %s\n", commit_hash);
    goto cleanup;
  }

  // 检查给定的 commit 是否存在
  if (git_commit_lookup(&given_commit, repo, &given_oid) != 0) {
    // fprintf(stderr, "Commit not found: %s\n", commit_hash);
    goto cleanup;
  }

  // 获取 HEAD 指向的 commit
  git_oid head_oid;
  if (git_reference_name_to_id(&head_oid, repo, "HEAD") != 0) {
    // fprintf(stderr, "Could not get HEAD\n");
    goto cleanup;
  }

  if (git_commit_lookup(&head_commit, repo, &head_oid) != 0) {
    // fprintf(stderr, "Could not lookup HEAD commit\n");
    goto cleanup;
  }

  // 比较两个 commit 的先后关系
  if (git_graph_descendant_of(repo, &head_oid, &given_oid) == 1) {
    result = true;
  }

  // 补：相同的话也可以
  if (strncmp((char*)head_oid.id, (char*)given_oid.id, 20) == 0) {
    result = true;
  }

cleanup:
  git_commit_free(given_commit);
  git_commit_free(head_commit);
  git_repository_free(repo);
  git_libgit2_shutdown();

  return result;
}

// 写死一个freekill-core的commit（一般是发布时freekill-core的版本）
// 达到强制加载高版本脚本的效果 防止老core爆炸
static const char *min_commit = "b57d89fa4c1a1ae5a0711b97598747b8cbc7428e";

bool PackMan::shouldUseCore() {
  if (!QFile::exists("packages/freekill-core")) return false;
  if (disabled_packs.contains("freekill-core")) return false;
  bool ret = is_head_newer_than_commit("packages/freekill-core", min_commit);
  return ret;
}

#define GIT_FAIL                                                               \
  const git_error *e = git_error_last();                                       \
  qCritical("Error %d/%d: %s\n", err, e ? e->klass : 0, e ? e->message : "unknown")

#define GIT_CHK_CLEAN  \
  if (err < 0) {     \
    GIT_FAIL;          \
    goto clean;        \
  }

int PackMan::open(const QString &name, GitRepo &repo) {
  git_repository *raw = nullptr;
  auto path = QString("packages/%1").arg(name).toUtf8();
  int err = git_repository_open(&raw, path);
  if (err < 0) {
    GIT_FAIL;
    return err;
  }
  repo.repo = raw;
  return 0;
}

static int transfer_progress_cb(const git_indexer_progress *stats,
                                void *payload) {
  if (Backend == nullptr) {
    Q_UNUSED(payload);
    if (stats->received_objects == stats->total_objects) {
      printf("Resolving deltas %u/%u\r", stats->indexed_deltas,
             stats->total_deltas);
    } else if (stats->total_objects > 0) {
      printf("Received %u/%u objects (%u) in %zu bytes\r",
             stats->received_objects, stats->total_objects,
             stats->indexed_objects, stats->received_bytes);
    }
  } else {
#ifndef FK_SERVER_ONLY
    // 后台下载节流，避免高频 git 回调淹没主线程 UI 事件循环
    static std::atomic<qint64> lastEmitMs{0};
    const bool isMilestone =
      (stats->received_objects == 0) ||
      (stats->total_objects > 0 && stats->received_objects == stats->total_objects &&
       stats->indexed_deltas == stats->total_deltas);
    const qint64 nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
      std::chrono::steady_clock::now().time_since_epoch()).count();
    qint64 prev = lastEmitMs.load(std::memory_order_relaxed);
    if (!isMilestone && nowMs - prev < 80) {
      return 0;
    }
    lastEmitMs.store(nowMs, std::memory_order_relaxed);

    notifyUIOnGuiThread("PackageTransferProgress", QJsonObject {
      { "received_objects", qint64(stats->received_objects) },
      { "total_objects", qint64(stats->total_objects) },
      { "indexed_objects", qint64(stats->indexed_objects) },
      { "received_bytes", qint64(stats->received_bytes) },
      { "indexed_deltas", qint64(stats->indexed_deltas) },
      { "total_deltas", qint64(stats->total_deltas) },
    });
#endif
  }

  return 0;
}

int PackMan::clone(const QString &u, GitRepo &repo) {
  QString fileName = extract_pack_name(u);
  QString clonePath = QString("packages/%1").arg(fileName);

  git_repository *raw = nullptr;
  git_clone_options opt;
  git_clone_init_options(&opt, GIT_CLONE_OPTIONS_VERSION);
  opt.fetch_opts.proxy_opts.version = 1;
  opt.fetch_opts.callbacks.transfer_progress = transfer_progress_cb;
  int err = git_clone(&raw, u.toUtf8(), clonePath.toUtf8(), &opt);
  if (err < 0) {
    QDir(clonePath).removeRecursively();
    GIT_FAIL;
  } else {
    repo.repo = raw;
    if (Backend == nullptr)
      printf("\n");
  }
  return err;
}

// git fetch && git checkout FETCH_HEAD -f
int PackMan::pull(git_repository *repo) {
  int err;
  git_remote *remote = NULL;
  git_fetch_options opt;
  git_fetch_init_options(&opt, GIT_FETCH_OPTIONS_VERSION);
  opt.proxy_opts.version = 1;
  opt.callbacks.transfer_progress = transfer_progress_cb;

  git_checkout_options opt2 = GIT_CHECKOUT_OPTIONS_INIT;
  opt2.checkout_strategy = GIT_CHECKOUT_FORCE;

  // first git fetch origin
  err = git_remote_lookup(&remote, repo, "origin");
  GIT_CHK_CLEAN;

  err = git_remote_fetch(remote, NULL, &opt, NULL);
  GIT_CHK_CLEAN;

  // then git checkout FETCH_HEAD
  err = git_repository_set_head(repo, "FETCH_HEAD");
  GIT_CHK_CLEAN;

  err = git_checkout_head(repo, &opt2);
  GIT_CHK_CLEAN;

  if (Backend == nullptr)
    printf("\n");

clean:
  git_remote_free(remote);
  return err;
}

int PackMan::hasCommit(git_repository *repo, const QString &hash) {
  int err;
  git_oid oid = {0};
  git_commit *commit = NULL;

  auto sha = hash.toLatin1();
  err = git_oid_fromstr(&oid, sha);
  GIT_CHK_CLEAN;
  err = git_commit_lookup(&commit, repo, &oid);
  // 这里就没必要弹窗了
  // GIT_CHK_CLEAN;

clean:
  git_commit_free(commit);
  return err;
}

int PackMan::checkout(git_repository *repo, const QString &hash) {
  int err;
  git_oid oid = {0};
  git_checkout_options opt = GIT_CHECKOUT_OPTIONS_INIT;
  opt.checkout_strategy = GIT_CHECKOUT_FORCE;
  auto sha = hash.toLatin1();
  err = git_oid_fromstr(&oid, sha);
  GIT_CHK_CLEAN;
  err = git_repository_set_head_detached(repo, &oid);
  GIT_CHK_CLEAN;
  err = git_checkout_head(repo, &opt);
  GIT_CHK_CLEAN;

clean:
  return err;
}

// git checkout -B branch origin/branch --force
int PackMan::checkout_branch(git_repository *repo, const QString &branch) {
  git_oid oid = {0};
  int err;
  git_object *obj = NULL;
  git_reference *branch_ref = NULL;
  git_reference *remote_ref = NULL;
  git_reference *new_branch_ref = NULL;
  git_checkout_options checkout_opts = GIT_CHECKOUT_OPTIONS_INIT;
  checkout_opts.checkout_strategy = GIT_CHECKOUT_FORCE;

  QString local_branch;
  QString remote_branch;

  // 查找远程分支的引用 (refs/remotes/origin/branch)
  remote_branch = QString("refs/remotes/origin/%1").arg(branch);
  err = git_reference_lookup(&remote_ref, repo, remote_branch.toUtf8());
  GIT_CHK_CLEAN;

  // 获取远程分支指向的对象
  err = git_reference_peel(&obj, remote_ref, GIT_OBJECT_COMMIT);
  GIT_CHK_CLEAN;

  // 获取commit的OID
  git_oid_cpy(&oid, git_object_id(obj));

   // 查找本地分支的引用
  local_branch = QString("refs/heads/%1").arg(branch);
  err = git_reference_lookup(&branch_ref, repo, local_branch.toUtf8());
  if (err == 0) {
    // 分支存在，强制重置
    err = git_reference_set_target(&new_branch_ref, branch_ref, &oid, "reset: moving to remote branch");
    GIT_CHK_CLEAN;
  } else {
    // 分支不存在，创建新分支
    err = git_branch_create(&new_branch_ref, repo, branch.toUtf8(),
        (git_commit*)obj, 0);
    GIT_CHK_CLEAN;
  }

  // 设HEAD到分支
  err = git_repository_set_head(repo, git_reference_name(new_branch_ref));
  GIT_CHK_CLEAN;

  // 强制检出到HEAD
  err = git_checkout_head(repo, &checkout_opts);
  GIT_CHK_CLEAN;

clean:
  git_reference_free(new_branch_ref);
  git_reference_free(branch_ref);
  git_reference_free(remote_ref);
  git_object_free(obj);

  return err;
}

int PackMan::status(git_repository *repo) {
  int err;
  git_status_list *status_list = NULL;
  size_t i, maxi;
  const git_status_entry *s;
  err = git_status_list_new(&status_list, repo, NULL);
  GIT_CHK_CLEAN;
  maxi = git_status_list_entrycount(status_list);
  for (i = 0; i < maxi; ++i) {
    char *istatus = NULL;
    s = git_status_byindex(status_list, i);
    if (s->status != GIT_STATUS_CURRENT && s->status != GIT_STATUS_IGNORED) {
      git_status_list_free(status_list);
      status_list = NULL;

      // 如果是程序设置HEAD后未checkout导致，index和workdir之间没有diff，可以自动恢复
      git_diff *diff = NULL;
      git_diff_options diff_opts = GIT_DIFF_OPTIONS_INIT;
      if (git_diff_index_to_workdir(&diff, repo, NULL, &diff_opts) == 0) {
        size_t num_deltas = git_diff_num_deltas(diff);
        git_diff_free(diff);
        if (num_deltas == 0) {
          git_checkout_options checkout_opts = GIT_CHECKOUT_OPTIONS_INIT;
          checkout_opts.checkout_strategy = GIT_CHECKOUT_FORCE;
          err = git_checkout_head(repo, &checkout_opts);
          if (err == 0) {
            qInfo("Auto-recovered from interrupted set_head.");
            return 0;
          }
          GIT_FAIL;
          return err;
        }
      }

      qCritical("Workspace is dirty.");
      return 100;
    }
  }

clean:
  git_status_list_free(status_list);
  return err;
}

QString PackMan::head(git_repository *repo) {
  int err;
  git_object *obj = NULL;
  const git_oid *oid;
  char buf[42] = {0};
  err = git_revparse_single(&obj, repo, "HEAD");
  GIT_CHK_CLEAN;

  oid = git_object_id(obj);
  git_oid_tostr(buf, 41, oid);
  git_object_free(obj);
  return QString(buf);

clean:
  git_object_free(obj);
  return QString("0000000000000000000000000000000000000000");
}

struct ConvCommit {
  QString raw_message_head;
  enum { Feat, Fix } type;
  bool breaking = false;
  QString subtype;
  QString message_title;
};

// 根据Conventional Commit规范，对于给定commit_range生成摘要
// 但是实际上是简化版方法，只检测feat: 和 fix:，以及他俩携带括号的版本和携带感叹号的版本
// 比如feat(foo)!: message title\n\n  LONG MESSAGE BODY
// 这单独一条显示为 - **破坏性!** (foo) message title
QString PackMan::generate_changelog(git_repository *repo, const QString &commit_range) {
  int err;
  git_revwalk *walk = NULL;
  git_oid oid;
  QList<ConvCommit> feats;
  QList<ConvCommit> fixes;
  QString result;

  err = git_revwalk_new(&walk, repo);
  GIT_CHK_CLEAN;

  err = git_revwalk_push_range(walk, commit_range.toUtf8());
  GIT_CHK_CLEAN;

  while (!git_revwalk_next(&oid, walk)) {
    git_commit *commit = NULL;
    err = git_commit_lookup(&commit, repo, &oid);
    if (err < 0) continue;

    const char *msg = git_commit_message(commit);
    QString msg_str(msg);
    auto first_line = msg_str.left(msg_str.indexOf('\n'));
    if (first_line.isEmpty())
      first_line = msg_str;

    ConvCommit cc;
    cc.raw_message_head = first_line;

    int pos = 0;
    if (first_line.startsWith("feat")) {
      cc.type = ConvCommit::Feat;
      pos = 4;
    } else if (first_line.startsWith("fix")) {
      cc.type = ConvCommit::Fix;
      pos = 3;
    } else {
      git_commit_free(commit);
      continue;
    }

    if (pos < first_line.size() && first_line[pos] == '(') {
      int end = first_line.indexOf(')', pos);
      if (end != -1) {
        cc.subtype = first_line.mid(pos + 1, end - pos - 1);
        pos = end + 1;
      }
    }

    if (pos < first_line.size() && first_line[pos] == '!') {
      cc.breaking = true;
      pos++;
    }

    if (pos < first_line.size() && first_line[pos] == ':') {
      pos++;
      if (pos < first_line.size() && first_line[pos] == ' ') {
        pos++;
      }
    }

    cc.message_title = first_line.mid(pos);

    if (cc.type == ConvCommit::Feat) {
      feats.append(cc);
    } else {
      fixes.append(cc);
    }

    git_commit_free(commit);
  }

  std::reverse(feats.begin(), feats.end());
  std::reverse(fixes.begin(), fixes.end());

  if (!feats.isEmpty()) {
    result += "## Feature(s)\n\n";
    for (const auto &c : feats) {
      result += "- ";
      if (c.breaking) {
        result += "**BREAKING!** ";
      }
      if (!c.subtype.isEmpty()) {
        result += "(" + c.subtype + ") ";
      }
      result += c.message_title + "\n";
    }
    result += "\n";
  }

  if (!fixes.isEmpty()) {
    result += "## Fix(es)\n\n";
    for (const auto &c : fixes) {
      result += "- ";
      if (c.breaking) {
        result += "**BREAKING!** ";
      }
      if (!c.subtype.isEmpty()) {
        result += "(" + c.subtype + ") ";
      }
      result += c.message_title + "\n";
    }
    result += "\n";
  }

clean:
  git_revwalk_free(walk);
  return result;
}

QString PackMan::extract_pack_name(const QString &u) {
  auto url = u;
  while (url.endsWith('/')) {
    url.chop(1);
  }
  QString fileName = QUrl(url).fileName();
  if (fileName.endsWith(".git"))
    fileName.chop(4);
  return fileName;
}

void PackMan::syncLocalPackagesToDb() {
  static const QStringList builtinPkgs = {
    "standard", "standard_cards", "maneuvering", "test",
  };

  // 1) 清理数据库里磁盘目录已被删除的残留记录，并刷新已入库包的真实 HEAD hash
  Sqlite3::QueryResult rows;
  {
    QMutexLocker dbLock(&m_dbMutex);
    rows = db->select("SELECT name, hash FROM packages;");
  }
  QSet<QString> knownNames;
  for (const auto &row : rows) {
    const QString name = row["name"];
    if (name.isEmpty()) continue;
    const QString dirPath = QString("packages/%1").arg(name);
    if (!QDir(dirPath).exists()) {
      if (Sqlite3::checkString(name)) {
        QMutexLocker dbLock(&m_dbMutex);
        db->exec(QString("DELETE FROM packages WHERE name = '%1';").arg(name));
        disabled_packs.removeOne(name);
      }
      continue;
    }
    knownNames.insert(name);
    GitRepo repo;
    if (open(name, repo) == 0) {
      const QString actualHash = head(repo.repo);
      if (!actualHash.isEmpty() && actualHash != row["hash"]
          && Sqlite3::checkString(name) && Sqlite3::checkString(actualHash)) {
        QMutexLocker dbLock(&m_dbMutex);
        db->exec(QString("UPDATE packages SET hash = '%1' WHERE name = '%2';")
                 .arg(actualHash).arg(name));
      }
    }
  }

  // 2) 扫描 packages/ 目录下存在但未入库的合法 git 扩展包，自动登记到 packages.db（enabled=1）
  //    仅登记 freekill-core 或含 init.lua 的扩展目录，避免误扫 FreeEngine/freekill-asio 等源码目录
  QDir pkgRoot("packages");
  const auto dirs = pkgRoot.entryList(QDir::Dirs | QDir::NoDotAndDotDot);
  for (const QString &name : dirs) {
    if (name.endsWith(".disabled")) continue;
    if (builtinPkgs.contains(name)) continue;
    if (knownNames.contains(name)) continue;
    if (name != "freekill-core" && !QFile::exists(QString("packages/%1/init.lua").arg(name))) {
      continue;
    }
    if (!Sqlite3::checkString(name)) continue;
    sanitize_package_db(name);
  }
}

bool PackMan::syncLocalPacks() {
  // 后台同步进行中时不做并发扫描，避免把半成品目录登记进数据库
  if (!m_syncMutex.tryLock()) return false;

  syncLocalPackagesToDb();
  m_syncMutex.unlock();

  notifyUIOnGuiThread("RefreshPackageList");
  return true;
}

void PackMan::sanitize_package_db(const QString &packname) {
  QString dirPath = QString("packages/%1").arg(packname);
  QDir dir(dirPath);
  bool dirExists = dir.exists();

  bool dbHasRecord = false;
  {
    QMutexLocker dbLock(&m_dbMutex);
    auto result = db->select(QString("SELECT name FROM packages WHERE name='%1';").arg(packname));
    dbHasRecord = !result.isEmpty();

    if (!dirExists && dbHasRecord) {
      db->exec(QString("DELETE FROM packages WHERE name='%1';").arg(packname));
      return;
    }
  }

  if (dirExists && !dbHasRecord) {
    GitRepo repo;
    if (open(packname, repo) != 0)
      return;

    git_remote *remote = NULL;
    QString url;
    if (git_remote_lookup(&remote, repo.repo, "origin") == 0) {
      url = QString::fromUtf8(git_remote_url(remote));
      git_remote_free(remote);
    }

    QString hash = head(repo.repo);
    QString safeUrl = url;
    safeUrl.replace('\'', "''");

    QMutexLocker dbLock(&m_dbMutex);
    db->exec(QString("INSERT INTO packages (name,url,hash,enabled) VALUES ('%1','%2','%3',1);")
             .arg(packname).arg(safeUrl).arg(hash));
  }
}

#undef GIT_FAIL
#undef GIT_CHK_CLEAN
