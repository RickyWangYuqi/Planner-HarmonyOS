# 次数配额展示与置顶回归（2026-11-11）

## 本轮结果

- 次数配额仅在打卡页显示：首页配额区及配额专用的 62% 初始分栏逻辑移除，原分栏偏好保留；固定日期打卡仍同步当日日程。
- 新建与旧数据迁移均默认 `quotaPinned=true`；明确取消后保存为 `false`。已退役 `showQuotaCard`，旧首页关闭偏好不会影响新的置顶默认值。
- 在今日、其他计划、进行中、已暂停各自分区内稳定前置；保留同级存储顺序与完成 / 撤销后的原位。已结束项仍只进历史打卡。
- 编辑器随计划保存置顶；详情通过 `CHECKIN_QUOTA_PIN`（`id` + 布尔 `quotaPinned`）仅改显示偏好，不走完整编辑保存。

## 自动化与构建

- 全部 19 个 `scripts/test-*.mjs` 通过，运行报告合计 **1496 项断言**。其中 `test-checkin.mjs` 289 项，`test-checkin-view.mjs` 191 项。
- 覆盖默认值、旧开关 true/false 迁移、明确取消后的编辑 / 重载 / 跨周期保持、状态分区与稳定排序、暂停 / 结束边界、普通日程联动与配额未来日程隔离。
- 专用置顶动作以完整数据快照验证：旧 `useRange=false` 等编号字段、节律、记录及设置不变；无效布尔、非配额、缺失及已结束计划拒绝修改。
- npm `@deveco/deveco-cli 1.3.9`：`check arkts` 45 文件无错误；`build --build-mode release` 成功。
- 签名产物：`entry/build/default/outputs/default/entry-default-signed.hap`，V1.3.0 / 1300000；本轮未修改版本。
- SHA-256：`EE9708F2FBA5BC3FCC652AB268DB9AB95FC06A61367EAF3DFC813664C06BE0BA`。
- 构建仍提示既有 `TaskEditor.ets` 输入控制器设备能力及未启用混淆警告，无编译错误。

## 手机检查

设备：HUAWEI Mate 80 Pro Max，API 26。使用 npm CLI 覆盖安装，未卸载 / 清数据，启动 `Smoke: PASS`。

1. 首页不再显示配额卡；日程内容占回原卡片区域。
2. 已有两项配额默认显示“置顶”且排在今日打卡前部；取消置顶后恢复相对顺序。
3. 详情开关直接反馈，不关闭详情；取消后重启仍保留取消状态。验证后恢复默认置顶。
4. 新建 → 每周 → 按次数，置顶开关默认开启，旧首页开关消失；取消草稿，没有创建新计划。
5. 最终包再次取消 / 恢复置顶，通过设备 `data.json` 比较确认只有 `quotaPinned` 改变。
6. 最终与本轮操作前数据比较：8 项计划及其顺序保留；除 `showQuotaCard` → `quotaPinned` 迁移外，全部业务字段、日程、打卡记录、历史与设置一致。

最初真机检查发现旧实现使用 `CHECKIN_SAVE` 保存置顶，会把一个旧配额的 `useRange` 从 false 重新解析为 true；已拆为专用动作并加入回归。该轮测试引起的单字段变化已从最新设备文件定点撤销，未回写整份旧备份；最终数据比较通过。npm CLI 文件上传需用绝对本机源路径，避免相对路径被带入目标目录。

本机证据目录：`.tooling/quota-pin-20261111/`，包含 `before.json`、`final-unpinned.json`、`final.json`、`home.png`、`checkin.png`、`restart-unpinned.png`、`new-quota-default.png`、`final-detail.png`、`final-home.png`。设备备份与用户画面仅作本机证据，不作为公开素材。

## 验证边界

本轮真机检查限上述手机浅色模式；没有重新进行平板、API 24 或所有算力档材质验收。排序、暂停 / 结束及未来开始边界由受控模型与真实组件方法回归覆盖，不等同于全部设备渲染验收。旧主页卡片与按钮的历史 QA 保留当时事实，不代表当前入口。
