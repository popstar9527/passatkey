'use strict';
(function(root){
 const groups=[['用车设置',[[3,'离车提醒'],[5,'智能闭锁提醒'],[4,'电动尾门'],[0,'远程车控风险提醒'],[9,'手动锁车升窗'],[14,'蓝牙连接开尾门']]],['更多设置',[[23,'手动与智能锁车升窗'],[24,'锁车提示音'],[15,'洗车模式']]]];
 const descriptions={3:'车辆出现异常车况时，上汽大众会发出离车提醒。',5:'发生智能闭锁时，上汽大众会发出消息提醒。',0:'设置本机远程控车前的安全提醒。',4:'按车辆实际配置设置，仅适用于配有电动尾门的车辆。',9:'手动锁车时，自动关闭车窗。',23:'手动锁车或智能闭锁时，自动关闭车窗。',14:'蓝牙钥匙已连接时，可按尾门上的开关开启尾门。',24:'设置锁车时的鸣笛提示。',15:'洗车前查看或调整此模式，使用条件以车辆提示为准。'};
 const settingTypes={awayReminder:3,smartLockReminder:5,remoteControlReminder:0,electricTailgate:4,lockWindowRise:9,bleTailgateOpen:14,lockSound:24,washMode:15,allLockWindows:23};
 const text=value=>typeof value==='string'&&value.trim()&&value.length<=500?value.trim():'';
 const time=value=>typeof value==='string'&&Number.isFinite(Date.parse(value))?new Date(value).toLocaleString('zh-CN',{hour12:false}):'时间未提供';
 const labelFor=type=>groups.flatMap(group=>group[1]).find(item=>item[0]===type)?.[1]||'车辆设置';
 const keyFor=active=>active?.kind==='setting'?'setting:'+active.type:active?.kind==='climate'?'climate':'settings';
 const configFields=['configType','configValue','isSupport','showFlag','supported','shown','enabled'];
 function create({el,icon,call,state,openDetail,toast,openClimate}){
  let active=null,pending=null,panel=null,listHost=null,settingsNeedRead=true;const results=Object.create(null);
  const current=()=>state()?.digitalVehicle||{},entry=()=>current().settings;
  const settings=()=>Array.isArray(entry()?.data?.configMap)?entry().data.configMap.filter(row=>row&&typeof row==='object'&&!Array.isArray(row)):[];
  const setting=type=>{const matches=settings().filter(row=>row.configType===type);return matches.length===1?matches[0]:null;};
  const fresh=()=>entry()?.status==='ok'&&entry().cached!==true&&!settingsNeedRead;
  const adjustable=row=>fresh()&&current().connection?.connected===true&&current().connection?.requiresReconnect!==true&&row?.isSupport===1&&row.showFlag===1&&typeof row.enabled==='boolean';
  const ownsDialog=()=>!!(panel&&root.document?.getElementById('detail-dialog')?.open&&root.document?.getElementById('detail-body')?.contains(panel));
  const button=(label,cls,handler)=>{const node=el('button',cls,label);node.type='button';node.onclick=handler;return node;};
  function renderDetail(){if(!active||!ownsDialog())return;panel.replaceChildren();fill(panel);}
  function render(){renderDetail();if(listHost)rows(listHost);}
  function request(action,params,node,key=keyFor(active)){
   if(pending)return null;
   let id;try{id=call(action,params,node);}catch(ignored){id=null;}
   if(!id){results[key]={kind:'error',message:'本次操作尚未提交，请查看提示后重试。'};render();return null;}
   pending={id,action,key,section:params.section,label:key==='settings'?'车辆设置':key==='climate'?'空调预约':labelFor(Number(key.split(':')[1]))};
   results[key]={kind:'progress',message:action==='readIngeek'?'正在读取，请等待结果…':action==='saveSetting'?'请在确认窗口中确认或取消，等待保存结果。':'正在处理，请等待结果…'};
   if(action==='readIngeek'&&params.section==='settings')settingsNeedRead=true;
   render();return id;
  }
  const refresh=(section,node,key)=>request('readIngeek',{section},node,key);
  function feedback(body,key){
   if(pending&&pending.key!==key){const note=el('p','digital-notice',pending.label+'操作正在进行，请等待结果。');note.setAttribute('role','status');body.append(note);}
   const value=results[key];if(value){const node=el('p',value.kind==='error'?'digital-error':'digital-notice digital-feedback',value.message);node.setAttribute('role',value.kind==='error'?'alert':'status');body.append(node);}
  }
  function historyNotice(body){if(settings().length&&!fresh())body.append(el('p','digital-notice digital-settings-cache','显示上次设置，当前状态尚未核对。请先刷新设置，再保存更改。'));}
  function rows(host){
   listHost=host;host.replaceChildren();const banner=el('article','glass digital-connect');
   const header=el('div','digital-connect-heading'),copy=el('div');copy.append(el('h2','','本车设置'),el('p','',fresh()?(results.settings?.kind==='finished'?results.settings.message:'已读取本车设置'):settings().length?'显示上次设置':'刷新后查看本车支持的项目'));
   const refreshButton=button(pending?.action==='readIngeek'&&pending.section==='settings'?'正在读取…':'刷新车辆设置','outline',()=>refresh('settings',refreshButton,'settings'));refreshButton.disabled=!!pending;header.append(copy,refreshButton);banner.append(header);historyNotice(banner);if(results.settings?.kind!=='finished')feedback(banner,'settings');host.append(banner);
   if(!current().connection?.connected||current().connection?.requiresReconnect){const connect=button('连接车辆服务','primary full',()=>request('connectDigital',{},connect,'settings'));connect.disabled=!!pending;banner.append(connect);}
   for(const [title,items]of groups){const section=el('article','glass account-panel digital-settings-section');section.append(el('h2','',title));for(const [type,label]of items){
    const row=type===0?{enabled:current().preferences?.remoteControlWarning!==false}:setting(type),known=typeof row?.enabled==='boolean',last=type!==0&&known&&!fresh(),value=known?(row.enabled?'已开启':'已关闭'):'尚未读取',canToggle=known&&(type===0||adjustable(row)),expected=row?{...row}:null;
    const node=button('','settings-button digital-setting-row',()=>{
     if(pending)return;
     if(!canToggle){showType(type,label);return;}
     if(type===0){const enabled=current().preferences?.remoteControlWarning!==false;if(enabled!==expected.enabled){showType(type,label);return;}request('saveDigitalPreference',{key:'remoteControlWarning',enabled:!enabled},node,'setting:0');}
     else saveSetting(type,expected,node);
    }),copy=el('span','digital-setting-label');copy.append(el('b','',label),el('small','',descriptions[type]));
    const status=el('small','digital-setting-state '+(last?'setting-pending':''),(last?'上次设置：':'')+value),toggle=el('span','digital-setting-switch'+(known&&row.enabled?' is-on':'')+(last||!canToggle?' is-unverified':''));toggle.setAttribute('aria-hidden','true');
    node.setAttribute('aria-label',label+'，'+(last?'上次设置：':'')+value);if(canToggle){node.setAttribute('role','switch');node.setAttribute('aria-checked',String(row.enabled));}else node.setAttribute('aria-haspopup','dialog');
    node.disabled=!!pending;node.append(copy,status,toggle);section.append(node);
    const result=results['setting:'+type];if(result){const feedback=el('p',result.kind==='error'?'digital-error digital-row-feedback':'digital-notice digital-row-feedback',result.message);feedback.setAttribute('role',result.kind==='error'?'alert':'status');section.append(feedback);}
   }host.append(section);}
   const climate=button('','glass settings-button',showClimate);climate.append(icon('snowflake'),el('span','','空调预约'),icon('chevron-right'));host.append(climate);
  }
  function showType(type,label){active={kind:'setting',type,label};show();}
  function saveSetting(type,expected,node){
   if(pending)return;
   const row=setting(type),same=row&&configFields.every(key=>row[key]===expected[key]);
   if(!adjustable(row)||!same){const message='设置已变化或尚未核对，请先刷新设置再保存。';results['setting:'+type]={kind:'error',message};toast?.(message);render();return;}
   request('saveSetting',{type,enabled:!row.enabled,expectedConfig:{...row}},node,'setting:'+type);
  }
  function renderSetting(body){
   const {type}=active,row=setting(type),record=entry(),key=keyFor(active);
   if(type===0){const enabled=current().preferences?.remoteControlWarning!==false;body.append(el('p','digital-notice','远程控车前，显示车辆周围及车内安全提醒。此设置保存在本机。'));const toggle=button(enabled?'关闭提醒':'开启提醒','primary full',()=>request('saveDigitalPreference',{key:'remoteControlWarning',enabled:!enabled},toggle,key));toggle.disabled=!!pending;body.append(el('strong','',enabled?'已开启':'已关闭'),toggle);feedback(body,key);return;}
   body.append(el('p','digital-setting-explanation',descriptions[type]));
   if(type===9||type===23)body.append(el('p','digital-notice','两项升窗设置对应不同的锁车方式，请分别查看。保存后核对车辆返回的设置。'));
   const known=typeof row?.enabled==='boolean',last=known&&!fresh(),result=el('div','digital-setting-result'),status=el('div','digital-setting-copy');if(last)status.append(el('small','','上次设置：'));status.append(el('strong','',known?(row.enabled?'已开启':'已关闭'):'尚未读取'));result.append(icon('settings'),status);body.append(result);historyNotice(body);
   if(record?.receivedAtUtc)body.append(el('p','record-age',(last?'上次读取于 ':'读取于 ')+time(record.receivedAtUtc)));
   if(text(record?.message))body.append(el('p','digital-notice',record.message));
   const refreshButton=button('刷新设置','outline full',()=>refresh('settings',refreshButton,key));refreshButton.disabled=!!pending;body.append(refreshButton);
   if(row?.isSupport===0)body.append(el('p','digital-notice','当前车辆未开放此项设置。'));
   else if(known){const expected={...row},save=button(row.enabled?'关闭':'开启','primary full',()=>saveSetting(type,expected,save));save.disabled=!!pending||!adjustable(row);body.append(save);if(row.isSupport!==1||row.showFlag!==1)body.append(el('p','digital-notice','当前车辆未返回可调整状态，请刷新后再试。'));else if(fresh()&&(!current().connection?.connected||current().connection?.requiresReconnect))body.append(el('p','digital-notice','连接车辆服务后再调整设置。'));}
   feedback(body,key);
  }
  function renderClimate(body){
   const record=current().climateBookings,data=record?.data,list=Array.isArray(data?.taskList)?data.taskList:[];
   const hero=el('div','digital-setting-result');hero.append(icon('snowflake'),el('strong','',data?list.length+' 个预约':'尚未读取预约'));body.append(hero);
   for(const task of list){const card=el('article','glass digital-booking');card.append(el('h3','',String(task.hour??'—').padStart(2,'0')+':'+String(task.minute??'—').padStart(2,'0')),el('span','badge '+(task.enabled?'':'neutral'),task.enabled?'已启用':'已暂停'));
    if(task.temperatureCelsius!==null&&task.temperatureCelsius!==undefined)card.append(el('p','',task.temperatureCelsius+' °C'));const date=task.executionTime?new Date(task.executionTime):null;if(date&&Number.isFinite(date.getTime()))card.append(el('p','record-age',date.toLocaleString('zh-CN',{hour12:false})));body.append(card);}
   if(data&&!list.length)body.append(el('p','digital-notice','还没有空调预约。'));
   const refreshButton=button('刷新预约','outline full',()=>refresh('climate',refreshButton,'climate'));refreshButton.disabled=!!pending;body.append(refreshButton);if(record?.receivedAtUtc)body.append(el('p','record-age','读取于 '+time(record.receivedAtUtc)));feedback(body,'climate');
  }
  function fill(body){body.setAttribute('aria-busy',String(!!pending));if(active.kind==='setting')renderSetting(body);else renderClimate(body);}
  function show(){openDetail(active.kind==='setting'?active.label:'空调预约',body=>{panel=el('div','digital-vehicle-detail');body.append(panel);fill(panel);});}
  function showClimate(){if(openClimate){openClimate();return;}active={kind:'climate'};show();if(!current().climateBookings)refresh('climate',undefined,'climate');}
  function showSetting(key){if(key==='climateSchedules'){showClimate();return true;}const type=settingTypes[key];if(type===undefined)return false;showType(type,labelFor(type));if(type!==0&&!entry())refresh('settings',undefined,'setting:'+type);return true;}
  function receive(event,progress=false){
   if(!pending||event?.id!==pending.id)return;
   const supplied=event.data?.operation,operation=!supplied?.id||supplied.id===event.id?supplied:null,stage=event.stage||operation?.stage,terminal=['finished','cancelled','error','resultUnknown'].includes(stage),continuing=progress||event.progress===true||!terminal&&(operation?.active===true||['preflight','awaitingConfirmation','executing'].includes(stage));
   if(continuing){results[pending.key]={kind:'progress',message:text(event.message)||'正在处理，请等待结果…'};render();return;}
   const job=pending;pending=null;
   const cancelled=stage==='cancelled'||event.code==='CANCELLED',unknown=stage==='resultUnknown'||typeof event.code==='string'&&event.code.includes('UNCERTAIN'),failed=!cancelled&&(event.ok!==true||stage==='error'||unknown),kind=cancelled?'cancelled':failed?'error':'finished';
   results[job.key]={kind,message:text(event.message)||(cancelled?'本次操作已取消。':failed?'本次结果尚未确认，请刷新后核对。':job.action==='readIngeek'?'读取已结束，请以当前记录为准。':job.action==='saveSetting'?'保存结果已返回，请以读取后的设置为准。':'操作已结束，请核对当前状态。')};
   if(job.action==='readIngeek'&&job.section==='settings')settingsNeedRead=kind!=='finished'||entry()?.status!=='ok'||entry()?.cached===true;
   else if(job.action==='connectDigital'){
    // Native reconnect independently reads settings before returning its new session.
    // A restored entry or a bare success event cannot establish that read.
    const returned=event.data?.digitalVehicle,read=returned?.settings;
    settingsNeedRead=kind!=='finished'||returned?.connection?.connected!==true||returned.connection.requiresReconnect===true||read?.status!=='ok'||read.cached===true||!Number.isFinite(Date.parse(read?.receivedAtUtc))||!Array.isArray(read?.data?.configMap);
   }
   else if(job.action==='saveSetting'&&failed)settingsNeedRead=true;
   render();
  }
  return Object.freeze({renderSettings:rows,showSetting,showClimate,receive});
 }
 root.DigitalVehicleUI=Object.freeze({create});
})(typeof globalThis!=='undefined'?globalThis:this);
