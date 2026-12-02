/* App integration: rendered state is read-only; commands stay in existing flows. */
(function(root){
 'use strict';
 if(!root.document?.documentElement||!root.document.addEventListener)return;
 const S=root.VehicleSceneState,$=id=>document.getElementById(id);
 function create({state,call,showCard,showControl,showPhoto,openDetail,el,icon,toast}){
  let scene=null,lastState=null,selected='frontLeftDoor',demo=null,activePage='overview',lastRender='',preferenceBusy=false,failure=false,foreground=root.PassatNative?.isForeground?.()!==false;
  let sceneRequested=false,scenePending=false;
  let pref=S.preferences(),effectiveDark=false,effectiveReduced=false,preferenceRequest=null;
  const systemDark=matchMedia('(prefers-color-scheme: dark)'),systemReduced=matchMedia('(prefers-reduced-motion: reduce)');
  const node=(tag,cls,copy)=>el(tag,cls,copy),button=(copy,cls,fn)=>{const b=node('button',cls,copy);b.type='button';b.onclick=fn;return b;};
  const home=$('home-model-host'),detail=$('detail-model-host'),selector=$('scene-part-list'),selection=$('scene-selection'),demoBanner=$('scene-demo-banner');
  const order=['frontLeftDoor','frontRightDoor','rearLeftDoor','rearRightDoor','trunk','hood','frontLeftWindow','frontRightWindow','rearLeftWindow','rearRightWindow','0x030105000B'];
  for(const id of order){const b=button(S.titles[id],'scene-part-chip',()=>select(id,true));b.dataset.scenePart=id;b.setAttribute('aria-pressed',String(id===selected));selector.append(b);}
  function applyPreferences(){
   effectiveDark=pref.theme==='dark'||pref.theme==='system'&&systemDark.matches;effectiveReduced=pref.motion==='reduced'||systemReduced.matches;
   document.documentElement.dataset.theme=effectiveDark?'dark':'light';document.documentElement.dataset.motion=effectiveReduced?'reduced':'full';
   const useModel=pref.vehicleView==='model'&&!failure;
   $('home-model-wrap').hidden=!useModel;$('home-photo-edit').hidden=useModel;$('detail-model-card').hidden=failure;
   $('home-model-guide').hidden=!useModel;
   $('vehicle-detail').classList.toggle('has-model',!failure);
   document.querySelectorAll('[data-vehicle-view]').forEach(b=>{const chosen=b.dataset.vehicleView===pref.vehicleView;b.setAttribute('aria-pressed',String(chosen));b.classList.toggle('selected',chosen);});
   $('appearance-summary').textContent=(pref.theme==='system'?'跟随系统':pref.theme==='dark'?'深色':'浅色')+' · '+(pref.motion==='reduced'?'减少动态效果':'自然动效');
   if(!useModel&&activePage==='overview')scene?.setVisible(false);else route();
   if(lastState)updateScene();
  }
  function savePreference(key,value){
   if(key==='vehicleView'&&value==='model'){sceneRequested=true;route();}
   if(preferenceBusy)return;const next=S.preferences({...pref,[key]:value});
   if(root.PassatNative){const id=call('saveAppearance',next);if(id){preferenceRequest=id;preferenceBusy=true;document.querySelectorAll('[data-vehicle-view],.appearance-options button').forEach(b=>b.disabled=true);}}
   else{pref=next;try{localStorage.setItem('passat-preview-appearance',JSON.stringify(pref));}catch(ignored){}applyPreferences();renderPreferencePanel();}
  }
  let preferencePanel=null;
  function renderPreferencePanel(){
   if(!preferencePanel||!$('detail-body').contains(preferencePanel))return;
   preferencePanel.replaceChildren();
   for(const [title,key,items]of [['显示主题','theme',[['system','跟随系统'],['light','浅色'],['dark','深色']]],['首页爱车展示','vehicleView',[['model','立体车辆'],['photo','爱车照片']]],['动态效果','motion',[['system','自然动效'],['reduced','减少动态效果']]]]){
    const section=node('section','appearance-section');section.append(node('h3','',title));const options=node('div','appearance-options');for(const [value,label]of items){const b=button(label,pref[key]===value?'chosen':'',()=>savePreference(key,value));b.disabled=preferenceBusy;b.setAttribute('aria-pressed',String(pref[key]===value));options.append(b);}section.append(options);preferencePanel.append(section);
   }
   const photo=button('更换爱车照片','outline full',showPhoto);preferencePanel.append(photo,node('p','connection-note','立体车辆为车型示意；照片和显示偏好保存在本机。'));
   const about=node('details','scene-about');about.append(node('summary','','立体车辆说明'),node('p','','原创三厢车型示意，用于显示部位状态，不代表具体年款和配置。中性姿态的部位不表示已经关闭，请同时查看文字状态与时间。渲染使用 Three.js（MIT）。'));preferencePanel.append(about);
  }
  $('appearance-open').onclick=()=>openDetail('外观与动效',body=>{preferencePanel=node('div','appearance-panel');body.append(preferencePanel);renderPreferencePanel();});
  document.querySelectorAll('[data-vehicle-view]').forEach(b=>b.onclick=()=>savePreference('vehicleView',b.dataset.vehicleView));
  $('home-model-start').onclick=()=>{sceneRequested=true;route();};
  $('home-model-expand').onclick=()=>root.PassatUI.showVehicleDetails();$('scene-photo-manage').onclick=showPhoto;
  $('scene-reset').onclick=()=>scene?.reset();$('scene-zoom-in').onclick=()=>scene?.zoom(-.6);$('scene-zoom-out').onclick=()=>scene?.zoom(.6);
  $('scene-demo').onclick=()=>{if(demo){stopDemo();return;}demo=Object.fromEntries(Object.entries(lastState?.parts||{}).map(([key,value])=>[key,{...value}]));demoBanner.hidden=false;$('scene-demo').textContent='退出演示';$('scene-demo').setAttribute('aria-pressed','true');select(selected);};
  $('scene-demo-exit').onclick=stopDemo;
  document.querySelectorAll('[data-scene-view]').forEach(b=>b.onclick=()=>scene?.view(b.dataset.sceneView));
  function stopDemo(){demo=null;demoBanner.hidden=true;$('scene-demo').textContent='动画演示';$('scene-demo').setAttribute('aria-pressed','false');renderSelection();updateScene();}
  function select(id,reveal=false){if(!Object.hasOwn(S.titles,id))return;selected=id;if(activePage==='overview'){root.PassatUI.showVehicleDetails();}selector.querySelectorAll('[data-scene-part]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.scenePart===id)));if(reveal)scene?.view(id==='trunk'?'rear':id==='hood'?'front':id==='0x030105000B'?'top':id.includes('Left')?'left':'right');renderSelection();updateScene();}
  function renderSelection(){
   if(!lastState)return;const part=lastState.parts[selected];selection.replaceChildren();
   const info=node('div','scene-selection-copy');info.append(node('small','',S.titles[selected]),node('strong',part?.active===true?'warn':'',demo?'动画演示':part?.value||'状态未知'));
   info.append(node('span','',demo?'仅改变模型，不会控制车辆':part?.updatedAtMs?(part.stale?'上次记录 · ':'')+new Date(part.updatedAtMs).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit',hour12:false}):'暂未获取有效车况'));
   selection.append(info);
   if(demo){const label=demo[selected]?.active===true?'演示关闭':'演示打开';selection.append(button(label,'outline',()=>{demo=S.demonstration(demo,selected);renderSelection();updateScene();}));}
   else{
    const card=part?.kind==='windows'?'windows':'closures',read=button('查看详情','outline',()=>showCard(card));selection.append(read);
    if(selected!=='hood'&&selected!=='0x030105000B'){const control=selected==='trunk'?'tailgate':selected.includes('Window')?'windows':'doors';selection.append(button('操作','scene-control-entry',()=>showControl(control)));}
   }
  }
  function updateScene(){if(scene&&lastState)scene.update(demo||lastState.parts,{selection:activePage==='vehicle-detail'?selected:null,isDark:effectiveDark,reduceMotion:effectiveReduced});}
  function ensureScene(){
   if(scene||failure)return;scene=root.VehicleScene?.create({host:activePage==='vehicle-detail'?detail:home,onPart:select,onFailure:()=>{failure=true;$('scene-fallback').hidden=false;$('scene-fallback').textContent='立体视图暂不可用，文字车况仍可查看';applyPreferences();}})||null;
   if(!scene&&!failure){failure=true;$('scene-fallback').hidden=false;applyPreferences();}
   if(scene)$('home-model-gesture').textContent='拖动旋转 · 双指缩放 · 点按部位';
  }
  function route(){
   const enabled=foreground&&!failure&&(activePage==='vehicle-detail'||activePage==='overview'&&pref.vehicleView==='model');
   if(enabled&&sceneRequested){
    if(!scene&&!scenePending){
     scenePending=true;$('home-model-start').setAttribute('aria-busy','true');
     // Let the requested page paint before creating the WebGL context and shaders.
     requestAnimationFrame(()=>requestAnimationFrame(()=>{scenePending=false;$('home-model-start').removeAttribute('aria-busy');if(!foreground||failure||!sceneRequested||!(activePage==='vehicle-detail'||activePage==='overview'&&pref.vehicleView==='model'))return;ensureScene();$('home-model-start').hidden=!!scene;route();}));
    }
    const host=activePage==='vehicle-detail'?detail:home;if(scene&&sceneHost()!==host)scene.mount(host);scene?.setVisible(true);updateScene();
   }else scene?.setVisible(false);
  }
  const sceneHost=()=>home.contains(document.querySelector('.vehicle-canvas'))?home:detail;
  function setForeground(value){const next=value===true;if(next===foreground)return;foreground=next;document.documentElement.dataset.foreground=foreground&&!document.hidden?'true':'false';if(!foreground){if(demo)stopDemo();scene?.setVisible(false);}else route();}
  function onPage(name){if(name==='vehicle-detail')sceneRequested=true;if(activePage===name){route();return;}activePage=name;if(demo)stopDemo();route();}
  function renderOperation(op){
   const host=$('scene-operation');host.replaceChildren();host.hidden=!op?.active&&op?.stage!=='resultUnknown'&&op?.stage!=='error';if(host.hidden)return;
   host.className='scene-operation '+op.stage;host.setAttribute('role','status');host.append(icon(op.active?'clock':'alert-circle'),node('span','',op.title+' · '+op.label),button('查看','',()=>root.PassatUI.showOperationHistory()));
  }
  function render(){
   const current=state(),nextPref=root.PassatNative?S.preferences(current.appearance?.ui):pref;
   const prefChanged=JSON.stringify(nextPref)!==JSON.stringify(pref);pref=nextPref;
   const next=S.select(current),key=JSON.stringify(next);lastState=next;
   if(prefChanged)applyPreferences();
   if(key!==lastRender){lastRender=key;renderSelection();renderOperation(next.operation);updateScene();}
   renderPreferencePanel();
  }
  systemDark.addEventListener('change',applyPreferences);systemReduced.addEventListener('change',applyPreferences);
  let backgroundTimer;
  let hiddenAt=0;
  document.addEventListener('visibilitychange',()=>{document.documentElement.dataset.foreground=document.hidden||!foreground?'false':'true';clearTimeout(backgroundTimer);if(document.hidden){hiddenAt=performance.now();backgroundTimer=setTimeout(()=>{if(document.hidden&&demo)stopDemo();},250);}else{if(hiddenAt&&performance.now()-hiddenAt>=250&&demo)stopDemo();hiddenAt=0;}});
  if(!root.PassatNative){try{pref=S.preferences(JSON.parse(localStorage.getItem('passat-preview-appearance')));}catch(ignored){}}
  document.documentElement.dataset.foreground=foreground&&!document.hidden?'true':'false';applyPreferences();render();
  function receive(event,progress){if(event?.id!==preferenceRequest||progress)return;preferenceRequest=null;preferenceBusy=false;document.querySelectorAll('[data-vehicle-view]').forEach(b=>b.disabled=false);if(event.ok!==true)toast?.('显示设置未保存，请重试。');}
  return Object.freeze({render,receive,page:onPage,setForeground,preferences:()=>({...pref}),diagnostics:()=>({page:activePage,foreground,demo:!!demo,selected,failure,sceneRequested,scenePending,preferences:{...pref},scene:scene?.diagnostics()||null})});
 }
 root.VehicleExperience=Object.freeze({create});
})(typeof globalThis!=='undefined'?globalThis:this);
