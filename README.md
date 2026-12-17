# OPD2407-PPS

一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行固件的 **零刷分区运行时 PPS 快充 KernelSU 模块**。

> **核心特点：不修改 `dtbo_a`、`lk_a`、`vendor_boot_a` 或任何系统分区，无变砖风险；自带四层开机防砖熔断保护，卸载/关闭模块或重启即 100% 恢复原厂状态。**

---

## 原理说明

与骁龙机型不同，OPD2407（MT6897）的启动链对 `dtbo` 和 `lk` 均有联发科 RSA-PSS 强制签名校验，直接刷写修改后的 `dtbo` 或 `lk` 会被引导阶段拦截。而国行原厂固件本身已完整内置 PPS 驱动与 55W 充电曲线，只是国行地区码 `oplus_region=151 (0x97)` 在初始化时未将 PPS 放入内存中的 CPA 协议表。

本模块通过一个约 11 KB 的轻量内核模块 `opd2407_pps_cpa.ko`，在系统进桌面后**仅修改内存中的 `struct oplus_cpa` 协议表**：
- 将 `PPS (type=2)` 写入协议表首位（顺序：`PPS → UFCS → VOOC → PD → QC → BC1.2`），既启用 18–55W PPS，又保留原厂 67W SUPERVOOC、33W UFCS、18W PD 与原厂温控策略；
- 写入前执行严格的指针与指纹校验（核对 `cpa->dev`、`region=0x97`、原厂掩码 `0x3b`/`0x1b`、原厂 5 槽协议类型及槽 5 为空），任一项不匹配直接中止；
- 支持 `rmmod` 即时还原内存原值；重启平板直接回归原厂。

### 四层开机自启防砖熔断保护

1. **延迟进桌面再加载**：等待 `sys.boot_completed=1` 且充电驱动就绪后再延迟 15 秒加载，绝不阻塞开机早期阶段；
2. **内核版本 + SHA-256 双重校验**：`uname -r` 精确匹配且 `.ko` 哈希一致才加载，OTA 升级到未适配内核时自动安全跳过；
3. **落盘熔断哨兵（防循环重启）**：`insmod` 前写入 `boot_pending` 并 `sync` 落盘，加载稳定运行 20 秒后清除；若期间发生异常重启，下次开机检测到哨兵未清除会**自动关闭自启并跳过加载**，WebUI 会显示熔断提示；
4. **安全模式兜底**：系统安全模式或 KernelSU 按键安全模式均直接跳过。

---

## 已适配系统与内核版本（v1.1.0，共 12 个内核 / 14 个正式版 ROM）

全部 12 个内核均已从官方正式版 ROM 的 `vendor_boot` 反汇编核实 `struct oplus_cpa` 布局、协议表步长（ColorOS 15 为 12 字节，ColorOS 16 为 16 字节）、符号 CRC 与 kCFI 哈希：

| 系统版本（CN01） | 内核版本（`uname -r`） | `oplus_cpa` 布局 |
|---|---|---|
| ColorOS 15 `15.0.0.402 (A.29)` / `15.0.0.404 (A.31)` | `6.1.75-android14-11-o-ge5d82ccdfe1a` | `0x378` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 15 `15.0.0.601 (A.32)` / `15.0.0.602 (A.33)` | `6.1.75-android14-11-o-gb7517652b2f1` | `0x380` / stride `0x0c` / `prio=0x2b8` |
| ColorOS 15 `15.0.0.801 (A.36)` | `6.1.75-android14-11-o-g9818fd88d6d9` | `0x378` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 15 `15.0.0.1001 (A.37)` | `6.1.128-android14-11-o-gb8923bb89f89` | `0x380` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 15 `15.0.0.1201 (A.38)` | `6.1.128-android14-11-o-g163599eeb21c` | `0x380` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 15 `15.0.0.1351 (A.39)` | `6.1.128-android14-11-o-g024c24b34f5e` | `0x380` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 15 `15.0.0.1601 (A.40)` | `6.1.128-android14-11-o-g415ded6ed906` | `0x380` / stride `0x0c` / `prio=0x2ac` |
| ColorOS 16 `16.0.2.400 (C.16)` | `6.1.134-android14-11-o-g1b711a429d91` | `0x4f0` / stride `0x10` / `prio=0x32c` |
| ColorOS 16 `16.0.3.501 (C.18)` | `6.1.134-android14-11-o-gd252f36df142` | `0x548` / stride `0x10` / `prio=0x35c` |
| ColorOS 16 `16.0.5.700 (C.19)` | `6.1.134-android14-11-o-g64347b9905bc` | `0x548` / stride `0x10` / `prio=0x35c` |
| ColorOS 16 `16.0.5.1001 (C.21)` | `6.1.157-android14-11-o-gc86e8a5e6d02` | `0x548` / stride `0x10` / `prio=0x35c` |
| ColorOS 16 `16.0.5.1301 (C.22)` | `6.1.157-android14-11-o-ga55e23467c6c` | `0x510` / stride `0x10` / `prio=0x32c` |

> 机型：OnePlus Pad / OPD2407（`OP615AL1` / `k6897v1_64` / MT6897），33W 与 55W PPS 均已在实机握手验证通过。

---

## 安装与使用

1. 从 Releases 下载 `OPD2407-PPS-v1.1.0.zip`。
2. 在 **KernelSU 管理器 → 模块 → 安装** 中刷入该 ZIP，重启生效。
3. 在 KernelSU 管理器点击本模块的 **打开（WebUI）** 进入离线极简控制面板（自动跟随系统日间/夜间模式）：
   - 实时查看当前协议、输入功率/电压/电流、电量/温度与运行日志；
   - 一键切换 **33W / 45W / 55W** 或自定义 **18–55W** 上限（切换前如正在快充，请先拔掉快充线）；
   - 一键 **还原原厂（`rmmod`）** 与开关 **开机自启**。

---

## 卸载与恢复

- 在 KernelSU 管理器中**卸载**或**禁用**本模块后重启，即 100% 恢复原厂状态；
- 卸载脚本 `uninstall.sh` 会立即执行 `rmmod opd2407_pps_cpa` 实时还原内存；
- 无需刷写任何分区。

---

## 从源码复现编译

前置依赖：Windows 下的 LLVM（`clang` + `ld.lld` + `llvm-objdump`）与 Python 3。

```powershell
# 1. 批量编译全部 12 个内核的 ARM64 .ko 并执行离线 ELF/kCFI/x18/重定位全项校验
.\src\build_all.ps1

# 2. 打包 KernelSU 模块 ZIP（自动保证所有脚本为 LF 换行）
python .\scripts\pack_zip.py
```

若未来 OTA 推送新内核，只需从新版本 `vendor_boot` 提取 `oplus_chg_v2.ko` 核实 `vermagic` 与 `struct oplus_cpa` 字段偏移，将其加入 `src/kernels.json` 后重跑 `.\src\build_all.ps1` 即可。

---

## 许可协议

本项目采用 [GPL-2.0](LICENSE) 许可协议开源。充电功率受电池电量、温度、线缆与原厂温控策略共同限制，请合理使用并自行承担风险。
