# 沉浸光感按钮形变裁切修复

> 历史验证说明：文中主页次数配额按钮、`QuotaCardView` 与截图属于 2026-11-10 的验证场景。2026-11-11 起主页配额入口移除，次数配额仅在打卡页展示并默认置顶，见 [配额设计](CHECKIN-QUOTA-DESIGN.md)。共享按钮的材质、绘制余量与阴影修复仍适用；本文保留当轮过程和结果，不代表新页面布局已验收。

日期：2026-11-10。范围：PlanerHarmony 当前 V1.2.2 工作区；本次未修改版本、业务数据模型或桌面项目。

## 原因与处理

1. `entry/src/main/ets/components/MaterialButtonScope.ets` 原来把 Navigation 设为真实按钮尺寸并圆角裁切。原生材质发生位移/形变时，祖先裁切仍固定在原位置，截掉越界部分。Navigation 内部 NavBar / TitleBar 还有独立裁切，因此只把外层 `.clip(true)` 改成 false 不能保证解决。
2. 配额按钮曾使用 `QUOTA_BUTTON_INSET = 3vp` 扩大容器，内容 Row 同时绘制 `palette.panel`。这块静态底板不跟随按钮运动，造成额外外圈；此补丁已从 `QuotaCardView.ets`、`CheckInView.ets`、`CheckInEditor.ets` 移除，无引用的 `QuotaButtonMetrics.ets` 已删除。
3. 共享 scope 现在保持外层原宽高，在其内部绝对定位一个四边各扩 20vp 的透明 Navigation / TitleBar。标题中央放回原尺寸真实内容，外层允许绘制溢出；保留远端宿主的圆角裁切。`responseRegion` 默认限定到原内容区域；紧凑 `IconButton` 和日程编辑器 24vp 分组叉号通过 `touchExpansion` 显式传入原有 44vp 热区，避免宿主缩小它们的既有点击范围。绘制余量本身不增加点击范围。
4. `HistoryBackButton.ets` 复用同一 scope，保留自身图标、44vp 尺寸、材质及反馈清理逻辑。`MaterialTextButton.ets`、`IconButton.ets` 和其他既有调用方自动使用共享修复。
5. 配额按钮的加 / 减 / 关闭图片显式 `.draggable(false)`，避免按住图标时触发独立图片拖拽、产生悬浮副本；手势交给真实按钮的原生材质交互。
6. 保留原生 `interactive: true`、系统档位适配和按压反馈。未改 `MaterialSection` / `SheetMaterialSurface` 的非交互背景裁切，也未改滚动与转场的页面边界裁切。

## 修改约束

- 调用方仍传真实按钮尺寸，不能再以可见 padding 或不透明 Row 衬底补偿宿主裁切。
- 标题、Navigation、中央内容及外层均保持透明；真实按钮负责材质和圆角。
- 20vp 是当前布局的绘制余量，不是业务间距。现有正文最大宽度 1280vp、编辑半模态最大宽度 920vp；未来若支持更宽控件或系统交互发生变化，重新检查最大形变和投影。
- 修改宿主必须检查浅/深色拖动、释放、相邻按钮与空隙点击、键盘避让；静态截图与构建通过不能单独证明原生形变正确。
- 历史的关闭 clip 后方形残影见 [旧验收](EDITOR-LAYOUT-QA.md)，不能删除历史记录或将其当成本轮现象。本轮透明扩大宿主的真机画面未见该残影。

## 已执行验证

- npm 版 `@deveco/deveco-cli 1.3.9`：通过项目 `scripts/deveco.ps1` 查阅沉浸光感 FAQ / Navigation 与 clip 文档，release 构建成功并覆盖安装到连接的 API 26 手机。
- 构建保留既有 TaskEditor 两处控制器系统能力提示及混淆配置提示；无编译错误。
- Node 回归：`test-materials.mjs` 48、`test-checkin-navigation.mjs` 105、`test-editor.mjs` 116、`test-checkin-view.mjs` 175、`test-checkin-editor-groups.mjs` 35、`test-checkin-archive.mjs` 27，共 **506 项通过**。
- 手机真机：浅/深色新增按钮按住后向不同方向拖出原位置、释放，连续录像帧中形状完整并正常复位；浅色新增日程表单的关闭、分组和底部按钮无静态方底板。
- 未保存的新建打卡草稿：每周 / 按次数切换成功；加号 3→4、减号 4→3；点击输入框与加号之间空隙后仍为 3。草稿已关闭，没有创建计划。
- 主页配额按钮的静态外圈已消失；最终小按钮拖动录像中没有独立图片副本，材质形变与释放完整。
- 紧凑分组删除图标的可见32vp之外、既有44vp热区之内点击可正常打开确认；验证后已取消，没有删除分组。24vp编辑器叉号同样显式保留44vp热区，但本轮未单独做其边缘点击实测。
- 本轮只覆盖连接的 API 26 手机；没有把手机结果扩展为平板或中低档设备实测结论。既有材料档位回归包含在上述测试中。

本机验证文件位于被忽略的 `.tooling/button-overflow-20261110/`：`expanded-home.png`、`editor-light.png`、`home-dark.png`、`drag-light.mp4`、`drag-dark.mp4`、`drag-small-final.mp4` 及局部帧图。包含真实页面信息，勿将这些文件打包进公开文档或发行资源。`before/` 是本轮改动前代码备份；不要覆盖用户后续修改。

最终 HAP SHA256：`01ABC508CBE61156702E6E257EF36CC0858991C68A586D70EC55EE69A1CE5DF6`。同一路径后续构建会覆盖此产物。验证结束后，`data-verified.json` 与开始前 `data-before.json` 解析后的全部字段一致；浅色主题已恢复，无新增、删除或改写的业务记录。

## 参考入口

- npm CLI 文档：`开发指南/ArkUI_方舟UI框架/UI开发_ArkTS声明式开发范式/沉浸光感/沉浸光感常见问题/arkts-immersive-light-sense-faq`。
- 官方源码：[Navigation 内部 NavBar](https://github.com/openharmony/arkui_ace_engine/blob/master/frameworks/core/components_ng/pattern/navigation/navigation_model_ng.cpp)、[TitleBar 裁切](https://github.com/openharmony/arkui_ace_engine/blob/master/frameworks/core/components_ng/pattern/navigation/title_bar_pattern.cpp)、[原生材质交互参数](https://github.com/openharmony/arkui_ace_engine/blob/master/frameworks/core/common/visual_effect/component_material_interaction.cpp)。这些链接用于解释实现背景，master 分支会变化，不能替代当前 SDK 与真机验证。


## 后续调整：按钮轻阴影（2026-11-10）

前轮保留了系统原生投影。宿主不再按按钮大小裁切后，大范围原生投影完整显露，添加按钮底部接近绘制边界时会形成明显分界。现按反馈改为更贴近按钮的普通轻阴影，仍保留20vp透明绘制余量，不通过收紧裁切减小投影。

- `Appearance.ets` 的 `PlanerControlModifier` 和 `Materials.button()` 关闭 `applyShadow`，真实 Button 使用统一 `Materials.buttonShadow()`；原生材质、交互形变与按压反馈保留。
- 普通按钮：模糊半径8vp、下偏移2vp，浅色 `#10000000` / 深色 `#38000000`。紧凑按钮：半径4vp、下偏移1vp，浅色 `#08000000` / 深色 `#24000000`。均为 `fill:false`，不染黑通透内部。
- `QuotaCardView` 的主页次数加 / 减 / 关闭、≤32vp 的 `IconButton`、日程编辑器24vp分组叉号采用紧凑档；返回按钮沿用普通档。阴影附着真实按钮并随其运动，不新增静态投影底板；inactive和材质不支持分支清除普通阴影，避免复用节点残留。
- 半模态、底栏、确认框和分区投影未调整。不同设备仍由系统决定材质档位；本轮仅在已连接 API 26 手机验证外观。

验证：npm DevEco CLI release构建与覆盖安装成功；`test-materials.mjs` 48、`test-editor.mjs` 116、`test-checkin-navigation.mjs` 105、`test-checkin-view.mjs` 175，共444项通过。现有材质断言更新为按钮单层轻影、紧凑档更小更淡及回退清理，脚本断言数量未改变。

浅/深色主页均已核对；浅色主添加按钮和次数小按钮拖动录像中阴影随控件移动，未见原底部硬分界、静止阴影底板或形变裁切。原浅色主题已恢复，验证前后完整JSON业务数据一致。私有证据位于 `.tooling/button-shadow-20261110/`：`before.png`、`after-light.png`、`after-dark.png`、`drag-light.mp4` 与局部帧图；不要发布其中的用户页面数据。

本轮最终 HAP SHA256：`202A9300EF965E64540834E6116C54FEF36F199B9E8367A1EE6A917BA2392CFA`；前文哈希为上一轮构建的历史记录。


## 后续修复：浅色白卡上的高光对比（2026-11-10）

> 此节的灰色材质赋色方案已根据用户反馈撤回；不得作为当前实现或后续开发建议。现行方案见文末“恢复透明原生材质”。

减淡投影后，主页次数按钮的原生白色高光与纯白卡片背景融合。高光并未关闭：修复前局部截图中高光与卡片都是RGB(255,255,255)，按钮内部约(252,252,252)；主页添加按钮后方约(242,242,246)，因此仍能看见白色轮廓。不能用恢复大阴影来补偿该对比度缺陷。

- `PlanerControlModifier` 新增可选 `onPanel`，当前仅 `QuotaCardView.actionContent()` 开启。浅色普通态使用半透明中性材质赋色 `#0A000000`，使原生白色高光与材质内部有对比；没有新增描边层、不改变轻阴影、按钮几何或触摸区域。
- 深色普通态仍为原透明材质；强调/危险态保留原赋色。赋色继续经过 `Materials.adaptiveTint()`，低档与查询失败保持 `undefined`，不覆盖系统默认可读背板。材质缓存按最终tint区分，防止深浅色切换或其他按钮共用错误材质。
- `test-materials.mjs` 增加3项断言，共51项，验证白卡对比、明暗切换缓存隔离及强调/危险态保护，并扩充既有低档断言；README测试表同步。与编辑116、导航105、打卡视图175合计447项通过。
- npm DevEco CLI release构建、覆盖安装与启动冒烟通过。API 26手机已核对浅色小按钮高光、深色既有效果和切回浅色；主题恢复为原浅色，验证前后完整业务JSON一致。未将手机结果扩展为其他设备实测结论。

本轮私有证据在 `.tooling/button-highlight-20261110/`：`after-light.png`、`detail-light.png`、`verified-dark.png`、`final-light.png`。`after-dark.png` 是首次切换未成功时抓到的过渡画面，不能作为深色证据。最终 HAP SHA256：`72FB0B6CAC1976A28627E7CFB73521315FA4C626C98A67DB10DE037CEBAB0F03`。前文构建哈希与测试数量均为对应轮次历史记录。


## 恢复透明原生材质（2026-11-10）

用户明确要求小按钮不要呈灰色实心块，材质及高光与主页添加按钮一致，同时保留紧凑柔和阴影。已移除前轮 `#0A000000` 材质赋色。

- `PlanerControlModifier` 中，主页小按钮与普通添加按钮直接复用同一缓存的透明 `ULTRA_THIN` 材质对象，`lightEffect`、交互形变、赋色/档位处理完全一致。没有新增灰色底板或手工描边。
- `onPanel` 现在只用于普通态的接触投影。浅色白卡小按钮仍为4vp半径、1vp下偏移、`fill:false`，仅投影色从 `#08000000` 调至 `#18000000`，在轮廓外形成很短的柔和明暗差；按钮内部不染灰，远处没有旧的大范围投影边界。深色保持 `#24000000`，其它紧凑按钮不受影响。
- 20vp透明绘制余量、命中范围、业务动作和白卡布局均保留。白卡和页面的采样背景不同，不能承诺两处所有像素相同；验收标准为透明原生材质/高光一致、白色轮廓可辨、无额外灰色实心填充。
- 当前工作区版本配置为V1.3.0（1300000），此轮没有修改版本配置。

验证：npm DevEco CLI release构建及手机覆盖安装、启动冒烟通过。材质51、打卡视图175、导航105共331项回归通过；材质测试直接检查小按钮与添加按钮共用同一原生材质对象，阴影范围4vp/1vp及无额外描边，并保留深色、危险/强调态和低档回退检查。

连接的API 26手机已对照浅色小按钮/添加按钮，核查深色和切回浅色；浅色拖动录像确认按压高光与形变正常、无静态蒙版裁切。数据JSON与验证前完全一致，原浅色设置已恢复。私有证据：`.tooling/button-glass-20261110/light.png`、`detail-light.png`、`dark.png`、`drag-light.mp4`、`drag-frames.png`。这些含真实页面，勿发布到发行资源。

本轮最终HAP SHA256：`CBA87F9F911D3D00F7D13DBC29CB9EC1943336C793A59564D8576CADB10F1E69`。
