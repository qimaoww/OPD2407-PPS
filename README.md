# OPD2407-PPS

一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行固件的 **零刷分区运行时 PPS 快充与安全充电加速方案**，提供 **KernelSU 模块** 与 **纯原生 Android 控制端 APK**（支持刷模块后免 Root 联动，也支持独立 Root 使用）。

> **核心特点：全程不修改 `dtbo`、`lk`、`vendor_boot` 或任何系统分区，无变砖风险；自带四层开机防砖熔断保护，卸载/关闭模块或重启即 100% 恢复原厂状态。**

---

## v1.2.0 特性一览

1. **零刷分区 18–55W PPS 快充**
   - 通过仅 ~18 KB 的轻量内核模块 `opd2407_pps_cpa.ko`，在系统进桌面后仅修改内存中的 `struct oplus_cpa` 协议表，将 `PPS` 插入首位（`PPS → UFCS → VOOC → PD → QC → BC1.2`），完整保留原厂 67W SUPERVOOC、33W UFCS 与 18W PD。
   - 写入前执行指针与指纹校验（核对 `cpa->dev`、`region=0x97`、原厂掩码与协议槽位），不匹配直接中止；支持 `rmmod` 即时还原内存。
2. **安全充电加速（可选开关）**
   - 基于实机验证的一加充电投票机制实现：**`COOL_DOWN = 0`**（解除保守温控限档）+ **`PPS_CURR` 仅放行 `LED_ON_VOTER`**（亮屏不降流）。
   - 动态锚定内核导出符号 `oplus_is_vooc_project` 并逐一核验 kCFI 哈希后才生效，卸载时完整摘链并撤销投票；**不修改电芯最高电压（4.49V/4.50V）、不突破原厂 55W 阶梯电流曲线，完整保留硬件过压与高温保护**。
3. **纯原生控制端 APK（双模运行）**
   - 100% 纯原生 Android 界面（零 WebView、零网页资源、零 `INTERNET` 权限），自动跟随系统日间/夜间模式，适配平板横屏双栏与竖屏单栏。
   - **模式一：KSU 模块 + APK 免 Root 联动（推荐）**  
     刷入 KSU 模块后，**无需给 APK 授权 Root**。模块内建仅 8 KB 的静态零依赖 ARM64 守护进程 `opd2407_ppsd`，监听抽象 Unix Socket，通过内核 `SO_PEERCRED` 实时核验调用方是否为 `com.opd2407.pps`，并严格限制 6 条命令白名单，实时读取模块状态、配置与内核日志。
   - **模式二：独立 Root 模式**  
     未刷 KSU 模块时，单独安装 APK 并授予 Root（KernelSU / Magisk）即可自动释放内置 `.ko` 独立挂载控制，同样具备四层开机防砖保护。
   - 也可仅刷 KSU 模块，直接在 KernelSU 管理器内打开内置 WebUI 控制。
4. **四层开机自启防砖熔断保护**
   - **延迟加载**：等待 `sys.boot_completed=1` 与 `oplus_chg_v2` 就绪后再延迟 15 秒加载，绝不阻塞开机早期阶段；
   - **内核 + SHA-256 校验**：`uname -r` 精确匹配且 `.ko` 哈希一致才加载，OTA 升级到未适配内核时自动安全跳过；
   - **落盘熔断哨兵**：`insmod` 前写入 `boot_pending` 并 `sync` 落盘，稳定运行 20 秒后清除；若期间发生异常重启，下次开机自动熔断并关闭自启；
   - **安全模式兜底**：系统安全模式或 KernelSU 按键安全模式均直接跳过。

---

## 已适配系统与内核版本（共 12 个内核 / 14 个正式版 ROM）

全部 12 个内核均已从官方正式版 ROM 的 `vendor_boot` 反汇编核实 `struct oplus_cpa` 布局、协议表步长（ColorOS 15 为 12 字节，ColorOS 16 为 16 字节）、投票函数偏移、符号 CRC 与 kCFI 哈希：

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

> 机型：OnePlus Pad / OPD2407（`OP615AL1` / `k6897v1_64` / MT6897），33W / 55W PPS 与安全充电加速均已在实机验证通过。

---

## 安装与使用

从 [Releases](https://github.com/qimaoww/OPD2407-PPS/releases) 下载对应文件：

### 方式 A：KSU 模块 + APK 免 Root 联动（推荐）
1. 在 **KernelSU 管理器 → 模块 → 安装** 中刷入 `OPD2407-PPS-v1.2.0.zip` 并重启。
2. 安装 `OPD2407-PPS-v1.2.0.apk`，**无需授予 Root 权限**，直接打开即可免 Root 联动管理（右上角显示 `KSU 免 Root 联动 · v1.2.0`）。
3. 也可直接在 KernelSU 管理器点击本模块的 **打开（WebUI）** 进行控制，配置实时双向同步。

### 方式 B：单独安装 APK（独立 Root 模式）
1. 直接安装 `OPD2407-PPS-v1.2.0.apk`。
2. 在 KernelSU / Magisk 中为本应用授予 Root 权限后打开，右上角显示 `独立 Root 模式`。

> 切换功率上限或还原原厂时，如当前正处于快充握手状态，建议先拔掉快充线再操作。

---

## 卸载与恢复

- **模块方式**：在 KernelSU 管理器中卸载或禁用本模块即可，`uninstall.sh` 会立即停止守护进程并 `rmmod opd2407_pps_cpa` 还原内存；重启后 100% 回归原厂。
- **APK 方式**：点击 **还原原厂**（并关闭开机自启）即可实时卸载内存模块并清理自启钩子，无需刷写任何分区。

---

## 从源码复现编译

前置依赖：Windows 下的 LLVM（`clang` / `ld.lld` / `llvm-objdump` / `llvm-readobj` / `llvm-strip`）、Python 3、JDK 21 与 Android SDK Build-Tools 34（`aapt2` / `d8` / `zipalign` / `apksigner`）。

```powershell
# 1. 批量编译全部 12 个内核的 ARM64 .ko 并执行离线 ELF/kCFI/x18/重定位全项校验
.\src\build_all.ps1

# 2. 编译静态零依赖 ARM64 免 Root 通信守护进程 (bin/opd2407_ppsd)
.\src\build_daemon.ps1

# 3. 打包 KernelSU 模块 ZIP（自动确保全部脚本为 LF 换行）
python .\scripts\pack_zip.py

# 4. 构建并签名纯原生 Android APK（零 WebView）
.\apk\build_apk.ps1
```

若未来 OTA 推送新内核，只需从新版本 `vendor_boot` 提取 `oplus_chg_v2.ko` 核实 `vermagic`、`struct oplus_cpa` 偏移及投票函数偏移，加入 `src/kernels.json` 后重新执行上述构建脚本即可。

---

## 许可协议

本项目采用 [GPL-2.0](LICENSE) 许可协议开源。充电功率受电池电量、温度、线缆与原厂保护机制共同限制，请合理使用并自行承担风险。
