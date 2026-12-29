package com.godot.game;

import com.android.apksig.ApkSigner;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.PrivateKey;
import java.security.cert.Certificate;
import java.security.cert.X509Certificate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;
import java.util.zip.ZipOutputStream;

/**
 * On-device APK builder: repackages a prebuilt Godot template APK into a
 * finished, signed Gyro game without AAPT2 or a Gradle round-trip.
 *
 * <p>Pipeline (each stage returns "" on success or
 * {@code "ERR_<STAGE>|<CODE>|<message>"} which GyroBuildDialog parses and shows):
 * <ol>
 *   <li>{@link #validate} — preflight: paths, package name format, keystore
 *       loadability, icon decodability, output directory;</li>
 *   <li>{@link #compile} — icon/splash WebP overrides + first manifest and
 *       resources.arsc patch, staged into the work dir;</li>
 *   <li>{@link #link} — final manifest patch (version/permissions) and zip
 *       assembly of the unsigned APK;</li>
 *   <li>{@link #sign} — apksig v2 signature with the user keystore.</li>
 * </ol>
 *
 * <p>{@link #buildApk} is the legacy all-in-one entry kept for older callers;
 * it simply runs the four stages in order.
 *
 * <p>All binary formats (Android binary XML, resources.arsc, zip alignment)
 * are handled by hand below — see the region comments for the wire layouts.
 */
public class ApkBuilderHelper {

    /** Package name baked into the template APK; string-pool rewrites key off it. */
    private static final String OLD_PKG = "com.ffsonDev.GyroEngine";
    /** Application label baked into the template APK. */
    private static final String OLD_LABEL = "Gyro Engine";
    private static final String ANDROID_NS = "http://schemas.android.com/apk/res/android";

    // Stage 1: validate

    /**
     * Preflight checks. Deliberately exhaustive: every failure mode of the
     * later stages (missing template, bad package, unloadable keystore,
     * undecodable icon) is reported here with a machine-readable code so the
     * UI can localize it.
     *
     * @return "" when everything is ready, otherwise an ERR_VALIDATE payload.
     */
    public static String validate(
            String templatePath, String outputPath,
            String pkg, String label, String versionName, int versionCode,
            String ksPath, String ksAlias, String ksPass, String keyPass,
            String iconPath, String splashPath) {
        try {
            if (templatePath == null || templatePath.isEmpty())
                return "ERR_VALIDATE|TEMPLATE_MISSING|Template path is empty";
            File tpl = new File(templatePath);
            if (!tpl.exists())
                return "ERR_VALIDATE|TEMPLATE_NOT_FOUND|Template file not found: " + templatePath;
            // A real APK is always far bigger; guards against a truncated download.
            if (tpl.length() < 1000)
                return "ERR_VALIDATE|TEMPLATE_CORRUPT|Template file is too small (" + tpl.length() + " bytes)";
            if (pkg == null || pkg.isEmpty())
                return "ERR_VALIDATE|PKG_EMPTY|Package name is empty";
            // Java package rules, lowercase-only (Play requirement for new apps).
            if (!pkg.matches("^[a-z][a-z0-9_]*(\\.[a-z][a-z0-9_]*)+$"))
                return "ERR_VALIDATE|PKG_INVALID|Package name format invalid: " + pkg;
            if (label == null || label.isEmpty())
                return "ERR_VALIDATE|LABEL_EMPTY|App name is empty";
            if (versionName == null || versionName.isEmpty())
                return "ERR_VALIDATE|VNAME_EMPTY|Version name is empty";
            if (versionCode < 1)
                return "ERR_VALIDATE|VCODE_INVALID|Version code must be >= 1";
            if (ksPath == null || ksPath.isEmpty())
                return "ERR_VALIDATE|KS_PATH_EMPTY|Keystore path is empty";
            File ksFile = new File(ksPath);
            if (!ksFile.exists())
                return "ERR_VALIDATE|KS_NOT_FOUND|Keystore file not found: " + ksPath;
            if (ksAlias == null || ksAlias.isEmpty())
                return "ERR_VALIDATE|KS_ALIAS_EMPTY|Keystore alias is empty";
            if (ksPass == null || ksPass.isEmpty())
                return "ERR_VALIDATE|KS_PASS_EMPTY|Keystore password is empty";
            // Probe-load the keystore: type is unknown, so try the three formats
            // Android tooling produces. Failing here beats failing mid-sign.
            try {
                KeyStore ks = null;
                String lastErr = "";
                for (String type : new String[]{"PKCS12", "JKS", "BKS"}) {
                    try {
                        KeyStore c = KeyStore.getInstance(type);
                        InputStream fis = new FileInputStream(ksPath);
                        c.load(fis, ksPass.toCharArray());
                        fis.close();
                        ks = c;
                        break;
                    } catch (Exception e) {
                        lastErr = type + ": " + e.getMessage();
                    }
                }
                if (ks == null)
                    return "ERR_VALIDATE|KS_LOAD_FAILED|Cannot load keystore: " + lastErr;
                // Key password falls back to the store password (common single-pass setups).
                PrivateKey key = (PrivateKey) ks.getKey(ksAlias, keyPass != null && !keyPass.isEmpty() ? keyPass.toCharArray() : ksPass.toCharArray());
                if (key == null)
                    return "ERR_VALIDATE|KS_ALIAS_NOT_FOUND|Alias '" + ksAlias + "' not found in keystore";
                Certificate cert = ks.getCertificate(ksAlias);
                if (cert == null)
                    return "ERR_VALIDATE|KS_CERT_MISSING|No certificate for alias '" + ksAlias + "'";
            } catch (Exception e) {
                return "ERR_VALIDATE|KS_ERROR|Keystore validation failed: " + e.getMessage();
            }
            // Decode the icon now: a corrupt PNG would otherwise surface as a
            // cryptic failure deep inside the arsc scan.
            if (iconPath != null && !iconPath.isEmpty()) {
                File iconFile = new File(iconPath);
                if (!iconFile.exists())
                    return "ERR_VALIDATE|ICON_NOT_FOUND|Icon file not found: " + iconPath;
                Bitmap testIcon = BitmapFactory.decodeFile(iconPath);
                if (testIcon == null)
                    return "ERR_VALIDATE|ICON_DECODE_FAILED|Cannot decode icon (not a valid image): " + iconPath;
                testIcon.recycle();
            }
            if (splashPath != null && !splashPath.isEmpty()) {
                File splashFile = new File(splashPath);
                if (!splashFile.exists())
                    return "ERR_VALIDATE|SPLASH_NOT_FOUND|Splash image not found: " + splashPath;
            }
            File outFile = new File(outputPath);
            File outDir = outFile.getParentFile();
            if (outDir != null && !outDir.exists() && !outDir.mkdirs())
                return "ERR_VALIDATE|OUTPUT_DIR_FAILED|Cannot create output directory: " + outDir.getAbsolutePath();
            return "";
        } catch (Throwable e) {
            return "ERR_VALIDATE|UNEXPECTED|Validation crashed: " + e.getClass().getSimpleName() + ": " + e.getMessage();
        }
    }

   

    // Stage 2: compile

    /**
     * Produces the staged artifacts in {@code workDir}:
     * {@code _manifest.bin}, {@code _resources.bin} and (when icon/splash are
     * present) the WebP override files plus {@code _overrides.txt}.
     *
     * <p>Note on permissions: this first manifest pass runs with an EMPTY
     * allow-list, which strips every uses-permission node from the template.
     * The real whitelist is injected later by {@link #link}, so the template's
     * placeholder permissions can never leak into a build.
     */
    public static String compile(
            String templatePath, String workDir,
            String pkg, String label,
            String iconPath, String splashPath) {
        try {
            File work = new File(workDir);
            if (!work.exists()) work.mkdirs();
            boolean hasIcon = iconPath != null && !iconPath.isEmpty() && new File(iconPath).exists();
            boolean hasSplash = splashPath != null && !splashPath.isEmpty() && new File(splashPath).exists();
            Bitmap source = null;
            Bitmap splashSource = null;
            if (hasIcon) {
                source = BitmapFactory.decodeFile(iconPath);
                if (source == null)
                    return "ERR_COMPILE|ICON_DECODE|Failed to decode icon: " + iconPath;
            }
            if (hasSplash) {
                splashSource = BitmapFactory.decodeFile(splashPath);
                if (splashSource == null)
                    return "ERR_COMPILE|SPLASH_DECODE|Failed to decode splash: " + splashPath;
            }
            if (hasIcon || hasSplash) {
                byte[] templateArsc = loadTemplateResources(new File(templatePath));
                if (templateArsc == null)
                    return "ERR_COMPILE|NO_ARSC|Template has no resources.arsc";
                // Walks the arsc and replaces every launcher/splash bitmap entry
                // with a density-scaled WebP rendered from the user image.
                Map<String, byte[]> overrides = buildIconAndSplashOverrides(
                        templateArsc, source, splashSource, hasIcon, hasSplash);
                if (source != null) source.recycle();
                if (splashSource != null) splashSource.recycle();
                if (overrides.isEmpty())
                    return "ERR_COMPILE|NO_OVERRIDES|No icon resources found in template";
                // Overrides ride as files because link() may run after a restart
                // of the build dialog; the txt manifest lists their zip paths.
                for (Map.Entry<String, byte[]> entry : overrides.entrySet()) {
                    File outFile = new File(work, entry.getKey().replace('/', '_'));
                    FileOutputStream fos = new FileOutputStream(outFile);
                    fos.write(entry.getValue());
                    fos.close();
                }
                StringBuilder sb = new StringBuilder();
                for (String key : overrides.keySet()) sb.append(key).append("\n");
                File manifestFile = new File(work, "_overrides.txt");
                FileOutputStream mfos = new FileOutputStream(manifestFile);
                mfos.write(sb.toString().getBytes(StandardCharsets.UTF_8));
                mfos.close();
            }
            // First manifest pass: identity only (version/permissions come at link).
            byte[] manifest = patchManifest(
                    loadTemplateManifest(new File(templatePath)),
                    pkg, label, null, 1, new String[0]);
            if (manifest == null)
                return "ERR_COMPILE|MANIFEST_FAILED|Failed to compile manifest";
            File mf = new File(work, "_manifest.bin");
            FileOutputStream mfos = new FileOutputStream(mf);
            mfos.write(manifest);
            mfos.close();
            byte[] resources = patchResources(
                    loadTemplateResources(new File(templatePath)), pkg, label);
            if (resources == null)
                return "ERR_COMPILE|RESOURCES_FAILED|Failed to compile resources";
            File rf = new File(work, "_resources.bin");
            FileOutputStream rfos = new FileOutputStream(rf);
            rfos.write(resources);
            rfos.close();
            return "";
        } catch (Throwable e) {
            return "ERR_COMPILE|UNEXPECTED|Compilation crashed: " + e.getClass().getSimpleName() + ": " + e.getMessage();
        }
    }

   

    // Stage 3: link

    /**
     * Assembles the unsigned APK: re-patches the staged manifest with the
     * final versionCode/versionName/permissions, reloads the icon overrides
     * and rebuilds the zip from the template (see {@link #assembleZip}).
     */
    public static String link(
            String templatePath, String workDir, String outputPath,
            String pkg, String label, String versionName, int versionCode,
            String[] permissions, String projectJson,
            String[] assetPaths, String[] assetNames) {
        try {
            File work = new File(workDir);
            byte[] manifest = readFileBytes(new File(work, "_manifest.bin"));
            byte[] resources = readFileBytes(new File(work, "_resources.bin"));
            if (manifest == null) return "ERR_LINK|NO_MANIFEST|Compiled manifest not found";
            if (resources == null) return "ERR_LINK|NO_RESOURCES|Compiled resources not found";
            // Second manifest pass: real version and the permission whitelist.
            manifest = patchManifest(manifest, pkg, label, versionName, versionCode, permissions);
            Map<String, byte[]> overrides = new LinkedHashMap<>();
            File overridesFile = new File(work, "_overrides.txt");
            if (overridesFile.exists()) {
                String content = new String(readFileBytes(overridesFile), StandardCharsets.UTF_8);
                for (String line : content.split("\n")) {
                    line = line.trim();
                    if (line.isEmpty()) continue;
                    File dataFile = new File(work, line.replace('/', '_'));
                    if (dataFile.exists()) {
                        overrides.put(line, readFileBytes(dataFile));
                    }
                }
            }
            File unsigned = new File(outputPath + ".unsigned");
            String err = assembleZip(new File(templatePath), unsigned, manifest, resources,
                    projectJson, assetPaths, assetNames, overrides);
            if (err != null) {
                unsigned.delete();
                return "ERR_LINK|ASSEMBLE_FAILED|" + err;
            }
            return "";
        } catch (Throwable e) {
            return "ERR_LINK|UNEXPECTED|Linking crashed: " + e.getClass().getSimpleName() + ": " + e.getMessage();
        }
    }

   

    // Stage 4: sign

    /**
     * Signs {@code outputPath + ".unsigned"} into {@code outputPath} with
     * apksig. V2-only signing: minSdk is 29, where v1 (JAR) signatures are no
     * longer required and v3 is only needed for key rotation.
     */
    public static String sign(
            String outputPath,
            String ksPath, String ksAlias, String ksPass, String keyPass) {
        try {
            File unsigned = new File(outputPath + ".unsigned");
            File signed = new File(outputPath);
            if (!unsigned.exists())
                return "ERR_SIGN|NO_INPUT|Unsigned APK not found: " + unsigned.getAbsolutePath();
            // Same PKCS12/JKS/BKS probe as validate(); the store may have been
            // moved between stages, so re-check instead of trusting stage 1.
            KeyStore ks = null;
            String lastErr = "";
            for (String type : new String[]{"PKCS12", "JKS", "BKS"}) {
                try {
                    KeyStore c = KeyStore.getInstance(type);
                    InputStream fis = new FileInputStream(ksPath);
                    c.load(fis, ksPass.toCharArray());
                    fis.close();
                    ks = c;
                    break;
                } catch (Exception e) {
                    lastErr = type + ": " + e.getMessage();
                }
            }
            if (ks == null)
                return "ERR_SIGN|KS_LOAD|Cannot load keystore: " + lastErr;
            char[] kp = (keyPass != null && !keyPass.isEmpty()) ? keyPass.toCharArray() : ksPass.toCharArray();
            PrivateKey key;
            try {
                key = (PrivateKey) ks.getKey(ksAlias, kp);
            } catch (Exception e) {
                return "ERR_SIGN|KEY_EXTRACT|Cannot extract key for alias '" + ksAlias + "': " + e.getMessage();
            }
            if (key == null)
                return "ERR_SIGN|ALIAS_NOT_FOUND|Alias '" + ksAlias + "' not found in keystore";
            Certificate cert = ks.getCertificate(ksAlias);
            if (cert == null)
                return "ERR_SIGN|NO_CERT|No certificate for alias '" + ksAlias + "'";
            try {
                ApkSigner.SignerConfig cfg = new ApkSigner.SignerConfig.Builder(
                        "GYRO", key, Collections.singletonList((X509Certificate) cert)).build();
                ApkSigner signer = new ApkSigner.Builder(Collections.singletonList(cfg))
                        .setInputApk(unsigned)
                        .setOutputApk(signed)
                        // Matches the template's minSdk; v2 covers 24.., we ship 29+.
                        .setMinSdkVersion(29)
                        .setV1SigningEnabled(false)
                        .setV2SigningEnabled(true)
                        .setV3SigningEnabled(false)
                        .build();
                signer.sign();
            } catch (Exception e) {
                signed.delete();
                return "ERR_SIGN|SIGNING_FAILED|APK signing failed: " + e.getMessage();
            }
            unsigned.delete();
            if (!signed.exists() || signed.length() == 0)
                return "ERR_SIGN|EMPTY_OUTPUT|Signed APK is empty or missing";
            return "";
        } catch (Throwable e) {
            return "ERR_SIGN|UNEXPECTED|Signing crashed: " + e.getClass().getSimpleName() + ": " + e.getMessage();
        }
    }

   

    // Legacy entry point

    /**
     * One-call build (validate → compile → link → sign). Kept for backwards
     * compatibility; new callers should drive the stages separately so the UI
     * can report progress per stage.
     */
    public static String buildApk(
            String templatePath, String outputPath,
            String pkg, String label, String versionName, int versionCode,
            String[] permissions, String projectJson,
            String[] assetPaths, String[] assetNames,
            String ksPath, String ksAlias, String ksPass, String keyPass,
            String iconPath, String splashPath) {
        String workDir = outputPath + ".work";
        File workDirFile = new File(workDir);
        if (!workDirFile.exists() && !workDirFile.mkdirs()) {
            return "Failed to create work directory.";
        }
        try {
            String err = validate(templatePath, outputPath, pkg, label, versionName, versionCode,
                    ksPath, ksAlias, ksPass, keyPass, iconPath, splashPath);
            if (!err.isEmpty()) return err;
            err = compile(templatePath, workDir, pkg, label, iconPath, splashPath);
            if (!err.isEmpty()) return err;
            err = link(templatePath, workDir, outputPath, pkg, label, versionName, versionCode,
                    permissions, projectJson, assetPaths, assetNames);
            if (!err.isEmpty()) return err;
            err = sign(outputPath, ksPath, ksAlias, ksPass, keyPass);
            return err;
        } catch (Exception e) {
            return "Internal build error: " + e.getMessage();
        } finally {
            cleanup(workDir);
        }
    }

   

    // File helpers

    private static final byte[] ZIP_MAGIC = {0x50, 0x4B, 0x03, 0x04};

    private static void cleanup(String workDir) {
        File work = new File(workDir);
        if (work.exists()) deleteRecursively(work);
    }

    private static void deleteRecursively(File file) {
        if (file.isDirectory()) {
            File[] children = file.listFiles();
            if (children != null) for (File child : children) deleteRecursively(child);
        }
        file.delete();
    }

    private static byte[] readFileBytes(File f) {
        if (!f.exists()) return null;
        try (FileInputStream fis = new FileInputStream(f)) {
            return readStream(fis);
        } catch (Exception e) {
            return null;
        }
    }

   

    // Binary XML string pool codec

    /**
     * Parsed view of a ResStringPool chunk (binary XML and arsc both use it).
     * Keeps the decoded strings plus the raw style blob, which is copied
     * through untouched (we never edit styles).
     */
    private static final class StringPool {
        int headerSize, stringCount, styleCount, flags, stringsStart, stylesStart, chunkSize;
        boolean utf8;
        int[] stringOffsets;
        int[] styleOffsets;
        List<String> strings = new ArrayList<>();
        byte[] styleData = new byte[0];
    }

    /**
     * Decodes a string pool at {@code off}. Supports both UTF-8 and UTF-16
     * length prefixes (high-bit continuation form) and tolerates truncated
     * entries by substituting empty strings rather than throwing.
     */
    private static StringPool parsePool(byte[] d, int off) {
        StringPool sp = new StringPool();
        sp.headerSize = ru16(d, off + 2);
        sp.chunkSize = ru32(d, off + 4);
        sp.stringCount = ru32(d, off + 8);
        sp.styleCount = ru32(d, off + 12);
        sp.flags = ru32(d, off + 16);
        sp.stringsStart = ru32(d, off + 20);
        sp.stylesStart = ru32(d, off + 24);
        sp.utf8 = (sp.flags & 0x100) != 0;
        sp.stringOffsets = new int[sp.stringCount];
        for (int i = 0; i < sp.stringCount; i++)
            sp.stringOffsets[i] = ru32(d, off + sp.headerSize + i * 4);
        sp.styleOffsets = new int[sp.styleCount];
        for (int i = 0; i < sp.styleCount; i++)
            sp.styleOffsets[i] = ru32(d, off + sp.headerSize + sp.stringCount * 4 + i * 4);
        int base = off + sp.stringsStart;
        for (int i = 0; i < sp.stringCount; i++) {
            int p = base + sp.stringOffsets[i];
            if (p < 0 || p >= d.length) { sp.strings.add(""); continue; }
            if (sp.utf8) {
                // UTF-8: char count then byte count, each 1 or 2 bytes.
                int cc = d[p] & 0xFF;
                p += (cc & 0x80) != 0 ? 2 : 1;
                if (p >= d.length) { sp.strings.add(""); continue; }
                int bc = d[p] & 0xFF;
                if ((bc & 0x80) != 0) { bc = ((bc & 0x7F) << 8) | (d[p + 1] & 0xFF); p += 2; } else p += 1;
                if (p + bc > d.length) { sp.strings.add(""); continue; }
                sp.strings.add(new String(d, p, bc, StandardCharsets.UTF_8));
            } else {
                // UTF-16: char count in u16 (or u32 with the 0x8000 marker).
                int cc = ru16(d, p); p += 2;
                if ((cc & 0x8000) != 0) { cc = ((cc & 0x7FFF) << 16) | ru16(d, p); p += 2; }
                if (p + cc * 2 > d.length) { sp.strings.add(""); continue; }
                sp.strings.add(new String(d, p, cc * 2, StandardCharsets.UTF_16LE));
            }
        }
        // Styles are preserved verbatim; their offsets stay valid because the
        // style blob is appended right after the rebuilt string data.
        if (sp.styleCount > 0 && sp.stylesStart > 0) {
            int s0 = off + sp.stylesStart;
            int s1 = off + sp.chunkSize;
            if (s1 > s0 && s1 <= d.length) {
                sp.styleData = new byte[s1 - s0];
                System.arraycopy(d, s0, sp.styleData, 0, s1 - s0);
            }
        }
        return sp;
    }

    /**
     * Re-encodes a pool after string edits. Offsets and chunk size are
     * recomputed; the chunk-size field is patched at the very end because the
     * total is only known after serialization.
     */
    private static byte[] buildPool(StringPool sp) {
        ByteArrayOutputStream sd = new ByteArrayOutputStream();
        ByteArrayOutputStream so = new ByteArrayOutputStream();
        for (String s : sp.strings) {
            u32(so, sd.size());
            if (sp.utf8) {
                byte[] sb = s.getBytes(StandardCharsets.UTF_8);
                int cc = s.length();
                if (cc > 0x7F) { sd.write(0x80 | ((cc >> 8) & 0x7F)); sd.write(cc & 0xFF); } else sd.write(cc);
                int bc = sb.length;
                if (bc > 0x7F) { sd.write(0x80 | ((bc >> 8) & 0x7F)); sd.write(bc & 0xFF); } else sd.write(bc);
                sd.write(sb, 0, sb.length);
                sd.write(0);
            } else {
                byte[] sb = s.getBytes(StandardCharsets.UTF_16LE);
                int cc = sb.length / 2;
                if (cc > 0x7FFF) { u16(sd, 0x8000 | (cc >> 16)); u16(sd, cc & 0xFFFF); } else u16(sd, cc);
                sd.write(sb, 0, sb.length);
                u16(sd, 0);
            }
        }
        while ((sd.size() & 3) != 0) sd.write(0);
        int stringsStartNew = sp.headerSize + 4 * sp.stringCount + 4 * sp.styleCount;
        int stylesStartNew = (sp.styleCount > 0) ? stringsStartNew + sd.size() : 0;
        ByteArrayOutputStream pool = new ByteArrayOutputStream();
        u16(pool, 0x0001); u16(pool, sp.headerSize); u32(pool, 0);
        u32(pool, sp.stringCount); u32(pool, sp.styleCount); u32(pool, sp.flags);
        u32(pool, stringsStartNew); u32(pool, stylesStartNew);
        pool.write(so.toByteArray(), 0, so.size());
        for (int v : sp.styleOffsets) u32(pool, v);
        pool.write(sd.toByteArray(), 0, sd.size());
        if (sp.styleData.length > 0) pool.write(sp.styleData, 0, sp.styleData.length);
        while ((pool.size() & 3) != 0) pool.write(0);
        byte[] pb = pool.toByteArray();
        w32(pb, 4, pb.length);
        return pb;
    }

    private static String safeGet(List<String> list, int idx) {
        if (idx < 0 || idx >= list.size()) return null;
        return list.get(idx);
    }

   

    // Binary manifest patching

    /**
     * Rewrites a compiled AndroidManifest.xml in place:
     * <ul>
     *   <li>string pool: OLD_PKG (and its {@code OLD_PKG.*} subpackages) and
     *       OLD_LABEL are replaced by the target identity;</li>
     *   <li>versionCode attributes (type 0x10 INT_DEC) get {@code vcode};</li>
     *   <li>versionName attributes (type 0x03 STRING) are repointed at the
     *       (added if missing) version string;</li>
     *   <li>uses-permission nodes not in {@code allowedPerms} are cut out as
     *       start/end tag pairs;</li>
     *   <li>missing allowed permissions are injected as new nodes just before
     *       the final end-element (i.e. still inside {@code <manifest>}).</li>
     * </ul>
     * Node chunk types: 0x0102 = start element, 0x0103 = end element.
     * The outer XML chunk size is recomputed; inner nodes are walked
     * sequentially, so pair removal/injection keeps the document consistent.
     */
    private static byte[] patchManifest(byte[] ax, String pkg, String label, String vname,
                                         int vcode, String[] allowedPerms) {
        try {
            StringPool sp = parsePool(ax, 8);
            for (int i = 0; i < sp.strings.size(); i++) {
                String s = sp.strings.get(i);
                if (s.equals(OLD_PKG)) sp.strings.set(i, pkg);
                else if (s.startsWith(OLD_PKG + ".")) sp.strings.set(i, pkg + s.substring(OLD_PKG.length()));
                else if (s.equals(OLD_LABEL)) sp.strings.set(i, label);
            }
            int idxVersionName = sp.strings.indexOf("versionName");
            int vnameIdx = -1;
            if (vname != null && !vname.isEmpty()) {
                vnameIdx = sp.strings.indexOf(vname);
                if (vnameIdx < 0) {
                    vnameIdx = sp.strings.size();
                    sp.strings.add(vname);
                }
            }
            int oldPoolSize = sp.chunkSize;
            // Everything after the pool is the node stream ("tail").
            byte[] tail = new byte[ax.length - (8 + oldPoolSize)];
            System.arraycopy(ax, 8 + oldPoolSize, tail, 0, tail.length);
            Set<String> allowed = new HashSet<>();
            if (allowedPerms != null)
                for (String p : allowedPerms)
                    if (p != null && !p.isEmpty()) allowed.add(p);
            int idxName = sp.strings.indexOf("name");
            int idxUsesPerm = sp.strings.indexOf("uses-permission");
            int idxVersionCode = sp.strings.indexOf("versionCode");
            List<int[]> skip = new ArrayList<>();
            List<String> existingPerms = new ArrayList<>();
            int removeStart = -1;
            String curPerm = "";
            int pos = 0;
            while (pos + 8 <= tail.length) {
                int t = ru16(tail, pos);
                int sz = ru32(tail, pos + 4);
                if (sz < 8 || pos + sz > tail.length) break;
                if (t == 0x0102) {
                    int nameIdx = ru32(tail, pos + 20);
                    int attrStart = ru16(tail, pos + 24);
                    int attrSize = ru16(tail, pos + 26);
                    int attrCount = ru16(tail, pos + 28);
                    if (attrSize < 20) attrSize = 20;
                    int attrBase = pos + 16 + attrStart;
                    removeStart = -1;
                    if (nameIdx == idxUsesPerm && idxUsesPerm >= 0) {
                        // Read the permission name to decide keep-or-cut.
                        for (int i = 0; i < attrCount; i++) {
                            int b = attrBase + i * attrSize;
                            if (b + 20 > tail.length) break;
                            int aName = ru32(tail, b + 4);
                            int aType = tail[b + 15] & 0xFF;
                            int aData = ru32(tail, b + 16);
                            if (aName == idxName && aType == 0x03) {
                                String sv = safeGet(sp.strings, aData);
                                if (sv != null) { curPerm = sv; existingPerms.add(sv); }
                            }
                        }
                        if (!allowed.contains(curPerm)) removeStart = pos;
                    }
                    for (int i = 0; i < attrCount; i++) {
                        int b = attrBase + i * attrSize;
                        if (b + 20 > tail.length) break;
                        int aName = ru32(tail, b + 4);
                        int aType = tail[b + 15] & 0xFF;
                        if (aName == idxVersionCode && aType == 0x10) {
                            w32(tail, b + 16, vcode);
                        }
                        if (aName == idxVersionName && aType == 0x03 && vnameIdx >= 0) {
                            // Both the raw-value index and the typed value point
                            // at the string pool for STRING attributes.
                            w32(tail, b + 8, vnameIdx);
                            w32(tail, b + 16, vnameIdx);
                        }
                    }
                } else if (t == 0x0103) {
                    // End of a cut start-tag: drop the whole pair range.
                    if (removeStart >= 0) {
                        skip.add(new int[]{removeStart, pos + sz});
                        removeStart = -1;
                    }
                }
                pos += sz;
            }
            byte[] newTail;
            if (skip.isEmpty()) {
                newTail = tail;
            } else {
                ByteArrayOutputStream tb = new ByteArrayOutputStream();
                int prev = 0;
                for (int[] r : skip) {
                    tb.write(tail, prev, r[0] - prev);
                    prev = r[1];
                }
                tb.write(tail, prev, tail.length - prev);
                newTail = tb.toByteArray();
            }
            List<String> permsToAdd = new ArrayList<>();
            for (String p : allowed)
                if (!existingPerms.contains(p)) permsToAdd.add(p);
            int idxNs = sp.strings.indexOf(ANDROID_NS);
            if (idxNs < 0) { idxNs = sp.strings.size(); sp.strings.add(ANDROID_NS); }
            if (idxUsesPerm < 0) { idxUsesPerm = sp.strings.size(); sp.strings.add("uses-permission"); }
            if (idxName < 0) { idxName = sp.strings.size(); sp.strings.add("name"); }
            Map<String, Integer> permIdx = new LinkedHashMap<>();
            for (String p : permsToAdd) {
                int ix = sp.strings.indexOf(p);
                if (ix < 0) { ix = sp.strings.size(); sp.strings.add(p); }
                permIdx.put(p, ix);
            }
            sp.stringCount = sp.strings.size();
            byte[] newPool = buildPool(sp);
            // Hand-built start/end element chunks for each new permission.
            ByteArrayOutputStream inj = new ByteArrayOutputStream();
            for (String p : permsToAdd) {
                int pi = permIdx.get(p);
                u16(inj, 0x0102); u16(inj, 16); u32(inj, 56);
                u32(inj, 1); u32(inj, 0xFFFFFFFF);
                u32(inj, idxNs); u32(inj, idxUsesPerm);
                u16(inj, 20); u16(inj, 20); u16(inj, 1);
                u16(inj, 0); u16(inj, 0); u16(inj, 0);
                u32(inj, idxNs); u32(inj, idxName); u32(inj, pi);
                u16(inj, 8); u8(inj, 0); u8(inj, 0x03); u32(inj, pi);
                u16(inj, 0x0103); u16(inj, 16); u32(inj, 24);
                u32(inj, 1); u32(inj, 0xFFFFFFFF);
                u32(inj, idxNs); u32(inj, idxUsesPerm);
            }
            if (inj.size() > 0) {
                // Insert before the LAST end-element (= </manifest>), so the new
                // nodes land inside the manifest element after all children.
                int lastEnd = -1;
                int p2 = 0;
                while (p2 + 8 <= newTail.length) {
                    int t = ru16(newTail, p2);
                    int sz = ru32(newTail, p2 + 4);
                    if (sz < 8 || p2 + sz > newTail.length) break;
                    if (t == 0x0103) lastEnd = p2;
                    p2 += sz;
                }
                if (lastEnd >= 0) {
                    ByteArrayOutputStream tb = new ByteArrayOutputStream();
                    tb.write(newTail, 0, lastEnd);
                    tb.write(inj.toByteArray(), 0, inj.size());
                    tb.write(newTail, lastEnd, newTail.length - lastEnd);
                    newTail = tb.toByteArray();
                }
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            u16(out, 0x0003); u16(out, 8);
            u32(out, 8 + newPool.length + newTail.length);
            out.write(newPool, 0, newPool.length);
            out.write(newTail, 0, newTail.length);
            return out.toByteArray();
        } catch (Exception e) { return null; }
    }

   

    // resources.arsc patching

    /**
     * Rewrites resources.arsc: label/package strings in the global pool and
     * the UTF-16 package name field of the ResTable_package chunk (type
     * 0x0200, name at offset 12, 128 UTF-16 chars = 256 bytes).
     * The file-level chunk size at offset 4 is patched at the end.
     */
    private static byte[] patchResources(byte[] arsc, String pkg, String label) {
        if (arsc == null) return null;
        try {
            StringPool sp = parsePool(arsc, 12);
            for (int i = 0; i < sp.strings.size(); i++) {
                String s = sp.strings.get(i);
                if (s.equals(OLD_LABEL)) sp.strings.set(i, label);
                else if (s.equals(OLD_PKG)) sp.strings.set(i, pkg);
            }
            byte[] newPool = buildPool(sp);
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            out.write(arsc, 0, 12);
            out.write(newPool, 0, newPool.length);
            int restOff = 12 + sp.chunkSize;
            out.write(arsc, restOff, arsc.length - restOff);
            byte[] res = out.toByteArray();
            int total = res.length;
            res[4] = (byte) (total & 0xFF); res[5] = (byte) ((total >> 8) & 0xFF);
            res[6] = (byte) ((total >> 16) & 0xFF); res[7] = (byte) ((total >> 24) & 0xFF);
            int off = 12 + newPool.length;
            while (off + 8 <= res.length) {
                int t = ru16(res, off);
                int sz = ru32(res, off + 4);
                if (sz < 8 || off + sz > res.length) break;
                if (t == 0x0200) {
                    byte[] nb = pkg.getBytes(StandardCharsets.UTF_16LE);
                    for (int i = 0; i < 256; i++) res[off + 12 + i] = 0;
                    System.arraycopy(nb, 0, res, off + 12, Math.min(nb.length, 254));
                    break;
                }
                off += sz;
            }
            return res;
        } catch (Exception e) { return null; }
    }

   

    // Icon & splash overrides

    /**
     * Finds every launcher/splash bitmap entry in the arsc and produces WebP
     * replacements keyed by their zip path (e.g. {@code res/mipmap-xxxhdpi/icon.png}).
     * The icon background colour is sampled from the source corner pixel so
     * adaptive-icon backgrounds match the artwork.
     */
    private static Map<String, byte[]> buildIconAndSplashOverrides(byte[] arsc, Bitmap iconSource,
            Bitmap splashSource, boolean hasIcon, boolean hasSplash) {
        Map<String, byte[]> out = new LinkedHashMap<>();
        if (arsc == null) return out;
        StringPool sp = parsePool(arsc, 12);
        if (hasIcon && iconSource != null) {
            int corner = iconSource.getPixel(0, 0);
            int bgColor = (Color.alpha(corner) < 128) ? 0xFF000000 : (corner | 0xFF000000);
            int off = 12 + sp.chunkSize;
            while (off + 8 <= arsc.length) {
                int t = ru16(arsc, off);
                int sz = ru32(arsc, off + 4);
                if (sz < 8 || off + sz > arsc.length) break;
                if (t == 0x0200) {
                    scanPackage(arsc, off, sp, iconSource, bgColor, out, true, false);
                }
                off += sz;
            }
        }
        if (hasSplash && splashSource != null) {
            int off = 12 + sp.chunkSize;
            while (off + 8 <= arsc.length) {
                int t = ru16(arsc, off);
                int sz = ru32(arsc, off + 4);
                if (sz < 8 || off + sz > arsc.length) break;
                if (t == 0x0200) {
                    scanPackage(arsc, off, sp, splashSource, 0, out, false, true);
                }
                off += sz;
            }
        }
        return out;
    }

    /**
     * Walks one ResTable_package: resolves its type/key string pools, picks
     * the mipmap/drawable (icon) or drawable (splash) type ids, then scans the
     * default-configuration type chunks.
     */
    private static void scanPackage(byte[] arsc, int pkg, StringPool sp, Bitmap source,
                                     int bgColor, Map<String, byte[]> out, boolean isIcon, boolean isSplash) {
        int chunkSize = ru32(arsc, pkg + 4);
        int headerSize = ru16(arsc, pkg + 2);
        int typeStringsOff = ru32(arsc, pkg + 268);
        int keyStringsOff = ru32(arsc, pkg + 276);
        if (typeStringsOff <= 0 || keyStringsOff <= 0) return;
        if (pkg + typeStringsOff + 8 > arsc.length || pkg + keyStringsOff + 8 > arsc.length) return;
        StringPool types = parsePool(arsc, pkg + typeStringsOff);
        StringPool keys = parsePool(arsc, pkg + keyStringsOff);
        List<Integer> targetTypes = new ArrayList<>();
        for (int i = 0; i < types.strings.size(); i++) {
            String typeName = types.strings.get(i);
            if (isIcon && ("mipmap".equals(typeName) || "drawable".equals(typeName))) {
                targetTypes.add(i + 1);
            } else if (isSplash && "drawable".equals(typeName)) {
                targetTypes.add(i + 1);
            }
        }
        if (targetTypes.isEmpty()) return;
        int p = pkg + headerSize;
        int end = pkg + chunkSize;
        while (p + 8 <= end && p + 8 <= arsc.length) {
            int t = ru16(arsc, p);
            int sz = ru32(arsc, p + 4);
            if (sz < 8 || p + sz > arsc.length) break;
            int typeId = arsc[p + 8] & 0xFF;
            // 0x0201 = ResTable_type; config byte 0 == default configuration only,
            // so locale/night variants keep the template artwork.
            if (t == 0x0201 && targetTypes.contains(typeId) && (arsc[p + 9] & 0xFF) == 0) {
                scanType(arsc, p, sp, keys, source, bgColor, out, isIcon, isSplash);
            }
            p += sz;
        }
    }

    /**
     * Scans one ResTable_type chunk and replaces matching entries:
     * icon / ic_launcher, icon_background / ic_launcher_background,
     * icon_foreground / ic_launcher_foreground, splash_icon /
     * splash_branding_image. Only simple STRING values are touched (complex
     * maps and non-string values are skipped).
     */
    private static void scanType(byte[] arsc, int p, StringPool sp, StringPool keys,
                                  Bitmap source, int bgColor, Map<String, byte[]> out, boolean isIcon, boolean isSplash) {
        int headerSize = ru16(arsc, p + 2);
        int entryCount = ru32(arsc, p + 12);
        int entriesStart = ru32(arsc, p + 16);
        int density = ru16(arsc, p + 34);
        if (density == 0) density = 480;
        int idxBase = p + headerSize;
        int entBase = p + entriesStart;
        for (int i = 0; i < entryCount; i++) {
            int o = ru32(arsc, idxBase + i * 4);
            if (o == 0xFFFFFFFF) continue;
            int e = entBase + o;
            if (e + 16 > arsc.length) continue;
            int flags = ru16(arsc, e + 2);
            int key = ru32(arsc, e + 4);
            if ((flags & 0x0001) != 0) continue;          // FLAG_COMPLEX: map, not a file ref
            if ((arsc[e + 11] & 0xFF) != 0x03) continue;   // Res_value dataType must be STRING
            String path = safeGet(sp.strings, ru32(arsc, e + 12));
            String name = safeGet(keys.strings, key);
            if (path == null || name == null || path.endsWith(".xml")) continue;
            if (isIcon) {
                if (name.equals("icon") || name.equals("ic_launcher")) {
                    out.put(path, webp(scale(source, iconSize(density))));
                } else if (name.equals("icon_background") || name.equals("ic_launcher_background")) {
                    out.put(path, webp(solid(bgColor, 432)));
                } else if (name.equals("icon_foreground") || name.equals("ic_launcher_foreground")) {
                    // Foreground artwork occupies the inner 66% safe zone.
                    out.put(path, webp(centered(source, 432)));
                }
            } else if (isSplash) {
                if (name.equals("splash_icon") || name.equals("splash_branding_image")) {
                    int s = densitySplashSize(density);
                    out.put(path, webp(scale(source, s)));
                }
            }
        }
    }

    /** Android splash drawable sizes per density bucket (dp → px at 108dp). */
    private static int densitySplashSize(int d) {
        if (d >= 480) return 432;
        if (d >= 320) return 288;
        if (d >= 240) return 216;
        if (d >= 160) return 144;
        return 108;
    }

    /** Launcher icon sizes per density bucket (48dp → px). */
    private static int iconSize(int d) {
        if (d >= 480) return 192;
        if (d >= 320) return 144;
        if (d >= 240) return 96;
        if (d >= 160) return 72;
        return 48;
    }

    private static byte[] webp(Bitmap b) {
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        b.compress(Bitmap.CompressFormat.WEBP, 90, bos);
        return bos.toByteArray();
    }

    private static Bitmap scale(Bitmap src, int size) {
        return Bitmap.createScaledBitmap(src, size, size, true);
    }

    private static Bitmap solid(int color, int size) {
        Bitmap out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
        out.eraseColor(color);
        return out;
    }

    private static Bitmap centered(Bitmap src, int size) {
        Bitmap out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(out);
        int inner = (int) (size * 0.66);
        int off = (size - inner) / 2;
        c.drawBitmap(scale(src, inner), off, off, null);
        return out;
    }

   

    // Zip assembly

    /**
     * Rebuilds the APK zip from the template:
     * <ul>
     *   <li>patched manifest and resources.arsc are STORED and 4-byte aligned
     *       (aapt2/Android requirement for these two);</li>
     *   <li>{@code lib/*.so} stay STORED and get 16384-byte alignment so the
     *       loader can mmap them directly (16K page devices);</li>
     *   <li>everything else is DEFLATED;</li>
     *   <li>META-INF/ is dropped entirely — it holds the template signature,
     *       which must not survive re-signing;</li>
     *   <li>project JSON and the game assets are injected under
     *       {@code assets/gyro_data/...}.</li>
     * </ul>
     *
     * @return null on success, otherwise an error message.
     */
    private static String assembleZip(File template, File out, byte[] manifest, byte[] resources,
        String projectJson, String[] assetPaths, String[] assetNames,
        Map<String, byte[]> overrides) throws Exception {
        CountingOutputStream counter = new CountingOutputStream(new FileOutputStream(out));
        ZipOutputStream zos = new ZipOutputStream(counter);
        Map<String, byte[]> inject = new LinkedHashMap<>();
        inject.put("AndroidManifest.xml", manifest);
        if (resources != null) inject.put("resources.arsc", resources);
        inject.put("assets/gyro_data/project.json", projectJson.getBytes(StandardCharsets.UTF_8));
        if (overrides != null) {
            for (Map.Entry<String, byte[]> e : overrides.entrySet()) {
                inject.put(e.getKey(), e.getValue());
            }
        }
        for (int i = 0; i < assetNames.length; i++)
            inject.put(assetNames[i], readFile(new File(assetPaths[i])));
        putStoredAligned(zos, counter, "AndroidManifest.xml", manifest, crc32(manifest), 4);
        for (Map.Entry<String, byte[]> e : inject.entrySet()) {
            String n = e.getKey();
            if (n.equals("AndroidManifest.xml")) continue;
            if (n.equals("resources.arsc")) {
                putStoredAligned(zos, counter, n, e.getValue(), crc32(e.getValue()), 4);
            } else {
                putDeflated(zos, n, e.getValue());
            }
        }
        ZipFile zf = new ZipFile(template);
        var en = zf.entries();
        while (en.hasMoreElements()) {
            ZipEntry ze = en.nextElement();
            String name = ze.getName();
            if (name.startsWith("META-INF/") || inject.containsKey(name)) continue;
            byte[] data = readStream(zf.getInputStream(ze));
            if (ze.getMethod() == ZipEntry.STORED) {
                putStoredAligned(zos, counter, name, data, ze.getCrc(),
                        name.startsWith("lib/") ? 16384 : 4);
            } else {
                putDeflated(zos, name, data);
            }
        }
        zf.close();
        zos.close();
        return null;
    }

    private static void putDeflated(ZipOutputStream zos, String name, byte[] data) throws Exception {
        ZipEntry ze = new ZipEntry(name);
        ze.setMethod(ZipEntry.DEFLATED);
        ze.setSize(data.length);
        ze.setCrc(crc32(data));
        zos.putNextEntry(ze);
        zos.write(data);
        zos.closeEntry();
    }

    /**
     * Writes a STORED entry padded to {@code align} bytes. The padding lives
     * in the zip "extra" field, so the local header size grows and the data
     * offset lands on the alignment boundary; the byte count is known only
     * through [CountingOutputStream].
     */
    private static void putStoredAligned(ZipOutputStream zos, CountingOutputStream counter,
                                          String name, byte[] data, long crc, int align) throws Exception {
        ZipEntry ze = new ZipEntry(name);
        ze.setMethod(ZipEntry.STORED);
        ze.setSize(data.length);
        ze.setCrc(crc);
        byte[] nameB = name.getBytes(StandardCharsets.UTF_8);
        long base = counter.count + 30 + nameB.length;
        int pad = (int) ((align - (base % align)) % align);
        if (pad > 0) ze.setExtra(new byte[pad]);
        zos.putNextEntry(ze);
        zos.write(data);
        zos.closeEntry();
    }

    private static long crc32(byte[] data) {
        java.util.zip.CRC32 c = new java.util.zip.CRC32();
        c.update(data);
        return c.getValue();
    }

    /** Stream wrapper counting bytes written — needed for alignment math. */
    private static class CountingOutputStream extends OutputStream {
        final OutputStream inner; long count = 0;
        CountingOutputStream(OutputStream o) { inner = o; }
        public void write(int b) throws java.io.IOException { inner.write(b); count++; }
        public void write(byte[] b, int off, int len) throws java.io.IOException { inner.write(b, off, len); count += len; }
        public void flush() throws java.io.IOException { inner.flush(); }
        public void close() throws java.io.IOException { inner.close(); }
    }

   

    // IO & template access

    private static byte[] readFile(File f) throws Exception {
        FileInputStream fis = new FileInputStream(f);
        byte[] r = readStream(fis);
        fis.close();
        return r;
    }

    private static byte[] readStream(InputStream in) throws Exception {
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        byte[] buf = new byte[262144];
        int r;
        while ((r = in.read(buf)) > 0) bos.write(buf, 0, r);
        in.close();
        return bos.toByteArray();
    }

    private static byte[] loadTemplateManifest(File templateApk) throws Exception {
        ZipFile zf = new ZipFile(templateApk);
        try {
            ZipEntry e = zf.getEntry("AndroidManifest.xml");
            if (e == null) throw new Exception("template has no AndroidManifest.xml");
            return readStream(zf.getInputStream(e));
        } finally { zf.close(); }
    }

    private static byte[] loadTemplateResources(File templateApk) throws Exception {
        ZipFile zf = new ZipFile(templateApk);
        try {
            ZipEntry e = zf.getEntry("resources.arsc");
            if (e == null) return null;
            return readStream(zf.getInputStream(e));
        } finally { zf.close(); }
    }

   

    // Little-endian primitives

    private static int ru16(byte[] b, int p) { return (b[p] & 0xFF) | ((b[p + 1] & 0xFF) << 8); }
    private static int ru32(byte[] b, int p) { return ru16(b, p) | (ru16(b, p + 2) << 16); }
    private static void w32(byte[] b, int p, int v) {
        b[p] = (byte) (v & 0xFF); b[p + 1] = (byte) ((v >> 8) & 0xFF);
        b[p + 2] = (byte) ((v >> 16) & 0xFF); b[p + 3] = (byte) ((v >> 24) & 0xFF);
    }
    private static void u8(ByteArrayOutputStream b, int v) { b.write(v & 0xFF); }
    private static void u16(ByteArrayOutputStream b, int v) { b.write(v & 0xFF); b.write((v >> 8) & 0xFF); }
    private static void u32(ByteArrayOutputStream b, int v) {
        b.write(v & 0xFF); b.write((v >> 8) & 0xFF);
        b.write((v >> 16) & 0xFF); b.write((v >> 24) & 0xFF);
    }

   
}
