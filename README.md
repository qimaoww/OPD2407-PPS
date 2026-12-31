# OPD2407-PPS

[![License: MITNC-1.0](https://img.shields.io/badge/License-MITNC--1.0-red.svg)](LICENSE)

一加平板（`OPD2407` / 天玑 8350）国行专用 KernelSU 模块，支持 **ColorOS 15 / 16 / 17 全部 15 个官方版本**。

## 功能

- **解锁第三方 18–55W PPS 快充（动态模式）**：不修改系统分区，支持 **18–55W 连续调节**及 **33W / 45W / 55W** 快捷档位，完整保留原厂 67W SUPERVOOC、33W UFCS 与 18W PD。
- **充电加速**：解除亮屏和使用时的温控降流，同时保留原厂高温与过压保护。
- **UFCS 开关**：一键关闭或恢复 UFCS 协议（支持开机保持）。
- **开机自启保护**：支持开机自动保持配置；若系统 OTA 到未适配内核或开机异常，自动安全跳过或关闭自启，避免异常重启。
- **App 联动与在线更新**：支持搭配 [OnePPS](https://github.com/qimaoww/OnePPS/releases) **KSU 联动**控制，也可直接在 KernelSU 管理器打开内置 WebUI；后续版本可在 KernelSU 管理器直接在线更新。

## 动态模式原理

- 进系统并等待原厂充电驱动就绪后，按当前内核版本匹配并校验对应的轻量内核模块（`opd2407_pps_cpa.ko`），未适配内核直接安全跳过。
- 模块仅在内存中修改原厂协议仲裁表，将 PPS 放行并排至优先顺位（`PPS → UFCS → VOOC → PD → QC → BC1.2`），再按所选功率与加速设置更新限流策略，同时保留原厂 67W SUPERVOOC、33W UFCS、18W PD 及硬件高温/过压保护。
- 全程不修改 `dtbo`、`lk`、`vendor_boot` 等任何系统分区，禁用、卸载或重启即恢复原厂；开机自启自带延迟加载、版本与哈希双校验、异常熔断及安全模式跳过四层保护。

## 支持系统版本

| 系统版本（国行 CN01） | 内核版本 |
| :--- | :--- |
| ColorOS 15 `15.0.0.402` / `15.0.0.404` | `6.1.75-android14-11-o-ge5d82ccdfe1a` |
| ColorOS 15 `15.0.0.601` / `15.0.0.602` | `6.1.75-android14-11-o-gb7517652b2f1` |
| ColorOS 15 `15.0.0.801` | `6.1.75-android14-11-o-g9818fd88d6d9` |
| ColorOS 15 `15.0.0.1001` | `6.1.128-android14-11-o-gb8923bb89f89` |
| ColorOS 15 `15.0.0.1201` | `6.1.128-android14-11-o-g163599eeb21c` |
| ColorOS 15 `15.0.0.1351` | `6.1.128-android14-11-o-g024c24b34f5e` |
| ColorOS 15 `15.0.0.1601` | `6.1.128-android14-11-o-g415ded6ed906` |
| ColorOS 16 `16.0.2.400` | `6.1.134-android14-11-o-g1b711a429d91` |
| ColorOS 16 `16.0.3.501` | `6.1.134-android14-11-o-gd252f36df142` |
| ColorOS 16 `16.0.5.700` | `6.1.134-android14-11-o-g64347b9905bc` |
| ColorOS 16 `16.0.5.1001` | `6.1.157-android14-11-o-gc86e8a5e6d02` |
| ColorOS 16 `16.0.5.1301` | `6.1.157-android14-11-o-ga55e23467c6c` |
| ColorOS 17 `17.0.1.201` | `6.1.172-android14-11-o-gf87ad508a2ff` |

## 安装与卸载

1. 从 [Releases](https://github.com/qimaoww/OPD2407-PPS/releases) 下载最新模块 ZIP，在 KernelSU 管理器刷入并重启。
2. 安装 [OnePPS](https://github.com/qimaoww/OnePPS/releases) 打开即可 **KSU 联动**控制，或直接在 KernelSU 管理器打开模块 WebUI。切换功率或恢复原厂前建议先拔掉充电线。
3. **卸载**：在 KernelSU 管理器卸载或禁用并重启，即 100% 恢复原厂状态。

> 实际充电功率受电量、温度、线缆与原厂保护限制。

## 构建与许可

- **构建**：运行 `.\src\build_all.ps1`、`.\src\build_daemon.ps1`、`python .\scripts\pack_zip.py`。
- **许可**：用户态脚本与界面采用 [MITNC-1.0](LICENSE)；内核模块源码与 `.ko` 采用 [GPL-2.0-only](LICENSES/GPL-2.0-only.txt)。
