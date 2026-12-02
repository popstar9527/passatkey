'use strict';
(function(root){
const clone=value=>JSON.parse(JSON.stringify(value));
const definitions={speed:{title:'超速提醒',icon:'gauge',singular:'提醒'},geofence:{title:'电子围栏',icon:'fence',singular:'围栏'}};
const dayKeys=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'],dayLabels=['周一','周二','周三','周四','周五','周六','周日'];
function beijingValue(utc){const ms=Date.parse(utc);return Number.isFinite(ms)?new Date(ms+8*3600000).toISOString().slice(0,16):'';}
function utcValue(local){if(!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(local))throw Error('请选择完整的日期和时间');const iso=new Date(Date.parse(local+':00Z')-8*3600000).toISOString().replace('.000Z','Z');if(beijingValue(iso)!==local)throw Error('日期或时间无效');return iso;}
function clock(utc,offset){if(!/^\d{2}:\d{2}:\d{2}$/.test(utc))throw Error('时间格式无效');const minutes=Number(utc.slice(0,2))*60+Number(utc.slice(3,5))+offset;if(Number(utc.slice(0,2))>23||Number(utc.slice(3,5))>59)throw Error('时间无效');return {value:String(Math.floor(((minutes%1440)+1440)%1440/60)).padStart(2,'0')+':'+String(((minutes%60)+60)%60).padStart(2,'0'),shift:Math.floor(minutes/1440)};}
function scheduleForm(schedule={mode:'always'}){const mode=schedule.mode||'always',out={mode,start:beijingValue(schedule.startUtc),end:beijingValue(schedule.endUtc)};if(mode==='repeat'){const start=clock(schedule.startTimeOfDayUtc,480),end=clock(schedule.endTimeOfDayUtc,480);out.from=start.value;out.until=end.value;out.weekInterval=schedule.weekInterval;out.days=(schedule.days||[]).map(day=>dayKeys[(dayKeys.indexOf(day)+start.shift+7)%7]);}return out;}
function schedulePayload(form){if(form.mode==='always')return {mode:'always'};const startUtc=utcValue(form.start),endUtc=utcValue(form.end);if(Date.parse(endUtc)<=Date.parse(startUtc))throw Error('结束时间需要晚于开始时间');const out={mode:form.mode,startUtc,endUtc};if(form.mode==='repeat'){const from=clock(form.from+':00',-480),until=clock(form.until+':00',-480),days=form.days;if(!days?.length)throw Error('请选择至少一天');const interval=Number(form.weekInterval);if(!Number.isInteger(interval)||interval<1||interval>52)throw Error('重复间隔需为 1 至 52 周');if(days.some(day=>!dayKeys.includes(day))||new Set(days).size!==days.length)throw Error('重复日期无效');Object.assign(out,{startTimeOfDayUtc:from.value+':00',endTimeOfDayUtc:until.value+':00',weekInterval:interval,days:days.map(day=>dayKeys[(dayKeys.indexOf(day)+from.shift+7)%7])});}else if(form.mode!=='once')throw Error('生效时间无效');return out;}
function scheduleText(schedule){try{const f=scheduleForm(schedule);if(f.mode==='always')return '全天生效';if(f.mode==='once')return f.start.replace('T',' ')+' 至 '+f.end.replace('T',' ');return (f.weekInterval===1?'每周':'每 '+f.weekInterval+' 周')+' '+f.days.map(day=>dayLabels[dayKeys.indexOf(day)]).join('、')+' '+f.from+'–'+f.until+'（北京时间）';}catch(e){return '已设置生效时段';}}
function syncView(value){const key=typeof value==='string'?value:value?.state||value?.status;return ({acknowledged:['车辆已确认','good'],pending:['等待车辆同步','warn'],error:['车辆同步失败','error'],unknown:['车辆同步待确认','neutral']})[key]||null;}
// This is a dimension diagram, not a map. Axes never imply geographic bearings.
function rangeModel(shape,first,second){
 const a=Number(first),b=Number(second),valid=['ellipse','rectangle'].includes(shape)&&String(first??'').trim()!==''&&String(second??'').trim()!==''&&[a,b].every(n=>Number.isInteger(n)&&n>=500&&n<=500000);
 if(!valid)return {valid:false,message:'输入 500–500000 米的整数后显示尺寸比例。'};
 const width=shape==='rectangle'?b:a,height=shape==='rectangle'?a:b,max=Math.max(width,height),circle=shape==='ellipse'&&a===b;
 return {valid:true,shape,circle,width:180*width/max,height:180*height/max,title:shape==='rectangle'?'矩形范围':circle?'圆形范围':'椭圆范围',
  summary:shape==='rectangle'?'边长一 '+a.toLocaleString('zh-CN')+' 米 · 边长二 '+b.toLocaleString('zh-CN')+' 米':'距离一 '+a.toLocaleString('zh-CN')+' 米 · 距离二 '+b.toLocaleString('zh-CN')+' 米',
  extent:shape==='rectangle'?'两项数值表示矩形的两条边长。':'两方向的边界全长分别为 '+(a*2).toLocaleString('zh-CN')+' 米和 '+(b*2).toLocaleString('zh-CN')+' 米。'};
}
function create(host){
 const {el,icon,page,call,toast,state}=host,$=id=>document.getElementById(id);let kind='speed',draft=null,revision='',pending=new Map(),error='';
 const button=(label,cls,handler)=>{const b=el('button',cls,label);b.type='button';b.onclick=handler;return b;};
 const back=(target)=>{const b=button('','icon-button back-button',()=>page(target));b.setAttribute('aria-label','返回');b.append(icon('arrow-right'));return b;};
 const heading=(title,subtitle,target)=>{const h=el('header','page-header');h.append(back(target));const copy=el('div');copy.append(el('h1','',title),el('p','',subtitle));h.append(copy);return h;};
 const listPage=$('alerts-page'),editor=$('alert-editor');
 listPage.append(heading('车辆提醒','', 'control'));const banner=el('div','alert-banner'),list=el('div','alert-rule-list'),toolbar=el('div','alert-toolbar');const refresh=button('刷新','outline',()=>read()),add=button('新增提醒','primary',()=>edit(null));toolbar.append(refresh,add);const help=el('details','alert-help'),helpTitle=el('summary'),helpMeaning=el('p'),helpTiming=el('p');help.append(helpTitle,helpMeaning,helpTiming);listPage.append(banner,toolbar,help,list);
 editor.append(heading('编辑提醒','', 'alerts-page'));const form=el('form','glass alert-form'),fields=el('div'),feedback=el('p','alert-feedback'),save=button('保存设置','primary full',()=>submit());feedback.setAttribute('role','status');form.append(fields,feedback,save);form.onsubmit=e=>{e.preventDefault();submit();};editor.append(form);
 const current=()=>state().alerts?.[kind]||{};
 function busy(){return pending.size>0;}
 function request(action,params,b){if(busy())return;error='';const id=call(action,{kind,...params},b);if(id){pending.set(id,{action,kind});render();}return id;}
 function read(){return request('readAlerts',{},refresh);}
 function open(value){if(!definitions[value])return;if(busy()){toast('本次提醒操作尚未结束，请等待结果。');page(draft?'alert-editor':'alerts-page');return;}kind=value;draft=null;help.open=false;page('alerts-page');render();read();}
 function label(text,node){const wrap=el('label','alert-field');wrap.append(el('span','',text),node);return wrap;}
 function input(type,value,extra={}){const n=el('input');n.type=type;n.value=value??'';for(const [key,val]of Object.entries(extra))n[key]=val;return n;}
 function select(options,value){const n=el('select');for(const [v,title]of options){const opt=el('option','',title);opt.value=v;n.append(opt);}n.value=value;return n;}
 function note(text){return el('p','alert-hint',text);}
 function rangeDiagram(shape,dimensions){
  const box=el('section','alert-range-preview'),title=el('h2','','范围比例示意'),caption=note('不是地图，仅比较尺寸比例，不表示实际方位。圆点表示围栏中心。'),plot=el('div','alert-range-plot');
  const svg=(name,attrs={})=>{const node=document.createElementNS('http://www.w3.org/2000/svg',name);for(const [key,value]of Object.entries(attrs))node.setAttribute(key,String(value));return node;};
  const graphic=svg('svg',{viewBox:'0 0 200 200','aria-hidden':'true',focusable:'false'}),area=svg(shape==='rectangle'?'rect':'ellipse',{'class':'alert-range-boundary'}),firstAxis=svg('line',{'class':'alert-range-axis'}),secondAxis=svg('line',{'class':'alert-range-axis'}),center=svg('circle',{cx:100,cy:100,r:3,'class':'alert-range-center'});
  graphic.append(area,firstAxis,secondAxis,center);plot.append(graphic);
  const description=el('p','alert-range-description'),extent=note(''),feedback=el('p','alert-range-feedback');description.setAttribute('aria-live','polite');feedback.setAttribute('role','status');feedback.setAttribute('aria-live','polite');
  box.append(title,caption,plot,description,extent,feedback);
  const update=()=>{
   const values=Object.values(dimensions),view=rangeModel(shape,values[0].value,values[1].value);plot.hidden=!view.valid;description.hidden=!view.valid;extent.hidden=!view.valid;
   if(!view.valid){feedback.textContent=view.message;return;}
   const left=100-view.width/2,top=100-view.height/2;
   if(shape==='rectangle'){for(const [key,value]of Object.entries({x:left,y:top,width:view.width,height:view.height}))area.setAttribute(key,String(value));}
   else{for(const [key,value]of Object.entries({cx:100,cy:100,rx:view.width/2,ry:view.height/2}))area.setAttribute(key,String(value));}
   for(const [key,value]of Object.entries({x1:left,y1:100,x2:100+view.width/2,y2:100}))firstAxis.setAttribute(key,String(value));
   for(const [key,value]of Object.entries({x1:100,y1:top,x2:100,y2:100+view.height/2}))secondAxis.setAttribute(key,String(value));
   description.textContent=view.title+' · '+view.summary;extent.textContent=view.extent;feedback.textContent='';
  };
  for(const field of Object.values(dimensions))field.oninput=update;
  update();return box;
 }
 let ui={};
 function edit(rule){
  const record=current();if(busy())return;if(!record.revision||!['ok','empty'].includes(record.status)){toast('请先刷新并读取车辆提醒');return;}
  const adding=!rule,locations=record.locationChoices||[];if(adding&&kind==='geofence'&&!locations.length){toast('车辆位置尚未就绪，获取可用位置后即可新增围栏。');return;}
  revision=record.revision;draft=rule?clone(rule):{name:'',active:true,schedule:{mode:'always'}};error='';fields.replaceChildren();ui={};
  editor.querySelector('h1').textContent=(adding?'新增':'编辑')+definitions[kind].singular;
  const title=input('text',draft.name,{maxLength:80,placeholder:kind==='speed'?'例如：高速提醒':'例如：离家提醒'});ui.name=title;fields.append(label('名称',title));
  const enabled=input('checkbox');enabled.checked=draft.active===true;ui.active=enabled;const active=el('label','alert-enabled');active.append(el('span','','启用'+definitions[kind].singular),enabled);fields.append(active);
  if(kind==='speed'){
   const c=record.config||{},min=Number.isInteger(c.minimumSpeedLimitKmh)?c.minimumSpeedLimitKmh:0,max=Number.isInteger(c.maximumSpeedLimitKmh)?c.maximumSpeedLimitKmh:400;
   ui.speed=input('number',draft.speedLimitKmh??Math.min(120,max),{min,max,step:1,inputMode:'numeric'});fields.append(label('超过此速度时提醒（km/h）',ui.speed),note('可设置范围 '+min+'–'+max+' km/h。'));
  }else{
   if(adding){ui.location=select(locations.map(x=>[x.id,x.label]),locations[0].id);fields.append(label('围栏中心',ui.location));}else fields.append(note('保留现有围栏中心，可调整提醒方向与范围。'));
   const area=draft.area||{},shape=area.shape||'ellipse';ui.direction=select([['entry','进入时提醒'],['exit','离开时提醒']],area.alert==='exit'?'exit':'entry');fields.append(label('提醒方式',ui.direction));
   const names=shape==='rectangle'?[['heightMeters','范围边长一（米）'],['widthMeters','范围边长二（米）']]:[['firstRadiusMeters','中心到边界的距离一（米）'],['secondRadiusMeters','中心到边界的距离二（米）']];ui.dimensions={};for(const [key,title]of names){const n=input('number',area[key]??500,{min:500,max:500000,step:1,inputMode:'numeric'});ui.dimensions[key]=n;fields.append(label(title,n));}
   fields.append(note(shape==='rectangle'?'两条边长共同决定矩形大小。每项可填 500–500000 米。':'两项距离相同为圆形，不同为椭圆形。每项可填 500–500000 米。'),rangeDiagram(shape,ui.dimensions),note(adding?'以所选车辆位置为中心；示意不显示地图或实际方位。':'保存时保留现有围栏中心、形状和方向。'));
  }
  let original;try{original=scheduleForm(draft.schedule);}catch(e){original={mode:'always'};}ui.schedule=select([['keep','保留当前时段'],['always','全天生效'],['once','指定起止时间'],['repeat','按周重复']],adding?'always':'keep');if(adding)ui.schedule.querySelector('option').disabled=true;fields.append(label('生效时间',ui.schedule));
  const scheduleBox=el('div','alert-schedule');ui.start=input('datetime-local',original.start);ui.end=input('datetime-local',original.end);scheduleBox.append(label('开始时间（北京时间）',ui.start),label('结束时间（北京时间）',ui.end));
  const repeatBox=el('div','alert-repeat');ui.from=input('time',original.from||'08:00');ui.until=input('time',original.until||'20:00');ui.interval=input('number',original.weekInterval||1,{min:1,max:52,step:1});repeatBox.append(label('每日开始（北京时间）',ui.from),label('每日结束（北京时间）',ui.until),label('每隔几周',ui.interval));
  const daySet=el('div','alert-weekdays');ui.days={};dayKeys.forEach((day,index)=>{const n=input('checkbox');n.checked=(original.days||dayKeys).includes(day);ui.days[day]=n;const l=el('label');l.append(n,el('span','',dayLabels[index]));daySet.append(l);});repeatBox.append(daySet);scheduleBox.append(repeatBox);fields.append(scheduleBox);
  const scheduleVisibility=()=>{scheduleBox.hidden=!['once','repeat'].includes(ui.schedule.value);repeatBox.hidden=ui.schedule.value!=='repeat';};ui.schedule.onchange=scheduleVisibility;scheduleVisibility();
  if(!adding){fields.append(note('当前：'+scheduleText(draft.schedule)));const remove=button('删除'+definitions[kind].singular,'outline full danger',()=>{request('saveAlert',{action:'remove',id:draft.id,revision},remove);});remove.dataset.alertMutate='true';fields.append(remove);}
  feedback.textContent='';page('alert-editor');render();
 }
 function payload(){
  const name=ui.name.value.trim();if(!name)throw Error('请填写名称');const out={action:draft.id?'edit':'add',revision,name,active:ui.active.checked};if(draft.id)out.id=draft.id;
  if(kind==='speed'){const speed=Number(ui.speed.value);if(ui.speed.value===''||!Number.isInteger(speed)||speed<Number(ui.speed.min)||speed>Number(ui.speed.max))throw Error('请输入范围内的整数速度');out.speedLimitKmh=speed;}
  else{
   const old=draft.area||{},area=clone(old);if(!draft.id){const choice=(current().locationChoices||[]).find(x=>x.id===ui.location.value);if(!choice?.area)throw Error('请刷新可用车辆位置');Object.assign(area,choice.area,{shape:'ellipse',rotationAngle:0});out.locationChoiceId=choice.id;}
   area.alert=ui.direction.value;for(const [key,n]of Object.entries(ui.dimensions)){const value=Number(n.value);if(n.value===''||!Number.isInteger(value)||value<500||value>500000)throw Error('范围需为 500–500000 米的整数');area[key]=value;}
   if(!draft.id||JSON.stringify(area)!==JSON.stringify(old))out.area=area;
  }
  if(ui.schedule.value!=='keep')out.schedule=schedulePayload({mode:ui.schedule.value,start:ui.start.value,end:ui.end.value,from:ui.from.value,until:ui.until.value,weekInterval:ui.interval.value,days:dayKeys.filter(day=>ui.days[day].checked)});
  return out;
 }
 function submit(){if(!draft||busy())return;try{request('saveAlert',payload(),save);}catch(e){error=e.message||'请检查设置';feedback.textContent=error;}}
 function render(){
  const rec=current(),d=definitions[kind];listPage.querySelector('h1').textContent=d.title;listPage.querySelector('header').querySelector('p').textContent='设置提醒，安心用车';add.textContent='新增'+d.singular;
  helpTitle.textContent=kind==='speed'?'什么是超速提醒？':'什么是电子围栏？';helpMeaning.textContent=kind==='speed'?'为车辆设置一个速度上限，超过设定速度时提醒。你可以暂停提醒，或设置只在指定日期、时段生效。':'以一个位置为中心划定范围，选择车辆进入或离开范围时提醒。你可以暂停围栏，或设置只在指定日期、时段生效。';helpTiming.textContent='保存后请留意同步状态：“等待车辆同步”表示车辆尚未确认，“车辆已确认”表示车辆已接收设置。';
  const rules=Array.isArray(rec.rules)?rec.rules:[],sync=syncView(rec.synchronization);banner.replaceChildren();banner.className='alert-banner';
  const status=rec.status,title=busy()?(pending.values().next().value.action==='saveAlert'?'正在提交设置，请等待确认':'正在读取车辆提醒'):error?'本次操作未完成':status==='ok'||status==='empty'?'已读取 '+rules.length+' 条'+d.singular:status==='error'?'暂未读取成功':'尚未读取车辆提醒';
  banner.append(el('b','',title));if(error)banner.append(el('p','',error));else if(rec.message&&status==='error')banner.append(el('p','',rec.message));
  if(sync){banner.append(el('span','badge '+sync[1],sync[0]));if(sync[1]==='warn')banner.append(el('p','','设置已提交，车辆确认后生效。'));}if(rec.receivedAtUtc)banner.append(el('small','','最近读取：'+beijingValue(rec.receivedAtUtc).replace('T',' ')+'（北京时间）'));
  list.replaceChildren();for(const rule of rules){const card=el('article','glass alert-rule'),top=el('div','section-heading');top.append(el('h2','',rule.name||'未命名'+d.singular),el('span','badge '+(rule.active===true?'':'neutral'),rule.active===true?'已启用':rule.active===false?'已暂停':'启用状态待确认'));card.append(top);
   if(kind==='speed'){const speed=el('p','alert-speed');speed.append(el('strong','',rule.speedLimitKmh??'—'),el('span','','km/h'));card.append(speed,note('超过设定速度时提醒'));}
   else{const a=rule.area||{},shape=a.shape==='rectangle'?'矩形范围':'椭圆范围';card.append(el('p','alert-area',a.alert==='entry'?'进入范围时提醒':a.alert==='exit'?'离开范围时提醒':'提醒方向待确认'),note(shape+' · '+(a.shape==='rectangle'?[a.heightMeters,a.widthMeters]:[a.firstRadiusMeters,a.secondRadiusMeters]).map(v=>v??'—').join(' × ')+' 米'));}
   card.append(el('p','alert-schedule-summary',scheduleText(rule.schedule)));const actions=el('div','alert-rule-actions'),editButton=button('编辑','outline',()=>edit(rule)),toggle=button(rule.active===true?'暂停':'启用','outline',()=>request('saveAlert',{action:'toggle',id:rule.id,revision:rec.revision,active:rule.active!==true},toggle));editButton.disabled=busy()||!rule.id;toggle.disabled=busy()||!rule.id||typeof rule.active!=='boolean';actions.append(editButton,toggle);card.append(actions);list.append(card);
  }
  if(!rules.length){const empty=el('article','glass alert-empty');empty.append(icon(d.icon),el('h2','',status==='ok'||status==='empty'?'还没有'+d.title:'读取后查看'+d.title),note(status==='ok'||status==='empty'?(kind==='speed'?'设置速度阈值，超速时提醒。':'设置车辆进入或离开范围时的提醒。'):'点击刷新，读取车辆当前的提醒设置。'));list.append(empty);}
  const ready=!!rec.revision&&['ok','empty'].includes(status);refresh.disabled=busy();add.disabled=busy()||!ready||(kind==='geofence'&&!(rec.locationChoices||[]).length);if(kind==='geofence'&&ready&&!(rec.locationChoices||[]).length)list.append(note('新增围栏需要可用的车辆位置；现有围栏仍可查看和调整。'));
  save.disabled=busy();editor.querySelectorAll('[data-alert-mutate]').forEach(b=>b.disabled=busy());feedback.textContent=busy()?'正在处理，请等待车辆确认…':error;
 }
 function receive(event,progress=false){const job=pending.get(event.id);if(!job)return;if(progress||event.progress===true||event.data?.operation?.active===true)return;pending.delete(event.id);if(!event.ok)error=event.message||'操作没有完成，已保留你的设置，请稍后重试。';else if(job.action==='saveAlert'){draft=null;page('alerts-page');}render();}
 return {open,render,receive};
}
const api={create,scheduleForm,schedulePayload,scheduleText,syncView,beijingValue,utcValue,rangeModel};if(typeof module!=='undefined'&&module.exports)module.exports=api;root.VehicleAlertsUI=api;
})(typeof globalThis!=='undefined'?globalThis:this);
