// 执行真实Scroll标题动效模型；不读取用户数据，不代替ArkUI渲染检查。
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const require = createRequire(import.meta.url);
let ts;
for (const candidate of [process.env.TYPESCRIPT_PATH, 'typescript',
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'].filter(Boolean)) {
  try { ts = require(candidate); break; } catch { /* 复用已安装工具链。 */ }
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH');
const source = readFileSync(new URL('../entry/src/main/ets/theme/ScrollHeaderMotion.ets', import.meta.url), 'utf8').replace(/@Observed\s*/, '');
const ScrollSource = { DRAG: 0, FLING: 1, EDGE_EFFECT: 2, SCROLLER: 3 };
const TouchType = { Down: 0, Up: 1, Cancel: 2 };
const sandbox = { exports: {}, ScrollSource, TouchType, Curve: { EaseOut: 'easeOut' } };
vm.runInNewContext(ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS } }).outputText, sandbox);
const Motion = sandbox.exports.ScrollHeaderMotion;
function fixture(content = 1000) { const m = new Motion(); m.setViewport(500); m.setContent(content); return m; }
let count = 0;
function assert(value, message) { if (!value) throw new Error(message); count++; }
let m = fixture();
assert(m.titleScale() === 1 && m.bounceScale() === 1 && m.translateY() === 0, '首次进入保持原字号和位置');
m.source(ScrollSource.DRAG); m.sample(30);
assert(Math.abs(m.titleScale() - 20.5 / 24) < 1e-9, '前30vp大标题连续缩到20.5的视觉字号');
m.sample(60);
assert(Math.abs(m.titleScale() - 17 / 24) < 1e-9 && Math.abs(m.titleScale(22) - 17 / 22) < 1e-9, '不同原字号都在60vp缩到17');
m.sample(300);
assert(Math.abs(m.titleScale() - 17 / 24) < 1e-9 && m.bounceScale() === 1, '后续滚动不再缩小，按钮不参与标题收放');
m.sample(15);
assert(m.titleScale() > 20.5 / 24 && m.titleScale() < 1, '下拉按当前位置同步放大，无归位阈值');
m.sample(-18);
assert(m.bounceScale() === 1.02 && m.titleScale() === 1.02, '顶部越界在完整标题上叠加2%回弹');
m.sample(-36);
assert(m.bounceScale() === 1.04, '越界翻倍形变同比翻倍');
m.sample(-30);
assert(m.translateY() === 4, '纵向使用既有正号非线性映射');
m.source(ScrollSource.EDGE_EFFECT); m.sample(-9);
assert(m.bounceScale() === 1.01, '系统回弹阶段按实际距离回落');
m.sample(0);
assert(m.titleScale() === 1 && m.translateY() === 0, '回正同帧恢复，无停止后补播');
m.sample(530);
assert(m.bounceScale() < 1 && m.translateY() === -4 && m.offset === 500, '底部以内容减视口计算越界，普通缩放不超出范围');
m.sample(480);
assert(m.bounceScale() === 1 && m.translateY() === 0, '底部尚有内容时不提前触发');
m.source(ScrollSource.SCROLLER); m.sample(-30);
assert(m.bounceScale() === 1 && m.translateY() === 0, '程序定位不播放越界反馈');
m.source(ScrollSource.SCROLLER); m.sample(60);
assert(Math.abs(m.titleScale() - 17 / 24) < 1e-9, '程序定位后基础标题尺寸仍与页面实际位置一致');
m = fixture(200); m.source(ScrollSource.DRAG); m.sample(30);
assert(m.offset === 0 && m.bounceScale() < 1, '短内容页没有虚构滚动进度，仍支持下边界回弹');
m.sample(-30);
assert(m.titleScale() > 1 && m.translateY() === 4, '短内容页顶部回弹正常');
m.touch(TouchType.Down); m.stop();
assert(m.overscroll === 30, '按住停顿收到停止回调不清除当前回弹');
m.touch(TouchType.Up); m.stop();
assert(m.overscroll === 0, '松手停止后清理残留');
m.touch(TouchType.Down); m.sample(-30); m.touch(TouchType.Cancel);
assert(m.overscroll === 0, '触摸取消清理反馈');
const other = fixture(); other.source(ScrollSource.DRAG); other.sample(-18);
m.source(ScrollSource.DRAG); m.sample(-36); m.disappear();
assert(other.overscroll === 18 && m.overscroll === 0, '各页实例独立，离场不影响其它页');
m = fixture(); m.source(ScrollSource.DRAG); m.sample(400); m.setContent(700);
assert(m.offset === 200 && m.overscroll === -200, '内容高度改变后重算实际边界');
m.setViewport(0);
assert(m.overscroll === 0, '未测得有效视口时不生成错误回弹');
m = fixture(); m.source(ScrollSource.DRAG); m.sample(-6000);
assert(m.bounceScale() === 1.08 && m.translateY() < 12, '极端位移有界且平滑');
m.read({ currentOffset: () => { throw new Error('未绑定'); } });
assert(m.overscroll === 0, '控制器未绑定不崩溃、不残留形变');
// 执行真实最小字号状态机，显式控制动画完成顺序以覆盖反向与离场竞争。
function pulseFixture(content=1000) {
  const motion=fixture(content), calls=[];
  const ui={animateTo:(options,change)=>{ calls.push(options); change(); }};
  const settle={curve:'nativeSpring'};
  const read=(y,source=ScrollSource.DRAG)=>{motion.source(source);motion.read({currentOffset:()=>({yOffset:y})},ui,settle);};
  return {motion,calls,read};
}
let p=pulseFixture();p.read(59);
assert(p.calls.length===0 && p.motion.minimumScale===1,'未到最小字号前不启动独立动画');
p.read(60);
assert(p.calls.length===1 && p.motion.minimumScale===0.96 && Math.abs(p.motion.titleScale()-17/24)<1e-9,'到最小字号只轻压外层，基础跟手比例不变');
p.read(65);p.read(90);
assert(p.calls.length===1,'继续上滑不重复触发');
p.motion.stop();p.calls[0].onFinish();
assert(p.calls.length===2 && p.calls[1].curve==='nativeSpring' && p.motion.minimumScale===1,'停止不补播，已有轻压按非线性弹簧回到基准');
p.calls[1].onFinish();p.read(59);p.read(60);
assert(p.calls.length===2,'阈值附近微小反向不连续弹跳');
p.read(48);p.read(60);
assert(p.calls.length===3 && p.motion.minimumScale===0.96,'展开超过重新触发距离后允许下一次最小字号反馈');
const oldFinish=p.calls[2].onFinish;p.read(58);const cancelled=p.calls.length;oldFinish();
assert(p.motion.minimumScale===1 && p.calls.length===cancelled,'反向立即恢复跟手，迟到轻压回调不再启动弹簧');
p=pulseFixture();p.read(80,ScrollSource.SCROLLER);
assert(p.calls.length===0 && p.motion.minimumScale===1,'程序定位不播放最小字号反馈');
p=pulseFixture();p.motion.source(ScrollSource.DRAG);p.motion.read({currentOffset:()=>({yOffset:80})});
assert(p.calls.length===0,'只同步几何或历史页读取不传动画上下文时不触发');
p=pulseFixture(575);p.read(60);p.read(85);
assert(p.calls.length===0 && p.motion.bounceScale()<1,'短页达到最小字号后只播放触底回弹');
p=pulseFixture(540);p.read(90);
assert(p.calls.length===0,'不足60vp的短内容不制造最小字号事件');
p=pulseFixture();p.read(60);const leaving=p.calls[0].onFinish;p.motion.disappear();const left=p.calls.length;leaving();
assert(p.motion.minimumScale===1 && p.calls.length===left,'离场清理反馈并拒绝过期完成回调');
p=pulseFixture();p.read(60);p.calls[0].onFinish();p.motion.touch(TouchType.Cancel);
assert(p.motion.minimumScale===1 && !p.motion.minimumActive,'弹簧归位阶段收到触摸取消也终止反馈');
// 固定标题依赖原生空间渐变；将列表绑定给 HDS 会在快滑时短暂丢失模糊。
for (const page of ['HistoryView', 'CheckInHistoryView', 'SettingsView', 'CheckInView']) {
  const view = readFileSync(new URL(`../entry/src/main/ets/components/${page}.ets`, import.meta.url), 'utf8');
  const navigation = view.slice(view.lastIndexOf('HdsNavigation()'));
  assert(navigation.includes('ScrollEffectType.GRADIENT_BLUR') && /enableScrollEffect:\s*false/.test(navigation) &&
    !navigation.includes('.bindToScrollable(') && !navigation.includes('BlurStrategy.DISABLE') &&
    !navigation.includes('.linearGradientBlur('), page + ' 的原生渐变独立于列表滑动');
}
console.log(`页面标题动效：${count} 项通过。`);
