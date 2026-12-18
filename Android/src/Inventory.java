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
        checkHash(MessageDigest.getInstance("SHA-1").digest(data),expected);
    }
    static void checkHash(byte[] digest,String expected) throws IOException {
        StringBuilder hex = new StringBuilder();
        for(byte b:digest) hex.append(String.format(Locale.ROOT,"%02x",b&255));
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
    interface Progress { void update(int percent); }
    private static void stream(InputStream in, OutputStream out, long size, String hash, Progress progress) throws Exception {
        MessageDigest md=MessageDigest.getInstance("SHA-1");
        byte[] buffer=new byte[65536];
        long count=0;
        int last=-5;
        int n;
        while((n=in.read(buffer))!=-1) {
            if(Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
            count+=n;
            if(count>size) throw new IOException("Превышен размер клиента");
            md.update(buffer,0,n);
            if(out!=null) out.write(buffer,0,n);
            int percent=(int)(100*count/size);
            if(percent>=last+5){progress.update(percent);last=percent;}
        }
        if(count!=size) throw new IOException("Загрузка прервана");
        checkHash(md.digest(),hash);
    }
    String client(String id, Progress progress) throws Exception {
        File folder=dir(id);
        byte[] raw=Files.readAllBytes(new File(folder,"version.json").toPath());
        JSONArray versions=list();
        String expected=null;
        for(int i=0;i<versions.length();i++){
            JSONObject row=versions.getJSONObject(i);
            if(id.equals(row.getString("id"))){expected=row.getString("sha1");break;}
        }
        if(expected==null) throw new IOException("Обновите каталог");
        verify(raw,expected);
        JSONObject meta=new JSONObject(new String(raw,StandardCharsets.UTF_8));
        if(!id.equals(meta.getString("id"))) throw new IOException("Чужая версия");
        JSONObject client=meta.getJSONObject("downloads").getJSONObject("client");
        String hash=client.getString("sha1");
        long size=client.getLong("size");
        String link="https://piston-data.mojang.com/v1/objects/"+hash+"/client.jar";
        if(!hash.matches("[0-9a-f]{40}") || !link.equals(client.getString("url")) || size<=0 || size>104857600)
            throw new IOException("Недопустимый адрес или размер клиента");
        File file=new File(folder,"client.jar");
        if(file.isFile() && file.length()==size){
            try(InputStream in=new FileInputStream(file)){
                stream(in,null,size,hash,progress);
                return id+"  ·  Кэш проверен  ·  SHA-1";
            } catch(InterruptedIOException e){throw e;}
              catch(IOException corrupt){ /* Preserve the old file until replacement passes verification. */ }
        }
        if(folder.getUsableSpace()<size+4194304) throw new IOException("Не хватает места");
        HttpsURLConnection http=(HttpsURLConnection)new URL(link).openConnection();
        http.setInstanceFollowRedirects(false);
        http.setConnectTimeout(12000);
        http.setReadTimeout(25000);
        Path tmp=Files.createTempFile(folder.toPath(),"client-",".part");
        try {
            if(http.getResponseCode()!=200) throw new IOException("HTTP "+http.getResponseCode());
            try(InputStream in=http.getInputStream(); FileOutputStream out=new FileOutputStream(tmp.toFile())){
                stream(in,out,size,hash,progress);
                out.getFD().sync();
            }
            Files.move(tmp,file.toPath(),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
            return id+"  ·  Клиент загружен  ·  SHA-1";
        } finally {
            http.disconnect();
            Files.deleteIfExists(tmp);
        }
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
