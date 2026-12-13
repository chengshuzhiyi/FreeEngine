// SPDX-License-Identifier: GPL-3.0-or-later
package org.notify.FreeKill;

import java.io.*;
import java.util.Locale;

// Pure Java so the same limits apply to providers with no size or MIME metadata.
final class ImportFiles {
    static final long MB = 1024L * 1024;
    private long remaining;
    private int entries;

    ImportFiles(String purpose) {
        remaining = ("skin".equals(purpose) || "roomBg".equals(purpose) ? 512 : 64) * MB;
    }

    static String extension(String purpose, String name, String mime) throws IOException {
        String lower = name.toLowerCase(Locale.ROOT);
        int dot = lower.lastIndexOf('.');
        String ext = dot < 0 ? "" : lower.substring(dot + 1);
        if ("replay".equals(purpose) && (lower.endsWith(".fk.rep") || dot < 0))
            return "fk.rep";
        if (dot < 0) {
            if ("image/jpeg".equals(mime)) ext = "jpg";
            if ("image/png".equals(mime)) ext = "png";
            if ("image/webp".equals(mime)) ext = "webp";
            if ("image/gif".equals(mime)) ext = "gif";
            if ("video/mp4".equals(mime)) ext = "mp4";
            if ("audio/mpeg".equals(mime)) ext = "mp3";
            if ("audio/flac".equals(mime)) ext = "flac";
            if ("audio/ogg".equals(mime)) ext = "ogg";
            if ("audio/mp4".equals(mime)) ext = "m4a";
            if ("audio/aac".equals(mime)) ext = "aac";
            if ("audio/wav".equals(mime) || "audio/x-wav".equals(mime)) ext = "wav";
        }
        switch (purpose) {
        case "roomBg":
            if (ext.matches("gif|mp4")) return ext;
            // fall through
        case "lobbyBg": case "ladyImg":
            if (ext.matches("png|jpg|jpeg|webp")) return ext;
            break;
        case "bgmFile":
            if (ext.matches("mp3|ogg|wav|m4a|flac|aac")) return ext;
            break;
        case "skeleton":
            if (ext.matches("skel|json")) return ext;
            break;
        case "atlas":
            if (ext.equals("atlas")) return ext;
            break;
        }
        throw new IOException("文件格式不适用，请按提示选择文件。");
    }

    void checkEntry(String name, int depth) throws IOException {
        if (++entries > 512 || depth > 6) throw new IOException("皮肤目录过大或层级过深。");
        if (name == null || name.isEmpty() || name.equals(".") || name.equals("..")
                || name.contains("/") || name.contains("\\") || name.indexOf(0) >= 0)
            throw new IOException("皮肤目录包含无效文件名。");
    }

    void copy(InputStream source, File file) throws IOException {
        if (source == null) throw new IOException("无法打开文件，请先保存到下载目录。");
        boolean done = false;
        try (InputStream in = source) {
            if (!file.createNewFile()) throw new IOException("文件名重复。");
            try {
                try (OutputStream out = new FileOutputStream(file)) {
                    byte[] buffer = new byte[65536];
                    int size;
                    boolean empty = true;
                    while ((size = in.read(buffer)) != -1) {
                        if (size == 0) continue;
                        empty = false;
                        remaining -= size;
                        if (remaining < 0) throw new IOException("文件超出导入大小限制。");
                        out.write(buffer, 0, size);
                    }
                    if (empty) throw new IOException("文件为空，请重新选择。");
                }
                done = true;
            } finally {
                if (!done) file.delete();
            }
        }
    }
}
