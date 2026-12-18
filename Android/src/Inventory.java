// SPDX-License-Identifier: GPL-3.0-only
package dev.obsidianx.mobile;

import java.io.*;
import java.net.*;
import java.nio.file.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import org.json.*;
import javax.net.ssl.HttpsURLConnection;

final class Inventory {
    final File root;
    Inventory(File root) { this.root=root; }

    static String uuid(String user) {
        if (!user.matches("[A-Za-z0-9_]{3,16}")) throw new IllegalArgumentException("Ник: 3–16 символов A–Z, 0–9 или _");
        return UUID.nameUUIDFromBytes(("OfflinePlayer:"+user).getBytes(StandardCharsets.UTF_8)).toString();
    }
    static void verify(byte[] data, String expected) throws Exception {
        StringBuilder hex = new StringBuilder();
        for(byte b:MessageDigest.getInstance("SHA-1").digest(data)) hex.append(String.format(Locale.ROOT,"%02x",b&255));
        if(!hex.toString().equalsIgnoreCase(expected)) throw new IOException("Ошибка проверки SHA-1");
    }
    static byte[] fetch(String uri) throws Exception {
        URL url=new URL(uri);
        if (!url.getProtocol().equals("https") || !url.getHost().equals("piston-meta.mojang.com") ||
            url.getUserInfo()!=null || url.getPort()!=-1) throw new IOException("Неизвестный источник");
        HttpsURLConnection http=(HttpsURLConnection)url.openConnection();
        http.setInstanceFollowRedirects(false); http.setConnectTimeout(12000); http.setReadTimeout(15000);
        try {
            if(http.getResponseCode()!=200) throw new IOException("HTTP "+http.getResponseCode());
            try(InputStream in=http.getInputStream(); ByteArrayOutputStream bytes=new ByteArrayOutputStream()){
                byte[] buf=new byte[16384]; int n;
                while((n=in.read(buf))!=-1) {
                    if (bytes.size()+n>4194304) throw new IOException("Слишком большой JSON");
                    bytes.write(buf,0,n);
                }
                return bytes.toByteArray();
            }
        } finally { http.disconnect(); }
    }
    File dir(String version) {
        if(!version.matches("[0-9A-Za-z][0-9A-Za-z._-]{0,79}") || version.contains("..")) throw new IllegalArgumentException("Недопустимая версия");
        return new File(root,"instances/"+version);
    }
    static void save(File file,byte[] data) throws Exception {
        Files.createDirectories(file.getParentFile().toPath());
        Path tmp=Files.createTempFile(file.getParentFile().toPath(),"ox-",".tmp");
        try {
            Files.write(tmp,data);
            Files.move(tmp,file.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
        } finally {Files.deleteIfExists(tmp);}
    }
    void refresh() throws Exception {
        byte[] bytes=fetch("https://piston-meta.mojang.com/mc/game/version_manifest_v2.json");
        if(new JSONObject(new String(bytes,StandardCharsets.UTF_8)).getJSONArray("versions").length()<1) throw new IOException("Пустой каталог");
        save(new File(root,"manifest.json"),bytes);
    }
    JSONArray list() throws Exception {
        File f=new File(root,"manifest.json");
        if (!f.isFile()) return new JSONArray();
        return new JSONObject(new String(Files.readAllBytes(f.toPath()),StandardCharsets.UTF_8)).getJSONArray("versions");
    }
    int prepare(String version) throws Exception {
        File dest=dir(version);
        if(!new File(root,"manifest.json").isFile()) refresh();
        JSONArray a=list();
        for(int i=0;i<a.length();i++) {
            JSONObject row=a.getJSONObject(i);
            if(!row.getString("id").equals(version))continue;
            byte[] data=fetch(row.getString("url"));
            verify(data,row.getString("sha1"));
            JSONObject meta=new JSONObject(new String(data,StandardCharsets.UTF_8));
            if(!version.equals(meta.getString("id"))) throw new IOException("Версия не совпала");
            for(String name:new String[]{"saves","config","mods","logs"}) Files.createDirectories(new File(dest,name).toPath());
            save(new File(dest,"version.json"),data);
            return meta.has("javaVersion") ? meta.getJSONObject("javaVersion").getInt("majorVersion") : 8;
        }
        throw new IOException("Обновите каталог");
    }
}
