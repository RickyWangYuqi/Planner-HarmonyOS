# 四页标题跟手缩放与原生回弹验收

> 后续调整：历史日程与历史打卡标题取消普通滚动时的 22→17 缩放，只保留原生触顶 / 触底弹簧缩放和位移。下文设备尺寸与安装包哈希属于调整前记录，不代表本次修订后的验收。后续动画由用户自行验收，未经明确要求不再进行动画真机检查。

日期：2026-11-11。范围：打卡概览、设置、历史打卡、历史日程；沿用 V1.3.0 / 1300000，未修改版本号、数据模型或持久化规则。

## 实现与影响范围

- 计算入口：`entry/src/main/ets/theme/ScrollHeaderMotion.ets`。参数、来源过滤及测量约定见[动效指南](../列表回弹联动与跟手动画指南.md)的普通 Scroll 章节，不复制另一份参数表。
- 页面接线：`entry/src/main/ets/components/{CheckInView,SettingsView,CheckInHistoryView,HistoryView}.ets`（花括号表示四个独立文件）。每页持有自己的状态；打卡只绑定 overviewScroller，弹层显示时不接收概览反馈。
- 设置原生文字标题改由 `fixedHeader()` 绘制，以接入连续缩放；HdsNavigation 负责原生材质、固定渐变模糊和安全区，Scroll 自行驱动标题动效。标题旁的真实按钮仍使用 IconButton / HistoryBackButton / MaterialTextButton，外层承载回弹。
- 首页 Index 的两区算法不在本轮修改范围；没有增加定时器、端点关键帧或停止后的补弹。

## 自动检查与构建

| 检查 | 本轮结果 |
| --- | --- |
| `node scripts/test-page-header-motion.mjs` | 24 项；执行真实动效类，含短内容、边界测量、程序来源、取消与多实例隔离 |
| `node scripts/test-home-header.mjs` | 93 项（88 处静态断言） |
| `node scripts/test-index-sheets.mjs` | 22 项 |
| `node scripts/test-tablet.mjs` | 26 项 |
| `node scripts/test-checkin-view.mjs` | 191 项 |
| `node scripts/test-checkin-archive.mjs` | 27 项 |
| npm DevEco CLI `check arkts` | 46 文件，0 error |
| npm DevEco CLI release build / run | 构建成功、覆盖安装及 Smoke PASS |

以上共 **383 次运行断言**。打卡 view / archive 的 VM 测试装载真实动效类，修复新增字段依赖；既有断言数不变。构建仍有既有 TaskEditor 控制器 syscap 与混淆相关警告，不记录为无警告构建。产物 SHA-256：`4EA66FC38A9BB7E7FEC42F2E6A84A46BDD390077BDB95ABDCAAB5B245B13D01F`。

使用项目 `scripts/deveco.ps1` 调用 npm 安装的 @deveco/deveco-cli 1.3.9；本轮开发已参考其滚动与动画文档。构建后只补测试装载与文档，未再改应用源码。

## 手机检查与证据

设备：HUAWEI Mate 80 Pro Max，API 26；浅色模式。仅滚动、打开 / 关闭未填写的新增表单及历史入口，没有提交新增、恢复、删除或清空操作。

- 打卡标题节点高度从 95px 变为 68px；设置同样从 95px 变为 68px；历史日程从 87px 变为 68px，符合各自原字号到紧凑字号的视觉比例。打卡新增、取消与历史返回可用。
- 历史打卡当前有一条已结束计划，属于短内容场景。进入、滑动及返回可用；标题前后正常尺寸一致，不把没有正常滚动范围的页面强行缩为紧凑标题。不能将其写成空状态验收或长列表缩放验收。
- 本地证据位于 `.tooling/home-underlap-20261111/`：`page-checkin-compact.png`、`page-history-compact.png`、`page-checkin-history-verified.png`。截图只证明对应静态状态。
- `page-checkin-history.png` 实际为设置页面，不能作为历史打卡证据。`page-history-empty-bounce.mp4` 经抽帧核对实际录到历史日程滚动，文件名不准确；仅作为历史日程滚动的辅助材料，不作为历史打卡短内容回弹证据。素材含本机用户日程，不作为对外宣传资产。

## 验证边界与后续复验

Node 测试不渲染 ArkUI，录屏编码帧率不能证明屏幕 120fps 或逐帧同步。未量化 GPU 帧时，未完成四页所有边界速度的逐帧审计。此次未覆盖 API 24、平板、深色及大字体；历史打卡长列表和真正空列表仍需对应设备状态验证。清空按钮仅保留材质与接线，未为验证动效执行破坏性操作。

后续重点复验：各页轻拉 / 快甩、按住反向、触顶 / 触底同步、短内容回弹、切页无残留、按钮外扩不裁切；依本指南已有清单执行，不通过增删用户日程来凑测试数据。

## 后续最小字号反馈

按用户后续要求，仅打卡 / 设置的大标题在上滑缩到最小时增加独立轻压与欠阻尼弹簧归位。历史两页仍不使用普通滚动缩放；半模态标题也不因此新增缩放。参数、触发及取消规则见根目录动效指南。新增 12 项真实类回归，本脚本现为 36 项；覆盖达到阈值、保持上滑、防抖、重新展开后触发、反向取消、程序 / 几何过滤、短内容及迟到回调。先前设备与哈希记录不代表本轮效果。本轮不部署、不做设备动画验收。

## 首页同款最小字号反馈与部署

按用户追加要求，首页日期标题也接入 `ScrollHeaderMotion.minimumAt()`；当日列表与顶部空白手势达到最小字号时复用同款反馈，未来区不参与。首页真实方法回归增至 99 项（94 处静态断言），共享状态机 36 项；半模态 / 教程测试装载实际新增状态依赖。本轮用户授权构建后覆盖部署，不进行截图、录屏或界面动画验收。本轮相关回归共 218 项通过，ArkTS 47 文件无错误，release 构建成功。已通过 npm DevEco CLI 使用 HAP 绝对路径覆盖安装到 HUAWEI Mate 80 Pro Max，并成功启动 EntryAbility；未卸载、未清空数据、未执行界面或动画检查。
