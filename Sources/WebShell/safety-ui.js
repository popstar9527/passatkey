(function(root){
 'use strict';
 if(!root.document)return;
 function create({state,el,icon,call,openDetail}){
  const $=id=>document.getElementById(id),defaults={home:true,notifications:false,locks:true,windows:true,power:true,gear:true};
  const titles={home:'首页提醒',notifications:'系统通知',locks:'未锁车',windows:'车窗未关',power:'电源未关闭',gear:'未挂 P 挡'};
  let panel=null,busy=false,request=null,last='',previewPreferences=null;
  if(!root.PassatNative)try{previewPreferences=JSON.parse(localStorage.getItem('passat-preview-safety'));}catch(ignored){}
  const prefs=()=>({...defaults,...state().safety?.preferences,...(!root.PassatNative?previewPreferences:null)});
  function stamp(at){return at?new Date(at).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit',second:'2-digit',hour12:false})+' 上报':'上报时间未提供';}
  function save(key,value){
   if(busy)return;
   if(!root.PassatNative){previewPreferences={...prefs(),[key]:value};try{localStorage.setItem('passat-preview-safety',JSON.stringify(previewPreferences));}catch(ignored){}root.receiveNative({id:'preview-safety-preferences',ok:true,data:{safety:{...state().safety,preferences:previewPreferences}}});return;}
   request=call('saveSafetyPreferences',{...prefs(),[key]:value});busy=!!request;renderPanel();
  }
  function renderPanel(){
   if(!panel||!$('detail-body').contains(panel))return;
   const p=prefs(),s=state().safety||{};panel.replaceChildren();
   panel.append(el('p','safety-explainer','检查门锁、车窗、车辆电源与挡位。系统通知默认关闭，可单独开启。'));
   for(const key of Object.keys(defaults)){
    const label=el('label','safety-toggle'),copy=el('span','',titles[key]),input=el('input');input.type='checkbox';input.checked=p[key];input.disabled=busy;input.id='safety-toggle-'+key;input.onchange=()=>save(key,input.checked);label.append(copy,input);panel.append(label);
   }
   const permission=el('p','safety-permission',!root.PassatNative?'浏览器预览不会发送系统通知。':!p.notifications?'系统通知已关闭':s.permissionGranted?'系统通知已允许':'系统通知未获允许；首页提醒仍可使用。');permission.setAttribute('role','status');panel.append(permission);
   if(root.PassatNative&&p.notifications&&!s.permissionGranted){const button=el('button','outline full','打开系统通知设置');button.onclick=()=>call('safetyNotificationSettings');panel.append(button);}
   if(root.PassatNative&&p.notifications&&s.permissionGranted){const button=el('button','outline full','发送测试通知');button.id='safety-test-notification';button.onclick=()=>call('testSafetyNotification',{},button);panel.append(button);}
   panel.append(el('p','safety-explainer','系统通知需要收到 60 秒内的新车况，确认车辆静止，并持续观察到问题 30 秒。同一问题不会反复提醒；恢复正常后再次发生才重新提醒。'),el('p','safety-explainer','应用退到后台后不持续读取车辆，无法保证离车后及时通知。旧数据、未知状态和冲突读数不会触发通知。'),el('p','safety-explainer','当前接口仅提供车辆电源状态，不能直接确认发动机是否熄火。请以车辆现场和仪表为准。'));
  }
  function open(){openDetail('安全提醒',body=>{panel=el('div','safety-settings');body.append(panel);renderPanel();});}
  $('safety-open').onclick=open;$('home-safety-open').onclick=open;
  function render(){
   const s=state().safety||{},p=prefs(),key=JSON.stringify([s,p,busy]);if(key===last)return;last=key;renderPanel();
   $('safety-summary').textContent=p.home?(p.notifications?'首页与系统通知':'首页提醒已开启'):(p.notifications?'仅系统通知':'提醒已关闭');
   const host=$('home-safety'),list=$('home-safety-list');host.hidden=!p.home;list.replaceChildren();
   const rows=(s.rows||[]).filter(row=>p[row.id]),risk=rows.filter(row=>row.status==='risk');
   $('home-safety-title').textContent=risk.length?'停车后请检查':'停车安全检查';
   $('home-safety-note').textContent=s.moving?'车辆正在行驶，系统通知暂不触发。':s.stationary?'按各项上报时间检查；请以车辆现场为准。':'静止状态尚未确认，系统通知暂不触发。';
   if(!rows.length){list.append(el('p','safety-empty',s.available===false?'连接车辆后显示安全检查；尚未确认当前状态。':'尚未获取有效车况，无法确认门锁、车窗、电源与挡位。'));return;}
   for(const row of rows){
    const item=el('details','safety-check '+row.status),summary=el('summary'),copy=el('span','safety-check-copy');
    copy.append(el('b','',row.title),el('small','',row.status==='risk'?row.message:row.status==='safe'?row.message:row.status==='stale'?'旧记录 · '+row.message:row.status==='unsupported'?'本车不支持':row.message||'状态待确认'));
    const tag=el('span','safety-status',({risk:'需检查',safe:'已确认',stale:'旧车况',unsupported:'不支持',unknown:'待确认'})[row.status]||'待确认');summary.append(copy,tag);item.append(summary);
    if(row.parts?.length)for(const part of row.parts){const partRow=el('div','safety-part');partRow.append(el('b','',part.title),el('span','',part.status==='risk'?(row.id==='locks'?'未上锁':'未关窗'):part.status==='safe'?(row.id==='locks'?'已上锁':'已关窗'):part.status==='unsupported'?'不支持':part.status==='stale'?'旧记录 · '+(part.risk?'需检查':'上次已关闭'):'状态未知'),el('small','',stamp(part.updatedAtMs)));item.append(partRow);}
    else item.append(el('p','safety-part-time',stamp(row.updatedAtMs)));
    if(row.note)item.append(el('p','safety-explainer',row.note));list.append(item);
   }
  }
  function receive(event,progress){if(!progress&&event.id===request){request=null;busy=false;}}
  return {render,receive,open};
 }
 root.SafetyUI={create};
})(typeof globalThis!=='undefined'?globalThis:this);
