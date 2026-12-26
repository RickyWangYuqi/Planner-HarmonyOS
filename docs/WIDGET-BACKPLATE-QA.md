# 桌面背板对照实验

Mate 80 Pro Max，API 26，系统 7.0.0.130。独立包 com.example.planerblurprobe，调试签名。序笺未覆盖安装，实验前后私有 data.json 的 SHA-256 一致。测试包已卸载。

## 可复现条件

- 两个动态 ArkTS Form 使用同一透明根组件与固定白色、深蓝色两行样例。除名称和识别字母外，变量为 form_config.json 中的 enableBlurBackground。A 为 false，B 为 true。未声明 transparencyEnabled。模块启用 ohos.arkui.UIMaterial.state。已从签名 HAP 核对配置。
- 用桌面卡片选择器添加 A、B 的 1×2 实例和 B 的 2×4 实例。通过 hidumper 的 FormMgr 核实实例，使用 RenderService 的 RSTree 对照当前页 FormItem、其同区域效果节点与 innerAbsDrawRect。不同卡片处于同一壁纸的不同位置，未修改壁纸和主题。不要以预览图代替桌面结果。
- 签名测试包 SHA-256 为 1C95EFC338CC94ADA5FDC9D75EAB168D005B85FD3E746F93D36EC2C71CC52103。截图只在本机留存卡片区域。

## 观察

| 对象 | FormItem 主体 | 对应效果节点 RefractParams (x, y, z) |
| --- | --- | --- |
| 天气 OneMulTwoRealTimeCard 1×2 | HasFrostedGlassEffect | −0.1, 0.1, 0.2 |
| 运动健康 step_card_entry / widget 1×2 | HasFrostedGlassEffect | −0.2, 0.1, 0.1 |
| A 1×2 | 未见主体标记，白底 | 独立边缘层 0, 0, 0 |
| B 1×2 和 2×4 | 未见主体标记，有 UseEffect | 独立边缘层 0, 0, 0 |

A、B 小卡的边缘层相同。B 小卡初见深色，随后与大卡一起呈浅色，原因未隔离。深色时深蓝文字对比差，浅色时白字接近消失。运动健康在两次采样间同步改变了前景和背景明暗。

## 判断边界

[官方配置](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/arkts-ui-widget-configuration/)将该开关定义为模糊背板。此次看到了宿主背板变化，未复现天气和步数卡主体的非零折射。渲染树字段只用于同机比较，无法据此断定系统应用的具体接口或权限。没有足够依据将其作为官方沉浸光感选项上线。旧的组件内模糊实验另见[历史记录](WIDGET-BLUR-QA.md)。

## API 26 公开接入结论

序笺以普通第三方 ArkTS 桌面卡片发布，在本次 API 26 公开 SDK 下，无法指定与天气和运动健康小卡相同的桌面主体折射材质。此判断限定于公开、可支持的开发方式。系统内部选择条件及合作渠道未获证实。

- **排除兼容版本影响**。在独立工程中保持 compileSdkVersion、targetSdkVersion、compatibleSdkVersion 均为 26.0.0。只引入 @kit.ArkUI 的 uiMaterial，把透明背景换成 `.systemMaterial(new uiMaterial.ImmersiveMaterial())`。未使用设备判断、样式枚举或其他可疑接口。CompileArkTS 报 11706006，明确指出 ImmersiveMaterial 不支持 form application。恢复后测试源码哈希与实验前一致。
- **核对效果归属**。同次采样中，WindowManagerService 的 SCBDesktop 进程号与两张系统小卡 FormItem 上 MaterialShader 的提交进程号相同。它们的 FrostedGlassEffect 参数与上表一致。这说明效果设置在桌面宿主节点，无法由此推断宿主按包名、权限或其他条件选择材质。
- **核对公开能力**。[uiMaterial](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/arkts-apis-uimaterial/) 的 Material 基类标注卡片能力，具体 ImmersiveMaterial 构造器不具备该标注。普通布局容器不在支持全页面生效的例外范围内。HDS 标题栏和页签材质没有桌面卡片背板入口。
- **核对宿主配置**。Form Kit 的 renderingMode 选择色彩模式，enableBlurBackground 选择模糊背板，[透明背板开放能力](https://developer.huawei.com/consumer/cn/doc/harmonyOS-guides/arkts-ui-transparent-backplate-form-development/)允许透明区域。公开配置表及本机 SDK 的 modulecheck/forms.json 未给出选择该主体材质的字段，也未查到有这一用途的公开 metadata 键。两张系统小卡的 transparencyEnabled 均为 0。没有将透明权限视为材质授权，也未申请该权限。

如果未来 Form Kit 明确开放主体材质配置，或 SDK 为具体材质构造器和卡片根容器同时提供支持，再用同机同尺寸对照复验。

## 2026-12-23 · 实时毛玻璃通透度

现有毛玻璃使用系统模糊背板。此次只检查提高实时透出量的可能性。真机为 Mate 80 Pro Max，使用独立的 2×4 测试卡。没有使用截图或壁纸素材作为卡片背景。

- 桌面渲染树在 UseEffect 层上方绘制 Alpha 为 0.9 的白色层，应用的卡片内容在后面的独立 FormComponent 中绘制。0.9 是本次浅色实测值，不能据此推断所有主题和设备。
- 对照了 COLOR_BURN、COLOR_DODGE、DST_OUT、FAST 和 OFFSCREEN 混合，以及关闭应用侧 renderGroup、叠加亮度、对比度、饱和度和不同半径的背景模糊。混合可能产生纯灰或黑色块，未能稳定增强壁纸纹理。该调试签名下，声明 transparencyEnabled 和 autoColor 后，FormMgr 静态、运行记录的透明标记均为 0。未测试已获透明背板授权的签名。
- 最后一组从上至下为透明根容器、COMPONENT_ULTRA_THIN、backdropBlur(18)。在相同桌面分别取静止和滑动中的一帧。卡片左缘由 x=79 移至约 −138，文字中心横移约 217 像素。排除文字和边缘后，比较 RGB 三通道均值的绝对差，在固定屏幕坐标和跟随卡片坐标下，上区分别约 0 和 5.29，下区约 0.23 和 5.10。中区采样均为纯白。背景纹理随壁纸坐标变化，额外滤镜未提高通透度。两帧对照不能证明每一帧都刷新。
- 保留已部署的实时模糊。实验包和临时截图已清理，序笺 data.json 实验前后校验值一致。

## 2026-12-26 · 获批透明背板后的真机复测

Mate 80 Pro Max，HarmonyOS 7.0.0.130，API 26。以下结果仅针对这台设备上的序笺 2×4 动态卡片。前文关于未申请、未获授权的描述对应早期实验。

**签名验证**　DevEco Studio 关联已注册的序笺，在签名配置的开放能力中勾选 Back transparent card。核实调试 Profile 的 app-identifier 与审批通知一致，且含 `com.huawei.service.desktop.transparentForm`。同包名的旧自动签名不含该能力。旧标识向新标识覆盖安装报 9568332，保留数据卸载后仍冲突。涉及重装时须先核验最新备份并确认迁移。旧桌面实例 ID 不应回写。

**对照方法**　核对签名 HAP 里的 form_config.json、FormMgr 静态登记和桌面实例。保持壁纸、位置、样例日程与左侧不透明进度区相同，测量右侧列表。下表底色百分比指列表底色不透明度。截图是样稿，未使用壁纸截图绘制卡片。

| 样稿 | 配置与观测 |
| --- | --- |
| A（画面标识 AD）、B | 70% 浅底，均开启透明。仅 B 另开 enableBlurBackground。两者透明标记为 1，宿主均无 UseEffect 模糊层。 |
| G、I、L | 40% 浅底。G 仅透明，I 仅系统模糊，L 从 I 切到两者同时开启。I 有 UseEffect 和 Alpha 0.9 的宿主深色层。L 恢复为 G 的画面，未见系统小卡的折射效果。 |
| C、D、J | 透明背板下，C 在 70% 底上使用 backdropBlur(18)，D 在 40% 底上使用 backdropBlur(100)。D 的渲染节点有半径 58.2，但画面与 J 的约 64% 无滤镜底色接近，仍能看清壁纸线条。 |
| E、H | E 使用 COMPONENT_ULTRA_THIN，泛白且仍有轮廓。H 将 backdropBlur(100) 放到独立父层并关闭 renderGroup，子层保留 40% 底色，纹理与 G 接近。 |
| M | 60% 深色列表配白字，壁纸仍有明显线条。只验证了当前壁纸。 |

**复核数据**　截取桌面 (79, 614) 起的 1161×533 区域。取卡片内 x=[935,1115)、y=[48,474) 的无字区域，按 RGB 通道计算平均绝对差（0–255）。A/B 和 G/L 均为 0，G/H 为 0.76，D/J 为 1.33。用三通道均值的水平相邻像素绝对差第 99 百分位衡量边缘，G、H 均为 40，I 为 1。G 滑动中左移 237 像素，取 x=[421,690)、y=[422,490)，与静止帧同位置的平均绝对差为 0.09，与跟随卡片的区域差为 26.42。两帧表明透出的是实际壁纸，不能证明逐帧刷新。

`backgroundEffect`、`useEffect(true, EffectType.WINDOW_EFFECT)` 在卡片编译时均报 11706006。实测可用透明背板，未得到更通透的实时毛玻璃或官方沉浸光感。保留原系统模糊和渐变选项。复测结束后恢复原功能构建，确认卡片原位、登记正确、恢复系统模糊，日程文件、恢复副本和教程进度与迁移前最新备份一致。
