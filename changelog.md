## OPD2407-PPS v1.3.1

### 改进
- **配置 KernelSU 官方 `updateJson` 自动更新**：`module.prop` 接入标准 `updateJson`，支持在 KernelSU 管理器内一键检测与在线更新模块；
- **新增 GitHub Actions 自动同步工作流**：发布新版本 Release 时自动更新根目录 `update.json` 与 `changelog.md`；
- **内核与免 Root 联动保持冻结稳定**：全系 13 内核（ColorOS 15/16/17）`.ko` 驱动与 `@onepps_ctl` 守护进程保持不变。
