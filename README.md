# OPD2407-PPS

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行固件的 **零刷分区运行时 PPS 快充与安全充电加速 KernelSU 模块**。

> **核心特点：全程不修改 `dtbo`、`lk`、`vendor_boot` 或任何系统分区，无变砖风险；自带四层开机防砖熔断保护，卸载/关闭模块或重启即 100% 恢复原厂状态。**
>
> **原生控制端 APP 已统一迁移至通用控制端 [OnePPS](https://github.com/qimaoww/OnePPS)**（已移除旧版平板专属 APK）：刷入本模块后，安装 OnePPS **无需授予 Root 权限** 即可免 Root 联动管理。

---

## v1.3.0 特性一览

1. **新增 ColorOS 17（Android 17）适配**
   - 适配 `OPD2407_17.0.1.201 (CN01)` 内核 `6.1.172-android14-11-o-gf87ad508a2ff`，覆盖 ColorOS 15 / 16 / 17 全系 **13 个内核 / 15 个官方正式版 ROM**。
   - 针对 ColorOS 17 `struct votable` 结构变更（`check_list: 0x330 → 0x550`，`check_lock: 0x340 → 0x560`）完成按内核参数化适配，确保加载与 `rmmod` 卸载完全安全。
2. **原生控制端切换为通用版 [OnePPS](https://github.com/qimaoww/OnePPS)（免 Root 联动）**
   - 移除旧版平板专属 APK，模块内置仅 ~8 KB 的静态零依赖 ARM64 守护进程 `bin/onepps_ctld` 与桥接脚本 `bin/onepps_bridge.sh`，监听抽象 Unix Socket `\0onepps_ctl`。
   - 通过内核 `SO_PEERCRED` 实时核验调用方为 `io.github.qimaoww.onepps`（及 root），严格校验 8 条命令白名单，模块禁用/卸载时自动拒绝；安装 OnePPS 后**无需给 APP 授权 Root**即可联动控制全部功能（含 UFCS 开关与开机保持）。
   - 同时保留 KernelSU 管理器内置 WebUI，不装 APP 也可直接管理。
3. **零刷分区 18–55W PPS 快充 + 安全充电加速**
   - 轻量内核模块 `opd2407_pps_cpa.ko` 仅在进桌面后修改内存中的 `struct oplus_cpa` 协议表（`PPS → UFCS → VOOC → PD → QC → BC1.2`），完整保留原厂 67W SUPERVOOC、33W UFCS 与 18W PD。
   - 充电加速支持一键开启 **`COOL_DOWN = 0`** + **`PPS_CURR` 放行 `LED_ON_VOTER`**（亮屏不降流），动态锚定 `oplus_is_vooc_project` 并逐项校验 kCFI 哈希，保留全部硬件过压与高温保护。
4. **四层开机自启防砖熔断保护**
   - 延迟至进桌面且驱动就绪后再等 15 秒加载；
   - `uname -r` + `.ko` SHA-256 双重精确校验，OTA 未适配内核自动安全跳过；
   - `insmod` 前写入 `boot_pending` 并 `sync` 落盘，稳定运行 20 秒后清除，异常重启下次开机自动熔断关闭自启；
   - 安全模式兜底跳过。

---

## 已适配系统与内核版本（共 13 个内核 / 15 个正式版 ROM）

全部 13 个内核均已从官方正式版 ROM 的 `vendor_boot` 反汇编核实 `struct oplus_cpa`、`struct votable` 布局、协议表步长、投票函数偏移、符号 CRC 与 kCFI 哈希：

| 系统版本（CN01） | 内核版本（`uname -r`） | `oplus_cpa` / `votable` 布局 |
|---|---|---|
| ColorOS 15 `15.0.0.402 (A.29)` / `15.0.0.404 (A.31)` | `6.1.75-android14-11-o-ge5d82ccdfe1a` | `0x378` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.601 (A.32)` / `15.0.0.602 (A.33)` | `6.1.75-android14-11-o-gb7517652b2f1` | `0x380` / stride `0x0c` / `prio=0x2b8` / `vot=0x330` |
| ColorOS 15 `15.0.0.801 (A.36)` | `6.1.75-android14-11-o-g9818fd88d6d9` | `0x378` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1001 (A.37)` | `6.1.128-android14-11-o-gb8923bb89f89` | `0x380` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1201 (A.38)` | `6.1.128-android14-11-o-g163599eeb21c` | `0x380` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1351 (A.39)` | `6.1.128-android14-11-o-g024c24b34f5e` | `0x380` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1601 (A.40)` | `6.1.128-android14-11-o-g415ded6ed906` | `0x380` / stride `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 16 `16.0.2.400 (C.16)` | `6.1.134-android14-11-o-g1b711a429d91` | `0x4f0` / stride `0x10` / `prio=0x32c` / `vot=0x330` |
| ColorOS 16 `16.0.3.501 (C.18)` | `6.1.134-android14-11-o-gd252f36df142` | `0x548` / stride `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.700 (C.19)` | `6.1.134-android14-11-o-g64347b9905bc` | `0x548` / stride `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.1001 (C.21)` | `6.1.157-android14-11-o-gc86e8a5e6d02` | `0x548` / stride `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.1301 (C.22)` | `6.1.157-android14-11-o-ga55e23467c6c` | `0x510` / stride `0x10` / `prio=0x32c` / `vot=0x330` |
| ColorOS 17 `17.0.1.201` | `6.1.172-android14-11-o-gf87ad508a2ff` | `0x510` / stride `0x10` / `prio=0x32c` / `vot=0x550` |

> 机型：OnePlus Pad / OPD2407（`OP615AL1` / `k6897v1_64` / MT6897）。

---

## 安装与使用

1. 从本仓库 [Releases](https://github.com/qimaoww/OPD2407-PPS/releases) 下载 `OPD2407-PPS-v1.3.0.zip`，在 **KernelSU 管理器 → 模块 → 安装** 中刷入并重启。
2. **推荐使用通用控制端 [OnePPS](https://github.com/qimaoww/OnePPS/releases)**：
   - 安装 OnePPS APK，**无需授予 Root 权限**，打开即自动通过 `\0onepps_ctl` 免 Root 联动控制（支持功率滑块、充电加速、UFCS 开关、实时功率曲线与历史记录）。
   - 如不装 APP，也可直接在 KernelSU 管理器点击本模块的 **打开（WebUI）** 进行控制。

> 切换功率上限或还原原厂时，如当前正处于快充握手状态，建议先拔掉快充线再操作。

---

## 卸载与恢复

- 在 KernelSU 管理器中卸载或禁用本模块即可，`uninstall.sh` 会立即停止 `onepps_ctld` 并 `rmmod opd2407_pps_cpa` 还原内存；重启后 100% 恢复原厂状态，无需刷写任何分区。

---

## 从源码复现编译

前置依赖：Windows 下的 LLVM（`clang` / `ld.lld` / `llvm-objdump` / `llvm-readobj` / `llvm-strip`）与 Python 3。

```powershell
# 1. 批量编译全部 13 个内核的 ARM64 .ko 并执行离线 ELF/kCFI/x18/重定位全项校验
.\src\build_all.ps1

# 2. 编译静态零依赖 ARM64 OnePPS 免 Root 联动守护进程 (bin/onepps_ctld)
.\src\build_daemon.ps1

# 3. 打包 KernelSU 模块 ZIP（自动确保全部脚本为 LF 换行）
python .\scripts\pack_zip.py
```

---

## 许可协议

- 本项目用户态部分（WebUI、Shell 控制脚本、`onepps_ctld` 免 Root 守护进程、打包脚本与文档）采用 **[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)**（`LicenseRef-MITNC-1.0`）发布。
- Linux 内核模块源码与产物（`src/opd2407_pps_cpa.c`、`src/module_meta.c`、`src/entry_kcfi.S` 与 `ko/*/opd2407_pps_cpa.ko`）因对接 Linux 内核 `EXPORT_SYMBOL_GPL` 接口，单独适用 **[GPL-2.0-only](LICENSES/GPL-2.0-only.txt)**（与模块 `.modinfo` 中 `license=GPL` 声明一致）。

充电功率受电池电量、温度、线缆与原厂保护机制共同限制，请合理使用并自行承担风险。
