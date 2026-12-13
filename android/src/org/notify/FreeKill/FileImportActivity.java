// SPDX-License-Identifier: GPL-3.0-or-later
package org.notify.FreeKill;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ContentResolver;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.BitmapFactory;
import android.media.MediaMetadataRetriever;
import android.net.Uri;
import android.os.Bundle;
import android.provider.DocumentsContract;
import android.provider.DocumentsContract.Document;
import android.provider.OpenableColumns;
import android.widget.TextView;
import java.io.File;
import java.io.IOException;
import java.util.UUID;

/** Request a scoped read grant. Never guess a filesystem path from a provider URI. */
public final class FileImportActivity extends Activity {
    private static native void result(int id, String path, String error);
    private String purpose;
    private int id;
    private boolean picking;
    private boolean copying;
    private boolean finished;

    public static void open(Activity activity, int id, String purpose) {
        activity.runOnUiThread(() -> {
            try {
                activity.startActivity(new Intent(activity, FileImportActivity.class)
                        .putExtra("id", id).putExtra("purpose", purpose));
            } catch (RuntimeException e) {
                result(id, "", "无法启动文件选择器。");
            }
        });
    }

    private void complete(String path, String error) {
        if (finished || isDestroyed()) return;
        finished = true;
        // The OS may restore this activity before Qt has relaunched after process death.
        try { result(id, path, error); } catch (UnsatisfiedLinkError ignored) {}
        finish();
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        id = getIntent().getIntExtra("id", 0);
        purpose = getIntent().getStringExtra("purpose");
        if (purpose == null || !purpose.matches("lobbyBg|roomBg|ladyImg|bgmFile|replay|skin|skeleton|atlas")) {
            complete("", "不支持此导入类型。");
            return;
        }
        setFinishOnTouchOutside(false);
        if (state != null && state.getBoolean("copying")) {
            complete("", "导入已中断，请重新选择。");
            return;
        }
        if (state != null && state.getBoolean("picking")) {
            picking = true;
            return;
        }
        if ("skin".equals(purpose)) {
            pick(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE));
            return;
        }
        boolean music = "bgmFile".equals(purpose);
        boolean room = "roomBg".equals(purpose);
        boolean photo = room || "lobbyBg".equals(purpose) || "ladyImg".equals(purpose);
        String type = music ? "audio/*" : photo ? "image/*" : "*/*";
        String hint = music ? "音乐" : photo ? "相册" : "其他应用";
        String format = music ? "MP3、OGG、WAV、M4A、FLAC 或 AAC"
                : photo ? "JPG、PNG、WebP" + (room ? "、GIF 或 MP4" : "")
                : "replay".equals(purpose) ? ".fk.rep 录像" : "皮肤文件，配套贴图建议使用文件夹导入";
        String limit = room ? "512 MB" : "64 MB";
        new AlertDialog.Builder(this)
                .setTitle("授权读取所选文件")
                .setMessage("请选择 " + format + "。\n只读取你选中的文件，并复制到新月引擎（上限 " + limit
                        + "）。聊天文件若不可见，请在聊天应用中先保存到下载目录，再选“文件”。")
                .setPositiveButton("文件 / 下载", (d, w) ->
                        pick(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
                                .addCategory(Intent.CATEGORY_OPENABLE)))
                .setNeutralButton(hint, (d, w) -> {
                    Intent intent = new Intent(Intent.ACTION_GET_CONTENT)
                            .addCategory(Intent.CATEGORY_OPENABLE).setType(room ? "*/*" : type);
                    if (room) intent.putExtra(Intent.EXTRA_MIME_TYPES, new String[]{"image/*", "video/mp4"});
                    pick(intent);
                })
                .setNegativeButton("取消", (d, w) -> complete("", ""))
                .setOnCancelListener(d -> complete("", "")).show();
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putBoolean("picking", picking);
        state.putBoolean("copying", copying);
    }

    private void pick(Intent intent) {
        picking = true;
        try {
            startActivityForResult(intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), 1);
        } catch (RuntimeException e) {
            complete("", "系统未提供此选择器，请改用“文件 / 下载”。");
        }
    }

    @Override protected void onActivityResult(int code, int status, Intent data) {
        super.onActivityResult(code, status, data);
        picking = false;
        if (code != 1 || status != RESULT_OK || data == null || data.getData() == null) {
            complete("", "");
            return;
        }
        Uri uri = data.getData();
        if (!ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) {
            complete("", "请选择能授予读取权限的文件。");
            return;
        }
        copying = true;
        TextView progress = new TextView(this);
        progress.setPadding(48, 32, 48, 32);
        progress.setText("正在导入所选文件…");
        setContentView(progress);
        new Thread(() -> {
            try {
                String local = readSelection(uri);
                runOnUiThread(() -> complete(local, ""));
            } catch (SecurityException e) {
                runOnUiThread(() -> complete("", "没有读取权限，请重新授权或先另存到下载目录。"));
            } catch (IOException | RuntimeException e) {
                runOnUiThread(() -> complete("", "导入失败，请检查文件和剩余空间。" +
                        (e.getClass() == IOException.class ? "\n" + e.getMessage() : "")));
            }
        }, "FreeKillImport").start();
    }

    @Override public void onBackPressed() {
        if (!copying) complete("", "");
    }

    private String readSelection(Uri uri) throws IOException {
        boolean media = purpose.matches("lobbyBg|roomBg|ladyImg|bgmFile");
        File base = media ? getFilesDir() : getCacheDir();
        File parent = new File(base, "imports/" + purpose);
        File dir = new File(parent, UUID.randomUUID().toString());
        if (!dir.mkdirs()) throw new IOException("无法创建导入目录。");
        ImportFiles files = new ImportFiles(purpose);
        ContentResolver resolver = getContentResolver();
        boolean success = false;
        try {
            if ("skin".equals(purpose)) {
                int count = copyTree(files, uri, DocumentsContract.getTreeDocumentId(uri), dir, 0);
                if (count == 0) throw new IOException("目录中没有皮肤文件。");
                success = true;
                return dir.getAbsolutePath();
            }
            String name = "";
            try (Cursor c = resolver.query(uri, new String[]{OpenableColumns.DISPLAY_NAME}, null, null, null)) {
                if (c != null && c.moveToFirst() && !c.isNull(0)) name = c.getString(0);
            } catch (UnsupportedOperationException ignored) {
                // Some stream providers expose a MIME type only.
            }
            String ext = ImportFiles.extension(purpose, name, resolver.getType(uri));
            String localName = "selected." + ext;
            if ("skeleton".equals(purpose) || "atlas".equals(purpose)) {
                files.checkEntry(name, 0);
                localName = name;
            }
            File file = new File(dir, localName);
            files.copy(resolver.openInputStream(uri), file);
            if (ext.matches("png|jpg|jpeg|gif|webp")) {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inJustDecodeBounds = true;
                BitmapFactory.decodeFile(file.getAbsolutePath(), options);
                if (options.outWidth <= 0 || options.outHeight <= 0)
                    throw new IOException("无法识别图片。");
            } else if (media) {
                MediaMetadataRetriever metadata = new MediaMetadataRetriever();
                try {
                    metadata.setDataSource(file.getAbsolutePath());
                    int key = "mp4".equals(ext) ? MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO
                            : MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO;
                    if (!"yes".equals(metadata.extractMetadata(key))) throw new IOException("无法识别音乐或视频。");
                } finally {
                    metadata.release();
                }
            }
            if (media) pruneMedia(parent, dir);
            success = true;
            return file.getAbsolutePath();
        } finally {
            if (!success) discard(dir);
        }
    }

    // Retain the preceding selection while the new setting is being saved.
    // Never touch provider originals or paths taken from the configuration.
    private static void pruneMedia(File parent, File current) {
        File[] copies = parent.listFiles();
        if (copies == null) return;
        File previous = null;
        for (File copy : copies) {
            if (copy.equals(current) || !copy.getName().matches("[0-9a-f-]{36}")) continue;
            if (previous == null || copy.lastModified() > previous.lastModified()) {
                if (previous != null) discard(previous);
                previous = copy;
            } else discard(copy);
        }
    }

    private static void discard(File file) {
        File[] children = file.listFiles();
        if (children != null) for (File child : children) discard(child);
        file.delete();
    }

    private int copyTree(ImportFiles files, Uri tree, String parent, File dir, int depth) throws IOException {
        ContentResolver resolver = getContentResolver();
        Uri children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, parent);
        String[] columns = {Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE};
        int count = 0;
        try (Cursor c = resolver.query(children, columns, null, null, null)) {
            if (c == null) throw new IOException("无法读取皮肤目录。");
            while (c.moveToNext()) {
                String doc = c.getString(0), name = c.getString(1);
                files.checkEntry(name, depth);
                File child = new File(dir, name);
                if (Document.MIME_TYPE_DIR.equals(c.getString(2))) {
                    if (!child.mkdir()) throw new IOException("无法创建子目录。");
                    count += copyTree(files, tree, doc, child, depth + 1);
                } else if (name.matches("(?i).+\\.(skel|json|atlas|png|jpg|jpeg|webp)")) {
                    Uri source = DocumentsContract.buildDocumentUriUsingTree(tree, doc);
                    files.copy(resolver.openInputStream(source), child);
                    count++;
                }
            }
        }
        return count;
    }
}
