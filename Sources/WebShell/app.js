'use strict';
if(typeof document!=='undefined'){
// Choose the emulator's inexpensive compositor style before any WebGL context exists.
if(window.PassatNative?.uiPerformanceTier?.()==='software')document.documentElement.dataset.renderTier='software';
const $=id=>document.getElementById(id),D=globalThis.VehicleData,V=globalThis.VehicleView,E=globalThis.VehicleExtrasView;
let current={snapshot:{},auth:{},extras:{}},category='all',validity='all',originalView=false,pending=new Map(),seq=0,toastTimer,smsUntil=0,localOperation=null,localHistory=[],alertsUi,recordsUi,checkInUi,digitalUi,climateUi,remoteUi,keysUi,familyKeysUi,smartHomeUi,mapAddressesUi,liveCard=null,reauthRequested=false,homeControlsExpanded=false,photoPanel=null,photoImageFailed=false,experienceUi,loginMode='sms',passwordVerification=false;
let extraDetail=null,resultUi,safetyUi;
let smsChallengeMobile='';
const authActions=new Set(['sms','login','passwordLogin','passwordCaptcha','smsCaptcha']);
function loginChallenge(){const challenge=loginMode==='password'?current.loginChallenge||{}:current.smsLoginChallenge||{};return loginMode==='sms'&&challenge.required&&smsChallengeMobile!==$('mobile').value.trim()?{required:true}:challenge;}
const el=(tag,cls,value)=>{const n=document.createElement(tag);if(cls)n.className=cls;if(value!==undefined)n.textContent=String(value);return n;};
const iconPath=name=>['car','lock','window','tire','refresh','clock','fuel','cloud-download'].includes(name)?`media/${name}.svg`:`media/icons/${name}.svg`;
const icon=(name,cls='')=>{const n=el('img',cls);n.src=iconPath(name);n.alt='';return n;};
const text=(id,value)=>{const node=$(id);if(node&&node.textContent!==String(value))node.textContent=value;};
// Poll receipt times are not vehicle sample times. Keep state current without
// destroying unchanged controls, image nodes, expanded records or input focus.
const renderKeys=new Map();
function changed(key,value){const next=JSON.stringify(value);if(renderKeys.get(key)===next)return false;renderKeys.set(key,next);return true;}
function displayTelemetry(){const {lastCheckedAtMs,lastCheckedAtUtc,changedFields,...view}=current.digitalVehicle?.telemetry||{};return view;}
function displayConnection(){const {lastReadAtUtc,...view}=current.digitalVehicle?.connection||{};return view;}
function displayState(){return {...current,digitalVehicle:{...current.digitalVehicle,telemetry:displayTelemetry(),connection:displayConnection()}};}
const number=v=>v===null||v===undefined?'—':Number(v).toLocaleString('zh-CN',{maximumFractionDigits:1});
function toast(message){if(!message)return;text('toast',message);$('toast').hidden=false;clearTimeout(toastTimer);toastTimer=setTimeout(()=>$('toast').hidden=true,6000);}
function page(name){if(!$(name)?.classList.contains('page'))return;if(name!=='account'&&$('account-password'))$('account-password').value='';const tab=({'vehicle-detail':'overview','vehicle-settings':'control','climate-bookings':'control','climate-booking-editor':'control','operation-history':'control','alerts-page':'control','alert-editor':'control','vehicle-records':'services','check-in':'account'})[name]||name;document.querySelectorAll('.page').forEach(p=>p.classList.toggle('active',p.id===name));document.querySelectorAll('.bottom-nav [data-page]').forEach(b=>{const selected=b.dataset.page===tab;b.classList.toggle('selected',selected);if(selected)b.setAttribute('aria-current','page');else b.removeAttribute('aria-current');});window.scrollTo(0,0);experienceUi?.page(name);}
window.goHome=()=>page('overview');
const tracked=action=>['read','requestUpdate','vehicleCommand','digitalCommand','extras','readAlerts','saveAlert','vehicleRecords','readIngeek','readSmartHome','readSmartHomeDevices','readSmartHomeScenes','readMapAddresses','saveSetting','connectDigital','saveClimateBooking','changeClimateBooking','changeSharedKey','createSharedKey','prepareFamilyGift','prepareSmartHomeToggle','prepareSmartHomeAssociate','prepareSmartHomeSelectScene'].includes(action);
function commandBusy(){const record=operationRecords()[0];return [...pending.values()].some(p=>['vehicleCommand','digitalCommand'].includes(p.action))||!!((record?.action==='vehicleCommand'||record?.action==='digitalCommand'||record?.action?.startsWith('sdk-'))&&V.operation(record)?.active);}
function restoreButton(p){if(p?.button){p.button.disabled=false;p.button.innerHTML=p.original;}}
function refreshBusy(){
 const record=operationRecords()[0],busy=action=>[...pending.values()].some(p=>p.action===action)||!!(record?.action===action&&V.operation(record)?.active),connected=!!(current.auth?.vehicleConnected||current.auth?.accountLoggedIn);
 for(const id of ['read','detail-read','connect-account'])if($(id))$(id).disabled=!connected||busy('read');
 $('retry-account-vehicle').disabled=!connected||busy('read')||busy('connectDigital');
 $('update').disabled=!connected||busy('requestUpdate');$('refresh-extras').disabled=!current.auth?.accountLoggedIn||busy('extras');
 for(const p of pending.values())if(p.button){p.button.disabled=true;if(!p.button.querySelector('[data-busy-label]')){const label=el('span','','请稍候…');label.dataset.busyLabel='true';p.button.replaceChildren(label);}}
 const authBusy=[...pending.values()].some(p=>authActions.has(p.action));
 $('mobile').disabled=authBusy;
 $('sms').disabled=authBusy||Date.now()<smsUntil;
 for(const id of ['login','login-mode-sms','login-mode-password','password-captcha-refresh'])$(id).disabled=authBusy;
 document.querySelectorAll('[data-command-submit]').forEach(button=>button.disabled=commandBusy()||legacyDenied(button.dataset.commandSubmit));
 for(const id of ['home-reconnect','detail-reconnect','vehicle-connections'])if($(id))$(id).disabled=busy('read')||busy('connectDigital')||commandBusy();
}
function call(action,params={},button=null){
 if(!window.PassatNative){toast('请在安卓应用中使用此功能。');return;}
 if(authActions.has(action)&&[...pending.values()].some(p=>authActions.has(p.action)))return;
 if([...pending.values()].some(p=>p.action===action&&tracked(action))||['vehicleCommand','digitalCommand'].includes(action)&&commandBusy()){toast('本次操作尚未结束，请先查看操作进度。');return;}
 const id='r'+(++seq),original=button?.innerHTML;
 pending.set(id,{button,original,action,beforeSnapshot:current.snapshot,startedAt:Date.now(),command:params.command,...(action==='login'||action==='smsCaptcha'?{mobile:params.mobile}:{})});
 if(tracked(action)){localOperation={id,action,command:params.command,stage:'preflight',startedAt:Date.now(),message:'正在准备本次操作。'};renderOperations();}
 refreshBusy();
 try{window.PassatNative.call(id,action,JSON.stringify(params));return id;}catch(e){const p=pending.get(id);pending.delete(id);restoreButton(p);if(tracked(action)){localOperation={...localOperation,stage:'error',finishedAt:Date.now(),message:'未能连接本机服务，本次未确认提交。'};rememberLocal(localOperation);renderOperations();}refreshBusy();toast('暂时无法完成，请查看操作记录。');}
}
window.receiveNative=event=>{
 const p=pending.get(event.id),progress=V.isProgress(event),authFailure=!progress&&!event.ok&&(['ID_TOKEN_EXPIRED','ID_TOKEN_INVALID','ACCOUNT_EXPIRED','NO_ACCOUNT'].includes(event.code)||typeof event.code==='string'&&event.code.startsWith('MOS_RELOGIN_'));
 if(authFailure)reauthRequested=true;
 if(!progress){pending.delete(event.id);restoreButton(p);}
 if(event.data&&typeof event.data==='object')current={...current,...event.data};
 if(!progress&&p&&['login','smsCaptcha'].includes(p.action)&&current.smsLoginChallenge?.required)smsChallengeMobile=p.mobile||'';
 if(p&&tracked(p.action)){
  const nativeRecord=current.operation&&(!current.operation.id||current.operation.id===event.id)?current.operation:null;
  if(nativeRecord){localOperation=null;}
  else if(progress){localOperation={...(localOperation||{}),id:event.id,action:p.action,command:p.command,startedAt:p.startedAt,stage:event.stage||'preflight',message:event.message||'正在处理本次操作。'};}
  else{const sync=p.action==='read'&&event.ok?V.syncOutcome(p.beforeSnapshot,current.snapshot):null;localOperation={id:event.id,action:p.action,command:p.command,startedAt:p.startedAt,finishedAt:Date.now(),stage:event.stage||(!event.ok?'error':'finished'),message:sync?.message||event.message||'操作已结束，请核对结果。',resultType:sync&&!sync.updated?'unchanged':undefined};rememberLocal(localOperation);}
 }
 if(p?.action==='logout'&&event.ok){localOperation=null;localHistory=[];current.operation=null;current.operationHistory=[];}
 alertsUi?.receive(event,progress);recordsUi?.receive(event,progress);checkInUi?.receive(event,progress);digitalUi?.receive(event,progress);climateUi?.receive(event,progress);remoteUi?.receive(event,progress);keysUi?.receive(event,progress);familyKeysUi?.receive(event,progress);smartHomeUi?.receive(event,progress);mapAddressesUi?.receive(event,progress);
 experienceUi?.receive(event,progress);safetyUi?.receive(event,progress);
 render();
 const resultShown=resultUi?.receive(event,p);
 if(!progress&&event.message&&!resultShown&&!tracked(p?.action)&&!['login','passwordLogin','passwordCaptcha','smsCaptcha'].includes(p?.action))toast(event.message);
 if(!progress&&['login','passwordLogin'].includes(p?.action)){
  if(event.ok||p.action!=='login'||!['510014','510009','102159','510024','510025','510041','CAPTCHA_INPUT','PASSWORD_INPUT'].includes(event.code))$('sms-code').value='';
  $('account-password').value='';$('password-picture-code').value='';
  if(!event.ok&&p.action==='passwordLogin'&&event.code==='510073'){setLoginMode('sms');passwordVerification=true;renderLoginMode();$('sms-code').focus();}
  text('login-feedback',event.message||'');$('login-feedback').hidden=event.ok||!event.message;
  if(event.ok){$('mobile').value='';reauthRequested=false;passwordVerification=false;render();}
 }
 if(!progress&&['passwordCaptcha','smsCaptcha'].includes(p?.action)&&!event.ok){text('login-feedback',event.message||'图形验证码未能载入，请重试。');$('login-feedback').hidden=false;}
 if(authFailure||!progress&&!event.ok&&event.code==='EXPIRED')page('account');
};
function badge(node,label,state='neutral'){if(!node)return;if(node.textContent!==label)node.textContent=label;const cls='badge '+state;if(node.className!==cls)node.className=cls;}
function historyLine(){const s=current.snapshot||{},at=V.latestSampleTime(s,current.digitalVehicle?.telemetry);return !D.fields(s).length&&!at?'还没有车况':at&&Date.now()-at<=86400000?'以各项车况的更新时间为准':'车辆尚未上报新状态';}
function rememberLocal(record){localHistory=[record,...localHistory.filter(item=>item.id!==record.id)].slice(0,20);}
function operationRecords(){
 const records=[current.operation,localOperation,...(Array.isArray(current.operationHistory)?current.operationHistory:[]),...localHistory].filter(Boolean),seen=new Set();
 return records.map((record,index)=>({record,index,view:V.operation(record)})).filter(item=>item.view).sort((a,b)=>Number(b.view.active)-Number(a.view.active)||(b.view.started??0)-(a.view.started??0)||a.index-b.index).filter(item=>{const id=item.view.id||item.view.title+item.view.started;if(seen.has(id))return false;seen.add(id);return true;}).slice(0,20).map(item=>item.record);
}
function operationCard(record,history=false,expanded=false){
 const view=V.operation(record),compact=!history&&!view.active&&view.state==='neutral',card=el(compact?'details':'article','glass operation-card '+view.state+(compact?' operation-compact':'')),heading=el('div','section-heading');
 card._operationId=view.id||view.title+view.started;
 if(compact){card.open=expanded;const summary=el('summary','operation-compact-heading'),copy=el('span','operation-compact-copy');copy.append(el('small','','最近操作'),el('strong','operation-title',view.title));summary.append(copy,el('b','operation-outcome',view.label),icon('chevron-right'));card.append(summary);}
 else{heading.append(el(history?'h2':'h3','',history?view.title:'最近操作'));if(!history){const link=el('button','','操作记录');link.append(icon('chevron-right'));link.onclick=()=>page('operation-history');heading.append(link);}card.append(heading);if(!history)card.append(el('strong','operation-title',view.title));}
 const line=el('div','operation-stage');line.append(el('i','operation-dot'),el('b','',view.label));const elapsed=el('span','operation-elapsed',view.elapsed);elapsed.dataset.operationElapsed='true';elapsed._operationRecord=record;line.append(elapsed);card.append(line);
 if(view.active){const phases=el('div','operation-phases'),execution=record.controlPhase==='checking'?'核对车况':record.controlPhase==='sending'?'发送指令':record.controlPhase==='waiting'?'等待车辆':'执行';for(const [stage,label] of [['preflight','检查'],['awaitingConfirmation','确认'],['executing',execution]])phases.append(el('span',stage===view.stage?'current':'',label));card.append(phases);}
 card.append(el('p','operation-message',view.message));if(view.started!==null)card.append(el('small','operation-time',V.shortTime(view.started)));
 if(compact){const historyLink=el('button','subtle-link','全部操作记录');historyLink.onclick=()=>page('operation-history');card.append(historyLink);}
 if(view.stage==='resultUnknown'){const action=record.action,home=['prepareSmartHomeToggle','prepareSmartHomeAssociate','prepareSmartHomeSelectScene'].includes(action),family=action==='prepareFamilyGift',keys=['createSharedKey','changeSharedKey'].includes(action),settings=action==='saveSetting',climate=['saveClimateBooking','changeClimateBooking'].includes(action);const b=el('button','subtle-link',home?'查看智能家居':family?'查看亲情钥匙':keys?'查看共享钥匙':settings?'查看车辆设置':climate?'查看空调预约':'查看车况详情');b.append(icon('chevron-right'));b.onclick=()=>home?smartHomeUi?.open():family?familyKeysUi?.open():keys?keysUi?.open():settings?page('vehicle-settings'):climate?climateUi?.open():page('vehicle-detail');card.append(b);}
 return card;
}
function renderOperations(){
 const records=operationRecords(),latest=records[0];if(!changed('operations',records))return;
 for(const id of ['recent-operation','control-operation']){const host=$(id);if(!host)continue;const previous=host.querySelector('details'),view=latest&&V.operation(latest),expanded=!!(previous?.open&&previous._operationId===(view?.id||view?.title+view?.started));host.replaceChildren();if(latest)host.append(operationCard(latest,false,expanded));else{const link=el('button','glass operation-empty-link');link.append(icon('history'),el('span','','操作记录'),el('small','','暂无记录'),icon('chevron-right'));link.onclick=()=>page('operation-history');host.append(link);}}
 // Completed notices follow daily actions; pending and uncertain results stay prominent.
 const homeOperation=$('recent-operation'),homeActions=document.querySelector('.home-controls'),latestView=latest&&V.operation(latest);if(homeOperation&&homeActions){homeActions.insertAdjacentElement(latestView&&latestView.state!=='neutral'?'beforebegin':'afterend',homeOperation);}
 const history=$('operation-history-list');history.replaceChildren();if(records.length)records.forEach(record=>history.append(operationCard(record,true)));else{const empty=el('article','empty glass');empty.append(icon('history'),el('h3','','还没有操作记录'),el('p','','同步、更新与控车的阶段和结果会保存在这里。'));history.append(empty);}
}
function fieldTime(ms){const date=new Date(ms),now=new Date();if(!Number.isFinite(date.getTime()))return '';return date.toLocaleDateString()===now.toLocaleDateString()?date.toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hour12:false}):date.toLocaleString('zh-CN',{...(date.getFullYear()===now.getFullYear()?{}:{year:'numeric'}),month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit',hour12:false});}
function renderVehicleDetails(){
 if(!changed('vehicleDetails',[current.snapshot,displayTelemetry(),displayConnection(),Math.floor(Date.now()/60000)]))return;
 const detail=V.vehicleDetails(current.snapshot,current.digitalVehicle?.telemetry),source=$('detail-cloud-source');source.replaceChildren();source.className='source-banner '+detail.freshness.kind;const copy=el('div'),stamp=V.latestSampleTime(current.snapshot,current.digitalVehicle?.telemetry);copy.append(el('b','',stamp?'车况更新时间':D.fields(current.snapshot).length?'上次车况':'尚未获取车况'),el('p','',stamp?D.formatTime(stamp):detail.capturedAt?V.shortTime(detail.capturedAt):'连接车辆后自动刷新'));if(detail.telemetry?.status==='error')copy.append(el('p','','暂时未能刷新，显示上次车况'));source.append(icon('clock'),copy);
 const positions=$('detail-positions');positions.replaceChildren();for(const item of detail.positions){const row=el('div','position-item '+item.state),label=el('span','',item.title);if(item.updatedAtMs)label.append(el('small','position-time',fieldTime(item.updatedAtMs)+' 更新'));row.append(label,el('b',item.state,item.value));positions.append(row);}
 const sideDoors=detail.positions.slice(0,4),doorOpen=sideDoors.some(p=>p.active===true),doorsKnown=sideDoors.every(p=>p.active!==null),tailgate=detail.positions[4];
 const doorSummary={id:'closures',title:'车门',icon:'car-door',value:doorOpen?'有车门未关':doorsKnown?'全部关闭':'状态未知',state:doorOpen?'warn':doorsKnown?'good':'neutral'};
 const common=[doorSummary,{...tailgate,id:'tailgate',title:'尾门',icon:'car'},...detail.summary.filter(p=>p.id!=='closures')];
 const summary=$('detail-body-summary');summary.replaceChildren();for(const item of common){const button=el('button','condition-item condition-'+item.id+' '+item.state);button.append(icon(item.icon),el('b',item.state,item.value),el('span','',item.title));button.onclick=()=>showCard(item.id==='tailgate'?'closures':item.id);summary.append(button);}
 const connection=current.digitalVehicle?.connection,reconnect=connection?.requiresReconnect===true||connection?.connected!==true;
 text('detail-body-time',stamp?'按车辆上报显示':'');text('detail-live-connection',reconnect?'等待连接':detail.telemetry?.status==='ok'?'自动刷新中':stamp?'正在重试':'等待更新');text('detail-live-note',connection?.requiresReconnect?V.connectionHint(connection):reconnect?'连接车辆服务后查看温度和电瓶状态。':stamp?'车辆未上报新数据时，保留上次读数与更新时间。':'连接车辆后查看温度和电瓶状态。');
 const live=$('detail-live-values');live.replaceChildren();for(const item of detail.live){const row=el('div','condition-item condition-'+item.id),label=el('span','',item.title);if(item.updatedAtMs)label.append(el('small','position-time',fieldTime(item.updatedAtMs)+' 更新'));row.append(icon(item.icon),el('b','',item.value),label);live.append(row);}
}
const settingGroups=[['车辆提醒',[['awayReminder','离车提醒'],['smartLockReminder','智能闭锁提醒'],['remoteControlReminder','远程车控风险提醒']]],['便捷功能',[['electricTailgate','电动尾门'],['lockWindowRise','锁车升窗'],['bleTailgateOpen','连接蓝牙开尾门']]],['空调与预约',[['climateSchedules','空调预约']]]];
function showSetting(key){if(digitalUi?.showSetting(key))return;const setting=settingGroups.flatMap(group=>group[1]).find(item=>item[0]===key);if(!setting)return;openDetail(setting[1],body=>{body.append(el('p','connection-note','正在核对车辆配置，刷新设置后查看。'));const b=el('button','outline full','刷新车辆设置');b.onclick=()=>call('readIngeek',{section:'settings'},b);body.append(b);});}
function renderVehicleSettings(){if(!changed('settings',[current.digitalVehicle?.settings,displayConnection(),current.digitalVehicle?.preferences]))return;const host=$('vehicle-settings-list');if(digitalUi){digitalUi.renderSettings(host);return;}host.replaceChildren();for(const [title,items] of settingGroups){const section=el('article','glass account-panel');section.append(el('h2','',title));for(const [key,label] of items){const button=el('button','settings-button');button.dataset.setting=key;button.append(el('span','',label),el('small','setting-pending','待接入'),icon('chevron-right'));button.onclick=()=>showSetting(key);section.append(button);}host.append(section);}}
function renderHomeClimate(){
 const digital=current.digitalVehicle,range=digital?.temperatureRange,now=Date.now(),read=key=>V.telemetryField({},digital?.telemetry,key);
 const valid=field=>range?.valid===true&&Number.isFinite(range.min)&&Number.isFinite(range.max)&&field?.supported===true&&field.valid===true&&Number.isFinite(field.value)&&Number.isFinite(field.updatedAtMs)&&field.updatedAtMs>0&&field.updatedAtMs<=now+300000&&field.value>=range.min&&field.value<=range.max;
 const left=read('acLeftTemp'),right=read('acRightTemp'),hasLeft=valid(left),hasRight=valid(right),dual=hasLeft&&hasRight&&left.value!==right.value,fields=[...(hasLeft?[left]:[]),...(hasRight?[right]:[])],old=fields.length&&(digital?.telemetry?.status==='error'||fields.some(field=>now-field.updatedAtMs>60000));
 const value=dual?number(left.value)+'° / '+number(right.value)+'°':fields.length?number(fields[0].value)+'°':'—',label=old?(dual?'上次左 / 右':hasLeft&&!hasRight?'上次左侧':hasRight&&!hasLeft?'上次右侧':'上次设定'):dual?'左 / 右设定':hasLeft&&!hasRight?'左侧设定':hasRight&&!hasLeft?'右侧设定':'设定温度';
 text('climate-temperature',value);text('climate-temperature-label',label);$('climate-temperature').classList.toggle('dual-temperature',dual);$('climate-temperature').title=fields.length?fields.map((field,i)=>(dual?(i===0?'左侧 ':'右侧 '):'')+fieldTime(field.updatedAtMs)+' 更新').join('；'):'尚未获取空调设定温度';
}
function vehiclePhoto(){const photo=current.appearance?.vehiclePhoto,custom=photo?.custom===true&&/^[a-f0-9]{64}$/.test(photo.revision||'');return {custom,src:custom?'local-media/vehicle-photo-'+photo.revision+'.jpg':'media/passat-hero.webp'};}
function renderVehiclePhoto(){
 const photo=vehiclePhoto(),image=$('home-vehicle-photo');
 if(changed('vehicle-photo',photo)){photoImageFailed=false;image.src=photo.src;image.alt=photo.custom?'我的爱车照片':'帕萨特车型示意';text('home-photo-caption',photo.custom?'我的爱车':'车型示意');}
 if(photoPanel&&$('detail-dialog').open&&$('detail-body').contains(photoPanel)){
  const preview=photoPanel.querySelector('img');if(preview&&preview.getAttribute('src')!==photo.src)preview.src=photo.src;
  const busy=[...pending.values()].some(p=>['chooseVehiclePhoto','restoreVehiclePhoto'].includes(p.action));photoPanel.querySelectorAll('button').forEach(button=>button.disabled=busy||button.dataset.photoRestore==='true'&&!photo.custom);
 }
}
function showVehiclePhoto(){openDetail('爱车照片',body=>{
 photoPanel=el('div','vehicle-photo-editor');const preview=el('img','vehicle-photo-preview');preview.src=vehiclePhoto().src;preview.alt='爱车照片预览';const note=el('p','',photoImageFailed?'照片暂时无法显示，请重新选择。':'照片仅保存在当前设备，按原比例完整显示。');
 const choose=el('button','primary full','从相册选择');choose.onclick=()=>call('chooseVehiclePhoto',{},choose);
 const restore=el('button','outline full','恢复默认图片');restore.dataset.photoRestore='true';restore.disabled=!vehiclePhoto().custom;restore.onclick=()=>call('restoreVehiclePhoto',{},restore);
 photoPanel.append(preview,note,choose,restore);body.append(photoPanel);renderVehiclePhoto();
});}
function renderHomeMetrics(cards,range,fuel,mileage){
 const snapshot=current.snapshot||{},telemetry=current.digitalVehicle?.telemetry;
 // Use the same selectors as the displayed values; receipt time is not sample time.
 const stamp=(key,code)=>{const live=key&&V.telemetryField(snapshot,telemetry,key,code);return live?.supported===true?live.updatedAtMs:D.times(D.get(snapshot,code)).uploadedAtMs;};
 for(const [id,value,at] of [['home-range-at',range,stamp(null,'0x0301030005')],['home-fuel-at',fuel,stamp(null,'0x030103000A')],['home-mileage-at',mileage,stamp('totalMileage','0x0101010002')]])text(id,value===null?'暂未获取':at?fieldTime(at)+' 更新':'时间待确认');
 const cabin=cards.find(card=>card.id==='sdk-temperatureInside'),field=V.telemetryField(snapshot,telemetry,'temperatureInside'),valid=field?.supported===true&&field.valid===true&&Number.isFinite(field.value)&&Number.isFinite(field.updatedAtMs)&&field.updatedAtMs>0&&field.updatedAtMs<=Date.now()+300000;
 text('home-cabin',valid&&cabin?cabin.value:'—');text('home-cabin-at',valid?fieldTime(field.updatedAtMs)+' 更新':'暂未获取');
 const more=$('home-extra-readings-list');more.replaceChildren();
 for(const id of ['sdk-voltage','sdk-remainL','temperature','sdk-power']){
  const card=cards.find(item=>item.id===id);if(!card||['状态未知','暂未获取','待确认'].includes(card.value))continue;
  const at=card.updatedAtMs||card.fields.map(f=>D.times(f).uploadedAtMs).filter(Number.isFinite).sort((a,b)=>a-b)[0];
  if(!Number.isFinite(at)||at<=0||at>Date.now()+300000)continue;
  const button=el('button','home-extra-reading');button.dataset.moreReading=id;
  button.append(icon(dataCardIcon(card)),el('span','',card.title),el('b','',card.value),el('small','',fieldTime(at)+' 更新'));button.onclick=()=>showCard(id);more.append(button);
 }
 $('home-extra-readings').hidden=more.children.length===0;
}
function render(){
 if(!changed('screen',[displayState(),V.key(current.extras?.digitalKeys?.data).title,localOperation,localHistory,reauthRequested,category,validity,originalView,[...pending].map(([id,p])=>[id,p.action]),Math.floor(Date.now()/60000)])){refreshBusy();tickSms();return;}
 renderVehiclePhoto();
 const s=current.snapshot||{},a=current.auth||{},extras=current.extras||{},fs=D.fields(s),sum=D.summary(s),expiry=Number(a.expiresAt||0),connected=!!a.vehicleConnected;
 const renewable=a.sessionKind==='account'&&!!a.canRenew,expired=expiry>0&&expiry<=Date.now();
 text('connection-text',a.accountLoggedIn||connected?'账号已连接':'连接账号');$('connection').className='pill home-account-connection '+(connected||a.accountLoggedIn?'ok':'neutral');
 const model=extras.vehicle?.data;text('model-line',model?.model?[...new Set([model.series||'上汽大众',model.model])].join(' · '):'我的帕萨特');
 const {range,fuel,mileage}=V.measurements(s,current.digitalVehicle?.telemetry);
 text('range',number(range));text('fuel',number(fuel!==null&&fuel>=0&&fuel<=100?fuel:null));text('mileage',number(mileage));$('fuel-bar').style.width=(fuel!==null&&fuel>=0&&fuel<=100?fuel:0)+'%';$('range-bar').style.width=range!==null?'100%':'0';
 const latest=V.latestSampleTime(s,current.digitalVehicle?.telemetry);
 const cs=V.dataCards(s,current.digitalVehicle?.telemetry);renderHomeMetrics(cs,range,fuel,mileage);for(const [id,card] of [['door-status','locks'],['window-status','windows'],['closure-status','closures'],['brake-status','0x0301030001']]){const c=cs.find(c=>c.id===card);badge($(id),c?.value||'状态未知',c?.state);const tile=$(id).parentElement||$(id).parent;if(tile)tile.dataset.state=c?.state||'neutral';
  const fields=card==='locks'?V.lock(s).fields:card==='windows'?V.body(s,'window').fields:card==='closures'?V.body(s,'closure').fields:c?.fields||[],times=(c?.list?.length?c.list.map(row=>row.updatedAtMs):fields.map(field=>D.times(field).uploadedAtMs)).filter(at=>Number.isFinite(at)&&at>0),first=times.length?Math.min(...times):null,last=times.length?Math.max(...times):null;
  text('home-'+id.replace('-status','')+'-at',first?(first!==last?'最早 ':'')+fieldTime(first):'暂未获取');
 }
 const tele=current.digitalVehicle?.telemetry,failed=tele?.status==='error',priority=['0x0301030005','0x030103000A','0x0101010002','sdk-temperatureInside','locks','windows','closures','0x0301030001'],times=cs.filter(card=>priority.includes(card.id)).flatMap(card=>card.list?.length?card.list.map(row=>row.updatedAtMs):card.fields.map(field=>D.times(field).uploadedAtMs)).filter(at=>Number.isFinite(at)&&at>0),older=times.some(at=>Date.now()-at>60000)||!!(latest&&Date.now()-latest>60000);
 $('freshness').hidden=!!latest&&!failed&&!older;$('freshness').className='freshness '+(failed||older?'old':'neutral');text('fresh-title',failed&&tele?.dataStatus&&tele.dataStatus!=='decoded'?'本次车况尚未识别':failed?'暂时未能刷新':older?'部分车况较早':'还没有车况');text('fresh-detail',failed?tele.message||'显示上次车况，正在重试。':latest?'以各项车况的更新时间为准':'连接账号，同步你的爱车。');
 text('home-updated-at',latest?'最近车况 '+D.formatTime(latest):'尚未获取车况');
 text('tyre-status',sum.tyres.validCount?'查看轮胎信息':'暂未获取胎压');const tg=$('tyre-grid');
 if(!tg.children.length)for(const label of ['左前轮','右前轮','左后轮','右后轮']){const n=el('div');n.append(icon('tire'),el('span','',label),el('b','','—'));tg.append(n);}
 text('fields-note',originalView?'完整记录，点开可查看详情':historyLine());
 $('update').disabled=(!connected&&!a.accountLoggedIn)||[...pending.values()].some(p=>p.action==='requestUpdate');
 $('read').disabled=[...pending.values()].some(p=>p.action==='read');
 text('account-title',a.accountLoggedIn?`我的账号${a.phoneLabel?' · '+a.phoneLabel:''}`:connected?'爱车已连接':'连接上汽大众账号');
 const services=V.serviceConnections(current),vehicleReadable=services.readable;
 text('account-detail',a.requiresReauth?'账号需要重新验证，已保留原有资料':a.accountLoggedIn?(vehicleReadable?'账号已登录，爱车已连接':'账号已登录，爱车待连接'):connected?'爱车已连接':'连接后查看你的爱车');$('account-dot').style.background=a.requiresReauth?'#c78024':a.accountLoggedIn||connected?'#20a765':'#aab8cc';
 text('vehicle-access',vehicleReadable?'爱车已连接':a.vehicleBound?'已绑定，互联服务待连接':'尚未连接');text('session-expiry',expiry?D.formatTime(expiry):'—');
 text('login-verification',a.normalVehicleLoginVerified?(a.authorizationMethod==='app-password'?'密码登录已验证':'短信登录已验证'):a.authorizationMethod==='official-app-transfer'?'官方会话转入':'待验证');
 text('renewal-verification',a.automaticRenewalVerified?'自动续期已验证':a.appRenewalObserved?'已续期，跨期待验证':'待验证');
 renderHomeClimate();
 text('app-version',current.version||'0.7.10-dev');const reauth=!!a.accountLoggedIn&&(!!a.requiresReauth||reauthRequested);$('login-form').hidden=!!a.accountLoggedIn&&!reauth;$('reauth').hidden=!a.accountLoggedIn||reauth;text('login-heading',reauth?'重新验证账号':'登录上汽大众账号');text('login-note',reauth?'使用当前爱车绑定的手机号验证，车况和操作记录会保留。':'使用你在上汽大众绑定的手机号。');text('login',reauth?'验证并连接爱车':'登录');renderLoginMode();$('connect-account').disabled=!connected&&!a.accountLoggedIn;
 $('account-vehicle-status').hidden=!a.accountLoggedIn||vehicleReadable||reauth;
 text('account-vehicle-message',a.vehicleConnection?.message||'账号已登录，连接爱车后可查看这辆车支持的服务。');
 text('connect-account-label',vehicleReadable?'同步车况':'连接爱车');
 const digitalConnection=current.digitalVehicle?.connection,recover=reauth||services.needsConnection;
 for(const id of ['home-reconnect','detail-reconnect']){$(id).hidden=!recover;text(id,reauth?'重新验证账号':'连接爱车');}
 text('auto-refresh-note',reauth?'账号需要重新验证，已保留上次车况。':services.digital?(tele?.status==='error'?tele.message||'暂时未能刷新，正在重试。显示上次车况与更新时间。':'正在自动刷新，请留意各项车况的更新时间。'):services.carNet?'车联网已连接，可同步本车车况。':digitalConnection?.requiresReconnect?V.connectionHint(digitalConnection):'连接本车可用的车辆服务后查看车况。');
 $('pair-code').hidden=!a.pairingReady;text('pair-code',a.pairingReady?a.pairingCode:'');text('pair',a.pairingReady?'关闭开发连接':'开启三分钟开发连接');
 $('logout').disabled=!a.accountLoggedIn&&!connected&&!fs.length;$('export').disabled=!fs.length;
 if(current.smsWaitSeconds>0)smsUntil=Math.max(smsUntil,Date.now()+current.smsWaitSeconds*1000);
 renderFilters();renderFields();renderExtras();renderVehicleDetails();renderVehicleSettings();renderLiveCard();renderOperations();alertsUi?.render();recordsUi?.render();checkInUi?.render();climateUi?.render();mapAddressesUi?.render();experienceUi?.render();safetyUi?.render();refreshBusy();tickSms();
}
function renderFilters(){if(!changed('filters',category))return;const list=$('filters');list.replaceChildren();for(const [c,label] of Object.entries({all:'全部',energy:'动力',body:'门窗车身',fluids:'油液',tyres:'轮胎',other:'保养与其他'})){const b=el('button',category===c?'chosen':'',label);b.dataset.filter=c;b.onclick=()=>{category=c;renderFilters();renderFields();};list.append(b);}}
function rawBlock(parent,value){const details=el('details','technical-details');details.append(el('summary','','原始记录'),el('pre','raw-record',JSON.stringify(value,null,2)));parent.append(details);}
function addDetail(parent,label,value){const r=el('div','detail-row');r.append(el('span','',label),el('b','',value===undefined||value===null||value===''?'—':value));parent.append(r);}
function openDetail(title,fill){liveCard=null;extraDetail=null;text('detail-title',title);$('detail-body').replaceChildren();fill($('detail-body'));$('detail-dialog').showModal();$('detail-dialog').scrollTop=0;}
function recordDetails(parent,fields){const details=el('details','technical-details');details.append(el('summary','','记录详情'));const body=el('div','technical-body');fields.forEach(f=>{const s=D.semantic(f),d=el('div','record-detail');d.append(el('h3','',s.name));addDetail(d,'原值',s.displayValue);addDetail(d,'采集时间',s.capturedAtLabel);if(s.mappingNote)d.append(el('p','detail-note',s.mappingNote));rawBlock(d,f);body.append(d);});details.append(body);parent.append(details);}
function fillCard(c,body){
 const hero=el('div','status-result '+c.state);hero.append(icon(c.icon),el('strong','',c.value));body.append(hero);
 if(c.note)body.append(el('p','',c.note));
 if(c.list?.length){for(const item of c.list){const row=el('div','detail-row'),label=el('span','',item.title);if(item.updatedAtMs)label.append(el('small','position-time',fieldTime(item.updatedAtMs)+' 更新'));row.append(label,el('b',item.state||'',item.value));body.append(row);}}
 else if(['locks','windows','closures'].includes(c.id)){
  const fields=c.fields.filter(f=>!['safe-lock','window-opening'].includes(D.definition(f).kind));
  for(const f of fields){const d=D.definition(f);if(d.positionVerified&&d.position)addDetail(body,d.position,D.semantic(f).displayValue);}
 }else if(c.fields.length>1){
  for(const f of c.fields){const field=D.semantic(f),row=el('div','detail-row'),name=el('span','',field.name),at=D.times(f).uploadedAtMs;if(at)name.append(el('small','position-time',fieldTime(at)+' 更新'));row.append(name,el('b','',field.displayValue));body.append(row);}
 }
 if(c.id==='sdk-records')for(const field of c.liveFields){addDetail(body,'补充参数 · '+field.key,field.value==null?'暂未获取':String(field.value));if(field.updatedAtMs)addDetail(body,'车况时间',D.formatTime(field.updatedAtMs));}
 const at=c.fields.map(f=>D.times(f).capturedAt).filter(Boolean).sort().at(-1);if(at&&!c.liveFields?.length)addDetail(body,'车况时间',V.shortTime(at));
 if(c.fields.length)recordDetails(body,c.fields);if(c.liveFields?.length)rawBlock(body,c.liveFields);
}
function renderLiveCard(){if(!liveCard||!$('detail-dialog').open||!$('detail-body').contains(liveCard.panel))return;const c=V.dataCards(current.snapshot,current.digitalVehicle?.telemetry).find(c=>c.id===liveCard.id);if(!c)return;const opened=[...liveCard.panel.querySelectorAll('details')].map(n=>n.open);liveCard.panel.replaceChildren();fillCard(c,liveCard.panel);liveCard.panel.querySelectorAll('details').forEach((n,index)=>n.open=opened[index]===true);}
function showCard(id){const c=V.dataCards(current.snapshot,current.digitalVehicle?.telemetry).find(c=>c.id===id);if(!c){toast('请先同步车况。');return;}openDetail(c.title,body=>{const panel=el('div','live-vehicle-card');body.append(panel);liveCard={id,panel};fillCard(c,panel);});}
function dataCardIcon(card){return card.id==='temperature'||/temperature|Temp/.test(card.id)?'sun':card.icon;}
function dataCardTone(card){
 const symbol=dataCardIcon(card);
 if(card.category==='tyres'||symbol==='tire')return 'graphite';
 return ({sun:'sun',window:'aqua',snowflake:'ice',fuel:'amber',droplet:'gold',lock:'teal',power:'green',bulb:'gold',settings:'violet',database:'slate','heart-rate-monitor':'rose'})[symbol]||(card.category==='body'?'teal':card.category==='fluids'?'gold':'blue');
}
function renderFields(){
 if(!changed('fields',[current.snapshot,displayTelemetry(),current.extras,current.digitalVehicle?.settings,current.digitalVehicle?.climateBookings,category,validity,originalView,$('search').value,Math.floor(Date.now()/60000)]))return;
 $('simple-view').classList.toggle('chosen',!originalView);$('original-view').classList.toggle('chosen',originalView);$('status-filters').hidden=!originalView;$('original-note').hidden=!originalView;
 document.querySelectorAll('[data-validity]').forEach(b=>b.classList.toggle('chosen',b.dataset.validity===validity));
 const q=$('search').value.trim().toLowerCase(),list=$('field-list');list.classList.toggle('data-card-grid',!originalView);list.replaceChildren();let count=0;
 if(!originalView){
  const cards=V.dataCards(current.snapshot,current.digitalVehicle?.telemetry).filter(c=>(category==='all'||c.category===category)&&(!q||[c.title,c.value,...(c.list||[]).map(x=>x.title),...c.fields.map(f=>D.semantic(f).name)].join(' ').toLowerCase().includes(q)));
  for(const c of cards){
   const b=el('button','friendly-item glass'),copy=el('span','friendly-copy'),value=el('strong',c.state),numeric=/^(-?[\d,.]+)\s*(km\/h|km|%|°C|℃|V|L|天)$/.exec(c.value);
   copy.append(el('b','',c.title));b.dataset.cardId=c.id;b.dataset.tone=dataCardTone(c);b.dataset.state=c.state;const symbol=el('span','data-card-symbol');symbol.append(icon(dataCardIcon(c)));
   if(numeric){value.className+=' is-numeric'+(numeric[1].length>=6?' is-wide':'');value.append(el('span','data-value-number',numeric[1]),' ',el('small','data-value-unit',numeric[2]));}else value.textContent=c.value;
   const sample=V.cardSampleTime(c),time=el('span','data-card-time'),status=sample.stale?'旧车况':sample.missingTime?'时间不全':sample.mixedTime?'时间不同':'';
   time.dataset.stale=String(sample.stale);
   if(sample.oldestAtMs){
    time.append(el('small','data-card-at',fieldTime(sample.oldestAtMs)));
    if(status)time.append(el('small','data-card-age',status));
    const description=(sample.mixedTime?'最早车况：':'车况时间：')+D.formatTime(sample.oldestAtMs)+(sample.stale?'，旧车况':'')+(sample.missingTime?'，部分时间未提供':'');
    time.title=description;b.setAttribute('aria-label',c.title+'，'+c.value+'，'+description);
   }else time.append(el('small','data-card-at','时间待确认'));
   b.append(symbol,copy,value,time,icon('chevron-right','item-chevron'));b.onclick=()=>showCard(c.id);list.append(b);
  }count=cards.length;
 }else{
  let fs=D.find(current.snapshot,q,category);if(validity!=='all')fs=fs.filter(f=>D.validity(f).kind===validity);
  for(const f of fs){const s=D.semantic(f),n=el('details','field-item'),heading=el('summary');heading.append(icon(['lock','safe-lock'].includes(s.kind)?'lock':s.kind==='window'?'window':s.category==='fluids'?'droplet':s.category==='tyres'?'tire':'car'),el('h3','',s.name),el('span','field-value',s.validity==='valid'?s.displayValue:'—'));
   const detail=el('div','field-details');addDetail(detail,'数值',s.displayValue);addDetail(detail,'编码',s.code);addDetail(detail,'采集时间',s.capturedAtLabel);addDetail(detail,'上传时间',s.uploadedAtLabel);addDetail(detail,'记录说明',s.validityReason);if(s.mappingNote)detail.append(el('p','detail-note',s.mappingNote));rawBlock(detail,f);n.append(heading,detail);list.append(n);
  }count=fs.length;
  const seen=new Set();for(const card of V.dataCards(current.snapshot,current.digitalVehicle?.telemetry)){
   if(category!=='all'&&card.category!==category)continue;
   for(const field of card.liveFields||[]){if(seen.has(field.key))continue;seen.add(field.key);const item=card.list?.find(x=>x.key===field.key),title=item?.title||'车辆记录';if(q&&![title,item?.value||'',field.name||''].join(' ').toLowerCase().includes(q))continue;const kind=field.valid===true?'valid':field.reason==='unsupported'?'unsupported':field.value==null?'unreported':'invalid';if(validity!=='all'&&validity!==kind)continue;
    const node=el('details','field-item'),heading=el('summary');heading.append(icon(card.icon),el('h3','',title),el('span','field-value',item?.value||'查看记录'));const detail=el('div','field-details');if(item)addDetail(detail,'状态',item.value);if(field.updatedAtMs)addDetail(detail,'车况时间',D.formatTime(field.updatedAtMs));rawBlock(detail,field);node.append(heading,detail);list.append(node);count++;
   }
  }
 }
 renderExtraData(q);text('data-card-count',count+' 项车况');$('field-empty').hidden=count>0;$('field-empty').querySelector('h3').textContent=D.fields(current.snapshot).length?'没有找到相关信息':'还没有车况';$('field-empty').querySelector('p').textContent=D.fields(current.snapshot).length?'换个关键词试试。':'车况读数暂未获取，已返回的车辆资料可在下方查看。';
}
const labels={vehicle:'车辆资料',digitalKeys:'我的数字钥匙',location:'爱车位置',warningLights:'车辆提醒',licenses:'已开通的服务',benefits:'我的车辆权益',vehicleSettings:'车辆设置记录',climateBookings:'空调预约记录'};
const extraIcons={vehicle:'car',digitalKeys:'key',location:'map-pin',warningLights:'heart-rate-monitor',licenses:'shield-check',benefits:'crown',vehicleSettings:'settings',climateBookings:'snowflake'};
const extraRecord=key=>key==='vehicleSettings'?current.digitalVehicle?.settings:key==='climateBookings'?current.digitalVehicle?.climateBookings:current.extras?.[key];
function renderExtraData(query){
 const host=$('extra-data-list');host.replaceChildren();let total=0;
 for(const [key,title]of Object.entries(labels)){
  const record=extraRecord(key);if(['vehicleSettings','climateBookings'].includes(key)&&!record)continue;
  const rows=record?.data!=null?E.rows(record.data):[],known=E.count(record?.data);total+=known;
  if(query&&![title,...rows.map(row=>row.title+' '+row.value)].join(' ').toLowerCase().includes(query))continue;
  const b=el('button','glass extra-data-card'),copy=el('span','extra-data-copy');copy.append(el('b','',title),el('small','',E.summary(record)));
  b.dataset.extraRecord=key;b.append(icon(extraIcons[key]),copy,icon('chevron-right'));b.onclick=()=>showExtra(key,true);host.append(b);
 }
 text('extra-data-count',total+' 项资料');$('extra-data-section').hidden=!host.children.length;
}
function extraRows(body,record){
 const stamp=record.cached?record.lastSuccessfulAtUtc:record.receivedAtUtc;
 body.append(el('p','extra-read-time',stamp?'资料读取于 '+D.formatTime(stamp):'读取时间暂未提供'));
 if(record.status==='error'&&!record.cached)body.append(el('p','record-age','本次读取未成功，暂未获取资料。'));
 const rows=E.rows(record.data),list=el('div','extra-record-list');
 for(const row of rows){const entry=el('div','extra-record-row');entry.append(el('span','',row.title),el('b','',row.value));list.append(entry);}
 body.append(list);
}
function extraStatus(r){if(!r)return '尚未同步';if(r.status==='error')return r.cached?'暂时无法更新':'暂时无法获取';if(r.status==='empty')return '暂无信息';return '查看详情';}
function extraTechnical(body,r){const details=el('details','technical-details');details.append(el('summary','','记录详情'));const info=el('div','technical-body');addDetail(info,'读取时间',r.receivedAtUtc?D.formatTime(r.receivedAtUtc):'—');addDetail(info,'读取结果',r.cached?'保留上次记录':r.status==='ok'?'已读取':r.status==='empty'?'未返回记录':'读取失败');rawBlock(info,r.data??null);details.append(info);body.append(details);}
function officialButton(body,label,feature){const b=el('button','primary full official-action',label);b.append(icon('arrow-right'));b.onclick=()=>call('openOfficial',{feature},b);body.append(b);}
function showVehicleConnections(){
 openDetail('连接爱车',body=>{
  const services=V.serviceConnections(current),a=current.auth||{},d=current.digitalVehicle||{};
  body.append(el('p','connection-note','车辆服务按本车配置分别连接，任一服务可独立使用。车型年款不会代替实际权限。'));
  for(const [key,title,description,ready,action,params]of [
   ['carNet','车联网','读取车辆车况；上锁、解锁与寻车以本车权限为准。',services.carNet,'read',{service:'carNet'}],
   ['digital','数字车辆服务','读取车辆提供的车况、设置与预约；空调、车窗等操作以本车能力为准。',services.digital,services.digital?'readIngeek':'connectDigital',services.digital?{section:'state'}:{}]
  ]){
   const card=el('article','glass account-panel vehicle-service'),button=el('button','outline full',ready?'刷新'+title:'连接'+title);
   card.dataset.vehicleService=key;card.append(el('h3','',title),el('span','badge '+(ready?'good':'neutral'),ready?'已连接':'尚未连接'),el('p','connection-note',description));
   button.dataset.serviceConnect=key;button.disabled=commandBusy()||[...pending.values()].some(p=>tracked(p.action))||!a.accountLoggedIn&&!services.carNet;
   button.onclick=()=>{if(button.disabled)return;if(call(action,params,button))$('detail-dialog').close();};card.append(button);body.append(card);
  }
  for(const [name,title]of [['settings','车辆设置'],['climateBookings','空调预约']]){const entry=d[name];if(entry?.status==='error')body.append(el('p','connection-note',title+'暂未读取'+(entry.cached?'，显示上次记录':'')+'；其他可用服务可继续使用。'));}
  const t=d.telemetry;
  if(t?.dataStatus&&t.dataStatus!=='decoded')body.append(el('p','digital-notice',t.message||'车辆暂未返回可识别的车况，已保留上次记录。'));
  if(d.controls?.status&&d.controls.status!=='ok')body.append(el('p','connection-note','本车尚未返回可识别的控车能力，车况读取可继续使用。'));
  if(t?.packetStatus){const detail=el('details','technical-details');detail.append(el('summary','','兼容性详情'));const info=el('div','technical-body'),labels={decoded:'已识别',empty:'未返回',invalidTimestamp:'采样时间无法识别',missingRegulation:'本车未返回解析配置',invalidRegulation:'解析配置无法识别',invalidFormat:'车况格式无法识别',aboveMtu:'数据长度超出当前协议',belowMinimumLength:'数据长度不足',missingPayload:'车况内容缺失',invalidPayload:'车况内容无效',noValidFields:'未返回有效字段'};for(const [key,title]of [['stateData','基础车况'],['imStateData','即时车况'],['pstateData','周期车况']])addDetail(info,title,labels[t.packetStatus[key]?.status]||'尚未识别');detail.append(info);body.append(detail);}
 });
}
function showExtra(key,accountRecords=false){if(key==='digitalKeys'&&keysUi&&!accountRecords){keysUi.open();return;}openDetail(labels[key],body=>{
 const panel=el('div','extra-detail-panel');body.append(panel);extraDetail={key,panel,version:JSON.stringify([extraRecord(key),current.extras?.remotePermissions])};fillExtra(key,panel);
});}
function renderLiveExtra(){
 if(!extraDetail||!$('detail-dialog').open||!$('detail-body').contains(extraDetail.panel))return;
 const version=JSON.stringify([extraRecord(extraDetail.key),current.extras?.remotePermissions]);if(version===extraDetail.version)return;
 const scroll=$('detail-dialog').scrollTop;extraDetail.version=version;extraDetail.panel.replaceChildren();fillExtra(extraDetail.key,extraDetail.panel);$('detail-dialog').scrollTop=scroll;
}
function fillExtra(key,body){
 const r=extraRecord(key);
 if(!r||(!r.data&&r.status==='error')){body.append(icon(key==='digitalKeys'?'key':key==='location'?'map-pin':'cloud','empty-icon'),el('h3','empty-title',r?.status==='error'?'暂时无法获取':'还没有同步'),el('p','','稍后刷新试试，已保存的车况会为你保留。'));const b=el('button','outline full','刷新信息');b.onclick=()=>['vehicleSettings','climateBookings'].includes(key)?call('readIngeek',{section:key==='vehicleSettings'?'settings':'climate'},b):call('extras',{},b);body.append(b);return;}
 if(r.cached)body.append(el('p','record-age','更新未成功，显示上次保存的信息。'));
 if(key==='digitalKeys'){
  const k=V.key(r.data),card=el('article','key-detail-card');card.append(icon('key'),el('h3','',k.title));if(k.expires)card.append(el('p','','有效期至 '+k.expires));body.append(card);
  if(k.record){addDetail(body,'钥匙状态',k.title);if(k.record.bindTime)addDetail(body,'启用时间',V.shortTime(k.record.bindTime));if(k.record.expireTime)addDetail(body,'有效期至',V.shortTime(k.record.expireTime));}
  body.append(el('p','connection-note','账号钥匙记录不代表本机已连接蓝牙钥匙。'));extraRows(body,r);
 }else if(key==='location'){
  const l=r.data||{},hero=el('div','location-hero');hero.append(icon('map-pin'),el('h3','',l.coordinateValid?'已保存停车位置':'暂未获取停车位置'),el('p','',l.timeStamp?'车辆记录于 '+V.shortTime(l.timeStamp):'等待车辆更新位置'));body.append(hero);
  body.append(el('p','',l.coordinateValid?'这是车辆上次保存的停车位置，请留意记录时间。':'车辆可能在休眠，稍后更新车况再试。'));
  if(l.mapAvailable===true){const map=el('button','primary full official-action','在地图查看');map.onclick=()=>call('openVehicleMap',{mode:'marker'},map);body.append(map);}
  if(l.navigationAvailable===true){const navigate=el('button','outline full official-action','步行导航到停车点');navigate.onclick=()=>call('openVehicleMap',{mode:'walk'},navigate);body.append(navigate);}
  const addresses=el('button','outline full official-action','常用地址');addresses.onclick=()=>mapAddressesUi?.open();body.append(addresses);
  extraRows(body,r);
 }else if(key==='vehicle'){
  const v=r.data||{};const hero=el('div','vehicle-profile');hero.append(el('img'));hero.firstChild.src='media/passat-hero.webp';hero.firstChild.alt='帕萨特车型示意';hero.append(el('h3','',v.model||'我的帕萨特'));body.append(hero);
  extraRows(body,r);
 }else if(key==='warningLights'){
  const rows=Array.isArray(r.data)?r.data:[];body.append(icon('heart-rate-monitor','empty-icon'),el('h3','empty-title',E.count(r.data)?'车辆提醒':'暂无提醒记录'),el('p','','请同时留意车内仪表提示。'));if(rows.length)rows.forEach(x=>{const title=x.message||x.content||x.name||x.title;if(typeof title==='string')body.append(el('p','',title));});
  extraRows(body,r);
 }else if(key==='licenses'){
  if(current.extras?.remotePermissions?.status==='ok'){
  const ps=current.extras.remotePermissions;
  for(const [id,title] of [['lock','远程锁车与解锁'],['honk','闪灯鸣笛'],['position','寻车位置']]){const p=ps[id];if(!p)continue;const row=el('article','license-card');row.append(el('h3','',title),el('span','badge '+(p.available?'':'neutral'),p.available?'已开通':'暂不可用'));if(p.expiresAtUtc){const ms=Date.parse(p.expiresAtUtc);if(Number.isFinite(ms))row.append(el('p','','有效期至 '+V.shortTime(ms).slice(0,10)));}body.append(row);}
  }extraRows(body,r);
 }else{
  body.append(icon(extraIcons[key]||'shield-check','empty-icon'),el('h3','empty-title',r.status==='empty'?'暂无记录':labels[key]));extraRows(body,r);
 }
 extraTechnical(body,r);
}
const controls={doors:{title:'车门',icon:'car-door',copy:'选择车门操作',actions:[['lock','上锁'],['unlock','解锁']]},tailgate:{title:'尾门',icon:'car',copy:'在上汽大众中查看尾门可用的操作。'},engine:{title:'引擎',icon:'engine',copy:'启动或关闭引擎前，请确认车辆停在通风、安全的位置。'},windows:{title:'车窗',icon:'window',copy:'在上汽大众中查看车窗可用的操作。'},find:{title:'寻车',icon:'bell',copy:'通过灯光或鸣笛寻找爱车。',actions:[['flash','闪灯'],['honk','闪灯鸣笛']]},climate:{title:'空调设置',icon:'snowflake',copy:'在上汽大众中查看本车支持的空调功能。'},heat:{title:'极速升温',icon:'sun',copy:'在上汽大众中查看本车支持的升温功能。'},cool:{title:'极速降温',icon:'snowflake',copy:'在上汽大众中查看本车支持的降温功能。'},temperature:{title:'空调温度',icon:'snowflake',copy:'在上汽大众中读取和设置车辆空调温度。'},family:{title:'亲情钥匙',icon:'key',copy:'为家人管理车辆钥匙。请在已激活钥匙的手机上完成。'},share:{title:'钥匙分享',icon:'users',copy:'管理亲友的用车权限。请在已激活钥匙的手机上完成。'},fence:{title:'电子围栏',icon:'fence',copy:'在上汽大众中管理爱车的活动范围提醒。'},speed:{title:'超速提醒',icon:'gauge',copy:'在上汽大众中查看和设置超速提醒。'},home:{title:'智能家居',icon:'home',copy:'在上汽大众中查看支持的家居设备。'}};
function showControl(key){if(key==='home'&&smartHomeUi){smartHomeUi.open();return;}if(key==='family'&&familyKeysUi){familyKeysUi.open();return;}if(key==='share'&&keysUi){keysUi.open();return;}if(remoteUi?.show(key))return;if((key==='fence'||key==='speed')&&alertsUi){alertsUi.open(key==='fence'?'geofence':'speed');return;}const c=controls[key];if(!c)return;openDetail(c.title,body=>{
 const hero=el('div','control-sheet-icon');hero.append(icon(c.icon));body.append(hero,el('p','',c.copy));if(current.digitalVehicle?.preferences?.remoteControlWarning!==false&&['doors','tailgate','engine','windows','climate','heat','cool','temperature'].includes(key))body.append(el('p','remote-warning','远程操作前，请确认车辆停放安全，车内无人员或宠物。'));
 if(c.actions){const actions=el('div','command-choices');c.actions.forEach(([command,title])=>{const b=el('button','outline',title);b.disabled=legacyDenied(command);b.onclick=()=>{if(!b.disabled)showCommand(command);};actions.append(b);});body.append(actions);}
 if(key==='doors'){body.append(el('p','connection-note','远程上锁或解锁需要验证车辆安全码，通常需要等待车辆响应。'));}else if(key==='find'){body.append(el('p','connection-note','寻车需要手机当前位置，以验证可用范围。'));}else{body.append(el('p','connection-note','在上汽大众中使用此功能，完成后可回到这里同步车况。'));}officialButton(body,'打开上汽大众',key);
});}
function legacyDenied(command){const p=current.extras?.remotePermissions;return p?.status==='ok'&&p[['flash','honk'].includes(command)?'honk':command]?.available===false;}
function showCommand(command){const names={lock:'上锁',unlock:'解锁',flash:'闪灯',honk:'闪灯鸣笛'};if(!names[command])return;openDetail(names[command],body=>{body.append(el('p','',`${names[command]}会实际操作爱车。`));body.append(el('p','', ['lock','unlock'].includes(command)?'继续后，请在安全确认窗口中输入车辆安全码。':'继续后，请确认周围环境安全，并允许手机获取当前位置。'));if(legacyDenied(command))body.append(el('p','connection-note','本车当前未开放此操作，请刷新车辆服务信息后再查看。'));const b=el('button','primary full','继续'+names[command]);b.dataset.commandSubmit=command;b.disabled=commandBusy()||legacyDenied(command);b.onclick=()=>{if(b.disabled||legacyDenied(command))return;if(call('vehicleCommand',{command},b)){$('detail-dialog').close();page('control');}};body.append(b);});}

function buildHomeControls(){
 const grid=$('home-control-grid');grid.replaceChildren();
 const items=[['key','数字钥匙',()=>showExtra('digitalKeys')],['lock-open','解锁',()=>showCommand('unlock')],['lock','上锁',()=>showCommand('lock')],['bell','寻车',()=>showControl('find')],['snowflake','空调',()=>showControl('climate')],['map-pin','车辆位置',()=>showExtra('location')],['settings','车辆设置',()=>page('vehicle-settings')],['heart-rate-monitor','健康报告',()=>recordsUi?.open('health')],['bulb','闪灯',()=>showCommand('flash')],['fence','电子围栏',()=>showControl('fence')],['gauge','超速报警',()=>showControl('speed')],['home','智能家居',()=>showControl('home')]];
 const priority=['snowflake','bell','map-pin','settings','key','lock-open','lock','heart-rate-monitor','bulb','fence','gauge','home'];items.sort((a,b)=>priority.indexOf(a[0])-priority.indexOf(b[0]));
 for(const [index,[ic,label,handler]]of items.entries()){const b=el('button','');b.type='button';b.dataset.homeAction=ic;b.append(icon(ic),el('span','',label));b.onclick=handler;if(index>=4){b.dataset.homeMore='true';b.hidden=!homeControlsExpanded;}grid.append(b);}
}
function toggleHomeControls(){homeControlsExpanded=!homeControlsExpanded;const b=$('home-controls-expand');b.setAttribute('aria-expanded',String(homeControlsExpanded));b.replaceChildren(homeControlsExpanded?'收起 ':'全部功能 ',icon('chevron-down'));$('home-control-grid').querySelectorAll('[data-home-more]').forEach(n=>n.hidden=!homeControlsExpanded);}

function renderExtras(){
 renderLiveExtra();
 if(!changed('extras',[current.extras,V.key(current.extras?.digitalKeys?.data).title]))return;
 const e=current.extras||{},k=V.key(e.digitalKeys?.data);text('key-state',k.title);text('key-expiry',k.expires?'有效期至 '+k.expires:'连接账号后查看');text('home-key-state',k.title);text('home-location-time',e.location?.data?.timeStamp?V.shortTime(e.location.data.timeStamp):'查看停车位置');
 const grid=$('control-grid');grid.replaceChildren();for(const key of ['doors','tailgate','engine','windows','find']){const c=controls[key],b=el('button','control-tile');b.dataset.controlKind=key;const copy=el('div','control-tile-copy');copy.append(el('span','',c.title),el('small','',({doors:'上锁与解锁',tailgate:'开合后备厢',engine:'远程启动 / 关闭',windows:'开合车窗',find:'闪灯与鸣笛'})[key]));b.append(icon(c.icon),copy);if(key==='doors'){const image=el('img','control-car-visual');image.src='media/passat-top-cutout.webp';image.alt='帕萨特车型示意';b.append(image);}b.onclick=()=>showControl(key);grid.append(b);}
 const links=$('control-links');links.replaceChildren();for(const [ic,title,sub,key] of [['key','数字钥匙',k.title,'digitalKeys'],['users','亲情钥匙','家人的专属钥匙','family'],['users','钥匙分享','与亲友共享车辆','share'],['car','车况详情','门窗、温度与电瓶状态','vehicle-detail'],['settings','车辆设置','提醒与便捷功能','vehicle-settings'],['crown','功能服务','服务与到期时间','licenses'],['fence','电子围栏','车辆活动范围提醒','fence'],['gauge','超速提醒','安心驾驶提醒','speed'],['home','智能家居','连接更多设备','home'],['help-circle','帮助中心','用车与连接帮助','help']]){const b=el('button','glass'),t=el('div');b.dataset.entry=key;t.append(el('b','',title),el('small','',sub));b.append(icon(ic),t,icon('chevron-right','item-chevron'));b.onclick=()=>['vehicle-detail','vehicle-settings'].includes(key)?page(key):key==='help'?showHelp():controls[key]?showControl(key):showExtra(key);links.append(b);}
 const panels=$('service-sections');panels.replaceChildren();const daily=el('div','service-daily-grid'),dailyTitle=el('h2','service-section-title','日常用车'),accountServices=el('div','service-account-list');recordsUi?.entries(daily);mapAddressesUi?.entries(daily);for(const entry of daily.children){const children=Array.from(entry.children),image=children[0];if(image?.tagName?.toLowerCase()==='img'){const symbol=el('span','service-symbol');symbol.append(image);entry.replaceChildren(symbol,...children.slice(1));}}panels.append(dailyTitle,daily,el('h2','service-section-title','车辆与权益'),accountServices);for(const [key,title,description] of [['benefits','我的权益','查看车辆专属权益'],['licenses','车辆服务','已开通的功能与续费'],['warningLights','车辆提醒','留意车辆健康状态'],['vehicle','车辆资料','车型与服务到期时间']]){const b=el('button','glass service-entry'),copy=el('span');copy.append(el('b','',title),el('small','',description));b.append(icon(key==='benefits'?'crown':key==='warningLights'?'heart-rate-monitor':key==='vehicle'?'car':'shield-check'),copy,el('small','',extraStatus(e[key])),icon('chevron-right'));b.dataset.entry=key;b.onclick=()=>showExtra(key);accountServices.append(b);}

 text('extras-read-at',e.receivedAtUtc?'同步于 '+V.shortTime(Date.parse(e.receivedAtUtc)):'尚未同步');
}
function showHistory(){openDetail('车况更新时间',body=>{const s=current.snapshot||{},sum=D.summary(s);body.append(el('p','',historyLine()));const latest=V.latestSampleTime(s,current.digitalVehicle?.telemetry);addDetail(body,'最近车况',latest?V.shortTime(latest):'暂未获取');addDetail(body,'云端记录采集',sum.capturedAtLatest?V.shortTime(sum.capturedAtLatest):'暂未获取');addDetail(body,'本次同步',s.receivedAtUtc?V.shortTime(Date.parse(s.receivedAtUtc)):'尚未同步');body.append(el('p','','“同步车况”读取已保存的车况；“让车辆更新”会请求车辆重新上报。车辆休眠或信号弱时，可能暂时没有新车况。'));});}
function showHelp(){openDetail('使用帮助',body=>{for(const [title,copy] of [['车况多久更新？','打开应用后会自动检查新车况。每项状态旁会显示车辆采集时间；车辆休眠或信号较弱时，可能暂时没有新记录。'],['怎样主动更新车况？','点击“让车辆更新”，请求车辆重新上报。页面会区分正在等待、已收到新车况和暂未收到更新。'],['胎压为什么是横线？','车辆还没有提供有效读数。横线表示暂未获取，不是胎压为零。'],['怎样使用数字钥匙？','靠近车辆，用已激活钥匙的手机在上汽大众中连接蓝牙。账号有钥匙，不代表这台设备已经可以开锁。'],['怎样查看保养提醒？','进入“服务”的保养建议，查看车辆提供的保养时间和里程。请同时留意车内仪表提示。'],['怎样查看完整车况？','进入“全部数据”查看各项状态。需要核对记录时，可以展开该项的记录详情。']]){body.append(el('h3','help-title',title),el('p','',copy));}officialButton(body,'打开上汽大众','help');});}
function tickSms(){const left=Math.max(0,Math.ceil((smsUntil-Date.now())/1000));if(![...pending.values()].some(p=>p.action==='sms')){$('sms').disabled=left>0||[...pending.values()].some(p=>authActions.has(p.action));text('sms',left?`${left} 秒后重试`:'获取验证码');}}
document.querySelectorAll('[data-page]').forEach(b=>b.addEventListener('click',()=>page(b.dataset.page)));
document.querySelectorAll('[data-extra]').forEach(b=>b.onclick=()=>showExtra(b.dataset.extra));document.querySelectorAll('[data-setting]').forEach(b=>b.onclick=()=>showSetting(b.dataset.setting));document.querySelectorAll('[data-card]').forEach(b=>b.onclick=()=>showCard(b.dataset.card));document.querySelectorAll('[data-control]').forEach(b=>b.onclick=()=>showControl(b.dataset.control));
document.querySelectorAll('[data-record]').forEach(b=>b.onclick=()=>recordsUi?.open(b.dataset.record));$('home-controls-expand').onclick=toggleHomeControls;$('home-photo-edit').onclick=showVehiclePhoto;$('home-vehicle-photo').onerror=()=>{photoImageFailed=true;if($('home-vehicle-photo').getAttribute('src')!=='media/passat-hero.webp'){$('home-vehicle-photo').src='media/passat-hero.webp';text('home-photo-caption','照片暂未加载');}};
document.querySelectorAll('[data-validity]').forEach(b=>b.onclick=()=>{validity=b.dataset.validity;renderFields();});
$('simple-view').onclick=()=>{originalView=false;renderFields();text('fields-note',historyLine());};$('original-view').onclick=()=>{originalView=true;renderFields();text('fields-note','完整记录，点开可查看详情');};
$('search').oninput=renderFields;$('show-record-info').onclick=showHistory;$('home-history').onclick=showHistory;$('help').onclick=showHelp;$('use-key').onclick=()=>showExtra('digitalKeys');
$('close-detail').onclick=()=>$('detail-dialog').close();$('detail-dialog').addEventListener('click',e=>{if(e.target===$('detail-dialog')){const r=e.target.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)e.target.close();}});
$('connection').onclick=()=>page('account');$('read').onclick=()=>current.auth?.vehicleConnected||current.auth?.accountLoggedIn?call('read',{},$('read')):(page('account'),toast('请先连接账号。'));
$('detail-read').onclick=()=>call('read',{},$('detail-read'));$('connect-account').onclick=()=>call('read',{},$('connect-account'));$('update').onclick=()=>call('requestUpdate',{},$('update'));$('refresh-extras').onclick=()=>current.auth?.accountLoggedIn?call('extras',{},$('refresh-extras')):(page('account'),toast('请先连接账号。'));
 $('retry-account-vehicle').onclick=()=>{if(!$('retry-account-vehicle').disabled)showVehicleConnections();};
 $('vehicle-connections').onclick=showVehicleConnections;
 for(const id of ['home-reconnect','detail-reconnect'])$(id).onclick=()=>{if(current.auth?.requiresReauth||reauthRequested){page('account');$('mobile').focus();}else if(!$(id).disabled)showVehicleConnections();};
const params=()=>({mobile:$('mobile').value.trim(),smsCode:$('sms-code').value.trim(),consent:$('consent').checked});
function validate(){const p=params();if(!/^1[3-9]\d{9}$/.test(p.mobile)){toast('请输入中国大陆 11 位手机号');$('mobile').focus();return false;}if(!p.consent){toast('请先阅读并同意登录说明');return false;}return true;}
$('reauth').onclick=()=>{reauthRequested=true;render();$('mobile').focus();};
function renderLoginMode(){
 const pwd=loginMode==='password',challenge=loginChallenge(),reauth=!!current.auth?.accountLoggedIn&&(!!current.auth?.requiresReauth||reauthRequested);
 text('login-heading',passwordVerification?'继续验证登录':reauth?'重新验证账号':'登录上汽大众账号');
 text('login-note',passwordVerification?'请用绑定手机号收到的短信验证码继续登录。':reauth?'使用当前爱车绑定的手机号验证，车况和操作记录会保留。':'使用你在上汽大众绑定的手机号。');
 text('login',passwordVerification?'验证并登录':reauth?'验证并连接爱车':'登录');
 $('sms-fields').hidden=pwd;$('password-fields').hidden=!pwd;$('password-captcha').hidden=challenge.required!==true;
 $('login-mode-sms').setAttribute('aria-pressed',String(!pwd));$('login-mode-password').setAttribute('aria-pressed',String(pwd));
 if(changed('login-challenge',challenge)){const image=typeof challenge.image==='string'&&/^data:image\/(png|jpeg);base64,[A-Za-z0-9+/=]+$/.test(challenge.image)?challenge.image:'';$('password-captcha-image').hidden=!image;if(image)$('password-captcha-image').src=image;else $('password-captcha-image').removeAttribute('src');$('password-captcha-label').hidden=!!image;$('password-picture-code').value='';}
}
function setLoginMode(mode){loginMode=mode;if(mode==='password')passwordVerification=false;$('account-password').value='';$('account-password').type='password';text('password-visibility','显示');$('password-visibility').setAttribute('aria-label','显示密码');$('password-visibility').setAttribute('aria-pressed','false');$('sms-code').value='';$('password-picture-code').value='';$('login-feedback').hidden=true;renderLoginMode();}
$('mobile').addEventListener('input',()=>{passwordVerification=false;$('login-feedback').hidden=true;renderLoginMode();});
$('login-mode-sms').onclick=()=>setLoginMode('sms');$('login-mode-password').onclick=()=>setLoginMode('password');
$('password-visibility').onclick=()=>{const show=$('account-password').type==='password';$('account-password').type=show?'text':'password';text('password-visibility',show?'隐藏':'显示');$('password-visibility').setAttribute('aria-label',show?'隐藏密码':'显示密码');$('password-visibility').setAttribute('aria-pressed',String(show));};
$('password-captcha-refresh').onclick=()=>{if(!$('consent').checked){toast('请先阅读并同意登录说明');return;}if(loginMode==='sms'&&!validate())return;call(loginMode==='password'?'passwordCaptcha':'smsCaptcha',{consent:true,...(loginMode==='sms'?{mobile:params().mobile}:{})},$('password-captcha-refresh'));};
$('sms').onclick=()=>{if(validate())call('sms',params(),$('sms'));};$('login').onclick=()=>{
 if(!validate())return;$('login-feedback').hidden=true;
 if(loginMode==='password'){
  const password=$('account-password').value,challenge=current.loginChallenge||{};
  if(!password||password.length>20||/\s|[\x00-\x1f\x7f]/.test(password)){toast('请输入不含空白的账号密码，最多20位');$('account-password').focus();return;}
  const picContent=$('password-picture-code').value.trim();if(challenge.required&&(!challenge.key||!picContent)){toast(challenge.key?'请输入图形验证码':'请先载入图形验证码');return;}
  call('passwordLogin',{mobile:params().mobile,password,consent:true,picContent,challengeKey:challenge.key||''},$('login'));$('account-password').value='';
 }else{if(!/^\d{4,8}$/.test(params().smsCode)){toast('请输入短信验证码');$('sms-code').focus();return;}const challenge=loginChallenge(),picContent=$('password-picture-code').value.trim();if(challenge.required&&(!challenge.key||!picContent)){toast(challenge.key?'请输入图形验证码':'请先载入图形验证码');$('password-picture-code').focus();return;}call('login',{...params(),picContent:challenge.required?picContent:'',challengeKey:challenge.key||''},$('login'));}
};$('pair').onclick=()=>call(current.auth?.pairingReady?'pairStop':'pairStart',{},$('pair'));$('import').onclick=()=>call('import',{},$('import'));$('export').onclick=()=>call('export',{},$('export'));$('logout').onclick=()=>$('confirm').showModal();$('cancel-logout').onclick=()=>$('confirm').close();$('confirm-logout').onclick=()=>{$('confirm').close();call('logout');};
alertsUi=globalThis.VehicleAlertsUI?.create({el,icon,page,call,toast,state:()=>current});
recordsUi=globalThis.VehicleRecordsUI?.create({el,icon,page,call,state:()=>current});
resultUi=globalThis.FeedbackUI?.create({el});
checkInUi=globalThis.CheckInUI?.create({el,icon,page,call,state:()=>current,idle:()=>pending.size===0&&!V.operation(operationRecords()[0])?.active});
window.onPassatForeground=()=>{checkInUi?.maybeAuto();call('state');};
climateUi=globalThis.ClimateBookingsUI?.create({el,icon,page,call,state:()=>current,toast});
digitalUi=globalThis.DigitalVehicleUI?.create({el,icon,page,call,state:()=>current,openDetail,toast,openClimate:()=>climateUi?.open()});
remoteUi=globalThis.RemoteControlsUI?.create({el,icon,call,state:()=>current,openDetail,toast});
keysUi=globalThis.KeysUI?.create({el,icon,state:()=>current,call,openDetail,toast});
familyKeysUi=globalThis.FamilyKeysUI?.create({el,icon,state:()=>current,call,openDetail,toast});
smartHomeUi=globalThis.SmartHomeUI?.create({el,icon,state:()=>current,call,openDetail,toast});
mapAddressesUi=globalThis.MapAddressesUI?.create({el,icon,state:()=>current,call,openDetail});
buildHomeControls();
window.PassatUI=Object.freeze({page,showCheckIn:()=>checkInUi?.open(),showMapAddresses:()=>mapAddressesUi?.open(),showKeys:()=>keysUi?.open(),showFamilyKeys:()=>familyKeysUi?.open(),showSmartHome:()=>smartHomeUi?.open(),showSetting,showControl,showClimate:()=>climateUi?.open(),showVehicleRecords:section=>recordsUi?.open(section),showAlerts:kind=>alertsUi?.open(kind),showVehicleDetails:()=>page('vehicle-detail'),showVehicleSettings:()=>page('vehicle-settings'),showOperationHistory:()=>page('operation-history')});
experienceUi=globalThis.VehicleExperience?.create({el,icon,call,state:()=>({...current,operation:operationRecords()[0]}),showCard,showControl,showPhoto:showVehiclePhoto,openDetail,toast});
window.PassatExperience=experienceUi;
safetyUi=globalThis.SafetyUI?.create({el,icon,call,state:()=>current,openDetail});
window.openPassatSafety=()=>{page('overview');safetyUi?.open();};
$('audit-data').onclick=()=>call('auditData',{},$('audit-data'));
$('audit-refresh-read').onclick=()=>call('auditRefreshRead',{},$('audit-refresh-read'));
$('repair-vehicle-selection').onclick=()=>call('repairVehicleSelection',{},$('repair-vehicle-selection'));
render();call('state');setInterval(()=>{tickSms();document.querySelectorAll('[data-operation-elapsed]').forEach(node=>{const view=V.operation(node._operationRecord);if(view)node.textContent=view.elapsed;});},1000);
}

