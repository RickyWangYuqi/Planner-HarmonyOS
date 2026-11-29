# 首页顶部收放试用回归（2026-11-11）

> 本文记录初版试用。随后已增加文字弹簧动画和当日日程下穿标题渐变模糊；下文“不下穿标题”、`Motion.quick()` 及测试数量均为历史状态。当前实现与验证见 [首页弹性标题与下穿模糊回归](HOME-HEADER-UNDERLAP-QA.md)。

## 实现与边界

- `Index.ets`：`homeHeaderOffset` 为会话内 0–60vp 状态。`mainPage()` 顶部从 112vp 收为 52vp，品牌与完成概况淡出，日期与日历保留；两列表仍在标题下方布局，不从标题或状态栏后方穿过，因此未增加下穿式标题遮罩。
- `taskList()` 的 `onWillScroll` 调用 `homeListScroll()`：只接受手指拖动与随后惯性。上划先消耗标题剩余高度；下划先走完当前 Scroller 的顶部距离，同帧的剩余量用于展开。剩余滚动量返回 List，不同时滚动另一列表。
- 顶部与分区标题的纵向 `parallelGesture` 处理其空白区域；没有在整页祖先挂抢占手势。`settleHomeHeader()` 用现有 `Motion.quick()` 松手归位。
- `canMoveHomeHeader()` 隔离宽屏、非首页、半模态、教程、分栏调整、单卡与分组拖拽及落位动画。程序自动定位、回弹和拖拽边缘滚动不控制标题。
- 窗口跨宽屏断点清空标题状态；持久分栏比例不变。未来日期预览提示、保存错误提示仍在标题下方，不随概况隐藏。
- 这是用户选择的试用方案；触感仍待用户实际使用反馈，不等于确定最终交互。

## 验证

1. `test-home-header.mjs` 26、`test-drag.mjs` 206、`test-scroll-form.mjs` 27、`test-tablet.mjs` 26、`test-index-sheets.mjs` 22，共 307 项断言通过。
2. npm `@deveco/deveco-cli 1.3.9`，参考 CLI 的滚动量分配文档与本地 SDK 的 `onWillScroll` / `ScrollSource` 定义；`check arkts` 45 文件无错误，release 签名构建成功。保留既有输入控制器设备能力与混淆警告。
3. HUAWEI Mate 80 Pro Max / API 26 覆盖安装和启动 `Smoke: PASS`。
4. 真机未来列表上划后标题变为 52vp，下划回顶后变回 112vp；空白标题处上 / 下划也能收放；紧凑状态日历可打开和关闭。启动与最后回到首页均为展开状态。
5. 本轮前后 `data.json` 解析结果完全一致；没有创建、完成或修改任何用户计划，也未调整持久分栏比例。

产物：`entry/build/default/outputs/default/entry-default-signed.hap`，V1.3.0 / 1300000，SHA-256 `88E8ED7D7CD9C9A3B2F7336975BEB7A8B57F73C974B2684E11437C1E64554470`。未改版本配置。

本机证据：`.tooling/home-header-20261111/` 内 `expanded.png`、`collapsed.png`、`expanded-again.png`、`compact-calendar.png` 及 `before.json` / `after.json`；含用户数据，不作为公开素材。

## 未覆盖

本轮没有测量逐帧帧率，也没有重新做 API 24、平板、大字体及空数据真机验收；相关方法隔离与宽屏逻辑由自动化覆盖，不能代替真实触摸和布局验证。当前没有新增长距离外层滚动，不提供“整页一直上划直至未来列表末尾”的第三条滚动路径。
