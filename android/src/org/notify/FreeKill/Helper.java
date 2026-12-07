// SPDX-License-Identifier: GPL-3.0-or-later

package org.notify.FreeKill;

import java.util.*;
import android.provider.Settings;
import android.app.Activity;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.media.MediaPlayer;
import android.media.MediaPlayer.OnCompletionListener;

import androidx.annotation.NonNull;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;

public class Helper {
  private static Activity m_activity = null;

  // 旧包名，其数据目录为迁移来源
  private static final String LEGACY_PACKAGE = "org.notify.FreeKill";

  // 自动迁移的用户数据（相对路径）
  private static final String[] MIGRATE_FILES = {
    "freekill.client.config.json",
    "waiting_tips.txt",
    "server/game.db",
    "client/client.db"
  };
  private static final String[] MIGRATE_DIRS = {
    "records"
  };

  public static void SetActivity(Activity activity) {
    m_activity = activity;
  }

  /** 当前包的外部存储目录 */
  public static String GetFilesDir() {
    java.io.File dir = m_activity.getExternalFilesDir("");
    if (dir == null) return "";
    if (!dir.exists()) dir.mkdirs();
    return dir.getAbsolutePath();
  }

  /** 迁移旧包的用户数据，目标已存在则跳过 */
  public static void MigrateLegacyData() {
    java.io.File dst = m_activity.getExternalFilesDir("");
    if (dst == null) return;

    java.io.File src = GetLegacyDir();
    if (src == null) return;

    int n = 0;
    for (String rel : MIGRATE_FILES) {
      if (copyIfAbsent(new java.io.File(src, rel), new java.io.File(dst, rel))) n++;
    }
    for (String rel : MIGRATE_DIRS) {
      n += copyDirIfAbsent(new java.io.File(src, rel), new java.io.File(dst, rel));
    }
    if (n > 0) android.util.Log.i("FreeKill", "migrated " + n + " items from " + src);
  }

  /** 旧包的数据目录，不可用时返回 null */
  private static java.io.File GetLegacyDir() {
    java.io.File dst = m_activity.getExternalFilesDir("");
    if (dst == null) return null;
    if (m_activity.getPackageName().equals(LEGACY_PACKAGE)) return null;

    java.io.File src = new java.io.File(
        dst.getParentFile().getParentFile(), LEGACY_PACKAGE + "/files");
    return src.isDirectory() ? src : null;
  }

  /** 检测到旧包的美化包时弹窗询问是否迁移，结果记入标记文件 */
  public static void AskMigrateResourcePak() {
    java.io.File dst = m_activity.getExternalFilesDir("");
    if (dst == null) return;

    java.io.File src = GetLegacyDir();
    if (src == null) return;

    final java.io.File from = new java.io.File(src, "resource_pak");
    if (!from.isDirectory()) return;

    java.io.File mark = new java.io.File(dst, ".resource_pak_migrated");
    if (mark.exists()) return;

    m_activity.runOnUiThread(new Runnable() {
      @Override
      public void run() {
        new android.app.AlertDialog.Builder(m_activity)
          .setTitle("迁移美化包")
          .setMessage("检测到旧版本的美化包（resource_pak），是否迁移到新版本？\n\n"
              + "选择「否」将继续使用新版自带的默认外观。")
          .setCancelable(false)
          .setPositiveButton("迁移", (d, w) -> {
            new Thread(() -> {
              int n = copyDirIfAbsent(from, new java.io.File(dst, "resource_pak"));
              android.util.Log.i("FreeKill", "resource_pak migrated: " + n);
              touch(mark);
            }).start();
          })
          .setNegativeButton("否", (d, w) -> touch(mark))
          .show();
      }
    });
  }

  private static void touch(java.io.File f) {
    try {
      if (!f.exists()) f.createNewFile();
    } catch (Exception ignored) {
    }
  }

  private static boolean copyIfAbsent(java.io.File from, java.io.File to) {
    if (!from.isFile() || to.exists()) return false;
    try {
      java.io.File p = to.getParentFile();
      if (p != null && !p.exists()) p.mkdirs();
      try (java.io.InputStream in = new java.io.FileInputStream(from);
           java.io.OutputStream out = new java.io.FileOutputStream(to)) {
        byte[] buf = new byte[8192];
        int len;
        while ((len = in.read(buf)) > 0) out.write(buf, 0, len);
      }
      return true;
    } catch (Exception e) {
      return false;
    }
  }

  private static int copyDirIfAbsent(java.io.File from, java.io.File to) {
    if (!from.isDirectory()) return 0;
    int n = 0;
    java.io.File[] children = from.listFiles();
    if (children == null) return 0;
    for (java.io.File c : children) {
      if (c.isDirectory()) {
        n += copyDirIfAbsent(c, new java.io.File(to, c.getName()));
      } else if (copyIfAbsent(c, new java.io.File(to, c.getName()))) {
        n++;
      }
    }
    return n;
  }

  public static void InitView() {
    Activity activity = m_activity;

    // create app-specific dir on external storage
    activity.getExternalFilesDir("");

    activity.runOnUiThread(new Runnable() {
      @Override
      public void run() {
        Window window = activity.getWindow();
        View decorView = window.getDecorView();

        // by ChatGPT

        // ========= 1. CUTOUT 刘海区设置 =========
        WindowManager.LayoutParams lp = window.getAttributes();
        lp.layoutInDisplayCutoutMode =
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        window.setAttributes(lp);

        // ========= 2. 让内容延伸到全屏 =========
        WindowCompat.setDecorFitsSystemWindows(window, false);

        // ========= 3. 使用 WindowInsetsController =========
        WindowInsetsControllerCompat controller =
                WindowCompat.getInsetsController(window, decorView);

        if (controller != null) {
          controller.setSystemBarsBehavior(
                  WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);

          controller.hide(WindowInsetsCompat.Type.statusBars()
                  | WindowInsetsCompat.Type.navigationBars());
        }

        // 保持屏幕常亮
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
      }
    });
  }

  public static String GetSerial() {
    Activity activity = m_activity;
    return Settings.Secure.getString(
      activity.getContentResolver(),
      Settings.Secure.ANDROID_ID
    );
  }

  /** 调用系统安装器安装 APK（需要 FileProvider 与「安装未知应用」权限） */
  public static void InstallApk(String path) {
    try {
      java.io.File apk = new java.io.File(path);
      android.net.Uri uri = androidx.core.content.FileProvider.getUriForFile(
          m_activity, m_activity.getPackageName() + ".fileprovider", apk);
      android.content.Intent intent = new android.content.Intent(
          android.content.Intent.ACTION_VIEW);
      intent.setDataAndType(uri, "application/vnd.android.package-archive");
      intent.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
      intent.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK);
      m_activity.startActivity(intent);
    } catch (Exception e) {
      android.util.Log.e("FreeKill", "InstallApk failed: " + e);
    }
  }

  /** 当前安装时间（毫秒），用于和 release 附件时间比较 */
  public static long GetInstallTime() {
    try {
      return m_activity.getPackageManager()
          .getPackageInfo(m_activity.getPackageName(), 0).lastUpdateTime;
    } catch (Exception e) {
      return 0;
    }
  }

  @NonNull
  public static String GetLocaleCode() {
    return java.util.Locale.getDefault().toString();
  }

  // MediaPlayer 实例池：有限个常驻复用，既允许并发/连播（不掐断旧音频），
  // 又避免每音效新建导致文件句柄无限泄漏。
  static final int SOUND_POOL_SIZE = 8;
  static MediaPlayer[] sPlayers = new MediaPlayer[SOUND_POOL_SIZE];
  static int sNext = 0;

  public static void PlaySound(String path, float vol) {
    // 找一个空闲槽（未创建 或 不在播放）；全忙时轮转覆盖最旧那个
    int slot = -1;
    for (int i = 0; i < SOUND_POOL_SIZE; i++) {
      int s = (sNext + i) % SOUND_POOL_SIZE;
      MediaPlayer p = sPlayers[s];
      if (p == null || !p.isPlaying()) {
        slot = s;
        break;
      }
    }
    if (slot < 0) slot = sNext;
    sNext = (slot + 1) % SOUND_POOL_SIZE;

    MediaPlayer player = sPlayers[slot];
    if (player == null) {
      player = new MediaPlayer();
      // 播完仅 reset 以便复用（不 release，释放交给池）
      player.setOnCompletionListener(new OnCompletionListener() {
        @Override
        public void onCompletion(MediaPlayer p) {
          try {
            p.reset();
          } catch (Exception ignored) {
          }
        }
      });
      sPlayers[slot] = player;
    }

    try {
      player.reset();
      player.setDataSource(path);
      player.setVolume(vol, vol);
      player.prepare();
      player.start();
    } catch (Exception e) {
      e.printStackTrace();
      try {
        player.reset();
      } catch (Exception ignored) {
      }
    }
  }
}
