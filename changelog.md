## OPD2407-PPS v1.3.1

适用于一加平板（**OPD2407 / MT6897 / 天玑 8350**）国行 **ColorOS 15 / 16 / 17**（全系 13 个正式版内核 / 15 个 ROM）的零刷分区运行时 PPS 快充与安全充电加速 KernelSU 模块。

### 本次更新内容

1. **配置 KernelSU 官方 `updateJson` 自动更新**
   - `module.prop` 接入标准 `updateJson=https://raw.githubusercontent.com/qimaoww/OPD2407-PPS/main/update.json`，后续版本可在 KernelSU 管理器内直接检查与在线更新；
   - 新增标准 `update.json`、`changelog.md` 与 GitHub Actions 自动同步工作流（`.github/workflows/update-json.yml`），发布新版本 Release 时自动更新清单与更新日志。
2. **核心驱动与免 Root 联动基线保持稳定**
   - ColorOS 15 / 16 / 17 全系 13 内核 `.ko` 驱动、`@onepps_ctl` 免 Root 联动守护进程及模块 WebUI 均保持 v1.3.0 稳定基线不变；Shell 控制逻辑已完成 `lib/` 模块化分层。

---

### 安装说明

1. 在 KernelSU 管理器刷入 `OPD2407-PPS-v1.3.1.zip` 并重启；
2. 推荐搭配通用控制端 **[OnePPS](https://github.com/qimaoww/OnePPS/releases)** 使用（**不用给 Root**，打开即自动免 Root 联动）；不装 APP 也可在 KernelSU 管理器中直接打开内置 WebUI。

---

### 文件校验（SHA-256）

| 文件 | 说明 | SHA-256 |
|---|---|---|
| `OPD2407-PPS-v1.3.1.zip` | KernelSU 模块（含 ColorOS 15/16/17 共 13 内核 `.ko` + OnePPS 免 Root 联动守护进程 + WebUI + `updateJson` 自动更新） | `1eec5025bdcc056b40de75e66dd9f12b962b3838e60a684fc4ff64e8c64460d3` |
