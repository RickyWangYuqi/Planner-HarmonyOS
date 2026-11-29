# 半模态下穿标题、配额滚动与轻量材质

日期：2026-11-11；V1.3.0 配置不变。本轮只做代码、回归与构建，**未部署、未录屏、未进行动画真机验收**。用户已明确后续动画自行验收，除非再次要求，不主动进行动画设备检查。

## 当前实现

| 要求 | 实际实现 |
| --- | --- |
| 配额详情弹性滚动 | `CheckInView.sheetQuotaDetailBodyScroll()` 增加 `EdgeEffect.Spring`、`alwaysEnabled: true`，短内容也允许边界回弹；使用独立 `checkin-quota-detail-scroll` ID，同步接入分区材质刷新 |
| 半模态统一下穿标题 | `SheetScrollFrame.ets` 使用与首页 / 设置一致的 HdsNavigation、ADAPTIVE 材质、GRADIENT_BLUR；固定标题单独叠在上方，正文顶部留出实测标题高度，滚动后可进入标题下方 |
| 日期切换按钮 | `CheckInEditor.datePickerButton()` 保留原日历展开状态、按压释放与弹簧布局，使用 MaterialButtonScope + PlanerControlModifier；「日历」与「收起」是同一按钮的两个标签 |
| 所有 toast 最薄档 | `Appearance.ets` 的 `Materials.toast(options)` 统一 `ImmersiveStyle.ULTRA_THIN`，中高档透明赋色，低档不覆盖系统背板；原消息和时长保持不变 |

### 半模态覆盖地图

- `TaskEditor.ets`：新增、编辑、移动日程。
- `CheckInView.ets`：固定日期详情、次数配额详情、递增范围确认。
- `CheckInEditor.ets`：新增 / 编辑打卡。
- `CheckInBackfill.ets`：补卡；原底部 alpha 渐隐继续只影响滚动正文，固定错误提示与操作区位于其外部。
- `Index.ets` 的 `dateAndRestoreContent()`：选择日期、恢复日程。
- `TutorialView.ets`：教程；保留自身布局和分项入场动画。
- `CheckInHistoryRecord.ets`：遗留独立历史周期组件也同步接入；当前业务无运行入口，不据此宣称新增功能。

普通系统确认弹窗不是半模态，不增加正文滚动标题。`bindSheet` 的系统背板、宽屏尺寸、键盘局部避让与原有二级转场继续使用原实现。

## 维护要点

1. 每个 SheetScrollFrame 使用原页面的 viewportId，滚动控制器由正文持有，不替换原生滚动实现。标题高度通过实际布局测量，适应长标题、换行及字体变化；不重复加系统状态栏安全区。
2. 正文 content builder 接收 topInset getter，在padding求值时调用，只用于首屏留白；标题与正文真正重叠，不对整页做前景模糊，也不将按钮纳入截图缓存。底部保存等操作区放在共享容器之外。
3. `viewportId + '-header'` 标识固定标题。`TaskEditor.sheetVisibleTop()` 和 `CheckInView.sheetVisibleTop()` 以该节点的窗口位置和测量高度计算输入上界；尺寸 px 转 vp，不改变原来的可见底边。截止日期错误定位也需预留标题高度。
4. 配额和普通详情处于互斥分支，分别使用不同的视口 ID；MaterialSection 的 viewportId 必须与各自实际 Scroll 一致。
5. 全部四处 showToast 调用（Index 两处、CheckInView、CheckInEditor）经过工厂。API 26 的 apiAvailable 保护使用独立外层 if；与能力查询写成同一个 `&&` 条件时，本机编译器无法认可版本保护。旧系统 / 材质不支持 / 系统禁用时保留原系统 toast；不要叠加 backgroundColor、backgroundBlurStyle 或全局 opacity。

## 文档来源与非视觉验证

通过项目 `scripts/deveco.ps1` 使用 npm 安装的 DevEco CLI，参考本地官方文档：

- `ui-design-hdsnavigation`：GRADIENT_BLUR、maskExtraHeight、标题 / 内容安全区、绑定滚动容器。
- `js-apis-promptaction`：ShowToastOptions.systemMaterial（API 26；系统默认 THICK，显式改为 ULTRA_THIN）。
- `uiMaterial` 材质样式与自动分档说明；不强制提高设备等级。

| 脚本 | 本轮运行断言 |
| --- | ---: |
| test-materials.mjs | 58 |
| test-editor.mjs | 118 |
| test-checkin-view.mjs | 191 |
| test-checkin-navigation.mjs | 107（静态 assert 105 处） |
| test-checkin-backfill.mjs | 72 |
| test-checkin-history.mjs | 34 |
| test-index-sheets.mjs | 22 |
| test-tutorial.mjs | 35 |
| test-tablet.mjs | 26 |

合计 **663 项运行断言通过**。新增行为回归覆盖 toast 档位 / 兼容性、标题遮挡下输入聚焦、截止日期定位和键盘可见底边。既有 VM 测试补齐新依赖；补卡结构测试改为检查共享容器内部滚动区，不把新增容器的 viewportId 当作额外材质卡片。

最终 npm DevEco CLI ArkTS 检查 **47 文件、0 error**，release 构建 **BUILD SUCCESSFUL**；生成 `entry/build/default/outputs/default/entry-default-signed.hap`，未部署。不沿用旧 HAP 哈希或设备截图。本机编译仍可能提示 TaskEditor 控制器设备 syscap 及混淆配置警告。自动测试不证明 ArkUI 动画观感、材质透明度或帧率；这些留给用户自行验收。

## 半模态标题可读性补充

`SheetScrollFrame` 在 HDS 模糊与实际标题之间增加独立线性渐变层：浅色白、深色黑，透明度从顶部 0x80，经 55% 高度处的 0x38，至底部 0x00；高度为实测标题加 24vp，与模糊尾部衔接。透明端保持相同 RGB，避免白色向透明黑插值导致灰边。叠层不参与触摸与无障碍命中，不改变标题、按钮或正文透明度。仅修改此半模态共享容器，首页、打卡主页面、设置与两个历史页面不增加该层。此次为轻量样式调整，不新增镜像实现的测试；执行 ArkTS 检查和 release 构建，未进行设备视觉验收或部署。

## 教程首屏遮挡修复

用户截图显示首条内容与副标题重叠，标题叠层左右留有硬边。原因：共享容器将测量高度作为普通数值传给Builder，正文可能保留首次80vp快照；教程根容器的左右22vp、顶部8vp内边距还缩窄了整个标题背景。

`SheetScrollFrame.content` 改传 `() => number`，正文padding渲染时调用getter，直接读取最新headerHeight；留白含24vp模糊尾部。全部调用方同步接口，避免其他半模态长标题出现同类失效。教程去掉根级水平 / 顶部padding，将其移入标题文字、正文与固定页脚；文字内容仍限制520vp，背景层铺满面板宽度。只增加初始留白，滚动后仍可正常下穿标题。

本轮47文件ArkTS检查、release构建成功；教程35、半模态22、编辑器118、补卡72、打卡导航107，共354项既有回归通过。未新增仅匹配样式实现的测试，未进行真机视觉验收，未部署；新产物版本为1.3.1。

教程首行留白追加调整：按用户反馈，将 TutorialView 正文在共享标题留白之外的顶部间距由4vp增至24vp，额外下移20vp（约一行）；其他半模态不变。
