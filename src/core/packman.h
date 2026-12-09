// SPDX-License-Identifier: GPL-3.0-or-later

#ifndef _PACKMAN_H
#define _PACKMAN_H

#include <QMutex>
#include <QRecursiveMutex>

class Sqlite3;
struct git_repository;

// 管理拓展包所需的类，本质上是libgit2接口的再封装。
class PackMan : public QObject {
  Q_OBJECT

public:
  PackMan(QObject *parent = nullptr);
  ~PackMan();

  // 是否支持“只同步清单内的包、不禁用其它包”。旧版客户端没有这个属性，QML 会退化为全量同步。
  Q_PROPERTY(bool supportsSelectiveSync READ supportsSelectiveSync CONSTANT)
  bool supportsSelectiveSync() const { return true; }

  Q_INVOKABLE QString getPackSummary();
  Q_INVOKABLE QStringList getDisabledPacks();
  Q_INVOKABLE void loadSummary(const QString &, bool useThread = false, bool disableUnlisted = true);
  // 当前已启用的本地扩展包清单：[{name, hash}]，登录时上报给服务器
  QString getPackManifest();
  Q_INVOKABLE int downloadNewPack(const QString &url, bool useThread = false);
  Q_INVOKABLE void enablePack(const QString &pack);
  Q_INVOKABLE void disablePack(const QString &pack);
  Q_INVOKABLE int updatePack(const QString &pack, const QString &hash);
  int updatePackWithFallback(const QString &pack, const QString &hash, const QString &fallbackUrl);
  Q_INVOKABLE int upgradePack(const QString &pack);
  Q_INVOKABLE void removePack(const QString &pack);
  Q_INVOKABLE QString listPackages();
  // 手动同步本地扩展包：以磁盘为准清理/登记包并刷新记录的 HEAD hash
  // 返回 false 表示后台正在同步，本次跳过
  Q_INVOKABLE bool syncLocalPacks();

  Q_INVOKABLE void forceCheckoutMaster(const QString &pack);

  // 从数据库读取所有包。将repo的实际HEAD写入到db
  // 适用于自己手动git pull包后使用
  void syncCommitHashToDatabase();
  // 启动时将 packages/ 下已存在但未入库的合法 git 扩展自动登记到 packages.db，
  // 同时清理磁盘已删的残留记录并同步最新 HEAD hash，避免已下载扩展被误判为“未安装”
  void syncLocalPackagesToDb();

  bool shouldUseCore();

private:
  std::unique_ptr<Sqlite3> db;
  QStringList disabled_packs;
  mutable QRecursiveMutex m_dbMutex;
  QMutex m_syncMutex;

  struct GitRepo;
  int open(const QString &name, GitRepo &repo);
  int clone(const QString &url, GitRepo &repo);
  int pull(git_repository *repo);
  int hasCommit(git_repository *repo, const QString &hash);
  int checkout(git_repository *repo, const QString &hash);
  int checkout_branch(git_repository *repo, const QString &branch);
  int status(git_repository *repo); // return 1 if the workdir is modified
  QString head(git_repository *repo); // get commit hash of HEAD
  QString generate_changelog(git_repository *repo, const QString &commit_range);
  void sanitize_package_db(const QString &packname);
  static QString extract_pack_name(const QString &url);
};

extern PackMan *Pacman;

#endif
