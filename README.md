# OPD2407-PPS

一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行固件的 **零刷分区运行时 PPS 快充 KernelSU 模块**。

> **核心特点：不修改 `dtbo_a`、`lk_a`、`vendor_boot_a` 或任何系统分区，无变砖风险；卸载/关闭模块或重启即 100% 恢复原厂状态。**

---

## 为什么不改 `dtbo` 或 `lk`？

与骁龙机型不同，OPD2407（MT6897）的启动链对 `dtbo` 和 `lk` 均有联发科 RSA-PSS 强制签名校验：
1. `lk_a` 的安全策略表在 **SBC=1 且已解锁 BL** 的情况下仍对 `dtbo` 强制要求 MTK `cert1`/`cert2` 验签，直接刷写修改后的 `dtbo_a` 会在内核启动前触发 `image dtbo header auth fail (0x101010)` 并停机黑砖。
2. `lk_a` 自身全部子镜像的 `cert2` 摘要均位于 RSA-PSS 签名的 `TBSCertificate` 内部（不存在签名区外的“影子头”），Preloader 强制校验 `lk_a`，因此也不能通过改写 `lk_a` 绕过校验。
3. 实机检查确认：国行原厂固件本身已经完整包含 PPS 驱动（`oplus_pps_probe`、双 SC8547 电荷泵与 11V/5A 55W 策略曲线），只是国行地区 `oplus_region=151 (0x97)` 在 `oplus_cpa` 初始化时命中了 `oplus,cpa_region_cfg_ufcs` 分支，导致内存里的 CPA 协议表未启用 PPS。

本模块通过一个约 11 KB 的轻量内核模块 `opd2407_pps_cpa.ko`，在系统开机后**仅修改内存中的 `struct oplus_cpa` 协议表**：
- 将 `PPS (type=2)` 写入协议表首位（顺序：`PPS → UFCS → VOOC → PD → QC → BC1.2`），既启用 PPS，又保留原厂 67W SUPERVOOC、33W UFCS、18W PD 与原厂温控/充电曲线；
- 写入前执行严格的指针与指纹校验（核对 `cpa->dev`、`region=0x97`、原厂掩码 `0x3b`/`0x1b`、原厂 5 槽协议类型及槽 5 为空），任一项不匹配直接中止，绝不乱写内存；
- 支持 `rmmod` 即时还原内存原值；重启平板直接回归原厂。

---

## 支持版本与兼容说明

| 项目 | 实测已验证版本 |
|---|---|
| 机型 | OnePlus Pad / OPD2407 (`OP615AL1` / `k6897v1_64` / MT6897) |
| 固件 | `OPD2407_16.0.5.1301(CN01)`（国行 `oplus_region=151`） |
| 内核 | `6.1.157-android14-11-o-ga55e23467c6c` |
| Root 环境 | KernelSU（支持 `insmod` / `rmmod`） |
| 实测档位 | 33W、55W PPS 均已实机握手通过 |

**关于 OTA 升级兼容性**：
- 本模块预编译 `.ko` 绑定在内核 `vermagic` 与 `CONFIG_MODVERSIONS` 符号 CRC 上；
- 若 OTA 未更换内核版本，可继续使用；
- 若 OTA 升级更换了内核版本，`service.sh` 会自动检测不匹配并安全跳过加载（**绝不会卡开机或变砖**），需要从新固件提取新 `oplus_chg_v2.ko` 后按下方说明重新编译 `.ko`。

---

## 安装与使用

1. 从 Releases（或本地打包目录 `dist/`）获取最新版 `OPD2407-PPS-v1.0.0.zip`。
2. 在 **KernelSU 管理器 → 模块 → 安装** 中刷入该 ZIP，重启生效。
3. **WebUI 控制台**：在 KernelSU 管理器里点击本模块的 **打开（WebUI）** 即可进入离线极简控制面板（自动跟随系统日间/夜间模式）：
   - 实时查看当前充电协议、输入功率/电压/电流、电池电量/温度/SOH 及 PPS 激活状态；
   - 一键切换 **33W / 45W / 55W** 或自定义 **18–55W** 上限并热重载（切换前如正在快充，请先拔掉快充线）；
   - 一键 **关闭并还原原厂 CPA 表（`rmmod`）**、开关 **开机自动加载**、执行 **只读内存自检（`dry_run`）** 及查看 CPA/PPS 内核日志。
4. 也可以在 KernelSU 管理器直接点击 **执行（Action）** 快速查看状态，或编辑 `/data/adb/modules/opd2407_pps/config.sh` 调整 `PPS_MAX_W` / `AUTO_START`。

---

## 卸载与恢复

- 在 KernelSU 管理器中**卸载**或**禁用**本模块后重启，即 100% 恢复原厂状态；
- 卸载脚本 `uninstall.sh` 也会立即执行 `rmmod opd2407_pps_cpa`，实时还原内存中的 CPA 协议表；
- 即使进入安全模式或移除 KernelSU，也无需刷写任何分区。

---

## 从源码复现编译（含 OTA 适配思路）

前置依赖：Windows 下的 LLVM（`clang` + `ld.lld`）与 Python 3。

```powershell
# 1. 编译 ARM64 内核模块
.\src\build.ps1

# 2. 离线 ELF / kCFI / 重定位 / 指令安全校验
python .\src\verify_ko.py .\ko\6.1.157-android14-11-o-ga55e23467c6c\opd2407_pps_cpa.ko

# 3. 打包 KernelSU 模块 ZIP（自动保证所有脚本为 LF 换行）
python .\scripts\pack_zip.py
```

若未来系统 OTA 更换了内核版本，只需从新系统导出 `oplus_chg_v2.ko` 与任一小模块（如 `mtk_pd_adapter.ko`），核对并更新：
1. `src/module_meta.c` 中的 `vermagic` 与 8 个内核符号 CRC；
2. `src/entry_kcfi.S` 中的 `init_module` / `cleanup_module` kCFI 前缀字；
3. `src/opd2407_pps_cpa.c` 中 `struct oplus_cpa` 字段偏移（先用 `insmod opd2407_pps_cpa.ko dry_run=1` 只读核验再启用）。

---

## 许可协议

本项目采用 [GPL-2.0](LICENSE) 许可协议开源。充电功率受电池电量、温度、线缆与原厂温控策略共同限制，请合理使用并自行承担风险。
