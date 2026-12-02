(function(root){
 'use strict';
 const writes=new Set(['vehicleCommand','digitalCommand','saveSetting','saveClimateBooking','changeClimateBooking','saveAlert','changeSharedKey','createSharedKey','prepareFamilyGift','prepareSmartHomeToggle','prepareSmartHomeAssociate','prepareSmartHomeSelectScene','submitCheckIn','autoCheckIn','connectDigital','login','passwordLogin']);
 const confirmed={lock:'已锁车',unlock:'已解锁',flash:'闪灯已完成',honk:'闪灯鸣笛已完成',engineOn:'引擎已启动',engineOff:'引擎已关闭',windowsOpen:'已打开车窗',windowsClose:'已关窗',trunkOpen:'已打开尾门',trunkClose:'已关闭尾门',acOn:'空调已开启',acOff:'空调已关闭',temperature:'空调温度已调整',quickCool:'快速降温已开启',quickHeat:'快速升温已开启'};
 const legacy={lock:'车辆已确认上锁。',unlock:'车辆已确认解锁。',flash:'车辆已确认闪灯完成。',honk:'车辆已确认闪灯鸣笛完成。'};
 function model(event,request){
  if(!request||!writes.has(request.action)||event.progress===true||event.code==='CHECKIN_DEFERRED'||event.data?.automaticCheckInSkipped===true)return null;
  const supplied=event.data?.operation,op=supplied?.id===event.id?supplied:{},stage=event.stage||op.stage;
  if(['preflight','awaitingConfirmation','executing'].includes(stage)||op.active===true)return null;
  const message=typeof event.message==='string'?event.message:'',command=request.command;
  if(['login','passwordLogin'].includes(request.action)){
   if(event.ok!==true||event.data?.auth?.accountLoggedIn!==true)return null;
   const a=event.data.auth,c=event.data?.digitalVehicle?.connection,connected=a.vehicleConnected===true||c?.connected===true&&c.requiresReconnect!==true;
   return {tone:connected?'good':'warn',title:connected?'登录成功':'账号已登录，爱车待连接',message:message||(connected?'账号和车辆连接已确认。':'账号登录已成功，车辆服务连接仍需核对，无需重复获取短信验证码。')};
  }
  if(stage==='cancelled'||['CANCELLED','CONTROL_CANCELLED'].includes(event.code))return {tone:'neutral',title:'操作已取消',message:'本次操作已取消。'};
  if(stage==='resultUnknown'||/UNCERTAIN|UNCONFIRMED|CHECKIN_PENDING/.test(event.code||''))return {tone:'warn',title:'结果待确认',message:message||'暂未收到确认结果，请查看最新状态，勿重复提交。'};
  if(event.ok!==true||stage==='error')return {tone:'error',title:request.action.includes('CheckIn')?'签到未完成':'操作未完成',message:message||'本次未能完成，请查看提示后再试。'};
  if(['autoCheckIn','submitCheckIn'].includes(request.action)){
   const r=event.data?.checkIn,d=r?.data,day=new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Shanghai',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
   if(r?.status!=='ok'||d?.checkedDay!==day||d.signedToday!==true)return {tone:'warn',title:'签到结果待确认',message:'请刷新签到状态后查看。'};
   const award=Number.isSafeInteger(d.awardedBeans)&&d.awardedBeans>0?d.awardedBeans:null;
   return {tone:'good',title:d.outcome==='signed'?'签到成功':'今日已签到',message:(award?'本次获得 '+award+' V 豆。':'今日签到已核对。')+(Number.isSafeInteger(d.availableBeans)?'可用 '+d.availableBeans.toLocaleString('zh-CN')+' V 豆。':'余额暂未获取，请稍后刷新。')};
  }
  if(['digitalCommand','vehicleCommand'].includes(request.action)){
   const verified=stage==='finished'&&(op.resultType==='vehicleConfirmed'||legacy[command]===message);
   return verified?{tone:'good',title:confirmed[command]||'车辆操作已确认',message:message||'车辆已上报对应的操作状态。'}:{tone:'warn',title:'结果待确认',message:message||'请求已返回，车辆实际执行状态尚未确认。请查看最新车况。'};
  }
  const titles={saveSetting:'设置已保存',saveClimateBooking:'预约已保存',changeClimateBooking:'预约已更新',saveAlert:'提醒已保存',changeSharedKey:'钥匙设置已更新',createSharedKey:'共享邀请已生成',prepareFamilyGift:'亲情钥匙邀请已生成',prepareSmartHomeToggle:'家居设置已保存',prepareSmartHomeAssociate:'关联已保存',prepareSmartHomeSelectScene:'场景已关联',connectDigital:'车辆服务已连接'};
  if(request.action==='saveSetting'&&stage==='finished'&&op.resultType==='unchanged')return {tone:'good',title:'设置已一致',message:message||'当前设置与你选择的设置一致。'};
  const verified=stage==='finished'&&['serverSaved','vehicleConfirmed','invitationReady','connected'].includes(op.resultType);
  return {tone:verified?'good':'warn',title:verified?titles[request.action]:'结果待确认',message:message||(verified?'结果已重新读取核对。':'暂未收到确认结果，请刷新核对。')};
 }
 function create({el}){
  const dialog=el('dialog','result-dialog');dialog.id='operation-result';dialog.setAttribute('aria-labelledby','operation-result-title');
  const mark=el('span','result-mark'),title=el('h2'),copy=el('p'),dismiss=el('button','primary full','知道了');title.id='operation-result-title';copy.id='operation-result-copy';dialog.setAttribute('aria-describedby',copy.id);mark.setAttribute('aria-hidden','true');dismiss.type='button';dialog.append(mark,title,copy,dismiss);(root.document.body||root.document.querySelector('body')).append(dialog);
  const queue=[],seen=new Set();let showing=false;
  const next=()=>{if(showing||!queue.length)return;const item=queue.shift();showing=true;dialog.dataset.tone=item.tone;mark.textContent=({good:'✓',warn:'!',error:'×',neutral:'–'})[item.tone];title.textContent=item.title;copy.textContent=item.message;dialog.showModal();dismiss.focus({preventScroll:true});};
  dialog.addEventListener('close',()=>{showing=false;next();});dismiss.onclick=()=>{dialog.close();};
  function receive(event,request){const item=model(event,request);if(!item||!event.id||seen.has(event.id))return false;seen.add(event.id);queue.push(item);next();return true;}
  return {receive};
 }
 const api={model,create};if(typeof module==='object')module.exports=api;root.FeedbackUI=api;
})(typeof globalThis!=='undefined'?globalThis:this);
