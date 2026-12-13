// SPDX-License-Identifier: GPL-3.0-or-later
package org.notify.FreeKill;

import java.io.*;
import java.nio.file.Files;
import java.util.Arrays;

public class ImportFilesTest {
    interface Attempt { void run() throws IOException; }
    static void reject(Attempt attempt) {
        try { attempt.run(); } catch (IOException expected) { return; }
        throw new AssertionError("Expected rejection");
    }
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public static void main(String[] args) throws IOException {
        check(ImportFiles.extension("replay", "群聊 #1.FK.REP", "application/octet-stream").equals("fk.rep"));
        check(ImportFiles.extension("lobbyBg", "12345", "image/jpeg").equals("jpg"));
        check(ImportFiles.extension("roomBg", "a.MP4", null).equals("mp4"));
        check(ImportFiles.extension("ladyImg", "背景.WeBP", null).equals("webp"));
        check(ImportFiles.extension("bgmFile", "music.m4a", null).equals("m4a"));
        check(ImportFiles.extension("bgmFile", "", "audio/flac").equals("flac"));
        reject(() -> ImportFiles.extension("roomBg", "x.apk", "image/png"));
        reject(() -> ImportFiles.extension("ladyImg", "x.mp4", "video/mp4"));
        reject(() -> ImportFiles.extension("replay", "x.rep", null));
        ImportFiles skin = new ImportFiles("skin");
        for (String name : new String[]{"..", "x/y", ".", "x\\y", ""})
            reject(() -> skin.checkEntry(name, 0));
        reject(() -> skin.checkEntry("x", 7));
        skin.checkEntry("中文 1.png", 2);
        File dir = Files.createTempDirectory("fk-import-test").toFile();
        File file = new File(dir, "x");
        byte[] data = {0,1,2,3,4};
        try {
            reject(() -> skin.copy(null, file));
            reject(() -> skin.copy(new ByteArrayInputStream(new byte[0]), file));
            check(!file.exists());
            skin.copy(new ByteArrayInputStream(data), file);
            reject(() -> skin.copy(new ByteArrayInputStream(new byte[]{5}), file));
            check(Arrays.equals(data, Files.readAllBytes(file.toPath())));
            check(file.delete());
            reject(() -> skin.copy(new InputStream() {
                public int read() throws IOException { throw new IOException("provider closed"); }
            }, file));
            check(!file.exists());
            ImportFiles small = new ImportFiles("replay");
            reject(() -> small.copy(new InputStream() {
                public int read() { return 0; }
                public int read(byte[] b) { return b.length; }
            }, file));
            check(!file.exists());
        } finally { file.delete(); dir.delete(); }
        System.out.println("ImportFiles OK");
    }
}
