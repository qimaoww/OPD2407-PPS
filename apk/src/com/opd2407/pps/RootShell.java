package com.opd2407.pps;

import android.content.Context;
import android.content.res.AssetManager;
import android.net.LocalSocket;
import android.net.LocalSocketAddress;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;

public final class RootShell {
    public static final String WORK_DIR = "/data/adb/opd2407_pps";
    public static final String KSU_MOD_DIR = "/data/adb/modules/opd2407_pps";
    public static final String KO_NAME = "opd2407_pps_cpa.ko";
    public static final String PAYLOAD_STAMP = "120";
    public static final String DAEMON_SOCKET = "opd2407_pps_ctl";
    public static final int ERR_ROOT_DENIED = -13;

    private static final Set<String> ALLOWED_ACTIONS = new HashSet<>(Arrays.asList(
            "status", "apply", "disable", "set_boost", "set_autoboot", "logs"
    ));

    private static volatile boolean payloadSynced = false;

    public static final class Result {
        public final int code;
        public final String stdout;
        public final String stderr;
        public final boolean viaDaemon;

        public Result(int code, String stdout, String stderr) {
            this(code, stdout, stderr, false);
        }

        public Result(int code, String stdout, String stderr, boolean viaDaemon) {
            this.code = code;
            this.stdout = stdout == null ? "" : stdout;
            this.stderr = stderr == null ? "" : stderr;
            this.viaDaemon = viaDaemon;
        }
    }

    private RootShell() {}

    public static boolean isDaemonReachable() {
        try (LocalSocket sock = new LocalSocket()) {
            sock.connect(new LocalSocketAddress(DAEMON_SOCKET, LocalSocketAddress.Namespace.ABSTRACT));
            return true;
        } catch (IOException e) {
            return false;
        }
    }

    private static String readAsciiLine(InputStream in) throws IOException {
        ByteArrayOutputStream bos = new ByteArrayOutputStream(32);
        int b;
        while ((b = in.read()) != -1) {
            if (b == '\n') break;
            if (b != '\r') {
                bos.write(b);
                if (bos.size() > 64) {
                    throw new IOException("Header line too long");
                }
            }
        }
        if (b == -1 && bos.size() == 0) {
            return null;
        }
        return new String(bos.toByteArray(), StandardCharsets.US_ASCII);
    }

    private static byte[] readExactBytes(InputStream in, int len) throws IOException {
        byte[] data = new byte[len];
        int off = 0;
        while (off < len) {
            int n = in.read(data, off, len - off);
            if (n <= 0) {
                throw new IOException("Unexpected EOF from daemon");
            }
            off += n;
        }
        return data;
    }

    /**
     * Rootless KSU linkage via abstract Unix domain socket ("\0opd2407_pps_ctl").
     * Returns null when the KSU module daemon is unavailable so callers can fall back to su.
     */
    private static Result callDaemon(String action, String cleanArg, int timeoutMs) {
        try (LocalSocket sock = new LocalSocket()) {
            sock.connect(new LocalSocketAddress(DAEMON_SOCKET, LocalSocketAddress.Namespace.ABSTRACT));
            sock.setSoTimeout(timeoutMs);

            String cmdLine = cleanArg.isEmpty() ? (action + "\n") : (action + " " + cleanArg + "\n");
            OutputStream out = sock.getOutputStream();
            out.write(cmdLine.getBytes(StandardCharsets.US_ASCII));
            out.flush();

            BufferedInputStream in = new BufferedInputStream(sock.getInputStream(), 4096);
            String rcLine = readAsciiLine(in);
            if (rcLine == null || !rcLine.startsWith("RC:")) {
                return null;
            }
            int rc = Integer.parseInt(rcLine.substring(3).trim());

            String outHdr = readAsciiLine(in);
            if (outHdr == null || !outHdr.startsWith("OUT:")) {
                return null;
            }
            int outLen = Integer.parseInt(outHdr.substring(4).trim());
            if (outLen < 0 || outLen > 131072) {
                return null;
            }
            byte[] outBytes = readExactBytes(in, outLen);

            String errHdr = readAsciiLine(in);
            if (errHdr == null || !errHdr.startsWith("ERR:")) {
                return null;
            }
            int errLen = Integer.parseInt(errHdr.substring(4).trim());
            if (errLen < 0 || errLen > 32768) {
                return null;
            }
            byte[] errBytes = readExactBytes(in, errLen);

            String outStr = new String(outBytes, StandardCharsets.UTF_8);
            String errStr = new String(errBytes, StandardCharsets.UTF_8);

            // Module disabled or peer auth failed -> allow caller to fall back cleanly
            if (rc == 126 && "MODULE_DISABLED".equals(errStr.trim())) {
                return null;
            }
            if (rc == 13 && "UNAUTHORIZED".equals(errStr.trim())) {
                return null;
            }
            return new Result(rc, outStr, errStr, true);
        } catch (IOException | NumberFormatException e) {
            return null;
        }
    }

    public static Result execSu(String command, long timeoutMs) {
        Process proc = null;
        try {
            ProcessBuilder pb = new ProcessBuilder("su", "-c", command);
            proc = pb.start();

            final InputStream outStream = proc.getInputStream();
            final InputStream errStream = proc.getErrorStream();
            final StringBuilder outBuf = new StringBuilder();
            final StringBuilder errBuf = new StringBuilder();

            Thread tOut = new Thread(() -> outBuf.append(readAll(outStream)));
            Thread tErr = new Thread(() -> errBuf.append(readAll(errStream)));
            tOut.start();
            tErr.start();

            boolean finished;
            if (timeoutMs > 0) {
                finished = proc.waitFor(timeoutMs, TimeUnit.MILLISECONDS);
            } else {
                proc.waitFor();
                finished = true;
            }

            if (!finished) {
                proc.destroyForcibly();
                return new Result(-124, outBuf.toString(), "执行超时");
            }

            tOut.join(2000);
            tErr.join(2000);
            return new Result(proc.exitValue(), outBuf.toString(), errBuf.toString());
        } catch (IOException e) {
            return new Result(ERR_ROOT_DENIED, "", "刷入 KSU 模块可免 Root 联动；单独使用请在 KernelSU / Magisk 授权 Root");
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            if (proc != null) proc.destroyForcibly();
            return new Result(-1, "", "执行被中断");
        }
    }

    private static String readAll(InputStream in) {
        try (InputStream s = in; ByteArrayOutputStream bos = new ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = s.read(buf)) != -1) {
                bos.write(buf, 0, n);
            }
            return new String(bos.toByteArray(), StandardCharsets.UTF_8);
        } catch (IOException e) {
            return "";
        }
    }

    private static void copyAsset(AssetManager am, String assetPath, File dst) throws IOException {
        File parent = dst.getParentFile();
        if (parent != null && !parent.exists()) {
            parent.mkdirs();
        }
        try (InputStream in = am.open(assetPath);
             FileOutputStream out = new FileOutputStream(dst)) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) != -1) {
                out.write(buf, 0, n);
            }
        }
    }

    public static synchronized Result ensureReady(Context ctx, boolean force) {
        if (payloadSynced && !force) {
            return new Result(0, "ok", "");
        }

        // Fast root + mode check in one su call
        String probeCmd =
                "if [ \"$(id -u)\" != \"0\" ]; then exit 13; fi; " +
                "if [ -x '" + KSU_MOD_DIR + "/ctl.sh' ] && [ ! -f '" + KSU_MOD_DIR + "/disable' ] && [ ! -f '" + KSU_MOD_DIR + "/remove' ]; then " +
                "  echo KSU_LINKED; exit 0; " +
                "fi; " +
                "if [ -x '" + WORK_DIR + "/ctl.sh' ] && [ \"$(cat '" + WORK_DIR + "/.apk_ver' 2>/dev/null)\" = '" + PAYLOAD_STAMP + "' ]; then " +
                "  echo STANDALONE_OK; exit 0; " +
                "fi; " +
                "echo NEED_SYNC";
        Result probe = execSu(probeCmd, 6000);
        if (probe.code != 0) {
            payloadSynced = false;
            return new Result(ERR_ROOT_DENIED, "", "刷入 KSU 模块可免 Root 联动；单独使用请在 KernelSU / Magisk 授权 Root");
        }

        String state = probe.stdout.trim();
        if (!force && ("KSU_LINKED".equals(state) || "STANDALONE_OK".equals(state))) {
            payloadSynced = true;
            return new Result(0, state, "");
        }

        try {
            AssetManager am = ctx.getAssets();
            File stageDir = new File(ctx.getFilesDir(), "payload");
            File ctlFile = new File(stageDir, "ctl.sh");
            File shaFile = new File(stageDir, "ko.sha256");
            File koStageRoot = new File(stageDir, "ko");

            copyAsset(am, "payload/ctl.sh", ctlFile);
            copyAsset(am, "payload/ko.sha256", shaFile);

            String[] kvers = am.list("payload/ko");
            if (kvers == null || kvers.length == 0) {
                return new Result(-2, "", "安装包内未找到内核模块");
            }
            for (String kv : kvers) {
                if (kv == null || kv.isEmpty() || kv.contains("..")) continue;
                File koFile = new File(new File(koStageRoot, kv), KO_NAME);
                copyAsset(am, "payload/ko/" + kv + "/" + KO_NAME, koFile);
            }

            String cmd =
                    "mkdir -p '" + WORK_DIR + "/ko' && " +
                    "cp -f '" + ctlFile.getAbsolutePath() + "' '" + WORK_DIR + "/ctl.sh' && " +
                    "cp -f '" + shaFile.getAbsolutePath() + "' '" + WORK_DIR + "/ko.sha256' && " +
                    "cp -rf '" + koStageRoot.getAbsolutePath() + "/.' '" + WORK_DIR + "/ko/' && " +
                    "printf '%s\\n' '" + PAYLOAD_STAMP + "' > '" + WORK_DIR + "/.apk_ver' && " +
                    "chmod 755 '" + WORK_DIR + "' '" + WORK_DIR + "/ko' '" + WORK_DIR + "/ctl.sh' && " +
                    "chmod 644 '" + WORK_DIR + "/ko.sha256' '" + WORK_DIR + "/.apk_ver' && " +
                    "find '" + WORK_DIR + "/ko' -type d -exec chmod 755 {} + && " +
                    "find '" + WORK_DIR + "/ko' -type f -exec chmod 644 {} +";

            Result syncRes = execSu(cmd, 15000);
            if (syncRes.code != 0) {
                return new Result(syncRes.code, syncRes.stdout,
                        syncRes.stderr.isEmpty() ? "初始化 Root 运行目录失败" : syncRes.stderr);
            }
            payloadSynced = true;
            return new Result(0, "synced", "");
        } catch (IOException e) {
            return new Result(-2, "", "释放内置模块失败: " + e.getMessage());
        }
    }

    public static Result callCtl(Context ctx, String action, String arg) {
        if (action == null || !ALLOWED_ACTIONS.contains(action)) {
            return new Result(-22, "", "不支持的操作");
        }
        String cleanArg = arg == null ? "" : arg.trim();
        if (!cleanArg.isEmpty() && !cleanArg.matches("^[0-9]{1,3}$")) {
            return new Result(-22, "", "参数格式无效");
        }

        long timeout = ("apply".equals(action) || "disable".equals(action) || "set_boost".equals(action)) ? 15000 : 10000;

        // 1. Primary path: Rootless KSU module linkage via LocalSocket daemon
        Result daemonRes = callDaemon(action, cleanArg, (int) timeout);
        if (daemonRes != null) {
            return daemonRes;
        }

        // 2. Fallback path: Standalone Root mode via su
        Result init = ensureReady(ctx, false);
        if (init.code != 0) {
            return init;
        }

        String argsSuffix = cleanArg.isEmpty() ? "" : " " + cleanArg;
        String cmd =
                "if [ -x '" + KSU_MOD_DIR + "/ctl.sh' ] && [ ! -f '" + KSU_MOD_DIR + "/disable' ] && [ ! -f '" + KSU_MOD_DIR + "/remove' ]; then " +
                "  /system/bin/sh '" + KSU_MOD_DIR + "/ctl.sh' " + action + argsSuffix + "; " +
                "else " +
                "  /system/bin/sh '" + WORK_DIR + "/ctl.sh' " + action + argsSuffix + "; " +
                "fi";

        Result res = execSu(cmd, timeout);

        if (res.code == 127 || (res.code != 0 && res.stderr.contains("No such file"))) {
            payloadSynced = false;
            Result reinit = ensureReady(ctx, true);
            if (reinit.code == 0) {
                res = execSu(cmd, timeout);
            }
        }
        return res;
    }

    public static Map<String, String> parseKv(String text) {
        Map<String, String> map = new HashMap<>();
        if (text == null) return map;
        String[] lines = text.split("\\r?\\n");
        for (String line : lines) {
            int i = line.indexOf('=');
            if (i > 0) {
                map.put(line.substring(0, i).trim(), line.substring(i + 1).trim());
            }
        }
        return map;
    }
}
