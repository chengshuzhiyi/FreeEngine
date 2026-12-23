// SPDX-License-Identifier: GPL-3.0-or-later
pragma Singleton
import QtQuick
import Fk
import LunarLtk

QtObject {
  id: cache
  property var backend: typeof Backend !== "undefined" ? Backend : null
  readonly property var pending: ({})
  readonly property var pendingWaiters: ({})
  readonly property var pendingSince: ({})
  readonly property var lastFailures: ({})
  signal fileFinished(bool ok, string dest, string error)
  signal skeletonReady(string directory)

  // 后台批量下载状态（单例持久化，关闭皮肤设置窗口后仍继续下载）
  property var batchSkins: []
  property var batchPool: []
  property int batchPoolIdx: 0
  property int batchActiveCount: 0
  property int batchMaxConcurrent: 5
  property var batchProgress: []
  property int batchCompletedSkins: 0
  property bool batchPaused: false
  property int legacyStallTimeout: 30000
  property var legacyStallNotified: ({})
  property var batchActiveFiles: ({})
  property bool batchPumping: false
  property var batchLogs: []

  signal batchLogAppended(string text)
  signal batchLogUpdated(int row, string text)
  signal batchAllFinished(int completed, int failed, int total)

  function version(skin) {
    return Number.isSafeInteger(skin.revision) && skin.revision > 1 ? skin.revision : 1;
  }

  // 第一版沿用原目录。更新写到独立目录，Spine 的图集和骨骼必须来自同一版。
  function directory(skin, revision = version(skin)) {
    const hash = Ltk.urlToBase62(skin.path);
    if (!skin.is_skel) return `lunarltk/skins/${hash}/`;
    return `lunarltk/skel/${hash}/` + (revision > 1 ? `v${revision}/` : "");
  }

  function present(dest) {
    return !pending[dest] && backend.existsInAssets(dest);
  }

  function usesManagedDownloads() {
    return !!backend && typeof backend.supportsManagedDownloads === "function"
      && backend.supportsManagedDownloads() === true;
  }

  function startedAt(dest) {
    return Number(pendingSince[dest] || 0);
  }

  function missing(skin) {
    if (!/^https?:\/\//.test(skin.path)) return [];
    const dir = directory(skin);
    if (skin.is_skel) return skin.files.filter(f => !present(dir + f));
    return Fs.resolveFile(`${Cpp.path}/assets/${dir}${skin.name}`) ? [] : [skin.name];
  }

  function marker(skin) {
    return directory(skin, 1) + "active-revision.txt";
  }

  function previousDirectory(skin) {
    if (version(skin) === 1) return "";
    const key = marker(skin);
    const last = backend.existsInAssets(key) ? Number(backend.readFileFromAssets(key)) : 1;
    const candidates = Number.isSafeInteger(last) && last > 1 && last !== version(skin)
      ? [last, 1] : [1];
    for (const revision of candidates) {
      const dir = directory(skin, revision);
      if (skin.files.every(f => present(dir + f))) return dir;
    }
    return "";
  }

  // 批量与按需下载共用在途任务。同一目标的等待者共用一次请求，完成时统一通知。
  function request(skin, file) {
    const dest = directory(skin) + file;
    if (pending[dest]) {
      const waiters = pendingWaiters[dest];
      if (waiters) {
        if (waiters.indexOf(skin) < 0) waiters.push(skin);
      } else {
        pendingWaiters[dest] = pending[dest] === skin ? [skin] : [pending[dest], skin];
      }
      return false;
    }

    pending[dest] = skin;
    pendingWaiters[dest] = [skin];
    pendingSince[dest] = Date.now();
    delete lastFailures[dest];
    const suffix = skin.is_skel && version(skin) > 1 ? "?revision=" + version(skin) : "";
    const encodedFile = file.split("/").map(encodeURIComponent).join("/");
    try {
      backend.downloadFileToAssets(skin.path + encodedFile + suffix, dest);
    } catch (e) {
      if (pending[dest] !== skin) return false;
      delete pending[dest];
      delete pendingWaiters[dest];
      delete pendingSince[dest];
      const reason = String(e && e.message ? e.message : e).trim() || "下载失败";
      lastFailures[dest] = reason;
      cache.fileFinished(false, dest, reason);
      cache.handleBatchFileFinished(false, dest, reason);
      return false;
    }
    return true;
  }

  // ---- 后台批量下载逻辑 ----
  function escapeText(value) {
    return String(value ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  }

  function appendBatchLog(msg) {
    batchLogs.push(msg);
    batchLogAppended(msg);
  }

  function updateBatchLog(row, msg) {
    if (row >= 0 && row < batchLogs.length) {
      batchLogs[row] = msg;
      batchLogUpdated(row, msg);
    }
  }

  function updateBatchProgressState(p) {
    if (p.ready === p.total) p.state = "completed";
    else if (p.errors.length > 0) p.state = "failed";
    else if (p.stalled) p.state = "timedout";
    else if (batchPaused) p.state = "paused";
    else p.state = "downloading";
  }

  function showBatchProgress(i) {
    const p = batchProgress[i];
    if (!p || !batchSkins[i]) return;
    updateBatchProgressState(p);
    const complete = p.state === "completed";
    const failed = p.state === "failed";
    const status = failed ? Lua.tr("Download Fail")
      : complete ? Lua.tr("Download Success")
      : p.state === "timedout" ? Lua.tr("Response Timeout (old client)")
      : batchPaused ? Lua.tr("Paused") : Lua.tr("Downloading");
    const color = failed ? "#b42318" : complete ? "#127151" : p.state === "timedout" ? "#9a6700" : "#235fa4";
    const files = Lua.tr("%1 / %2 files").arg(p.ready).arg(p.total);
    const name = escapeText(batchSkins[i].name);
    const detail = failed ? "　" + escapeText(p.errors.join("，")) : "";
    const text = `<font color="${color}"><b>${status}</b></font>　${name}　${files}${detail}`;
    if (p.row < 0) {
      p.row = batchLogs.length;
      appendBatchLog(text);
    } else {
      updateBatchLog(p.row, text);
    }
  }

  function hasStalledActiveFile(skinIndex) {
    for (const path in legacyStallNotified) {
      const job = batchActiveFiles[path];
      if (job && job.owners.indexOf(skinIndex) >= 0) return true;
    }
    return false;
  }

  function finishBatchFile(job, ok, error) {
    for (const i of job.owners) {
      const p = batchProgress[i];
      if (!p) continue;
      if (ok) {
        if (p.ready < p.total) p.ready++;
        if (p.ready === p.total && p.errors.length === 0) batchCompletedSkins++;
      } else {
        p.failed++;
        const reason = String(error ?? "").trim();
        p.errors.push(job.name + (reason ? " (" + reason + ")" : ""));
      }
      p.stalled = hasStalledActiveFile(i);
      showBatchProgress(i);
    }
  }

  function generateBatchFiles(skinsList) {
    const files = [];
    const byDest = new Map();
    const progress = [];
    skinsList.forEach((skin, i) => {
      const dir = directory(skin);
      const missingFiles = [...new Set(missing(skin))];
      const total = skin.is_skel ? new Set(skin.files).size : 1;
      progress.push({ row: -1, total, ready: total - missingFiles.length, failed: 0, errors: [],
        state: missingFiles.length > 0 ? "downloading" : "completed", stalled: false });
      for (const name of missingFiles) {
        const dest = dir + name;
        let job = byDest.get(dest);
        if (!job) {
          job = { dest, name, skin, owners: [] };
          byDest.set(dest, job);
          files.push(job);
        }
        job.owners.push(i);
      }
    });
    batchProgress = progress;
    return files;
  }

  function pumpBatchDownload() {
    while (batchPoolIdx < batchPool.length) {
      const job = batchPool[batchPoolIdx++];
      // 排队期间可能已由预览下载完成。
      if (present(job.dest)) {
        finishBatchFile(job, true, "");
        continue;
      }
      batchActiveFiles[job.dest] = job;
      batchActiveCount++;
      for (const i of job.owners) {
        if (batchProgress[i] && batchProgress[i].row < 0) showBatchProgress(i);
      }
      request(job.skin, job.name);
      return;
    }
  }

  function continueBatchDownload() {
    if (batchPumping) return;
    if (batchSkins.length === 0) return;
    batchPumping = true;
    try {
      while (!batchPaused && batchActiveCount < batchMaxConcurrent && batchPoolIdx < batchPool.length) {
        pumpBatchDownload();
      }
    } finally {
      batchPumping = false;
    }
    if (batchActiveCount === 0 && batchPoolIdx >= batchPool.length) {
      const total = batchSkins.length;
      const completed = batchCompletedSkins;
      const failed = total - completed;
      const summary = Lua.tr("All skins downloaded: success: %1; fail: %2; total: %3")
        .arg(completed).arg(failed).arg(total);
      appendBatchLog(summary);
      batchSkins = [];
      batchPool = [];
      batchPoolIdx = 0;
      batchCompletedSkins = 0;
      batchActiveFiles = {};
      legacyStallNotified = ({});
      batchPaused = false;
      batchAllFinished(completed, failed, total);
      if (total > 0 && typeof App !== "undefined" && typeof App.showToast === "function") {
        App.showToast(summary);
      }
    }
  }

  function startBatchDownload(unsolvedList) {
    appendBatchLog(Lua.tr("Start Downloading Skins"));
    batchSkins = unsolvedList.slice();
    batchCompletedSkins = 0;
    batchPoolIdx = 0;
    batchActiveCount = 0;
    batchActiveFiles = {};
    legacyStallNotified = ({});
    batchPaused = false;
    batchPool = generateBatchFiles(batchSkins);
    if (batchSkins.length === 0) {
      const summary = Lua.tr("All skins downloaded: success: %1; fail: %2; total: %3").arg(0).arg(0).arg(0);
      appendBatchLog(summary);
      batchAllFinished(0, 0, 0);
      return;
    }
    continueBatchDownload();
  }

  onBatchPausedChanged: {
    batchSkins.forEach((skin, i) => {
      const p = batchProgress[i];
      if (p && p.row >= 0 && p.ready < p.total && p.errors.length === 0) showBatchProgress(i);
    });
  }

  function checkLegacyStalls(now = Date.now()) {
    if (usesManagedDownloads()) return [];
    const stalled = [];
    for (const path in batchActiveFiles) {
      const job = batchActiveFiles[path];
      const since = startedAt(path);
      if (!job || !since || now - since < legacyStallTimeout || legacyStallNotified[path]) continue;
      legacyStallNotified[path] = true;
      stalled.push(path);
      for (const i of job.owners) {
        const p = batchProgress[i];
        if (!p) continue;
        p.stalled = true;
        if (p.row >= 0) showBatchProgress(i);
      }
      appendBatchLog(Lua.tr("Download timeout warning: %1 has not completed after %2 seconds. The old client cannot safely cancel or resend this request, so it remains pending. Wait for completion or restart with the updated client.")
        .arg(escapeText(job.name)).arg(Math.floor(legacyStallTimeout / 1000)));
    }
    return stalled;
  }

  readonly property Timer legacyStallTimer: Timer {
    interval: 1000
    repeat: true
    running: !cache.usesManagedDownloads() && cache.batchActiveCount > 0
    onTriggered: cache.checkLegacyStalls()
  }

  function handleBatchFileFinished(ok, path, error) {
    const job = batchActiveFiles[path];
    if (!job) return;
    delete batchActiveFiles[path];
    delete legacyStallNotified[path];
    if (batchActiveCount > 0) batchActiveCount--;
    finishBatchFile(job, ok, error);
    continueBatchDownload();
  }

  readonly property Connections downloads: Connections {
    target: cache.backend
    function onAssetsDownloadFinished(ok, path, error) {
      const skin = cache.pending[path];
      if (!skin) return;
      const waiters = (cache.pendingWaiters[path] || [skin]).slice();

      // 最终回调只结算一次；之后迟到的同路径回调因没有在途记录而被忽略。
      delete cache.pending[path];
      delete cache.pendingWaiters[path];
      delete cache.pendingSince[path];

      const saved = ok === true && cache.present(path);
      const reason = saved ? "" : (ok === true ? "未找到下载文件"
        : (String(error ?? "").trim() || "下载失败"));
      if (saved) delete cache.lastFailures[path];
      else cache.lastFailures[path] = reason;

      if (saved) {
        const readyDirectories = [];
        for (const waiter of waiters) {
          if (!waiter || !waiter.is_skel || cache.missing(waiter).length > 0) continue;
          const dir = cache.directory(waiter);
          if (readyDirectories.indexOf(dir) < 0) readyDirectories.push(dir);
          if (cache.version(waiter) > 1) {
            cache.backend.writeFileToAssets(cache.marker(waiter), String(cache.version(waiter)));
          }
        }
        for (const dir of readyDirectories) cache.skeletonReady(dir);
      }
      cache.fileFinished(saved, path, reason);
      cache.handleBatchFileFinished(saved, path, reason);
    }
  }
}
