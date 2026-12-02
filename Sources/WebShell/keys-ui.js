(function(root){
 'use strict';
 const statuses=new Set(['使用中','待生效','待领取','已过期','已撤回','撤回中','已解绑','已转移','过期未领','状态待确认']);
 const text=(value,limit=256)=>typeof value==='string'&&value.trim()&&value.length<=limit?value.trim():'';
 const opaque=value=>typeof value==='string'&&value.length>0&&value.length<=512&&!/[\x00-\x20\x7f]/.test(value)?value:null;
 const time=value=>typeof value==='string'&&Number.isFinite(Date.parse(value))?new Date(value).toLocaleString('zh-CN',{hour12:false}):'';
 const epochTime=value=>typeof value==='number'&&Number.isFinite(value)&&Number.isFinite(new Date(value).getTime())?new Date(value).toLocaleString('zh-CN',{hour12:false}):'';
 const localDateTime=value=>{const date=new Date(value),pad=n=>String(n).padStart(2,'0');return String(date.getFullYear()).padStart(4,'0')+'-'+pad(date.getMonth()+1)+'-'+pad(date.getDate())+'T'+pad(date.getHours())+':'+pad(date.getMinutes())+':'+pad(date.getSeconds());};
 const epochFromLocal=value=>{if(typeof value!=='string'||!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2})?$/.test(value))return null;const epoch=new Date(value).getTime();return Number.isFinite(epoch)&&localDateTime(epoch)===(value.length===16?value+':00':value)?epoch:null;};
 const boolean=value=>value===true?'已有':value===false?'暂无':'待核对';
 function model(entry){
  const data=entry?.data&&typeof entry.data==='object'&&!Array.isArray(entry.data)?entry.data:null;
  let records=Array.isArray(data?.records)&&data.records.length<=512?data.records:null;
  if(records)for(const row of records)if(!row||typeof row!=='object'||Array.isArray(row)){records=null;break;}
  const revision=opaque(data?.revision),fresh=entry?.status==='ok'&&entry.cached!==true&&!!revision&&records!==null,seen=new Set(),duplicates=new Set();
  for(const row of records||[]){const ref=opaque(row.recordRef);if(ref&&seen.has(ref))duplicates.add(ref);if(ref)seen.add(ref);}
  return {known:records!==null,fresh,revision,usingAmount:Number.isSafeInteger(data?.usingAmount)&&data.usingAmount>=0?data.usingAmount:null,shareAvailable:data?.shareAvailable,hasSharedKey:data?.hasSharedKey,hasKinshipKey:data?.hasKinshipKey,records:(records||[]).map(row=>{
   const recordRef=opaque(row.recordRef),current=fresh&&!!recordRef&&row.revision===revision&&!duplicates.has(recordRef),revoking=row.revoking===true;
   return {name:text(row.name)||'共享钥匙用户',status:revoking?'撤回中':row.unclaimed===true?'待领取':statuses.has(row.status)?row.status:'状态待确认',recordRef,revision:row.revision,start:epochTime(row.startTimeMs),end:epochTime(row.endTimeMs),
    revoking,inUse:row.inUse===true,offerRevoke:row.canRevoke===true&&!revoking,offerHide:row.canHide===true&&!revoking,
    canRevoke:current&&row.canRevoke===true&&row.canHide!==true&&row.inUse===true&&row.revoking===false,
    canHide:current&&row.canHide===true&&row.canRevoke!==true&&row.inUse===false&&row.revoking===false};
  })};
 }
 function create({el,icon,state,call,openDetail,toast}){
  let panel=null,pending=null,progressText='',readResult=null,changeResult=null,recordsVerified=false,createDraft=null,createError='',createExpanded=false;
  const current=()=>state()||{},entry=()=>current().digitalVehicle?.keys;
  const button=(label,cls,handler)=>{const node=el('button',cls,label);node.type='button';node.onclick=handler;return node;};
  const ownsDialog=()=>!!(panel&&root.document?.getElementById('detail-dialog')?.open&&root.document?.getElementById('detail-body')?.contains(panel));
  function render(){if(!ownsDialog())return;panel.replaceChildren();fill(panel);}
  function request(action,params,node){
   if(pending)return null;
   if(action==='readIngeek')recordsVerified=false;
   let id;try{id=call(action,params,node);}catch(ignored){id=null;}
   if(!id){const result={kind:'error',message:'本次操作尚未提交，请查看提示后重试。'};if(action==='readIngeek')readResult=result;else changeResult=result;render();return null;}
   pending={id,action,recordRef:params.recordRef,change:params.action};
   progressText=action==='readIngeek'?'正在读取钥匙记录…':'请在确认窗口中确认或取消，等待操作结果。';
   if(action==='readIngeek')readResult=null;else changeResult=null;
   render();return id;
  }
  function read(node){return request('readIngeek',{section:'keys'},node);}
  function draft(){if(!createDraft){const now=Date.now();createDraft={note:'',start:localDateTime(now),end:localDateTime(now+3600000)};}return createDraft;}
  function canCreate(){const view=model(entry());return recordsVerified&&view.fresh&&view.shareAvailable===true;}
  function createShared(inputs,node){
   if(pending)return;createDraft={note:String(inputs.note.value),start:inputs.start.value,end:inputs.end.value};createError='';
   if(!canCreate())createError='请先刷新并核对本车共享资格。';
   else if(createDraft.note.length>140)createError='备注最多填写140个字符。';
   const startTime=epochFromLocal(createDraft.start),endTime=epochFromLocal(createDraft.end);
   if(!createError&&(startTime===null||endTime===null))createError='请选择有效的开始时间和结束时间。';
   else if(!createError&&endTime<=startTime)createError='结束时间需要晚于开始时间。';
   else if(!createError&&endTime<=Date.now())createError='结束时间需要晚于当前时间。';
   if(createError){render();return;}
   request('createSharedKey',{note:createDraft.note,startTime,endTime},node);
  }
  function change(action,row,node){
   if(pending)return;
   const latest=model(entry()).records.find(candidate=>candidate.recordRef===row.recordRef&&candidate.revision===row.revision);
   if(!recordsVerified||!latest||!(action==='revoke'?latest.canRevoke:action==='hide'&&latest.canHide)){
    const message='钥匙记录已更新或尚未核对，请刷新后再操作。';changeResult={kind:'error',message};toast?.(message);render();return;
   }
   request('changeSharedKey',{action,recordRef:latest.recordRef,revision:latest.revision},node);
  }
  function official(node){
   if(pending&&pending.action!=='readIngeek')return;
   let id;try{id=call('openOfficial',{feature:'key'},node);}catch(ignored){id=null;}
   if(!id)toast?.('暂时无法打开上汽大众，请稍后重试。');
  }
  function result(parent,value,label){if(!value)return;const node=el('p','keys-feedback is-'+value.kind,label+value.message);node.setAttribute('role',value.kind==='error'?'alert':'status');parent.append(node);}
  function createForm(parent,view){
   const values=draft(),editor=el('details','keys-invite-editor'),summary=el('summary','keys-invite-entry');summary.append(icon('users'),el('span','','邀请亲友用车'),icon('chevron-right'));editor.append(summary);editor.open=createExpanded||!!createError;editor.ontoggle=()=>{createExpanded=editor.open;};const form=el('section','keys-create'),intro=el('p','keys-create-note','设置用车时段，二维码将在弹窗中展示，等待亲友领取。');form.append(intro);
   const fields=el('div','keys-create-fields'),inputs={},noteLabel=el('label','keys-create-label'),noteTop=el('span','keys-create-label-top'),counter=el('small','keys-note-counter',values.note.length+' / 140');noteTop.append(el('span','','共享备注（选填）'),counter);inputs.note=el('input','keys-note-input');inputs.note.type='text';inputs.note.maxLength=140;inputs.note.placeholder='给亲友的备注';inputs.note.value=values.note;inputs.note.setAttribute('aria-label','共享备注');noteLabel.append(noteTop,inputs.note);fields.append(noteLabel);
   for(const [key,label]of [['start','开始时间'],['end','结束时间']]){const field=el('label','keys-create-label'),input=el('input','keys-time-input');input.type='datetime-local';input.step='1';input.value=values[key];input.setAttribute('aria-label','共享'+label);field.append(el('span','',label),input);fields.append(field);inputs[key]=input;}
   const error=el('p','keys-create-error',createError);error.hidden=!createError;error.setAttribute('role','alert');
   for(const [key,input]of Object.entries(inputs)){input.disabled=!!pending;input.oninput=()=>{draft()[key]=String(input.value);if(key==='note')counter.textContent=draft().note.length+' / 140';createError='';error.textContent='';error.hidden=true;};}
   form.append(fields,error);
   if(!canCreate())form.append(el('p','keys-create-eligibility',view.shareAvailable===false?'当前共享资格暂不可用，可在上汽大众中核对。':'请先成功读取记录并核对共享资格，再生成邀请。'));
   const submit=button(pending?.action==='createSharedKey'?'正在处理邀请…':'生成邀请二维码','primary full keys-create-submit',()=>createShared(inputs,submit));submit.disabled=!!pending||!canCreate();form.append(submit);editor.append(form);parent.append(editor);
  }
  function fill(body){
   const record=entry(),view=model(record),own=current().extras?.digitalKeys,ownKnown=Array.isArray(own?.data)&&own.data.every(row=>row&&typeof row==='object'&&!Array.isArray(row)),account=ownKnown&&typeof root.VehicleView?.key==='function'?root.VehicleView.key(own.data):null;
   body.setAttribute('aria-busy',String(!!pending));
   const hero=el('article','keys-own-card'),top=el('div','keys-own-heading'),copy=el('div');copy.append(el('span','keys-eyebrow','我的账号钥匙'),el('h3','',account?.title||(ownKnown?'账号钥匙状态待核对':own?.status==='error'?'账号钥匙暂时无法读取':'账号钥匙尚未读取')));top.append(icon('key','keys-hero-icon'),copy);hero.append(top);
   if(account?.expires)hero.append(el('p','keys-expiry','有效期至 '+account.expires));
   if(own?.cached)hero.append(el('p','keys-own-cache','账号钥匙为上次保存的记录。'));
   hero.append(el('p','keys-ble-note','本机尚未连接蓝牙钥匙。账号钥匙已激活，也不代表本机可以开锁。请靠近车辆，在上汽大众中连接后使用。'));body.append(hero);
   const overview=el('section','keys-overview'),heading=el('div','keys-section-heading');heading.append(el('h3','','共享概览'));overview.append(heading);
   const stats=el('div','keys-stats');for(const [label,value,unit]of [['正在使用',view.usingAmount===null?'—':String(view.usingAmount),'把'],['共享钥匙',boolean(view.hasSharedKey),''],['亲情钥匙',boolean(view.hasKinshipKey),'']]){const stat=el('div','keys-stat'),valueNode=el('b','',value);if(unit)valueNode.append(el('small','',unit));stat.append(el('span','',label),valueNode);stats.append(stat);}overview.append(stats);
   if(record?.cached)overview.append(el('p','keys-cache-note','刷新未成功，显示上次保存的共享记录。请刷新后再管理钥匙。'));
   else if(record?.status==='error')overview.append(el('p','keys-cache-note',view.known?'本次读取未完成，显示已有记录。请刷新后再管理钥匙。':'暂时无法读取共享记录，请稍后刷新。'));
   const stamp=time(record?.receivedAtUtc);if(stamp)overview.append(el('p','keys-read-time','读取于 '+stamp));body.append(overview);
   const list=el('section','keys-records'),listHeading=el('div','keys-section-heading');listHeading.append(el('h3','','共享钥匙记录'),el('small','',view.known?view.records.length+' 条':'待核对'));list.append(listHeading);
   if(!view.known)list.append(el('p','keys-list-empty',pending?.action==='readIngeek'?'正在核对共享记录，请稍候。':record?.status==='error'?'共享记录读取失败，尚不能确认是否有共享钥匙。':'共享记录尚未完整读取，请刷新后查看。'));
   else if(!view.records.length)list.append(el('p','keys-list-empty',record?.cached||record?.status==='error'?'上次保存的记录中暂无共享钥匙。':'暂无共享钥匙记录。'));
   for(const row of view.records){
    const card=el('article','keys-record'+(row.revoking?' is-revoking':'')),head=el('div','keys-record-heading'),name=el('h4','keys-record-name',row.name),status=el('span','keys-status'+(row.revoking?' is-revoking':row.inUse?' is-active':''),row.status);head.append(name,status);card.append(head);
    card.append(el('p','keys-record-validity',row.start&&row.end?'有效期：'+row.start+' 至 '+row.end:row.start?'开始：'+row.start+' · 结束时间未提供':row.end?'有效期至 '+row.end:'有效期暂未提供'));
    if(row.revoking)card.append(el('p','keys-record-note','撤回结果尚未完成，请刷新后核对。'));
    const actions=el('div','keys-record-actions');
    if(row.offerRevoke){const revoke=button('撤回钥匙','outline keys-revoke',()=>change('revoke',row,revoke));revoke.setAttribute('data-key-action','revoke');revoke.setAttribute('aria-label','撤回'+row.name+'的共享钥匙');revoke.disabled=!!pending||!recordsVerified||!row.canRevoke;actions.append(revoke);}
    if(row.offerHide){const hide=button('隐藏记录','outline keys-hide',()=>change('hide',row,hide));hide.setAttribute('data-key-action','hide');hide.setAttribute('aria-label','隐藏'+row.name+'的共享记录');hide.disabled=!!pending||!recordsVerified||!row.canHide;actions.append(hide);}
    if(actions.children.length)card.append(actions);list.append(card);
   }
   if(view.records.some(row=>(row.offerRevoke&&(!recordsVerified||!row.canRevoke))||(row.offerHide&&(!recordsVerified||!row.canHide))))list.append(el('p','keys-record-note','请先刷新并核对记录，再管理共享钥匙。'));
   body.append(list);
   if(pending){const progress=el('p','keys-progress',progressText);progress.setAttribute('role','status');progress.setAttribute('aria-live','polite');body.append(progress);}
   result(body,changeResult,'上次钥匙操作：');result(body,readResult,'读取结果：');
   const refresh=button(pending?.action==='readIngeek'?'正在读取…':'刷新钥匙记录','outline full keys-refresh',()=>read(refresh));refresh.disabled=!!pending;body.append(refresh);
   createForm(body,view);
   const share=el('section','keys-share');share.append(el('h3','','蓝牙钥匙与更多管理'),el('p','','使用蓝牙钥匙或查看其他共享方式，请打开上汽大众，在爱车页进入数字钥匙。'));
   const open=button('打开上汽大众','primary full keys-official',()=>official(open));open.disabled=!!pending&&pending.action!=='readIngeek';open.append(icon('arrow-right'));share.append(open);body.append(share);
  }
  function open(){
   openDetail('钥匙管理',body=>{panel=el('div','keys-ui');panel.setAttribute('aria-label','账号与共享钥匙管理');body.append(panel);fill(panel);});
   if(!pending)read();
  }
  function receive(event,progress=false){
   if(!pending||event?.id!==pending.id)return;
   const suppliedOperation=event.data?.operation,operation=!suppliedOperation?.id||suppliedOperation.id===event.id?suppliedOperation:null,stage=event.stage||operation?.stage;
   const terminal=['finished','cancelled','error','resultUnknown'].includes(stage);
   if(progress||event.progress===true||!terminal&&(operation?.active===true||['preflight','awaitingConfirmation','executing'].includes(stage))){
    progressText=pending.action==='createSharedKey'?(stage==='awaitingConfirmation'?'请在确认窗口中确认或取消共享邀请。':'正在处理共享邀请，请等待结果。'):text(event.message,500)||(pending.action==='readIngeek'?'正在读取钥匙记录…':'正在处理，请等待确认结果。');render();return;
   }
   const job=pending;pending=null;progressText='';
   const cancelled=stage==='cancelled'||event.code==='CANCELLED',uncertain=stage==='resultUnknown'||typeof event.code==='string'&&event.code.includes('UNCERTAIN');
   const kind=cancelled?'cancelled':event.ok!==true||uncertain?'error':'finished';
   const outcome={kind,message:job.action==='createSharedKey'?(cancelled?'已取消生成共享邀请。':kind==='error'?'共享邀请结果尚未确认，请先刷新钥匙记录再核对。':'邀请二维码已生成，等待亲友领取。请在弹窗查看。'):text(event.message,500)||(cancelled?'已取消本次操作，请以刷新后的记录为准。':kind==='error'?'本次结果尚未确认，请刷新后核对。':job.action==='readIngeek'?'读取已结束，请以当前记录为准。':'操作结果已返回，请刷新核对钥匙记录。')};
   if(job.action==='readIngeek'){readResult=outcome;recordsVerified=outcome.kind==='finished'&&model(entry()).fresh;}
   else{changeResult=outcome;if(outcome.kind==='error'||job.action==='createSharedKey'&&!cancelled)recordsVerified=false;}
   render();
  }
  return Object.freeze({open,receive});
 }
 root.KeysUI=Object.freeze({create});
 if(typeof module!=='undefined')module.exports=root.KeysUI;
})(typeof globalThis!=='undefined'?globalThis:this);
