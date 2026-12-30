// 执行真实滑块、手势回调和页面导航方法；动画环境只记录参数并立即提交状态。
// 不模拟 ArkUI 渲染、真实触摸、GPU 或读屏，不访问设备和用户数据。
import { createRequire } from 'node:module';
import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const require = createRequire(import.meta.url);
let ts;
for (const candidate of [process.env.TYPESCRIPT_PATH, 'typescript', path.join(root, '../Planer/node_modules/typescript'),
  'D:/Software/DevEco Studio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'].filter(Boolean)) {
  try { ts = require(candidate); break; } catch {}
}
if (!ts) throw new Error('请设置 TYPESCRIPT_PATH 指向现有 TypeScript 模块。');
function compile(source, filename) {
  const result = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS,
    target: ts.ScriptTarget.ES2021 }, fileName: filename, reportDiagnostics: true });
  const errors = (result.diagnostics || []).filter(value => value.category === ts.DiagnosticCategory.Error);
  if (errors.length) throw new Error(errors.map(value => value.messageText).join('\n'));
  return result.outputText;
}
const modules = new Map();
function model(name) {
  if (modules.has(name)) return modules.get(name);
  const filename = path.join(root, 'entry/src/main/ets/model', name + '.ets');
  const module = { exports: {} }; modules.set(name, module.exports);
  vm.runInThisContext('(function(require,module,exports){' + compile(readFileSync(filename, 'utf8'), filename) + '\n})',
    { filename })(request => model(path.basename(request)), module, module.exports);
  return module.exports;
}
const modelApi = { ...model('PlanerModel'), ...model('CheckInModel'), ...model('PlanerEngine'), ...model('CheckInEngine') };
const motionContext = { exports: {} };
const motionSource = readFileSync(path.join(root, 'entry/src/main/ets/theme/ScrollHeaderMotion.ets'), 'utf8').replace(/@Observed\s*/, '');
vm.runInNewContext(compile(motionSource, 'ScrollHeaderMotion.ets'), motionContext);
const ScrollHeaderMotion = motionContext.exports.ScrollHeaderMotion;
const componentDir = path.join(root, 'entry/src/main/ets/components');
const source = name => readFileSync(path.join(componentDir, name + '.ets'), 'utf8');
const filterSource = source('CheckInFilter');
const viewSource = source('CheckInView');
const toggleSource = source('CheckInToggleButton');
const appearanceSource = readFileSync(path.join(root, 'entry/src/main/ets/theme/Appearance.ets'), 'utf8');
const feedbackSource = appearanceSource.slice(appearanceSource.indexOf('export class ButtonFeedback'),
  appearanceSource.indexOf('const controlMaterials:')).replace('export class', 'class');
const timers = { next: 0, callbacks: new Map(),
  set(callback) { const id = ++this.next; this.callbacks.set(id, callback); return id; },
  clear(id) { this.callbacks.delete(id); },
  flush() { const current = [...this.callbacks.values()]; this.callbacks.clear(); current.forEach(callback => callback()); }
};
let now = 1000;
const TouchType = { Down: 0, Up: 1, Move: 2, Cancel: 3 };
function effect(options) { return { ...options, combine(other) { return effect({...options,combined:other}); },
  animation(value) { this.animationOptions=value; return this; } }; }
function callback(text, signature) {
  const at = text.indexOf(signature);
  if (at < 0) throw new Error('缺少真实回调：' + signature);
  let depth = 1;
  const start = at + signature.length;
  for (let index = start; index < text.length; index++) {
    if (text[index] === '{') depth++;
    if (text[index] === '}' && --depth === 0) return text.slice(start, index);
  }
  throw new Error('未闭合的真实回调：' + signature);
}
function argumentsOf(text, signature) {
  const at=text.indexOf(signature);
  if(at<0)throw new Error('缺少实际组件参数：'+signature);
  const scanner=ts.createScanner(ts.ScriptTarget.Latest,true,ts.LanguageVariant.Standard,text.slice(at));
  let depth=0;let end=0;
  while(true) {
    const kind=scanner.scan();if(kind===ts.SyntaxKind.EndOfFileToken)break;
    if(kind===ts.SyntaxKind.OpenParenToken)depth++;
    if(kind===ts.SyntaxKind.CloseParenToken && --depth===0){end=scanner.getTextPos();break;}
  }
  const call=text.slice(at,at+end).replace(/^\./,'');
  const ast=ts.createSourceFile('actual-arguments.ts','const actual='+call+';',ts.ScriptTarget.Latest,true,ts.ScriptKind.TS);
  const expression=ast.statements[0]?.declarationList?.declarations[0]?.initializer;
  if(ast.parseDiagnostics.length || !expression || !ts.isCallExpression(expression))throw new Error('参数解析失败：'+signature);
  return expression.arguments.map(argument=>argument.getText(ast));
}
function makeClass(name, text, appended = '') {
  const start = text.indexOf('@Component');
  const end = text.indexOf('  @Builder', start);
  if (start < 0 || end < 0) throw new Error('缺少组件方法边界：' + name);
  const core = text.slice(start, end);
  const watches = [...core.matchAll(/@Watch\('([^']+)'\)\s+(?:private\s+)?(\w+)/g)]
    .map(match => ({ method: match[1], field: match[2] }));
  const classSource = core.replace('@Component', '').replace('export struct ' + name, 'class ' + name)
    .replace(/@StorageProp\('[^']+'\)\s*/g, '').replace(/@Watch\('[^']+'\)\s*/g, '').replace(/@(?:Prop|State)\s+/g, '') + `
    getUIContext() { return {
      animateTo: (options, change) => { (this.testAnimations ||= []).push(options); change(); if(options.onFinish && !this.testDeferFinish)options.onFinish(); },
      createAnimator: options => ({ options, play() {}, cancel() { this.cancelled=true; } }),
      getHostContext: () => null,
      getFrameNodeById: id => this.testNodes?.get(id) || null,
      getMeasureUtils: () => ({measureTextSize: ({textContent,fontSize})=>({width:textContent.length*fontSize*(this.testDensity || 1)})}),
      vp2px: value => value * (this.testDensity || 1), fp2px: value => value * (this.testDensity || 1),
      px2vp: value => value / (this.testDensity || 1),
      postFrameCallback: callback => { (this.testFrames ||= []).push(callback); },
      postDelayedFrameCallback: (callback,delay) => { this.testFrameDelay=delay; (this.testFrames ||= []).push(callback); },
      getPromptAction: () => ({ showToast: options => { (this.testToasts ||= []).push(options.message); },
        showDialog: options => { this.testDialogOptions=options; return this.testDialogPromise || Promise.resolve({index:0}); } })
    }; }
    ${appended}
  }
  globalThis.ComponentClass=${name};`;
  const context = vm.createContext({ ...modelApi, ...model('../components/ToggleGuard'), console, ScrollHeaderMotion, TouchType, HitTestMode: {Default:'default',None:'none'},
    DismissReason: { PRESS_BACK: 0, SLIDE_DOWN: 3 },
    display: { getDefaultDisplaySync() { if (displayFailure) throw new Error('Display unavailable'); return { refreshRate: 60, supportedRefreshRates: displayRates }; } },
    Date: class extends Date { static now() { return now; } },
    LensRim: rimContext.exports.LensRim, ...glassMath.exports,
    LensFrame: class { constructor(fn){this.onFrame=fn;} },
    PathShape: class { constructor({commands}){this.commands=commands;} },
    LensReflection: class { update() {} refresh(_ui,style) { this.style=style; } clear() {} },
    SizeLens: class { constructor(labels) { this.labels=labels; } },
    ThemeColorMode: {DARK:true}, blendColor:model('../theme/CardAppearance').blendColor,
    Curve:{ EaseInOut:'ease-in-out' },
    Palette: class {}, Scroller: class {
      offset() { return {xOffset:0,yOffset:this.y??0}; }
      scrollTo(options) { (this.targets ||= []).push(options); }
      scrollBy(x,y) { (this.calls ||= []).push([x,y]); }
      scrollToIndex(index,smooth,align) { (this.indexCalls ||= []).push({index,smooth,align}); }
    },
    ScrollAlign: {START:'start'}, NestedScrollMode: { PARENT_FIRST:'parent-first', SELF_FIRST:'self-first' },
    Motion: { spring: () => ({ motion: 'spring' }), quick: () => ({ motion: 'quick' }) },
    TransitionEffect: { IDENTITY: {identity:true}, OPACITY:effect({opacity:true}),
      translate: options => effect({ translate: options }), asymmetric: (enter, exit) => effect({ enter, exit }) },
    Materials: { mode: palette => parseInt((palette.bg || "#ffffff").slice(1,3),16)<100, confirmation: (_palette, options) => options, toast: options => options },
    EditorMaterialRefresh: { request: () => {} },
    CheckInFocusFrame: class { constructor(callback) { this.callback=callback; } },
    curves: { springMotion: (...values) => values },
    setTimeout: callback => timers.set(callback), clearTimeout: id => timers.clear(id)
  });
  vm.runInContext(compile(feedbackSource + classSource, name + '.ets'), context);
  return { Class: context.ComponentClass, watches };
}
function watches(instance, bindings) {
  for (const binding of bindings) {
    let value = instance[binding.field];
    Object.defineProperty(instance, binding.field, { configurable: true, get: () => value,
      set(next) { if (Object.is(next, value)) return; value = next; instance[binding.method](); } });
  }
}
function filterClass(name, text) {
  const accessible = text.match(/\.accessibilityText\((this\.labels\[index\].+)\)\s*\n/)?.[1];
  if (!accessible) throw new Error('缺少实际筛选按钮无障碍文案');
  return makeClass(name, text, `
    accessibleFromView(index,mode) { return ${accessible}; }
    touchFromView(event) { ${callback(text, '.onTouch((event: TouchEvent) => {')} }
    panStartFromView(event) { ${callback(text, '.onActionStart((event: GestureEvent) => {')} }
    panUpdateFromView(event) { ${callback(text, '.onActionUpdate((event: GestureEvent) => {')} }
    panEndFromView() { ${callback(text, '.onActionEnd(() => {')} }
    panCancelFromView() { ${callback(text, '.onActionCancel(() => {')} }
  `);
}
let displayRates = [60, 120];
let displayFailure = false;
const glassMath = { exports:{} };
for(const name of ['LensMotion','LensProfile']) vm.runInNewContext(compile(source(name),name+'.ets'),glassMath);
const rimContext = { exports:{}, DrawModifier:class {invalidate(){}},
  require:name=>name==='./LensProfile'?glassMath.exports:({drawing:{ Brush:class {setAntiAlias(){}}, VertexMode:{TRIANGLES_VERTEXMODE:0},
    BlendMode:{SRC_OVER:3} }}) };
vm.runInNewContext(compile(source('LensRim'),'LensRim.ets'),rimContext);
const theme = filterClass('ThemeModePicker', source('ThemeModePicker'));
// 从打卡页封装的真实调用读取两档配置，手势和透镜均执行共用组件的方法。
const filter = { ...theme, options: vm.runInNewContext('(function(){return ' +
  argumentsOf(filterSource,'ThemeModePicker(')[0] + "}).call({selectedMode:'today',palette:{}})") };
const detailHeader = viewSource.slice(viewSource.indexOf('@Builder private detailHeader('), viewSource.indexOf('@Builder private modalHeader('));
const detailTitles = [...detailHeader.matchAll(/Text\((.+)\)\.fontSize\(/g)].map(value=>value[1]);
const modalBody = viewSource.slice(viewSource.indexOf('@Builder private modalBody('), viewSource.indexOf('@Builder private sheetContent('));
const materialGroups = [...modalBody.matchAll(/\.renderGroup\((.+)\)/g)].map(value => value[1]);
const detailAccess = modalBody.match(/\.accessibilityLevel\((.+)\)/)?.[1];
const detailHit = modalBody.match(/\.hitTestBehavior\((.+)\)/)?.[1];
const editorOffset = modalBody.match(/\.translate\(\{ x: (this\.selectedId[^\n]+) \}\)/)?.[1];
if (detailTitles.length!==3 || !detailAccess || !detailHit || !editorOffset) throw new Error('缺少真实详情标题、日期换行、隐藏条件或新建编辑转场');
const overview=viewSource.slice(viewSource.indexOf('@Builder private overview('),viewSource.indexOf('@Builder private detailHeader('));
const listFrameChain=overview.match(/\}\s*(\.width\([^)]*\)(?:\s*\.\w+\([^)]*\))*\.id\('checkin-plan-lists'\))/)?.[1];
if(!listFrameChain)throw new Error('缺少列表实际外框属性链');
const timelineBuilder=source('CheckInBackfill');
const view = makeClass('CheckInView', viewSource, `
  materialGroupsFromView() { return [${materialGroups.join(',')}]; }
  detailTitleFromView() { return ${detailTitles[0]}; }
  detailSubtitleFromView() { return ${detailTitles[1]}; }
  detailStartFromView() { return ${detailTitles[2]}; }
  detailAccessFromView() { return ${detailAccess}; }
  detailHitFromView() { return ${detailHit}; }
  editorOffsetFromView() { return ${editorOffset}; }
  panelStateFromView(open) { ${callback(viewSource,'onOptionsChange: (open: boolean): void => {')} }
  registerTimelineReturn(restore) { ${callback(viewSource,'onTimelineReturn: (restore: (() => void) | undefined): void => {')} }
  listFrameFromView() {
    const frame={}; const attributes={width(value){frame.width=value;return attributes;},clip(value){frame.clip=value;return attributes;},
      id(value){frame.id=value;return attributes;}};
    attributes${listFrameChain};return frame;
  }
  listResizeFromView(_old,size) { ${callback(overview,'.onSizeChange((_old: SizeOptions, size: SizeOptions): void => {')} }
`);
const toggle = makeClass('CheckInToggleButton', toggleSource, `
  touchFromView(event) { ${callback(toggleSource,'.onTouch((event: TouchEvent): void => {')} }
  clickFromView() { ${callback(toggleSource,'.onClick((): void => {')} }
  disappearFromView() { ${callback(toggleSource,'.onDisAppear((): void => {')} }
`);
function newFilter(type = filter, mode) {
  const instance = Object.assign(new type.Class(),type.options); watches(instance, type.watches);
  if (mode) instance.selectedMode = mode;
  instance.testSelections = [];
  instance.onSelect = value => { instance.testSelections.push(value); instance.selectedMode = value; };
  instance.aboutToAppear(); return instance;
}
function newView() {
  const instance = new view.Class(); watches(instance, view.watches);
  instance.data = new modelApi.AppData(); instance.data.currentDate = instance.data.lastRolloverDate = '2026-10-27';
  instance.data.checkIns = [Object.assign(new modelApi.CheckInItem(), {id:'a',name:'计划A',startDate:'2026-10-27'}),
    Object.assign(new modelApi.CheckInItem(), {id:'b',name:'计划B',startDate:'2026-10-27'})];
  instance.testActions = []; instance.testSheetChanges=[];
  instance.onAction = action => { instance.testActions.push(action); instance.data = modelApi.reduce(instance.data, action); };
  instance.onSheetChange = shown => instance.testSheetChanges.push(shown);
  instance.aboutToAppear(); return instance;
}
let passed = 0;
function assert(condition, message) { if (!condition) throw new Error(message); passed++; console.log('✓ ' + message); }
const close = (a,b) => Math.abs(a-b)<0.0001;

console.log('滑块变速、反向、停留与离场');
{
  const {LensMotion,LensProfile}=glassMath.exports;
  const peaks=[];
  for(const hz of [60,90,120,144]) {
    const step=1000/hz;
    const m=new LensMotion();
    let clock=0;
    m.reset(clock);
    function move(v,ms) {
      const samples=[];
      for(let i=0;i<Math.round(ms/step);i++) {
        clock+=step;
        if(v) m.move(clock,v*step/1000,v);
        else m.advance(clock);
        samples.push({strain:m.strain,lean:m.lean});
      }
      return samples;
    }
    const slow=move(75,300),fast=move(580,250),flip=move(-580,280),stop=move(0,520);
    const peak=points=>Math.max(...points.map(p=>p.strain));
    const dip=flip.findIndex(p=>p.strain<0);
    assert(peak(fast)>peak(slow)*2 && peak(fast)>fast.at(-1).strain && fast.at(-1).lean>0,
      hz+'Hz 加速时先拉长再回稳，前端鼓起');
    assert(flip[0].lean>0 && dip>0 && flip.slice(dip).some(p=>p.strain>0.08&&p.lean<-0.4),
      hz+'Hz 反向保留原惯性，先挤压再向反方向伸展');
    assert(stop.some(p=>p.strain<-0.02 && p.lean>0) && m.strain===0 && m.lean===0,
      hz+'Hz 急停时尾端回涌，持续按住后回到自然形态');
    peaks.push(peak(flip));
  }
  assert(Math.max(...peaks)-Math.min(...peaks)<0.01,'不同刷新率的反向拉伸峰值一致');
  const motion=new LensMotion();
  motion.reset(0);motion.move(16,6,340);motion.move(16,-5,NaN);
  assert(!motion.advance(1000)&&!motion.strain&&!motion.lean,'相同时间戳和长时间中断后无过期形变');
  let maxError=0;
  for(const width of [55,110,180,320]) {
    for(const lean of [-1,-0.55,0,0.55,1]) {
      const p=new LensProfile(width,50,lean,1);
      const reverse=new LensProfile(width,50,-lean,1);
      if (p.left.join+p.right.join>width+1e-6 || /NaN|Infinity/.test(p.commands()))throw new Error('窄槽曲线折返');
      // 单调凸曲面，两端接点不应有折角，最高点随运动方向平移。
      const dx=0.0001;
      for(const x of [p.left.join,p.apex,p.width-p.right.join]){
        const slopeBefore=(p.heightAt(x)-p.heightAt(x-dx))/dx;
        const slopeAfter=(p.heightAt(x+dx)-p.heightAt(x))/dx;
        if(Math.abs(slopeBefore-slopeAfter)>0.001)throw new Error('镜面接点出现折角');
      }
      for(let i=0;i<=100;i++) {
        const x=width*i/100;
        if(i>0 && i<100 && p.heightAt(x-width/100)+p.heightAt(x+width/100)>2*p.heightAt(x)+1e-6)
          throw new Error('镜面内凹');
        maxError=Math.max(maxError,Math.abs(p.heightAt(x)-reverse.heightAt(width-x)));
        if(!(p.heightAt(x)>=0 && p.heightAt(x)<=25))
          throw new Error('反向时曲面不对称或越界');
      }
    }
  }
  assert(maxError<0.0001,'窄槽、双档和三档轮廓在反向时连续镜像');
  const flat=new LensProfile(180,50,0),round=new LensProfile(180,50,0,1),shifted=new LensProfile(180,50,0.9,1);
  assert(flat.heightAt(45)===flat.heightAt(90) && round.heightAt(45)<round.heightAt(90) &&
    shifted.apex>90 && shifted.heightAt(shifted.apex)===25,'静止时保留原外形，浮起时镜面连续微鼓，峰值随方向移动');
}
{
  const s=newFilter(theme,'dark');s.resize({width:330});
  s.touchFromView({type:TouchType.Down});
  now+=16;s.panStartFromView({offsetX:10,velocityX:625});
  s.opticalMotion.onFinish();
  for(let i=2;i<=8;i++){now+=16;s.panUpdateFromView({offsetX:i*10,velocityX:625});}
  const shape=()=>[s.pillX(),s.pillWidth(),s.pillHeight(),s.visibleLean(),s.reflectionPosition()];
  const held=shape();
  assert(s.testFrames.length===1 && s.visibleLean()>0.35 && s.contour().commands.endsWith('Z'),
    '连续手势只排一条帧回调，裁切使用闭合的动态曲面');
  s.panEndFromView();
  assert(held.every((v,i)=>close(v,shape()[i])),'有方向的形变完整交接给松手首帧');
  const release=s.opticalMotion;
  release.onFrame(0.12);
  const recovering=shape();
  now+=16;s.touchFromView({type:TouchType.Down});
  assert(recovering.every((v,i)=>close(v,shape()[i])),'回落中按住接续未消失的曲面偏斜');
  s.panStartFromView({offsetX:-14,velocityX:-500});
  const previous=s.testFrames.shift();
  const current=shape();previous.onFrame();
  assert(s.testFrames.length===1 && current.every((v,i)=>close(v,shape()[i])),'旧帧不会覆盖反向拖动');
  s.aboutToDisappear();
  s.testFrames.shift().onFrame();
  assert(!s.testFrames.length && !s.visibleLean() && !s.visibleStretch(),'离场清理运动与延迟回调');
}
{
  // 同一落点松手，快甩应延续横向速度，停稳后的释放不应凭空滑动。
  for (const direction of [-1,1]) {
    const slider=newFilter(theme,'dark');
    slider.resize({width:330});
    slider.touchFromView({type:TouchType.Down});
    now+=16;
    slider.panStartFromView({offsetX:16*direction,velocityX:1000*direction});
    slider.opticalMotion.onFinish();
    for(let i=2;i<=5;i++){
      now+=16;
      slider.panUpdateFromView({offsetX:i*16*direction,velocityX:1000*direction});
    }
    const before=slider.reflectionPosition()*330;
    slider.panEndFromView();
    const end=165+direction*110;
    const release=slider.opticalMotion;
    release.onFrame(0.025);
    assert(slider.momentum*direction>0 && (slider.reflectionPosition()*330-before)*direction>0,
      '松手初段保留快甩的方向和速度 '+direction);
    let maxOver=0;
    for(let i=2;i<=80;i++) {
      release.onFrame(i/80);
      maxOver=Math.max(maxOver,direction*(slider.reflectionPosition()*330-end));
    }
    assert(maxOver>4 && maxOver<10 && close(slider.reflectionPosition()*330,end) && close(slider.momentum,0),
      '快速松手的吸附过冲不越出面板，最终准确居中 '+direction);
    release.onFinish();
    slider.aboutToDisappear();
  }
  // 末档后的手指位移不影响选择，但应能驱动镜心。停住、取消和重新按下都不继承过期的甩动。
  for(const hz of [60,90,120,144]) {
    const step=1000/hz;
    const m=new glassMath.exports.LensMotion();
    m.reset(0);
    let t=0;
    for(let i=0;i<Math.round(hz/6);i++) {
      t+=step;
      m.move(t,0,940,940*step/1000);
    }
    assert(m.lag===0 && m.releaseSpeed(t)>680 && m.releaseSpeed(t+150)===0,
      hz+'Hz 末档甩动保留真实速度，停留后冲量衰减为零');
    for(let i=0;i<Math.ceil(hz*0.032);i++){
      t+=step;
      m.move(t,-850*step/1000,940);
    }
    assert(m.releaseSpeed(t)<-300,hz+'Hz 突然反向优先使用最新位移');
  }
  function fling(from,dx,cancel=false) {
    const slider=newFilter(theme,from);
    slider.resize({width:330});
    slider.touchFromView({type:TouchType.Down});
    now+=16;
    slider.panStartFromView({offsetX:dx/8,velocityX:dx/0.128});
    slider.opticalMotion.onFinish();
    for(let i=2;i<=8;i++){
      now+=16;
      slider.panUpdateFromView({offsetX:dx*i/8,velocityX:dx/0.128});
    }
    const x=slider.reflectionPosition()*330;
    if(cancel)slider.panCancelFromView();else slider.panEndFromView();
    const release=slider.opticalMotion;
    release.onFrame(0);
    assert(close(slider.reflectionPosition()*330,x),'松手时镜心无跳变');
    const positions=[];
    const front=slider.pillX()+slider.pillWidth();
    let advance=0;
    for(let i=1;i<=60;i++){
      release.onFrame(i/60);
      advance=Math.max(advance,slider.pillX()+slider.pillWidth()-front);
      if(slider.pillX()<-11.001 || slider.pillX()+slider.pillWidth()>341.001)throw Error('滑块超出面板');
      positions.push(slider.reflectionPosition()*330);
    }
    if(!cancel && from==='dark' && dx>110) assert(advance>3,'甩向末档时前缘也随镜心滑行');
    release.onFinish();
    slider.aboutToDisappear();
    return positions;
  }
  const outer=fling('dark',151);
  assert(outer[0]>275 && Math.max(...outer)>282 && Math.min(...outer)<274 && close(outer.at(-1),275),
    '碰到末档后松手，镜心继续前行并越过落点回摆');
  const inner=fling('light',110);
  assert(inner[1]>inner[0] && Math.max(...inner)>176 && Math.min(...inner.slice(26))<164 && close(inner.at(-1),165),
    '甩到中间档后镜心有独立滑行和回摆，最终落回所选中心');
  const cancelled=fling('dark',151,true);
  assert(cancelled[0]<275 && close(cancelled.at(-1),165),'取消手势时无外冲，恢复原选择');
  const still=newFilter(theme,'dark');
  still.resize({width:330});still.touchFromView({type:TouchType.Down});now+=16;
  still.panStartFromView({offsetX:110,velocityX:900});still.opticalMotion.onFinish();
  now+=520;still.testFrames.shift().onFrame();
  still.panEndFromView();still.opticalMotion.onFrame(0.09);
  assert(close(still.reflectionPosition()*330,275) && close(still.momentum,0),
    '按住等滑块停稳再松手时没有残留横向冲量');
  still.aboutToDisappear();
}
console.log('1) 两项滑块初始化、尺寸、夹紧与主题动画一致性');
{
  const f = newFilter(); f.resize({width:300});
  assert(f.lens.labels.join(',')==='今天,全部计划' && close(f.reflectionPosition(),0.25) &&
    f.reflection.style==='checkin','打卡使用两档透镜，第一档倒影位于四分之一处');
  assert(f.selectedMode==='today' && f.selectedIndex()===0 && f.sliderX===0, '打卡筛选首次选中今天');
  assert(f.segmentWidth()===150 && f.pillWidth()===150 && f.pillHeight()===34 && f.pillY()===5, '两等宽槽位内的玻璃在44vp触控区中居中');
  f.selectedMode='all';
  assert(f.sliderX===150 && close(f.reflectionPosition(),0.75), '外部选择全部后滑块和倒影定位第二项');
  assert(f.accessibleFromView(1,'all')==='全部计划，已选中' && f.accessibleFromView(0,'today')==='今天',
    '固定筛选按钮的真实无障碍文案只标记当前项');
  f.resize({width:480});
  assert(f.sliderX===240 && f.segmentWidth()===240, '非拖动尺寸变化重新对齐当前项');
  const before=f.trackWidth; f.resize({width:0}); f.resize({width:NaN}); f.resize({width:'50%'});
  assert(f.trackWidth===before, '无效宽度不会污染滑块坐标');
  f.selectedMode='unknown';
  assert(f.selectedIndex()===0 && f.sliderX===0, '未知外部筛选值回退今天');
  f.select(99); f.select(-3);
  assert(f.lens.labels.join(',')==='今天,全部计划' && close(f.reflectionPosition(),0.25) &&
    f.reflection.style==='checkin','打卡使用两档透镜，第一档倒影位于四分之一处');
  assert(f.selectedMode==='today' && f.testSelections.slice(-2).join(',')==='all,today', '超范围索引被夹紧到两项边界');
  f.select(0.49); assert(f.sliderX===0, '不足半格回弹至第一项');
  f.select(0.51); assert(f.sliderX===240, '越过半格吸附第二项');
  const t=newFilter(theme,'light'); t.resize({width:720});
  f.snap(0); t.snap(0);
  assert(JSON.stringify(f.testAnimations.at(-1).curve)===JSON.stringify(t.testAnimations.at(-1).curve), '吸附使用与主题滑块相同的非线性弹簧参数');
  f.touchFromView({type:TouchType.Down});t.touchFromView({type:TouchType.Down}); now+=16;
  f.panStartFromView({offsetX:60});t.panStartFromView({offsetX:60});
  f.opticalMotion.onFinish();t.opticalMotion.onFinish();
  assert(f.lifted && t.lifted && f.pillHeight()>40,'打卡与主题拖动时都保持玻璃浮起');
  assert(close(f.pillWidth(),t.pillWidth()) && close(f.pillHeight(),t.pillHeight()) && close(f.pillX(),t.pillX()) && close(f.pillY(),t.pillY()),
    '相同槽宽和手势下伸缩及中心补偿与主题滑块一致');
  assert(f.fluidFrame && t.fluidFrame && close(f.lean,t.lean) && close(f.stretch,t.stretch),
    '打卡与主题的跟手使用相同速度响应与形变');
  f.aboutToDisappear();t.aboutToDisappear();
}
console.log('2) 实际拖动回调、取消、尺寸变化和迟到回调');
{
  const f=newFilter();f.resize({width:300});f.touchFromView({type:TouchType.Down});now+=16;
  f.panStartFromView({offsetX:75});
  assert(f.dragging && f.sliderX===75 && f.stretch>0 && f.stretch<=0.12, '真实手势开始进入局部跟手状态并限制伸长');
  assert(f.testFrames.length===1 && f.lean>0,'启动一次逐帧跟踪，手指向右时右端鼓起');
  for(let i=0;i<32 && f.testFrames.length;i++){now+=16;f.testFrames.shift().onFrame();}
  assert(f.stretch===0 && f.lean===0 && !f.testFrames.length,'手指停留时形变收敛，停止帧回调');
  f.resize({width:600});
  assert(f.sliderX===150, '拖动中尺寸变化保留所处槽位比例');
  f.panUpdateFromView({offsetX:75});
  assert(f.sliderX===150, '拖动中变宽后同一手指位置不跳回旧坐标');
  f.panUpdateFromView({offsetX:105});
  assert(f.sliderX===180, '变宽后新手指位移继续相对新基线跟手');
  f.panCancelFromView();
  assert(!f.dragging && f.sliderX===0 && f.stretch===0 && f.testSelections.length===0, '系统取消手势回到原选择且不提交筛选');
  const count=f.testAnimations.length;timers.flush();
  assert(f.testAnimations.length===count, '取消后没有迟到的放松动画');
  f.touchFromView({type:TouchType.Down});f.panStartFromView({offsetX:1000});f.panEndFromView();
  assert(f.selectedMode==='all' && f.sliderX===300, '越过右边界的拖动只提交全部计划');
  f.touchFromView({type:TouchType.Down});f.panStartFromView({offsetX:-1000});f.panEndFromView();
  f.opticalMotion.onFinish();
  assert(f.lens.labels.join(',')==='今天,全部计划' && close(f.reflectionPosition(),0.25) &&
    f.reflection.style==='checkin','打卡使用两档透镜，第一档倒影位于四分之一处');
  assert(f.selectedMode==='today' && f.sliderX===0, '越过左边界的拖动只提交今天');
  f.touchFromView({type:TouchType.Down});f.panStartFromView({offsetX:50});f.aboutToDisappear();
  const animations=f.testAnimations.length;timers.flush();
  assert(f.testAnimations.length===animations, '组件离场清理放松定时器');
}
{
  const f=newFilter();f.resize({width:300});const selections=[];
  f.onSelect=value=>selections.push(value); // 模拟父 Prop 还没返回的连续输入。
  f.select(1);f.select(0);
  assert(selections.at(-1)==='today' && f.sliderX===0, '连续点击最终选择不被延迟的父级Prop吞掉');
  f.aboutToDisappear();
}
{
  const t = newFilter(theme,'dark');
  t.resize({width:330});
  t.touchFromView({type:TouchType.Down});
  assert(t.pillHeight()===34,'按下首帧不改变外框几何');
  t.opticalMotion.onFinish();
  assert(t.lifted && t.pillHeight()===50 && t.reflection.style==='theme' && t.lens.labels[2]==='跟随系统',
    '主题选择器按下时抬起同一套玻璃透镜');
  t.touchFromView({type:TouchType.Up});
  assert(t.pillHeight()===50,'按住后松手首帧不提前缩回');
  t.opticalMotion.onFinish();
  assert(!t.lifted && t.pillHeight()===34 && !t.testSelections.length,'主题按住后松手不提前提交');
  t.sizePicker=true;
  assert(close(t.frostOpacity(),0.38) && t.lensScale()===1,'静止时保持雾面与原始字号');
  t.touchFromView({type:TouchType.Down});
  assert(t.lifted && t.testSelections.length===0, '按住尺寸滑块不提前切换尺寸');
  now+=16;
  const press=t.opticalMotion;
  press.onFrame(0.15);
  assert(t.pillWidth()>t.segmentWidth() && t.pillHeight()<34,'按下时先压扁展宽，再浮起');
  assert(t.compression>0 && t.frostOpacity()<0.38 && t.frostOpacity()>0.15,'轻压时雾面逐渐变薄');
  press.onFinish();
  assert(close(t.frostOpacity(),0.015+0.365*4/49) && close(t.lensScale(),1.175) && t.pillHeight()===50,'按住时轻微放大，保持少量雾面');
  t.panStartFromView({offsetX:30});
  t.opticalMotion.onFrame(0.5);
  assert(t.frostOpacity()<0.045 && t.frostOpacity()>0.015,'从按住到拖动连续变清');
  t.opticalMotion.onFinish();
  t.touchFromView({type:TouchType.Cancel});
  assert(t.lifted && t.dragging, '横拖接管触摸后保留透镜，交给手势结束或取消时回收');
  const center=t.reflectionPosition()*t.trackWidth;
  const lag=t.sliderX+t.segmentWidth()/2-center;
  assert(lag>0 && lag<=9,'右拖时镜心有界地滞后于手指，不改变选择目标');
  assert(close(t.pillX()+t.pillWidth()/2,center) && close(t.lensScale(),1.245) && close(t.frostOpacity(),0.015),
    '拖动伸缩时，放大文字与透镜共享移动中心');
  const prevH=t.pillHeight();
  t.panCancelFromView();
  assert(t.pillHeight()===prevH && close(t.pillX()+t.pillWidth()/2,center),'取消首帧保留镜心和被拉伸的高度');
  t.opticalMotion.onFinish();
  assert(!t.lifted && t.pillHeight()===34 && t.sliderX===110 && !t.testSelections.length, '取消拖动恢复原尺寸和悬浮高度');
  t.touchFromView({type:TouchType.Down});
  t.touchFromView({type:TouchType.Cancel});
  assert(!t.lifted && !t.testSelections.length, '滚动接管触摸时透镜收回');
  t.touchFromView({type:TouchType.Down});
  t.panStartFromView({offsetX:96});
  t.opticalMotion.onFinish();
  const shape=()=>[t.pillX(),t.pillY(),t.pillWidth(),t.pillHeight(),t.lensScale(),t.frostOpacity(),t.reflectionLight];
  const finalDrag=shape();
  t.touchFromView({type:TouchType.Up});
  t.panEndFromView();
  assert(!t.lifted && t.testSelections.join(',')==='system' && t.sliderX===220, '松手后仅提交一次目标选项');
  assert(shape().every((v,i)=>close(v,finalDrag[i])),'松手瞬间外框、雾面、倒影、文字均沿用拖动末帧');
  const release=t.opticalMotion;
  const releaseX=(110+96+55-t.fluid.lag)/330;
  assert(close(t.reflectionPosition(),releaseX),'松手瞬间倒影留在手指离开时的镜心');
  const before=t.reflectionLight;
  const startClarity=t.clarity;
  release.onFrame(0.2);
  assert(t.reflectionPosition()>releaseX && t.reflectionPosition()<(275+10)/330 && t.momentum>0 &&
    t.reflectionLight>0 && t.reflectionLight<before && t.clarity<startClarity && t.clarity>t.reflectionLight && t.elevation<1 && t.elevation>0.8,
    '吸附时倒影先淡出，同时开始平缓降落并逐渐恢复雾面');
  release.onFrame(0.5);
  assert(t.reflectionLight>0 && t.reflectionLight<t.clarity && t.elevation<1,'回落中段倒影先缓慢淡出，雾面与高度逐帧回落');
  const interruptedShape=shape();
  const interrupted=t.clarity;
  t.touchFromView({type:TouchType.Down});
  assert(shape().every((v,i)=>close(v,interruptedShape[i])),'重新按下从中途接续几何和材质');
  release.onFrame(0.9);
  release.onFinish();
  assert(release.cancelled && close(t.clarity,interrupted) && interrupted>0,'重新按下从当前帧接续，过期动画不会覆盖新状态');
  t.touchFromView({type:TouchType.Down});
  t.panStartFromView({offsetX:-96});
  t.opticalMotion.onFinish();
  assert(t.lifted && t.pillHeight()>40, '第二次反向拖动仍可抬起透镜');
  t.panEndFromView();
  t.opticalMotion.onFrame(0.8);
  assert(t.reflectionLight===0 && t.clarity>0,'落稳之前收掉可辨认的元素倒影');
  t.opticalMotion.onFinish();
  assert(close(t.frostOpacity(),0.38) && t.compression===0 && !t.opticalMotion,'松手后完整恢复雾面');
  assert(t.pillHeight()===34 && t.sliderX===110 && t.testSelections.join(',')==='system,dark', '连续切换后仍是悬浮滑块');
  t.aboutToDisappear();
}
{
  const picker=newFilter(theme,'light');
  picker.resize({width:330});
  picker.touchFromView({type:TouchType.Down});
  now+=16;
  picker.panStartFromView({offsetX:85});
  picker.opticalMotion.onFinish();
  picker.panEndFromView();
  picker.opticalMotion.onFrame(0.06);
  const previousX=picker.pillX()+picker.pillWidth()/2;
  picker.touchFromView({type:TouchType.Down});
  picker.panStartFromView({offsetX:-30});
  assert(picker.carryStretch>0 && picker.visibleStretch()<=0.14 &&
    close(picker.pillX()+picker.pillWidth()/2,previousX),'回弹中反拖沿用当前镜心且不叠加过量拉伸');
  picker.opticalMotion.onFinish();
  picker.panEndFromView();
  const settle=picker.opticalMotion;
  let opacity=picker.frostOpacity(), reflection=picker.reflectionLight;
  let contracted=false, rebounded=false;
  for(let i=1;i<=48;i++) {
    settle.onFrame(i/48);
    if(picker.visibleStretch()<-0.01) contracted=true;
    if(contracted && picker.visibleStretch()>0.003) rebounded=true;
    if(picker.frostOpacity()<opacity || picker.reflectionLight>reflection ||
      !close(picker.pillX()+picker.pillWidth()/2,picker.reflectionPosition()*picker.trackWidth))
      throw new Error('回落中出现反向闪变或镜心错位');
    opacity=picker.frostOpacity(); reflection=picker.reflectionLight;
  }
  assert(rebounded && close(picker.visibleStretch(),0),'松手后先收短再回弹，落稳时无残余拉伸');
  assert(close(opacity,0.38) && reflection===0 && close(picker.pillHeight(),34),
    '连续48个回落采样点内雾面单调恢复，倒影单调收敛，结束前已落稳');
  settle.onFinish();
  picker.aboutToDisappear();
}
{
  const t=newFilter(theme,'light');
  t.resize({width:330});
  t.touchFromView({type:TouchType.Down});t.panStartFromView({offsetX:100});
  t.opticalMotion.onFinish();t.panEndFromView();
  assert(!t.testSelections.length && t.sliderX===110,'主题横拖先吸附，不在松手帧触发整页重绘');
  t.opticalMotion.onFinish();
  assert(t.testSelections.join(',')==='dark','回落完成后提交一次目标主题');
  t.palette=model('../theme/Theme').paletteFor('ink',true);
  const old=t.inkTimer;
  assert(t.transitionInk==='#13141f' && t.contrastTint()==='#fafaff' && t.contrastTiming().delay===110,
    '由浅入深时先保持深字，底色经过中灰时翻为浅字');
  t.palette=model('../theme/Theme').paletteFor('ink',false);
  assert(!timers.callbacks.has(old) && t.transitionInk==='#fafaff' && t.contrastTint()==='#13141f' &&
    t.contrastTiming().delay===80,'明暗连续切换取消上一次动作，由深转浅先保持浅字再变深');
  timers.flush();
  assert(!t.transitionInk && t.maskingInk && t.contrastTint().startsWith('#00') && t.contrastTiming().duration===110,
    '恢复主题字色时沿用同一层遮罩，透明渐退');
  timers.flush();
  assert(!t.maskingInk && t.inkTimer===-1,'换色结束后，拖动不再进行额外离屏合成');
  t.palette=model('../theme/Theme').paletteFor('ink',true);
  const active=t.inkTimer;
  t.aboutToDisappear();
  assert(!timers.callbacks.has(active) && !t.maskingInk && !t.transitionInk,'离场回收过渡中的文字计时器');
  const rendering=source('ThemeModePicker');
  assert(rendering.match(/this\.inkMask\(\)/g)?.length===2 &&
    rendering.includes('this.maskingInk ? BlendMode.SRC_ATOP : BlendMode.NONE') &&
    rendering.includes('this.maskingInk ? BlendMode.SRC_OVER : BlendMode.NONE'),
    '同一处换色逻辑只覆盖玻璃内外的字形，关闭时恢复直接绘制');
}
{
  // 执行倒影节点的属性链，验证释放帧不会提前用静止尺寸重画网格。
  const view=source('ThemeModePicker');
  const surface=view.slice(view.indexOf('this.lensSurface()'),view.indexOf('.id(this.indicatorId'));
  assert(argumentsOf(surface,'.hitTestBehavior(')[0]==='HitTestMode.BLOCK_DESCENDANTS',
    '透镜及整行折射字形均不截获下方按钮的轻点');
  const draw=view.indexOf('.drawModifier(this.reflection');
  const layer=view.slice(view.lastIndexOf('Column()',draw),view.indexOf('\n    //',draw));
  const t=newFilter(theme,'system');
  t.sizePicker=true;
  t.resize({width:336});
  function geometry() {
    const node={
      width(w){this.w=w;return this;},height(h){this.h=h;return this;},
      drawModifier(){return this;},blur(){return this;},scale(s){this.transform=s;return this;}
    };
    vm.runInNewContext('(function(){return '+layer+'}).call(picker)',{picker:t,Column:()=>node});
    return {w:node.w,h:node.h,scale:node.transform,width:t.pillWidth(),height:t.pillHeight()};
  }
  const idle=geometry();
  t.touchFromView({type:TouchType.Down});
  t.panStartFromView({offsetX:-215});
  t.opticalMotion.onFinish();
  const drag=geometry();
  t.panEndFromView();
  const release=geometry();
  assert([drag,release].every(g=>g.w===idle.w && g.h===idle.h),'拖动和松手时倒影画布保持固定尺寸');
  assert([idle,drag,release].every(g=>g.scale.centerX===0 && g.scale.centerY===0 &&
    close(g.w*g.scale.x,g.width) && close(g.h*g.scale.y,g.height)),
    '从同一原点缩放倒影，果冻拉伸与回落时宽高均与外框匹配');
  t.aboutToDisappear();
}
{
  const rim = new rimContext.exports.LensRim();
  function rimFrame(width,height,clarity,dark) {
    let frame;
    rim.update(clarity,dark,'#5a49e0').drawFront({sizeInPixel:{width,height},canvas:{
      attachBrush(){},detachBrush(){},
      drawVertices(_mode,count,points,_uv,colors,num,indices) {
        frame={count,points,colors:[...colors],num,indices};
      }
    }});
    const {count,points,colors,num,indices}=frame;
    assert(num===indices.length && num%3===0 && indices.every(i=>i>=0&&i<count) &&
      count===points.length && count===colors.length,'弧边网格的三角形索引与颜色一一对应');
    const r=height/2;
    assert(points.every(p=>{
      const d=Math.hypot(Math.max(0,Math.abs(p.x-width/2)-(width/2-r)),p.y-r);
      return d>r*0.6 && d<=r+1e-5;
    }),'反光只在圆弧边缘，镜心保持通透');
    return frame.colors;
  }
  let detached=false;
  rim.drawFront({sizeInPixel:{width:360,height:114},canvas:{
    attachBrush(){},detachBrush(){detached=true;},drawVertices(){throw new Error('绘制失败');}
  }});
  assert(detached,'设备无法绘制边缘网格时仍释放画刷，不阻断后续绘制');
  for(const [w,h] of [[360,114],[600,114],[430,155]]) {
    const rest=rimFrame(w,h,0,false);
    const held=rimFrame(w,h,0.83,false);
    const dark=rimFrame(w,h,0.83,true);
    assert(rest.some((c,i)=>c!==held[i]) && held.some((c,i)=>c!==dark[i]),'侧壁随浮起加深，适配明暗');
    assert([...rest,...held,...dark].every(c=>(c&0xffffff)!==0xffffff),'弧面不绘制固定白色亮斑或白色描边');
  }
}
{
  // 用绘图调用的实际网格验证弧边与色散，不依赖设备分辨率。
  const lensContext = {
    exports: {}, DrawModifier: class { invalidate() {} },
    require: name => name==='./LensProfile'?glassMath.exports:({ drawing: { BlendMode:{ MULTIPLY:'multiply', SCREEN:'screen' },
      ImageFilter:{createBlurImageFilter:sigma=>sigma},TileMode:{DECAL:3},
      Brush: class { setAntiAlias() {} setColor() {} setBlendMode(value){this.mode=value;} setImageFilter(s){this.sigma=s;} } } }),
    RenderingContextSettings: class {},
    OffscreenCanvasRenderingContext2D: class {
      clearRect() {} fillText(label) { this.label=label; } getPixelMap() { return this.label; }
    }
  };
  vm.runInNewContext(compile(source('SizeLens'),'SizeLens.ets'),lensContext);
  const lens = new lensContext.exports.SizeLens(['2×2','2×4','4×4'],3,13);
  const passes=[],glints=[]; let depth=0,mode,sigma=0;
  const ctx = {sizeInPixel:{width:990,height:132},canvas:{
    attachBrush(brush){mode=brush.mode;},detachBrush(){mode=undefined;},
    saveLayer(rect,brush){depth++;sigma=brush?.sigma||0;},restore(){depth--;sigma=0;},
    drawPixelMapMesh(label,cols,rows,points,offset,colors) {
      (sigma>2?glints:passes).push({label,cols,rows,mode,depth,points:[...points],colors:[...colors]});
    }
  }};
  const luminance=color=>{
    const rgb=color.slice(-6).match(/../g).map(v=>parseInt(v,16)/255)
      .map(v=>v<=0.04045?v/12.92:((v+0.055)/1.055)**2.4);
    return 0.2126*rgb[0]+0.7152*rgb[1]+0.0722*rgb[2];
  };
  for(const picker of [newFilter(),newFilter(theme,'system')]) {
    const glass=new lensContext.exports.SizeLens(picker.labels,3,13);
    const n=picker.labels.length;
    assert(glass.w>4*13,'四字标签两侧保留字形边距');
    for(const preset of ['seasalt','forest','sunset','ink']) for(const dark of [false,true]) {
      picker.palette=model('../theme/Theme').paletteFor(preset,dark);
      const color=picker.labelColor();
      const a=luminance(color),b=luminance(picker.palette.accentSoft);
      assert((Math.max(a,b)+0.05)/(Math.min(a,b)+0.05)>=4.5,'文字与玻璃底色对比度 '+preset+(dark?' 深':' 浅'));
      passes.length=0;
      glass.update(0,330-330/n,330/n,34,color,dark).drawFront(ctx);
      const last=passes.at(-1);
      const center=(last.rows/2*(last.cols+1)+last.cols/2)*2;
      assert(passes.length===n && close(last.points[center],990*(1-0.5/n)) &&
        last.colors.every(v=>(v&0xffffff)===parseInt(color.slice(-6),16)),
        '末档标签按实际槽数居中并还原预设颜色');
    }
    picker.aboutToDisappear();
  }
  passes.length=0;
  lens.update(1,110,122,46,'#5a49e0').drawFront(ctx);
  assert(passes.length===3 && passes.every(p=>p.label==='2×4'),'镜心只处理当前标签并保留色散通道');
  const centerK=(passes[0].rows/2*(passes[0].cols+1)+passes[0].cols/2)*2;
  assert(passes.every(p=>close(p.points[centerK],495)&&close(p.points[centerK+1],66)) &&
    passes[1].points[centerK+14]>passes[2].points[centerK+14],'中心的笔画重合，离开镜心后在弧边以内逐渐分色');
  const ink=glints[0], inkMid=ink.cols/2, inkStep=ink.cols+1;
  const wallY=row=>ink.points[(row*inkStep+inkMid)*2+1];
  const bottom=Math.ceil(ink.rows/2);
  assert(glints.length===1 && ink.label==='2×4' && ink.colors.some(c=>c>>>24) &&
    wallY(0)<28 && wallY(ink.rows)>104 && wallY(0)>wallY(bottom-1) && wallY(bottom)>wallY(ink.rows),
    '同一张字形按入射位置分别折回上下内壁，避免复制两排文字');
  assert(ink.rows%2===1 && ink.colors.slice((bottom-1)*inkStep,(bottom+1)*inkStep).every(c=>(c>>>24)===0) &&
    ink.colors.every((c,i)=>!(c>>>24) || Math.abs(ink.points[2*i+1]-66)>42),
    '上下映像交界处透明，不把倒像画回镜心');
  glints.length=0;
  passes.length=0;
  lens.update(1,165,122,46,'#5a49e0').drawFront(ctx);
  assert(glints.length===2 && glints.every(g=>g.depth===1 && g.points.every(Number.isFinite) &&
    g.colors.some(color=>(color>>>24)>0) && g.colors.some(color=>(color>>>24)===0)),
    '拖至两档之间时，两端各自的笔画映到曲面并沿镜缘逐渐消失');
  assert(passes.length===6 && passes[0].label==='2×4' && passes[3].label==='4×4','跨档时左右镜缘各有三层字形');
  const [main,red,blue] = passes;
  const k=(main.rows/2*(main.cols+1)+main.cols/2)*2;
  assert(red.points[k]<main.points[k] && main.points[k]<blue.points[k] &&
    passes[4].points[k]>passes[3].points[k] && passes[3].points[k]>passes[5].points[k],
    '两端色散方向相反，偏移随弧边法线变化');
  assert(main.points[k]>495 && passes[3].points[k]<825 && main.points[k+1]===66,
    '径向弯折指向镜内，镜片中线保持水平');
  assert(passes.every(p=>p.points.every(Number.isFinite) && p.points.length===2*(p.cols+1)*(p.rows+1)),
    '各层顶点均有效且符合网格大小');
  passes.length=0;
  assert(blue.points[k]-main.points[k]>main.points[k]-red.points[k] &&
    blue.points[k]-red.points[k]<3*1.4,'短波偏折更大，弧面分色宽度限制在细笔画以内');
  assert(Math.abs(blue.points[k+main.cols-1]-red.points[k+main.cols-1])<Math.abs(blue.points[k]-red.points[k]),
    '内侧分色弱于弧边，避免整段文字泛彩');
  assert([main,red,blue].every(p=>p.points.every((v,j)=>j%2===0 ||
    Math.abs(v-66)<=3*lens.h*0.62)), '镜缘纵向拉伸限制在原字形高度的1.24倍内');
  function checkSpectrum(color,dark) {
    passes.length=0;
    lens.update(1,165,122,46,color,dark).drawFront(ctx);
    const channels=passes.slice(0,3);
    const target=Number.parseInt(color.slice(1),16);
    return depth===0 && channels.every(p=>p.depth===1 && p.mode===(dark?'screen':'multiply')) &&
      channels[0].colors.every((value,i)=>[0,8,16].every(shift=>{
        const component=v=>(v>>>shift)&255;
        let c=component(value);
        for(const p of channels.slice(1)){
          const f=component(p.colors[i]), weight=(p.colors[i]>>>24)/255;
          c+=weight*(dark?(255-c)*f/255:-c*(255-f)/255);
        }
        return Math.abs(c-component(target))<1;
      }));
  }
  assert(checkSpectrum('#5a49e0',false) && checkSpectrum('#1f8a4d',false),'浅色模式重叠通道还原主题色，混合仅限字形层');
  assert(checkSpectrum('#a69cff',true) && checkSpectrum('#ff9677',true),'深色模式滤色后保留主题文字的本色');
  passes.length=0;
  glints.length=0;
  lens.update(0,110,110,34,'#5a49e0').drawFront(ctx);
  assert(glints.length===0 && passes.length===3 && passes[1].label==='2×4' && close(passes[1].points[k],495),
    '放手后字形保留在同一层，恢复原位且无色边');
}
{
  const clock = new Map();
  let nextId = 0;
  const env = {
    exports:{}, DrawModifier:class {invalidate(){}},
    require:name=>name==='./LensProfile'?glassMath.exports:({image:{AntiAliasingLevel:{HIGH:3}},drawing:{
      ImageFilter:{createBlurImageFilter:(x,y,mode)=>({x,y,mode})},TileMode:{DECAL:'decal'},
      Brush:class {setAntiAlias(){} setColor(){} setImageFilter(f){this.filter=f;}}
    }}),
    setTimeout:fn=>{clock.set(++nextId,fn);return nextId;}, clearTimeout:id=>clock.delete(id)
  };
  vm.runInNewContext(compile(source('LensReflection'),'LensReflection.ets'),env);
  const glass = new env.exports.LensReflection(3);
  let layer=0;
  const gaussian=[];
  const samples=[], draws=[];
  const ui={
    getFrameNodeById:()=>({getMeasuredSize:()=>({width:960,height:480})}),
    getComponentSnapshot:()=>({get:async (id,options)=>{samples.push({id,options});return {
      id, getImageInfoSync:()=>({size:{width:360,height:60}}),
      createScaledPixelMap:async (x,y)=>({id:'tint',w:x*360,h:y*60})
    };}}),
    vp2px:v=>v*3,createAnimator:()=>({play(){this.onFinish();},cancel(){}})
  };
  const ctx={sizeInPixel:{width:360,height:138},canvas:{
    saveLayer(rect,brush){layer++;gaussian.push(brush.filter);},restore(){layer--;},
    attachBrush(){},detachBrush(){},
    drawPixelMapMesh(id,cols,rows,points,offset,colors){draws.push({id,layer,cols,rows,points:[...points],colors:[...colors]});}
  }};
  glass.refresh(ui,'list');
  glass.refresh(ui,'season');
  assert(clock.size===1,'连续更新预览合并成一次反射采样');
  await clock.get(nextId)();
  assert(samples.map(v=>v.id).join(',')==='lens-title-season,lens-preview-season' &&
    samples[1].options.region.bottom===204 && samples[1].options.scale<1,'只采样当前标题与示例卡片上部的缩略图');
  glass.update(1/6,0).drawFront(ctx);
  assert(draws.length===1 && draws[0].id.id==='tint' && draws[0].id.w===1 && draws[0].id.h===1 &&
    (draws[0].colors[2]>>>24)<26,'静止时只保留低于一成的环境色，不显示照片或文字');
  draws.length=0;
  glass.update(1/6,0.6).drawFront(ctx);
  glass.update(5/6,1).drawFront(ctx);
  const [,header,preview,,movedHeader,movedPreview]=draws;
  assert(draws.length===6 && header.id===movedHeader.id && preview.id===movedPreview.id &&
    header.id.id==='lens-title-season' && preview.id.id==='lens-preview-season',
    '每帧只保留环境色和各一层上下倒影，避免重复叠加导致发灰');
  assert(layer===0 && draws.every(d=>d.layer===(d.id.id==='tint'?0:1)) &&
    gaussian.length===2 && gaussian[0]===gaussian[1] && gaussian[0].mode==='decal' &&
    gaussian[0].x===gaussian[0].y && gaussian[0].x>3,'按住和拖动复用高斯滤镜，仅处理环境投影并恢复画布');
  const mid=preview.cols/2;
  assert([header,preview,movedHeader,movedPreview].every(d=>d.colors.every((c,i)=>{
    const x=d.points[i*2],y=d.points[i*2+1];
    return (c>>>24)<=124 && (x<108 || x>252 || y<17 || y>121);
  })), '环境映射只覆盖窄边，避开清晰的镜心，限制暗色叠加');
  assert(movedHeader.points[mid*2]<header.points[mid*2] &&
    movedHeader.points[mid*2]!==movedPreview.points[mid*2],'上下倒影对远近变化有不同的视差');
  assert(draws.every(d=>d.points.every((v,i)=>Number.isFinite(v) && v>=0 && v<=(i%2?138:360))),
    '折射和反射网格不越出绘制区域');
  assert(samples.length===2 && movedPreview.points[mid*2]<preview.points[mid*2],
    '玻璃右移时倒影向左移动且不重复采样');
  assert(header.points[mid*2+1]<69 && preview.points[mid*2+1]>69 &&
    preview.points[mid*2+1]>preview.points[(preview.cols+1+mid)*2+1],
    '倒影沿上下缘分布且预览图垂直翻转');
  assert(movedPreview.colors[mid]>preview.colors[mid] && movedHeader.points.every(Number.isFinite),
    '清透时倒影增强且网格有效');
  assert(preview.points[mid*2]!==preview.points[(preview.cols+1+mid)*2] &&
    (preview.colors[preview.cols-1]>>>24)===0,
    '网格远近层有视差，视野外的图案不挤进镜面');
  assert([preview,header,movedHeader,movedPreview].every(d=>d.colors.every((c,i)=>
    (i%(d.cols+1)!==0 && i%(d.cols+1)!==d.cols) || (c>>>24)===0)), '采样边界透明，倒影不会在镜内突然截断');
  glass.refresh(ui,'checkin');
  await clock.get(nextId)();
  assert(samples[2].id==='lens-title-checkin' && samples[3].id==='checkin-plan-lists' &&
    samples[3].options.region.bottom===84,'打卡倒影限制在统计与分节标题区域');
  draws.length=0;
  glass.clear();
  glass.drawFront(ctx);
  assert(!clock.size && draws.length===0,'关闭预览后清理倒影与定时器');
}
console.log('3) 实际页面导航、滚动控制器和过期焦点任务');
{
  const v=newView();v.openDetail(v.data.checkIns[0]);
  v.detailTextWidth=240;
  assert(v.detailSubtitleFromView()==='每天 · 10月27日起','同年日期随频率显示，省略年份');
  v.data.checkIns[0].startDate='2025-11-28';v.detailTextWidth=75;
  assert(v.detailSubtitleFromView()==='每天' && v.detailStartFromView()==='2025年11月28日起' &&
    v.splitStartLabel(),'跨年日期保留年份，空间不足时把整段日期移到下一行');
  v.data.checkIns[0].frequency='monthly';v.data.checkIns[0].monthDays=[1,4,8,12,15,19,20,24,26,30,31];
  v.detailTextWidth=165;v.testDensity=3;
  assert(v.splitStartLabel() && v.detailSubtitleFromView().endsWith('31 日') &&
    v.detailStartFromView()==='2025年11月28日起','月频率较长时保留频率和完整日期');
  v.detailTextWidth=620;
  assert(!v.splitStartLabel() && v.detailSubtitleFromView().endsWith(' · 2025年11月28日起'),'大屏重新测量后合并副标题');
}
{
  for(const later of [false,true]){
    const v=newView(); const item=v.data.checkIns[0];
    if(later)item.startDate='2027-01-03';
    v.createdPlanId=item.id;const calls=[];
    v.revealSection=(id,editor)=>calls.push({id,editor,all:v.showAll});
    v.sheetDisappeared();v.sheetDisappeared();
    assert(v.showAll===later && calls.length===1 && calls[0].all===later &&
      calls[0].id==='checkin-card-a' && !calls[0].editor,
      later?'非今日计划创建后先切到全部计划再定位，仅一次':'今日新建计划留在今天且只定位一次');
  }
}
{
  const v=newView();const before=JSON.stringify(v.data);
  assert(!v.showAll, '页面首次展示今天列表');
  v.switchList(true);const forward=v.listTransition();
  assert(v.showAll && forward.enter.translate.x>=360 && forward.exit.translate.x===-forward.enter.translate.x, '切到全部时新列表从右进入，离场距离覆盖最小窗口');
  const animations=v.testAnimations.length;v.switchList(true);
  assert(v.testAnimations.length===animations, '重复选择当前列表不重复启动转场');
  v.switchList(false);const backward=v.listTransition();
  assert(!v.showAll && backward.enter.translate.x===-forward.enter.translate.x && backward.exit.translate.x===forward.enter.translate.x, '快速切回今天时转场方向反转且距离不缩短');
  v.windowWidth=320;v.listResizeFromView({}, {width:288});const narrow=v.listTransition();
  assert(Math.abs(narrow.enter.translate.x)>v.windowWidth && Math.abs(narrow.exit.translate.x)>v.listViewportWidth,
    '窄手机窗口的进退距离都越过可见区域');
  v.windowWidth=1200;v.listResizeFromView({}, {width:760});const wide=v.listTransition();
  assert(Math.abs(wide.enter.translate.x)>v.windowWidth && Math.abs(wide.exit.translate.x)>v.listViewportWidth,
    '大屏受限内容宽度时仍以整个窗口距离完成进退');
  v.listResizeFromView({}, {width:1400});const resizing=v.listTransition();
  assert(Math.abs(resizing.enter.translate.x)>1400 && Math.abs(resizing.exit.translate.x)>1400,
    '布局先于窗口属性更新时按最新实测宽度覆盖整个列表');
  const frame=v.listFrameFromView();
  assert(frame.width==='100%' && frame.clip===true && frame.id==='checkin-plan-lists', '列表外框实际属性裁切进退内容，避免卡片留在页边');
  v.openDetail(v.data.checkIns[0]);
  assert(v.sheetShown && v.selectedId==='a' && v.modal==='detail', '详情入口选择条目并打开同一弹层');
  const detailSubtitle=v.detailSubtitleFromView();
  assert(v.detailAccessFromView()==='auto' && v.detailHitFromView()==='default', '详情可见时恢复正常触摸与无障碍访问');
  v.editSelected();
  assert(v.modal==='editor' && v.editorItem.id==='a' && v.editorItem!==v.selected(), '二级编辑使用独立草稿且保留当前条目');
  assert(v.detailTitleFromView()==='计划A' && v.detailSubtitleFromView()===detailSubtitle,
    '常驻详情在二级页动画期间保持自己的标题和副标题');
  assert(v.detailAccessFromView()==='no-hide-descendants' && v.detailHitFromView()==='none',
    '被二级页覆盖的详情同时屏蔽命中和全部无障碍子节点');
  v.editorItem.name='未保存';v.backToDetail();
  assert(v.modal==='detail' && v.selected().name==='计划A' && v.sheetShown, '编辑返回详情不关闭弹层也不保存草稿');
  const controllers=[];
  for(const modal of ['detail','editor','timeline','range']){v.showModal(modal);controllers.push(v.activeScroller());}
  assert(new Set(controllers).size===4, '常驻详情与三个二级内容不共享滚动控制器');
  v.sheetActive=true;v.focusedInput='old-field';v.scheduleFocusedInputScroll();
  const version=v.focusScrollVersion;let measurements=0;v.ensureFocusedInputVisible=()=>{measurements++;};
  v.showModal('detail');for(const frame of v.testFrames||[])frame.callback();timers.flush();
  assert(v.focusedInput==='' && v.focusScrollVersion>version && measurements===0, '二级切换废弃旧焦点帧和定时测量');
  assert(JSON.stringify(v.data)===before, '列表切换、二级进入和返回不修改业务数据');
  v.pressedButton='old';v.closeSheet();
  assert(!v.sheetShown && v.pressedButton==='' && v.testSheetChanges.at(-1)===false, '关闭弹层同步释放按压并通知父页面');
}
console.log('4) 等待确认期间更换条目不会把旧确认应用到新条目');
{
  const v=newView();v.openDetail(v.data.checkIns[0]);let resolve;
  v.testDialogPromise=new Promise(done=>{resolve=done;});
  const pending=v.confirmAction('CHECKIN_DELETE','删除A','确认A','已删除');
  v.requestedItemId='b';v.openRequestedItem();resolve({index:1});await pending;
  assert(v.testActions.length===1 && v.testActions[0].id==='a', '异步确认始终操作打开对话框时的条目');
  assert(v.data.checkIns.length===1 && v.data.checkIns[0].id==='b', '永久删除不会误删确认期间新选中的计划');
  assert(v.sheetShown && v.selectedId==='b' && v.modal==='detail', '旧确认完成不关闭或改写当前其他条目的页面');
  assert(v.detailTitleFromView()==='计划B', '常驻详情切换 selectedId 后标题立即跟随新条目');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);let resolve;
  v.testDialogPromise=new Promise(done=>{resolve=done;});
  const pending=v.confirmAction('CHECKIN_DELETE','删除A','确认A','已删除');
  v.openDetail(v.data.checkIns[1]);v.editSelected();resolve({index:1});await pending;
  assert(v.data.checkIns.length===1 && v.data.checkIns[0].id==='b', '新草稿打开期间旧删除确认仍只操作原条目');
  assert(v.selectedId==='b' && v.modal==='editor', '其他条目的确认完成不打断正在编辑的新草稿');
}
console.log('5) 实际半模态关闭拦截区分系统返回与直接关闭');
{
  let valid=true;
  for(const modal of ['editor','timeline','range']) {
    const v=newView();v.openDetail(v.data.checkIns[0]);v.showModal(modal);let dismisses=0;
    v.dismissSheet({reason:0,dismiss:()=>{dismisses++;}});
    valid=valid && v.modal==='detail' && v.sheetShown && v.selectedId==='a' && dismisses===0;
  }
  assert(valid, '有选中条目的所有二级页收到系统返回时只退回详情');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);let dismisses=0;
  v.dismissSheet({reason:0,dismiss:()=>{dismisses++;}});
  assert(dismisses===1 && v.modal==='detail', '详情页系统返回交给原生弹层关闭一次');
}
{
  const v=newView();v.openNew();let dismisses=0;
  v.dismissSheet({reason:0,dismiss:()=>{dismisses++;}});
  assert(dismisses===1 && v.selectedId==='' && v.modal==='editor', '新建页系统返回直接关闭，不进入空详情');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);v.editSelected();let dismisses=0;
  for(const reason of [1,2]) v.dismissSheet({reason,dismiss:()=>{dismisses++;}});
  assert(dismisses===2 && v.modal==='editor', '遮罩或下拉关闭原因不拦截为返回详情');
}
console.log('6) 新建与二级编辑分开转场，导航清理按钮按压');
{
  const v=newView();v.openNew();
  assert(v.editorOffsetFromView()===0,'新建表单只跟随半模态入场，不额外从右侧飞入');
  v.openDetail(v.data.checkIns[0]);v.modalWidth=620;v.editSelected();
  assert(v.editorOffsetFromView()===620 && v.navigationMoving && !v.testAnimations?.length,
    '二级页先在实测宽度外静态挂载，不在创建表单时启动动画');
  v.testFrames.shift().callback();
  assert(v.editorOffsetFromView()===620 && !v.testAnimations?.length, '首个布局提交后仍等待材质高度回填');
  v.testFrames.shift().callback();
  assert(v.editorOffsetFromView()===0 && !v.navigationMoving && v.testAnimations.at(-1).motion==='spring',
    '两次布局完成后只启动一次原生横向弹簧动画');
  v.buttonTouch('checkin-edit',{type:TouchType.Down});let stateAtAction='unset';
  v.tapButton(()=>{stateAtAction=v.pressedButton;v.backToDetail();});
  assert(stateAtAction==='' && v.modal==='detail','管理按钮执行页面切换前同步清理按压状态');
  v.buttonTouch('checkin-backfill',{type:TouchType.Down});v.showModal('timeline');
  assert(v.pressedButton==='','非按钮路径切换二级页面也清空旧按压');
}
console.log('6a) 动画生命周期、退场保留和迟到帧隔离');
{
  const v=newView();v.openDetail(v.data.checkIns[0]);v.editSelected();
  const first=v.testFrames.shift();v.testDeferFinish=true;v.backToDetail();first.callback();
  assert(v.modal==='detail' && v.modalProgress===0 && !v.testFrames.length,
    '预布局期间返回立即清理且不依赖空动画完成回调，旧入场回调失效');
  v.editSelected();const closingFrame=v.testFrames.shift();v.closeSheet();closingFrame.callback();
  assert(!v.navigationMoving && !v.sheetShown && !v.testFrames.length, '关闭弹层取消预布局回调和动画交互锁');
  v.openDetail(v.data.checkIns[0]);v.editSelected();const old=v.testFrames.shift();v.openDetail(v.data.checkIns[1]);old.callback();
  assert(v.selectedId==='b' && v.modal==='detail' && v.modalProgress===0 && !v.testFrames.length,
    '切换计划使旧计划的预布局回调失效');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);v.testDeferFinish=true;v.editSelected();
  v.testFrames.shift().callback();v.testFrames.shift().callback();
  const entering=v.testAnimations.at(-1);const scroller=v.detailScroller;
  assert(v.modalProgress===1 && v.navigationMoving && v.detailHitFromView()==='none',
    '原生动画结束之前保留交互锁，不把状态目标值误当视觉结束');
  entering.onFinish();v.backToDetail();const leaving=v.testAnimations.at(-1);
  assert(v.modal==='editor' && v.modalProgress===0 && v.navigationMoving && v.detailScroller===scroller,
    '退场动画中继续挂载完整子页和原详情控制器，避免先卸载导致画面跳变');
  leaving.onFinish();
  assert(v.modal==='detail' && !v.navigationMoving && v.detailScroller===scroller && v.detailHitFromView()==='default',
    '退场完成才卸载子页并恢复原详情命中和滚动位置');
  v.editSelected();v.testFrames.shift().callback();v.testFrames.shift().callback();const outdated=v.testAnimations.at(-1);
  v.openDetail(v.data.checkIns[1]);outdated.onFinish();
  assert(v.modal==='detail' && v.selectedId==='b' && v.modalProgress===0, '旧动画完成回调不能修改新打开的计划');
}
console.log('6b) 实时材质与转场刷新率');
{
  const v=newView();v.openDetail(v.data.checkIns[0]);
  assert(v.materialGroupsFromView().length===2 && v.materialGroupsFromView().every(value=>value===false),
    '详情与子页材质宿主初始均使用实时绘制，不缓存背景采样');
  v.editSelected();v.testDeferFinish=true;v.testFrames.shift().callback();v.testFrames.shift().callback();
  const entering=v.testAnimations.at(-1);
  assert(v.navigationMoving && v.materialGroupsFromView().every(value=>value===false),
    '入场中两页不切换为离屏缓存，避免按钮和分区背板消失');
  assert(entering.expectedFrameRateRange.expected===120 && entering.expectedFrameRateRange.max===120,
    '静止页面当前60Hz时仍按屏幕支持的120Hz请求入场动画');
  entering.onFinish();v.backToDetail();const leaving=v.testAnimations.at(-1);
  assert(leaving.expectedFrameRateRange.expected===120 && v.materialGroupsFromView().every(value=>value===false),
    '返回也请求最高刷新率且不切换材质渲染路径');
  leaving.onFinish();
  assert(v.materialGroupsFromView().every(value=>value===false), '转场完成不解除材质缓存，避免背景在终点突然出现');
  for (const maximum of [60,90,144]) {
    displayRates=[30,maximum];
    const range=v.navigationFrameRateRange();
    assert(range.expected===maximum && range.max===maximum && range.min===0,
      '刷新率请求适配设备支持上限：'+maximum+'Hz');
  }
  displayRates=[0,-1,Number.NaN,Number.POSITIVE_INFINITY];
  assert(v.navigationFrameRateRange().expected===120, '能力列表为空或无效时使用系统可修正的120Hz请求');
  displayFailure=true;
  assert(v.navigationFrameRateRange().expected===120, '查询屏幕失败不阻断页面切换');
  displayFailure=false;displayRates=[60,120];
}
console.log('7) 打卡切换按钮真实触摸回调不依赖 Up 才复位');
{
  const button=new toggle.Class();let callbacks=0;let pressedAtToggle=true;
  button.onToggle=()=>{callbacks++;pressedAtToggle=button.pressed;};
  button.touchFromView({type:TouchType.Down});
  assert(button.pressed && button.testAnimations.at(-1).motion==='quick','切换按钮按下保持快速弹簧反馈');
  button.touchFromView({type:TouchType.Move});
  assert(button.pressed && callbacks===0,'触摸移动不误提交打卡或撤销');
  button.touchFromView({type:TouchType.Cancel});
  assert(!button.pressed && callbacks===0,'触摸取消复位而不调用业务动作');
  button.touchFromView({type:TouchType.Down});button.touchFromView({type:TouchType.Up});
  assert(!button.pressed && callbacks===0,'正常释放只复位，业务动作只由点击回调产生');
  button.touchFromView({type:TouchType.Down});button.clickFromView();
  assert(!button.pressed && !pressedAtToggle && callbacks===1,'丢失 Up 的点击也先复位再只调用一次业务回调');
  button.touchFromView({type:TouchType.Down});button.disappearFromView();
  assert(!button.pressed && callbacks===1,'按钮被删除或页面离场时不留下按压也不触发业务');
}
{
  const button=new toggle.Class();button.future=true;button.completed=true;button.pressed=true;let callbacks=0;
  button.onToggle=()=>{callbacks++;};button.touchFromView({type:TouchType.Down});
  assert(button.pressed && callbacks===0, '未来已完成按钮允许按压，触摸本身不提前执行撤销');
  button.clickFromView();button.touchFromView({type:TouchType.Up});
  assert(callbacks===1 && !button.pressed, '未来已完成按钮点击提交一次撤销并清理按压，随后释放不重复提交');
  now+=400;
  button.completed=false;button.touchFromView({type:TouchType.Down});button.clickFromView();
  assert(callbacks===2 && !button.pressed, '同一组件撤销后可再次点击提前打卡');
  now+=400;
  button.completed=true;button.future=false;button.touchFromView({type:TouchType.Down});button.clickFromView();
  assert(callbacks===3 && !button.pressed, '日期到达当期后继续保持相同撤销交互');
}
{
  const button=new toggle.Class();button.buttonId='checkin-complete-a';let callbacks=0;
  button.onToggle=()=>{callbacks++;button.completed=!button.completed;};
  button.clickFromView();now+=311;button.touchFromView({type:TouchType.Down});button.clickFromView();
  assert(callbacks===1 && button.completed && !button.pressed, '快速双击只完成一次，不能把同一按钮刚显示的撤销也点掉');
  now+=89;button.clickFromView();
  assert(callbacks===2 && !button.completed, '连点保护从首次有效点击计时，400 毫秒后可撤销');
  button.buttonId='checkin-complete-b';button.clickFromView();
  assert(callbacks===3, '复用组件切换对象可立即操作');
  now-=500;button.clickFromView();
  assert(callbacks===4, '系统时钟回拨不会锁住切换按钮');
  now+=500;
}
{
  const button=new toggle.Class();button.historical=true;
  assert(button.label()==='补卡' && button.labelIcon(button.label())==='', '历史未完成按钮为补卡且没有完成勾号');
  button.completed=true;
  assert(button.label()==='撤销' && button.labelIcon(button.label())==='restore', '历史已完成使用同一按钮的撤销状态');
  button.completed=false;
  assert(button.label()==='补卡' && button.contentTransition().animationOptions.motion==='quick',
    '历史撤销后标签回到补卡并复用快速内部切换动画');
}
{
  for (const quota of [0,3]) for (const paused of [false,true]) {
    const v=newView();Object.assign(v.data.checkIns[0],{quota,paused});
    v.openDetail(v.data.checkIns[0]);v.detailScroller.y=80;
    const management=viewSource.slice(viewSource.indexOf('@Builder private managementSection('),viewSource.indexOf('@Builder private detailHeader('));
    assert(management.includes('.bindMenu(this.managementSection()') && management.includes('checkin-edit') &&
      management.includes('checkin-pause-resume') && management.includes('checkin-end'),
      '原生管理菜单保留编辑、暂停恢复和结束，次数 '+quota+'，暂停 '+paused);
    v.editSelected();v.backToDetail();
    assert(!v.testActions.length && !v.detailScroller.targets && !v.detailScroller.calls && v.detailScroller.y===80,
      '从管理菜单编辑后返回，不提交、不移动详情列表');
  }
}
{
  const v=newView();v.openNew();v.sheetActive=true;v.testDensity=2;
  v.sheetAreaKnown=true;v.sheetBottomVp=800;v.testNodes=new Map();
  v.sheetWindow={getWindowProperties:()=>({windowRect:{height:1600}}), off(){}};
  v.keyboardListener(480);
  assert(v.sheetInset(false)===240 && !v.sheetInset(true), '名称输入时主表单响应键盘高度');
  v.panelStateFromView(true); v.keyboardListener(600);
  assert(!v.sheetInset(false) && v.sheetInset(true)===300 && v.editorOptionsOpen, '步长或目标数字键盘只移动二级面板，主表单不重复避让');
  v.keyboardListener(0);v.panelStateFromView(false);v.keyboardListener(520);
  assert(!v.editorOptionsOpen && v.sheetInset(false)===260 && !v.sheetInset(true), '关闭二级面板后主表单仍能正常响应键盘');
  v.panelStateFromView(true);v.stopKeyboardObserver();
  assert(!v.editorOptionsOpen && !v.sheetActive && !v.keyboardInset, '主表单退场清理二级面板键盘状态');
}
{
  const v=newView();v.openNew();v.sheetActive=true;v.testDensity=2;v.safeTop=30;v.safeBottom=10;
  const node=(y,h)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y}),getMeasuredSize:()=>({height:h*2})});
  v.testNodes=new Map([['checkin-editor-scroll',node(100,600)],['checkin-editor-scroll-header',node(100,68)],
    ['checkin-rule-section',node(500,300)],['checkin-overview-scroll',node(0,780)],['checkin-card-a',node(800,120)]]);
  const frame=()=>v.testFrames.shift().callback();
  const show=(id='checkin-rule-section')=>{v.revealSection(id,true);frame();};
  const s=v.editorScroller;s.y=80;show();
  const first=s.targets[0];
  assert(v.testFrameDelay>0 && v.testFrameDelay<=120 && first.yOffset===188 && first.animation.curve==='ease-in-out' && first.animation.duration>=200 &&
    first.animation.duration<=340 && !first.animation.canOverScroll && !s.calls,
    '已滚动的编辑页在原偏移上只补足 108vp，使用有时长的动画且不越界');
  v.revealingEditor=false;
  v.testNodes.set('checkin-rule-section',node(200,300));show();
  assert(s.targets.length===1,'整个选择区已可见时不打断阅读');
  v.testNodes.set('checkin-rule-section',node(250,650));show();
  assert(s.targets[1].yOffset===154,'窄窗口放不下完整设置时从标题下开始展示');
  v.revealingEditor=false;
  v.testNodes.set('checkin-date-section',node(290,375));
  v.testNodes.set('checkin-editor-footer',node(620,80));
  v.keyboardInset=96;show('checkin-date-section');
  assert(s.targets[2].yOffset===133 && s.targets[2].animation && !v.detailScroller.targets,
    '日历按实际保存栏上沿避让，不重复扣掉键盘高度，不带动常驻详情');
  s.y=106;v.cancelReveal();
  assert(s.targets[3].yOffset===106 && s.targets[3].animation===false,'用户接管时停止在当前帧，没有回弹到旧位置');
  v.testNodes.set('checkin-date-section',node(140,260));show('checkin-date-section');
  assert(s.targets[4].yOffset===70,'展开区顶端被标题遮住时只往回滚动必要距离');
  v.revealingEditor=false;
  s.y=8;show('checkin-date-section');
  assert(s.targets[5].yOffset===0,'顶部回滚目标不为负值');
  v.revealingEditor=false;
  s.y=80;
  v.revealSection('checkin-rule-section',true);v.cancelReveal();frame();
  v.revealSection('checkin-rule-section',true);v.revealSection('checkin-date-section',true);frame();
  assert(s.targets.length===6,'手动触摸与切换面板都会取消过期定位');
  frame();assert(s.targets.at(-1).yOffset===44,'相邻两次展开只执行后一次');
  v.revealingEditor=false;
  v.testDeferFinish=true;v.setKeyboardInset(40);const early=v.testAnimations.at(-1);
  v.setKeyboardInset(0);const final=v.testAnimations.at(-1);
  show('checkin-date-section');early.onFinish();
  assert(!v.testFrames.length && s.targets.length===7,'键盘连续避让过程中，过时完成回调不定位');
  v.testNodes.set('checkin-date-section',node(280,360));v.testNodes.set('checkin-editor-footer',node(700,80));
  final.onFinish();frame();
  assert(s.targets.length===7,'键盘收起后重新测量，日历已完整可见则不滚动');
  v.testNodes.set('checkin-date-section',{isAttached:()=>false});show('checkin-date-section');show('missing');
  v.revealSection('checkin-rule-section',true);v.closeSheet();frame();
  assert(s.targets.length===7,'脱离视图的节点和离开表单后迟到的定位均无效');
  v.createdPlanId='a';v.sheetDisappeared();frame();
  assert(v.overviewScroller.targets[0].yOffset===250 && v.overviewScroller.targets[0].animation && !v.createdPlanId,
    '新卡片在下方时平滑滚到页签上方且下次关闭不重复定位');
}
{
  const v=newView();v.openNew();v.sheetActive=true;v.testDensity=3;
  const node=(y,h)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y}),getMeasuredSize:()=>({height:h*3})});
  v.testNodes=new Map([['checkin-editor-scroll',node(119,648.6)],['checkin-editor-scroll-header',node(119,68)],
    ['checkin-editor-footer',node(767.6,76)],['checkin-editor-body',node(-70.7,767.5)],['checkin-rule-section',node(396.4,163.6)]]);
  const s=v.editorScroller;s.y=189.7;
  const run=(id='checkin-rule-section')=>{v.revealSection(id,true,true);v.testFrames.shift().callback();};
  run();
  assert(s.targets.length===1 && Math.abs(s.targets[0].yOffset-118.9)<0.01 && s.targets[0].animation.duration>=200 &&
    !s.targets[0].animation.canOverScroll && !v.testFrameDelay,
    '真机月转周尺寸，标题已可见时仍需平滑回移70.8vp，下一帧启动且只有一个目标');
  v.revealingEditor=false;s.y=118.9;run('checkin-editor-body');run();
  assert(s.targets.length===1,'已在周选项自然范围内，定位和收起都不扰动当前偏移');
  s.y=205;run('checkin-editor-body');
  assert(s.targets.length===2 && Math.abs(s.targets[1].yOffset-118.9)<0.01,'关闭月历只回到内容末端，不会被拉回表单顶部');
  v.revealingEditor=false;s.y=189.7;
  v.testNodes.set('checkin-editor-body',node(-70.7,541));run();
  assert(!s.targets[2].yOffset && s.targets[2].animation,'短表单完全放得下时平滑回到零');
  v.revealingEditor=false;s.y=145;
  v.testNodes.set('checkin-editor-body',node(-26,910));run();
  assert(s.targets.length===3,'仍能保留滚动位置时，不把每次频率切换都变成滚动');
}
console.log('8) 三级表单与时间线输入的焦点跟随只滚动本页控制器');
{
  const v=newView();v.sheetActive=true;v.testDensity=2;
  const node=(top,height)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y:top}),getMeasuredSize:()=>({height:height*2})});
  v.testNodes=new Map([['field',node(180,60)],['checkin-editor-scroll',node(100,100)],
    ['checkin-range-scroll',node(100,100)],['checkin-timeline-list',node(100,100)]]);
  for(const modal of ['editor','range']) {
    v.showModal(modal);v.focusedInput='field';v.ensureFocusedInputVisible();
  }
  v.showModal('timeline');v.focusedInput='checkin-timeline-name';v.testNodes.set('checkin-timeline-name',node(180,60));v.ensureFocusedInputVisible();
  assert([v.editorScroller,v.rangeScroller].every(scroller=>scroller.calls?.length===1 && scroller.calls[0][1]===48) && v.timelineScroller.calls?.[0][1]===72,
    '编辑、确认内容与时间线行内补卡分别滚动各自控制器，输入时保留提交操作空间');
  assert(!v.detailScroller.calls && !v.overviewScroller.calls,'焦点跟随不移动常驻详情和背景列表');
  v.blurInput('checkin-timeline-name');v.ensureFocusedInputVisible();
  assert(!v.detailScroller.calls,'返回详情清空输入焦点后不继续滚动');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);v.openTimeline();v.sheetActive=true;v.focusedInput='checkin-timeline-name';
  const node=(top,height)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y:top}),getMeasuredSize:()=>({height})});
  v.testNodes=new Map([['checkin-timeline-list',node(100,220)],['checkin-timeline-name',node(350,48)]]);
  v.scheduleFocusedInputScroll();v.requestBack();
  for (const frame of v.testFrames || []) frame.callback();
  timers.flush();
  assert(!v.detailScroller.calls && !v.timelineScroller.calls,'退出月历后过期的焦点调整不能移动详情或时间线');
}
{
  const v=newView();v.openDetail(v.data.checkIns[0]);v.showModal('editor');v.sheetActive=true;v.focusedInput='field';
  let inputTop=150;
  const node=(top,height)=>({isAttached:()=>true,getPositionToWindowWithTransform:()=>({y:typeof top==='function'?top():top}),getMeasuredSize:()=>({height})});
  v.testNodes=new Map([['field',node(()=>inputTop,46)],['checkin-editor-scroll',node(100,200)],['checkin-editor-scroll-header',node(100,68)]]);
  v.ensureFocusedInputVisible();
  assert(v.editorScroller.calls.at(-1)[1]===-26,'打卡输入框被标题覆盖时按标题底边回滚');
  inputTop=280;v.ensureFocusedInputVisible();
  assert(v.editorScroller.calls.at(-1)[1]===34,'标题覆盖只抬高上界，不向下扩大键盘场景的可见底边');
  v.blurInput('field');timers.flush();
}
console.log('9) 时间线月历、跨月漏打导航及返回位置');
{
  for(const system of [false,true]){
    const v=newView();v.openDetail(v.data.checkIns[0]);v.openTimeline();
    let restores=0, exits=0;
    v.draftGuard={request(_ctx,_palette,leave){exits++;leave();}};
    v.registerTimelineReturn(()=>{restores++;});
    const back=()=>system?v.dismissSheet({reason:0,dismiss:()=>{throw Error('误关半模态');}}):v.requestBack();
    back();
    assert(v.modal==='timeline' && restores===1 && !exits && !v.returnWithinTimeline,
      (system?'系统':'标题')+'返回先恢复原月历，不中断草稿');
    back();
    assert(v.modal==='detail' && restores===1 && exits===1 && v.sheetShown,
      (system?'系统':'标题')+'再次返回经过草稿检查再回详情');
  }
}
{
  const v=newView();const older=modelApi.addDays(v.today(),-100);
  for(const item of v.data.checkIns)item.startDate=older;
  v.openDetail(v.data.checkIns[0]);v.detailScroller.y=96;
  const before=JSON.stringify(v.data);
  assert(v.selectedStats.missedDates.length===100 && v.selectedStats.missedDates[0]===older &&
    v.adjacentPeriods().length<=3,'漏打日覆盖全部历史，近期预览不创建整段历史列表');
  v.openTimeline();
  assert(v.modal==='timeline' && v.recordKey===v.today() && v.activeScroller()===v.timelineScroller &&
    timelineBuilder.includes('scrollBackward: NestedScrollMode.SELF_ONLY') && timelineBuilder.includes('Scroll(this.scroller)'),
    '月历定位今天，独立滚动且不会带动详情');
  let dismissed=false;v.dismissSheet({reason:3,dismiss:()=>{dismissed=true;}});
  assert(!dismissed && v.modal==='timeline','月历内下拉不会关闭时间线');
  for(const frame of v.testFrames || [])frame.callback();
  v.backToDetail();
  assert(v.detailScroller.y===96 && JSON.stringify(v.data)===before,'打开月历再返回维持详情阅读位置且不修改数据');
  v.openTimeline(older);
  assert(v.recordKey===older && v.modal==='timeline','从详情指定日期可打开 60 条以前的历史');
  v.openDetail(v.data.checkIns[1]);
  assert(!v.recordKey && !v.timelineScroller.indexCalls, '切换计划清除旧日期，不再有加载历史后的延迟定位');
  assert(!timelineBuilder.includes('CHECKIN_RESUME') && !timelineBuilder.includes('CHECKIN_PAUSE') &&
    !timelineBuilder.includes('CHECKIN_END') && !timelineBuilder.includes('CHECKIN_SAVE'),
    '时间线仅处理选中日期，不能改计划或暂停、恢复计划');
}
console.log('10) 材质容器内容回调必须绑定显式 Builder，避免空分支运行时链式调用');
// 用 TypeScript 词法/语法树检查实际属性回调。不能用“源码含 timelinePreview”代替绑定验证：
// 在普通箭头回调中 Text(...).fontSize(...) 会被当成普通调用，ArkTS 静态检查仍可能放行。
function materialContentBindings(text, filename) {
  const builders=new Set([...text.matchAll(/@Builder\s+(?:(?:private|public|protected)\s+)?(\w+)\s*\(/g)].map(value=>value[1]));
  const bindings=[];const issues=[];
  // 从每个实际调用起点单独扫描，避免整份 ArkUI 文件中的模板字符串需要 parser 重扫而跳过后续调用。
  for(const match of text.matchAll(/\b(MaterialSection|MaterialButtonScope|SheetMaterialSurface)\s*\(/g)) {
    const scanner=ts.createScanner(ts.ScriptTarget.Latest,true,ts.LanguageVariant.Standard,text.slice(match.index));
    let depth=0;let end=0;
    while(true) {
      const kind=scanner.scan();if(kind===ts.SyntaxKind.EndOfFileToken)break;
      if(kind===ts.SyntaxKind.OpenParenToken)depth++;
      if(kind===ts.SyntaxKind.CloseParenToken && --depth===0){end=scanner.getTextPos();break;}
    }
    const location=filename+':'+((text.slice(0,match.index).match(/\n/g)?.length||0)+1);
    const callSource=text.slice(match.index,match.index+end);
    const ast=ts.createSourceFile(filename,'const material = '+callSource+';',ts.ScriptTarget.Latest,true,ts.ScriptKind.TS);
    const call=ast.statements[0]?.declarationList?.declarations[0]?.initializer;
    const properties=call && ts.isCallExpression(call) && call.arguments[0] && ts.isObjectLiteralExpression(call.arguments[0]) ? call.arguments[0].properties : [];
    const property=properties.find(value=>ts.isPropertyAssignment(value) && value.name.getText(ast)==='content');
    const content=property?.initializer;
    if(ast.parseDiagnostics.length || !content || !ts.isArrowFunction(content)) {issues.push(location+'：content 不是可解析的 Builder 回调');continue;}
    const expressions=ts.isBlock(content.body) ? content.body.statements.map(statement=>ts.isExpressionStatement(statement)?statement.expression:null) : [content.body];
    const targets=[];
    for(const expression of expressions) {
      const callee=expression && ts.isCallExpression(expression)?expression.expression:null;
      if(!callee || !ts.isPropertyAccessExpression(callee) || callee.expression.kind!==ts.SyntaxKind.ThisKeyword || !builders.has(callee.name.text)) {
        issues.push(location+'：content 必须调用同组件已声明的 @Builder 方法');
      } else targets.push(callee.name.text);
    }
    if(expressions.length===0)issues.push(location+'：content 为空');
    bindings.push({filename,location,targets,callback:content.getText(ast)});
  }
  return {bindings,issues};
}
function arktsFiles(directory) {
  return readdirSync(directory,{withFileTypes:true}).flatMap(entry=>entry.isDirectory()?arktsFiles(path.join(directory,entry.name)):
    entry.name.endsWith('.ets')?[path.join(directory,entry.name)]:[]);
}
{
  const audits=arktsFiles(path.join(root,'entry/src/main/ets')).map(filename=>materialContentBindings(readFileSync(filename,'utf8'),filename));
  const bindings=audits.flatMap(value=>value.bindings);const issues=audits.flatMap(value=>value.issues);
  assert(bindings.length>0 && issues.length===0,'全部 '+bindings.length+' 个材质容器内容回调均调用本组件显式 Builder'+(issues.length?'：'+issues.join('; '):''));
  const settings=bindings.find(value=>value.filename.endsWith('CheckInEditor.ets') && value.targets.includes('optionsContent'));
  assert(!!settings && settings.targets.length===1,'打卡二级面板由显式 Builder 创建');
  const inlineSheet=source('CheckInEditor').replace('this.optionsContent();','CheckInOptions({});');
  assert(materialContentBindings(inlineSheet,'CheckInEditor.ets').issues.length===1,
    '拦截在半模态普通回调中直接调用组件构造器导致的真机退出');
  const empty=bindings.find(value=>value.filename.endsWith('CheckInView.ets') && value.targets.includes('timelinePreview'));
  assert(!!empty && empty.targets.length===1,'近期预览 MaterialSection 的实际 content 只绑定 timelinePreview Builder');
  let invoked=0;const owner={timelinePreview(){invoked++;}};
  const factory=vm.runInNewContext('(function(){return ('+empty.callback+');})');factory.call(owner)();
  assert(invoked===1,'直接执行真实近期预览内容回调只调用 Builder，不执行未绑定的 Text 链');
  const inline=viewSource.replace(empty.callback,"() => { Text('暂无记录').fontSize(14); }");
  assert(materialContentBindings(inline,'inline-regression.ets').issues.length>0,
    '在内存中恢复旧的内联 Text 链时，绑定检查能实际拦截该回归');
  const unbound=viewSource.replace('@Builder private timelinePreview()', 'private timelinePreview()');
  assert(materialContentBindings(unbound,'unbound-regression.ets').issues.length>0,
    '移除被调用方法的 Builder 装饰器也会被检查拦截');
}
console.log(`Check-in navigation regression: ${passed} assertions passed.`);
