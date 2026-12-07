let cbSeq = 0;

function nextCb(prefix) {
  cbSeq += 1;
  return `__opd2407_${prefix}_${Date.now()}_${cbSeq}`;
}

export function hasKsu() {
  return typeof window !== "undefined" && typeof window.ksu !== "undefined" && typeof window.ksu.exec === "function";
}

function runExec(command, options, timeoutMs) {
  if (!hasKsu()) {
    return Promise.reject(new Error("当前不在 KernelSU WebUI 环境中运行"));
  }
  return new Promise((resolve, reject) => {
    const cb = nextCb("exec");
    let timer = null;
    window[cb] = (errno, stdout, stderr) => {
      if (timer !== null) clearTimeout(timer);
      delete window[cb];
      const code =
        typeof errno === "number" || (typeof errno === "string" && /^-?\d+$/.test(errno))
          ? Number(errno)
          : -1;
      resolve({ errno: code, stdout: stdout || "", stderr: stderr || "" });
    };
    if (timeoutMs > 0) {
      timer = setTimeout(() => {
        window[cb] = () => {
          delete window[cb];
        };
        setTimeout(() => {
          delete window[cb];
        }, 60000);
        reject(new Error("读取超时，请点击刷新重试"));
      }, timeoutMs);
    }
    try {
      window.ksu.exec(command, JSON.stringify(options || {}), cb);
    } catch (err) {
      if (timer !== null) clearTimeout(timer);
      delete window[cb];
      reject(err);
    }
  });
}

export function execRead(command, timeoutMs = 8000) {
  return runExec(command, {}, timeoutMs);
}

export function execAction(command) {
  return runExec(command, {}, 0);
}

export function toast(msg) {
  try {
    if (typeof window !== "undefined" && window.ksu && typeof window.ksu.toast === "function") {
      window.ksu.toast(String(msg));
    }
  } catch (_) {}
}
