# OPD2407-PPS

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行固件的 **动态模式 PPS 快充与安全充电加速 KernelSU 模块**。全程不修改任何系统分区，自带四层开机防砖熔断，卸载或重启即恢复原厂。

## 核心特性

- **ColorOS 15 / 16 / 17 全适配**：覆盖 **13 个官方内核 / 15 个正式版 ROM**（含 Android 17 `17.0.1.201`），按内核参数化适配 `struct oplus_cpa` 与 `struct votable` 布局。
- **动态模式 18–55W PPS + 充电加速**：内存注入 `opd2407_pps_cpa.ko` 放行 PPS（`PPS → UFCS → VOOC → PD → QC → BC1.2`），完整保留原厂 67W SUPERVOOC、33W UFCS 与 18W PD；充电加速支持 `COOL_DOWN = 0` + 亮屏不降流，保留全部硬件过压与高温保护。
- **OnePPS KSU 联动 + 内置 WebUI**：内置静态零依赖 ARM64 守护进程 `bin/onepps_ctld`（`@onepps_ctl`、`SO_PEERCRED` 校验与 8 项白名单），推荐搭配 [OnePPS](https://github.com/qimaoww/OnePPS/releases) 统一管理，也可在 KernelSU 管理器直接打开内置 WebUI。
- **四层开机防砖熔断**：进桌面后延迟 15 秒加载 → `uname -r` 与 `.ko` SHA-256 双校验（未适配内核安全跳过）→ `boot_pending` 持久落盘与 20 秒稳定清除（异常自动熔断）→ 安全模式跳过。
- **KernelSU 在线更新**：已配置官方 `updateJson`，后续版本可直接在 KernelSU 管理器内检测更新。

## 已适配内核（13 内核 / 15 正式版 ROM）

全部 13 个内核均已从官方 `vendor_boot` 反汇编核实结构体偏移、符号 CRC 与 kCFI 哈希：

| 系统版本（CN01） | 内核版本（`uname -r`） | `oplus_cpa` / `votable` 布局 |
| :--- | :--- | :--- |
| ColorOS 15 `15.0.0.402` / `404` | `6.1.75-android14-11-o-ge5d82ccdfe1a` | `0x378` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.601` / `602` | `6.1.75-android14-11-o-gb7517652b2f1` | `0x380` / `0x0c` / `prio=0x2b8` / `vot=0x330` |
| ColorOS 15 `15.0.0.801` | `6.1.75-android14-11-o-g9818fd88d6d9` | `0x378` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1001` | `6.1.128-android14-11-o-gb8923bb89f89` | `0x380` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1201` | `6.1.128-android14-11-o-g163599eeb21c` | `0x380` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1351` | `6.1.128-android14-11-o-g024c24b34f5e` | `0x380` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 15 `15.0.0.1601` | `6.1.128-android14-11-o-g415ded6ed906` | `0x380` / `0x0c` / `prio=0x2ac` / `vot=0x330` |
| ColorOS 16 `16.0.2.400` | `6.1.134-android14-11-o-g1b711a429d91` | `0x4f0` / `0x10` / `prio=0x32c` / `vot=0x330` |
| ColorOS 16 `16.0.3.501` | `6.1.134-android14-11-o-gd252f36df142` | `0x548` / `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.700` | `6.1.134-android14-11-o-g64347b9905bc` | `0x548` / `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.1001` | `6.1.157-android14-11-o-gc86e8a5e6d02` | `0x548` / `0x10` / `prio=0x35c` / `vot=0x330` |
| ColorOS 16 `16.0.5.1301` | `6.1.157-android14-11-o-ga55e23467c6c` | `0x510` / `0x10` / `prio=0x32c` / `vot=0x330` |
| ColorOS 17 `17.0.1.201` | `6.1.172-android14-11-o-gf87ad508a2ff` | `0x510` / `0x10` / `prio=0x32c` / `vot=0x550` |

## 安装与卸载

1. 从 [Releases](https://github.com/qimaoww/OPD2407-PPS/releases) 下载最新模块 ZIP，在 KernelSU 管理器刷入并重启。
2. 搭配 [OnePPS](https://github.com/qimaoww/OnePPS/releases) 打开即自动 **KSU 联动**控制，或直接在 KernelSU 管理器打开模块 WebUI。切换功率或还原原厂前建议先拔掉快充线。
3. **卸载**：在 KernelSU 管理器卸载或禁用即可自动 `rmmod` 并停止守护进程，重启 100% 恢复原厂。

## 源码构建

依赖：Windows LLVM（`clang` / `ld.lld` / `llvm-objdump` / `llvm-readobj` / `llvm-strip`）与 Python 3。

```powershell
.\src\build_all.ps1          # 编译并校验 13 个内核 .ko
.\src\build_daemon.ps1       # 编译静态 ARM64 onepps_ctld
python .\scripts\pack_zip.py # 打包模块 ZIP（强制 LF 与权限校验）
```

## 许可协议

- **用户态部分**（WebUI、Shell 脚本、`onepps_ctld` 守护进程、打包脚本与文档）：**[MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)**（`LicenseRef-MITNC-1.0`）。
- **Linux 内核模块**（`src/opd2407_pps_cpa.c`、`src/module_meta.c`、`src/entry_kcfi.S` 与 `ko/*/opd2407_pps_cpa.ko`）：因对接 `EXPORT_SYMBOL_GPL` 接口，单独适用 **[GPL-2.0-only](LICENSES/GPL-2.0-only.txt)**。

> 实际充电功率受电量、温度、线缆与原厂保护机制限制，请合理使用。
