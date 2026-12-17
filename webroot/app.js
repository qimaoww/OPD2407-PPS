import { execAction, execRead, hasKsu, toast } from "./ksu.js";

const CTL = "/data/adb/modules/opd2407_pps/ctl.sh";

const el = {
  statusChip: document.getElementById("statusChip"),
  statusText: document.getElementById("statusText"),
  protoChip: document.getElementById("protoChip"),
  protoText: document.getElementById("protoText"),
  toastBar: document.getElementById("toastBar"),
  powerVal: document.getElementById("powerVal"),
  powerVi: document.getElementById("powerVi"),
  barFg: document.getElementById("barFg"),
  battSoc: document.getElementById("battSoc"),
  battTemp: document.getElementById("battTemp"),
  battVolt: document.getElementById("battVolt"),
  battCurr: document.getElementById("battCurr"),
  footInfo: document.getElementById("footInfo"),
  footMode: document.getElementById("footMode"),
  wattVal: document.getElementById("wattVal"),
  wattSlider: document.getElementById("wattSlider"),
  applyBtn: document.getElementById("applyBtn"),
  disableBtn: document.getElementById("disableBtn"),
  boostToggle: document.getElementById("boostToggle"),
  autoBootToggle: document.getElementById("autoBootToggle"),
  refreshBtn: document.getElementById("refreshBtn"),
  copyBtn: document.getElementById("copyBtn"),
  logOutput: document.getElementById("logOutput"),
  segs: Array.from(document.querySelectorAll(".seg")),
};

let busy = false;
let touched = false;
let pollId = null;

function setNotice(type, text) {
  if (!text) {
    el.toastBar.className = "toast-bar";
    el.toastBar.textContent = "";
    return;
  }
  el.toastBar.className = `toast-bar show ${type}`;
  el.toastBar.textContent = text;
}

function setBusy(v) {
  busy = v;
  el.applyBtn.disabled = v;
  el.disableBtn.disabled = v;
  el.boostToggle.disabled = v;
  el.autoBootToggle.disabled = v;
  el.segs.forEach((b) => { b.disabled = v; });
}

function parseKv(text) {
  const out = {};
  for (const line of String(text || "").split(/\r?\n/)) {
    const i = line.indexOf("=");
    if (i > 0) out[line.slice(0, i).trim()] = line.slice(i + 1).trim();
  }
  return out;
}

function num(v) {
  if (v === undefined || v === null || v === "") return NaN;
  const n = Number(v);
  return Number.isFinite(n) ? n : NaN;
}

function syncWatt(w) {
  el.wattVal.textContent = `${w} W`;
  el.wattSlider.value = String(w);
  el.segs.forEach((b) => b.classList.toggle("active", Number(b.dataset.watt) === w));
}

function render(d) {
  const loaded = d.loaded === "1";
  const koOk = d.ko_supported === "1";
  const fuseTripped = d.fuse_tripped === "1";
  const boostOn = d.boost === "1";
  const boostLive = d.boost_active === "1" || d.boost_param === "1";
  const activeW = num(d.active_w);
  const configW = num(d.config_w);

  if (!koOk) {
    el.statusChip.className = "chip err";
    el.statusText.textContent = "内核不匹配";
    el.applyBtn.disabled = true;
    setNotice("err", `当前内核 (${d.kver || "?"}) 无匹配 .ko`);
  } else if (loaded) {
    el.statusChip.className = "chip ok";
    const wLabel = Number.isFinite(activeW) ? activeW : configW;
    el.statusText.textContent = boostLive ? `PPS · ${wLabel}W · 加速` : `PPS · ${wLabel}W`;
    el.applyBtn.disabled = busy;
  } else {
    el.statusChip.className = "chip warn";
    el.statusText.textContent = "原厂";
    el.applyBtn.disabled = busy;
  }

  if (koOk && fuseTripped) {
    setNotice("warn", "上次开机自启异常已自动熔断，重新开启自启可恢复");
  }

  if (!touched && Number.isFinite(configW) && configW >= 18 && configW <= 55) {
    syncWatt(configW);
  }

  el.boostToggle.checked = boostOn;
  el.autoBootToggle.checked = d.auto_start !== "0";

  const rUsbV = num(d.usb_v);
  const rUsbI = num(d.usb_i);
  const usbV = Number.isFinite(rUsbV) ? (rUsbV > 100000 ? rUsbV / 1e6 : rUsbV / 1e3) : NaN;
  const usbA = Number.isFinite(rUsbI) ? (Math.abs(rUsbI) > 20000 ? rUsbI / 1e6 : rUsbI / 1e3) : NaN;
  const pW = Number.isFinite(usbV) && Number.isFinite(usbA) ? Math.abs(usbV * usbA) : NaN;

  if (Number.isFinite(pW)) {
    el.powerVal.textContent = pW.toFixed(1);
    el.powerVi.textContent = `${usbV.toFixed(2)}V · ${usbA.toFixed(2)}A`;
    el.barFg.style.width = `${Math.max(0, Math.min(100, (pW / 55) * 100)).toFixed(1)}%`;
  } else {
    el.powerVal.textContent = "--";
    el.powerVi.textContent = "--V · --A";
    el.barFg.style.width = "0%";
  }

  const ppsIng = d.ppschg_ing === "1";
  el.protoText.textContent = d.usb_proto || "--";
  el.protoChip.className = ppsIng ? "chip crimson" : "chip";

  const rBattV = num(d.batt_v);
  const battV = Number.isFinite(rBattV) ? (rBattV > 20000 ? rBattV / 1e6 : rBattV / 1e3) : NaN;
  const rBattI = num(d.batt_i);
  const battMa = Number.isFinite(rBattI) ? (Math.abs(rBattI) > 50000 ? rBattI / 1e3 : rBattI) : NaN;
  const t10 = num(d.temp_x10);

  el.battSoc.textContent = d.soc ? `${d.soc}%` : "--";
  el.battTemp.textContent = Number.isFinite(t10) ? `${(t10 / 10).toFixed(1)} °C` : "--";
  el.battVolt.textContent = Number.isFinite(battV) ? `${battV.toFixed(3)} V` : "--";
  el.battCurr.textContent = Number.isFinite(battMa)
    ? `${battMa < 0 ? "+" : "-"}${(Math.abs(battMa) / 1000).toFixed(2)} A`
    : "--";

  const shortKver = (d.kver || "").split("-")[0];
  el.footInfo.textContent = `${d.model || "OPD2407"}${shortKver ? " · " + shortKver : ""}`;
  if (el.footMode) {
    el.footMode.textContent = d.run_mode === "ksu_linked" ? "KSU 联动 · 熔断保护" : "零刷分区 · 熔断保护";
  }
}

async function fetchStatus(silent = false) {
  if (!hasKsu()) {
    el.statusChip.className = "chip warn";
    el.statusText.textContent = "预览";
    return;
  }
  try {
    const res = await execRead(`sh ${CTL} status`);
    if (res.errno !== 0) throw new Error(res.stderr.trim() || `rc=${res.errno}`);
    const data = parseKv(res.stdout);
    render(data);
    if (!silent && data.ko_supported === "1" && data.fuse_tripped !== "1") setNotice("", "");
  } catch (e) {
    if (!silent) setNotice("err", e.message);
  }
}

async function fetchLogs() {
  if (!hasKsu()) return;
  try {
    const res = await execRead(`sh ${CTL} logs`, 10000);
    el.logOutput.textContent = (res.stdout || res.stderr || "--").trim();
    el.logOutput.scrollTop = el.logOutput.scrollHeight;
  } catch (e) {
    el.logOutput.textContent = e.message;
  }
}

async function mutate(cmd, fallbackOk) {
  if (busy) return;
  setBusy(true);
  try {
    const res = await execAction(cmd);
    const out = (res.stdout || "").trim();
    const err = (res.stderr || "").trim();
    if (res.errno === 0) {
      const msg = out || fallbackOk;
      setNotice("ok", msg);
      toast(msg);
      touched = false;
    } else {
      const msg = err || out || `失败 (rc=${res.errno})`;
      setNotice("err", msg);
      toast(msg);
    }
  } catch (e) {
    setNotice("err", e.message);
  } finally {
    setBusy(false);
    await fetchStatus(true);
    await fetchLogs();
  }
}

el.segs.forEach((b) => {
  b.addEventListener("click", () => {
    touched = true;
    syncWatt(Number(b.dataset.watt));
  });
});

el.wattSlider.addEventListener("input", () => {
  touched = true;
  syncWatt(Number(el.wattSlider.value));
});

el.applyBtn.addEventListener("click", () => {
  const w = Number(el.wattSlider.value);
  mutate(`sh ${CTL} apply ${w}`, `已生效 ${w}W`);
});

el.disableBtn.addEventListener("click", () => {
  mutate(`sh ${CTL} disable`, "已还原原厂");
});

el.boostToggle.addEventListener("change", () => {
  const v = el.boostToggle.checked ? 1 : 0;
  mutate(`sh ${CTL} set_boost ${v}`, v ? "已开启充电加速" : "已关闭充电加速");
});

el.autoBootToggle.addEventListener("change", () => {
  const v = el.autoBootToggle.checked ? 1 : 0;
  mutate(`sh ${CTL} set_autoboot ${v}`, v ? "已开启自启" : "已关闭自启");
});

el.refreshBtn.addEventListener("click", () => {
  fetchStatus(false);
  fetchLogs();
});

el.copyBtn.addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(el.logOutput.textContent || "");
    toast("已复制");
  } catch (_) {}
});

function startPoll() {
  if (pollId) clearInterval(pollId);
  if (!hasKsu()) return;
  pollId = setInterval(() => {
    if (!busy && !document.hidden) fetchStatus(true);
  }, 2500);
}

fetchStatus(false);
fetchLogs();
startPoll();
