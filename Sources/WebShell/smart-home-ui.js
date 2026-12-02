(function(root){
 'use strict';
 const text=value=>typeof value==='string'&&value.length<=512?value.trim():'';
 const opaque=value=>typeof value==='string'&&value.length>0&&value.length<=512&&!/[\x00-\x20\x7f]/.test(value)?value:null;
 const object=value=>!!value&&typeof value==='object'&&!Array.isArray(value);
 const rows=value=>Array.isArray(value)&&value.length<=256&&value.every(object)?value:null;
 function model(record){
  const data=object(record?.data)?record.data:null,revision=opaque(data?.revision),providers=data?.providersReadStatus==='AVAILABLE'?rows(data.providers):null,fences=data?.fencesReadStatus==='AVAILABLE'?rows(data.fences):null,bound=data?.boundFenceReadStatus==='AVAILABLE'&&object(data.boundFence)?data.boundFence:null,scenes=bound?rows(bound.scenes):null,modes=[],seen=new Set(),duplicates=new Set();let modesKnown=scenes!==null;
  for(const scene of scenes||[]){const values=rows(scene.modes);if(!values)modesKnown=false;for(const mode of values||[]){modes.push(mode);const ref=opaque(mode.modeRef);if(ref&&seen.has(ref))duplicates.add(ref);if(ref)seen.add(ref);}}
  const fenceRefs=new Set(),duplicateFences=new Set();for(const fence of fences||[]){const ref=opaque(fence.fenceRef);if(ref&&fenceRefs.has(ref))duplicateFences.add(ref);if(ref)fenceRefs.add(ref);}
  const fresh=record?.status==='ok'&&record.cached!==true&&!!data&&!!revision&&(providers!==null||fences!==null||bound!==null);
  const validMode=mode=>fresh&&!!opaque(mode.modeRef)&&mode.revision===revision&&!duplicates.has(mode.modeRef);
  const candidatesRecord=record?.candidates,candidateData=object(candidatesRecord?.data)?candidatesRecord.data:null,candidateRevision=opaque(candidateData?.revision),candidates=candidateData?.candidatesReadStatus==='AVAILABLE'?rows(candidateData.candidates):null,candidateRefs=new Set(),duplicateCandidates=new Set();for(const candidate of candidates||[]){const ref=opaque(candidate.candidateRef);if(ref&&candidateRefs.has(ref))duplicateCandidates.add(ref);if(ref)candidateRefs.add(ref);}
  const candidatesFresh=fresh&&candidatesRecord?.status==='ok'&&candidatesRecord.cached!==true&&candidateData?.overviewRevision===revision&&!!candidateRevision&&candidates!==null;
  return {data,revision,providers,fences,bound,modes,modesKnown,fresh,candidates,candidateRevision,candidatesFresh,canReadScenes:fresh&&data?.sceneSelectionSupported===true,canSelect:(candidate,trigger)=>candidatesFresh&&data?.sceneSelectionSupported===true&&!!opaque(candidate.candidateRef)&&candidate.revision===candidateRevision&&!duplicateCandidates.has(candidate.candidateRef)&&(trigger==='COME'?candidate.canCome===true:trigger==='LEAVE'&&candidate.canLeave===true),canRead:mode=>validMode(mode)&&mode.deviceDetailsAvailable===true,canToggle:mode=>validMode(mode)&&mode.canToggle===true&&typeof mode.enabled==='boolean',canAssociate:fence=>fresh&&!!opaque(fence.fenceRef)&&fence.revision===revision&&!duplicateFences.has(fence.fenceRef)&&fence.canAssociate===true};
 }
 function create({el,icon,state,call,openDetail,toast}){
  let panel=null,pending=null,verified=false,scenesVerified=false,selected=null,overviewFeedback=null,deviceFeedback=null,scenesFeedback=null,mutationFeedback=null;
  const entry=()=>state()?.smartHome;
  const owns=()=>!!(panel&&root.document?.getElementById('detail-dialog')?.open&&root.document?.getElementById('detail-body')?.contains(panel));
  const button=(label,cls,handler)=>{const node=el('button',cls,label);node.type='button';node.onclick=handler;return node;};
  const notice=(body,message,cls='')=>body.append(el('p','smart-home-notice '+cls,message));
  function feedback(body,value){if(!value)return;const node=el('p','smart-home-feedback'+(value.failed?' is-error':''),value.message);node.setAttribute('role',value.failed?'alert':'status');body.append(node);}
  function render(){if(!owns())return;panel.replaceChildren();fill(panel);}
  function read(node){
   if(pending)return;verified=false;scenesVerified=false;let id;try{id=call('readSmartHome',{},node);}catch(ignored){}
   if(!id){overviewFeedback={failed:true,message:'尚未开始读取智能家居，请稍后重试。'};render();return;}
   pending={id,action:'readSmartHome'};overviewFeedback={failed:false,message:'正在读取智能家居…'};render();
  }
  function readDevices(expected,node){
   if(pending)return;
   const view=model(entry()),mode=view.modes.find(row=>row.modeRef===expected.modeRef&&row.revision===expected.revision);
   if(!verified||!mode||!view.canRead(mode)){deviceFeedback={failed:true,message:'场景已变化或尚未核对，请先刷新智能家居。'};render();return;}
   selected={modeRef:mode.modeRef,revision:view.revision,name:text(mode.name)||'家居场景模式'};deviceFeedback=null;
   let id;try{id=call('readSmartHomeDevices',{modeRef:selected.modeRef,revision:selected.revision},node);}catch(ignored){}
   if(!id){deviceFeedback={failed:true,message:'尚未开始读取场景设备，请稍后重试。'};render();return;}
   pending={id,action:'readSmartHomeDevices',modeRef:selected.modeRef,revision:selected.revision};deviceFeedback={failed:false,message:'正在读取场景设备…'};render();
  }
  function mutate(kind,expected,node){
   if(pending)return;
   const view=model(entry()),toggle=kind==='CONFIGURE_SCENE',row=toggle?view.modes.find(mode=>mode.modeRef===expected.modeRef&&mode.revision===expected.revision):view.fences?.find(fence=>fence.fenceRef===expected.fenceRef&&fence.revision===expected.revision),available=!!row&&(toggle?view.canToggle(row)&&row.enabled===expected.enabled:view.canAssociate(row));
   if(!verified||!available){mutationFeedback={failed:true,message:'设置已变化或尚未核对，请先刷新智能家居再操作。'};render();return;}
   const action=toggle?'prepareSmartHomeToggle':'prepareSmartHomeAssociate',params=toggle?{modeRef:row.modeRef,revision:view.revision,enabled:!row.enabled}:{fenceRef:row.fenceRef,revision:view.revision};let id;try{id=call(action,params,node);}catch(ignored){}
   if(!id){mutationFeedback={failed:true,message:'本次设置尚未提交，请稍后重试。'};render();return;}
   pending={id,action,kind,revision:view.revision,...(toggle?{modeRef:row.modeRef,enabled:!row.enabled}:{fenceRef:row.fenceRef})};mutationFeedback={failed:false,message:'请在确认窗口中确认或取消本次设置。'};render();
  }
  function readScenes(node){
   if(pending)return;const view=model(entry());if(!verified||!view.canReadScenes){scenesFeedback={failed:true,message:'围栏或平台授权尚未核对，请先刷新智能家居。'};render();return;}
   scenesVerified=false;let id;try{id=call('readSmartHomeScenes',{revision:view.revision},node);}catch(ignored){}if(!id){scenesFeedback={failed:true,message:'尚未开始读取平台场景，请稍后重试。'};render();return;}pending={id,action:'readSmartHomeScenes',revision:view.revision};scenesFeedback={failed:false,message:'正在读取平台已有场景…'};render();
  }
  function selectScene(expected,trigger,node){
   if(pending)return;const view=model(entry()),row=view.candidates?.find(candidate=>candidate.candidateRef===expected.candidateRef&&candidate.revision===expected.revision);
   if(!verified||!scenesVerified||!row||!view.canSelect(row,trigger)){mutationFeedback={failed:true,message:'平台场景已变化或尚未核对，请重新读取可关联场景。'};render();return;}
   let id;try{id=call('prepareSmartHomeSelectScene',{candidateRef:row.candidateRef,revision:view.candidateRevision,trigger},node);}catch(ignored){}if(!id){mutationFeedback={failed:true,message:'本次关联尚未提交，请稍后重试。'};render();return;}
   pending={id,action:'prepareSmartHomeSelectScene',kind:'SELECT_SCENE',candidateRef:row.candidateRef,revision:view.candidateRevision,trigger};mutationFeedback={failed:false,message:'请在确认窗口核对场景、到家或离家联动及现有关联，再确认或取消。'};render();
  }
  function mutationResult(event,job,cancelled){
   if(cancelled){mutationFeedback={failed:false,message:job.kind==='CONFIGURE_SCENE'?'已取消本次场景设置。':job.kind==='SELECT_SCENE'?'已取消关联平台场景。':'已取消关联围栏。'};return;}
   verified=false;scenesVerified=false;const result=event.data?.smartHomeMutation,matching=object(result)&&result.kind===job.kind&&result.revision===job.revision&&(job.kind==='CONFIGURE_SCENE'?result.modeRef===job.modeRef:job.kind==='SELECT_SCENE'?result.candidateRef===job.candidateRef&&result.trigger===job.trigger:result.fenceRef===job.fenceRef),observed=matching&&result.savedObserved===true&&result.readbackStatus==='MATCHED'&&typeof result.requestAccepted==='boolean',accepted=matching&&result.requestAccepted===true&&result.savedObserved===false&&result.readbackStatus==='UNVERIFIED';
   mutationFeedback={failed:!observed,message:observed?(job.kind==='CONFIGURE_SCENE'?'场景设置已保存。':job.kind==='SELECT_SCENE'?'平台场景已关联。':'家居围栏已关联。'):accepted?'已提交，暂未确认是否生效。请刷新查看，避免重复操作。':'本次结果尚未确认，请刷新查看，避免重复操作。'};
  }
  function heading(parent,title,subtitle){const row=el('div','smart-home-heading');row.append(el('h3','',title));if(subtitle)row.append(el('small','',subtitle));parent.append(row);}
  function providers(body,view){
   const section=el('section','smart-home-section');heading(section,'平台授权');
   if(!view.providers)notice(section,'家居平台尚未完整读取，请刷新查看。');
   else if(!view.providers.length)notice(section,entry()?.cached||entry()?.status==='error'?'上次记录中暂无家居平台。':'暂无家居平台记录。');
   for(const provider of view.providers||[]){const card=el('article','smart-home-provider'),copy=el('div');copy.append(el('h4','',text(provider.name)||'家居平台'));card.append(icon('home'),copy,el('span','smart-home-authorization'+(provider.authorized===true?' is-authorized':''),provider.authorized===true?'已授权':provider.authorized===false?'未授权':'授权状态待核对'));section.append(card);}
   body.append(section);
  }
  function modes(body,view){
   const section=el('section','smart-home-section');heading(section,'家居联动',view.modesKnown?view.modes.length+' 个场景':'待核对');
   if(!view.bound)notice(section,'关联围栏与联动场景尚未完整读取。');else{const bound=el('div','smart-home-bound');bound.append(icon('map-pin'),el('span','','已关联围栏'),el('strong','',text(view.bound.name)||'家居电子围栏'));section.append(bound);}
   if(!view.modesKnown)notice(section,'部分场景尚未完整读取，请刷新后查看。');else if(!view.modes.length)notice(section,entry()?.cached||entry()?.status==='error'?'上次记录中暂无联动场景。':'暂无联动场景记录。');
   for(const mode of view.modes){const card=el('article','smart-home-mode');card.append(el('h4','',text(mode.name)||'家居场景模式'));const provider=text(mode.providerName);if(provider)card.append(el('p','smart-home-meta','平台：'+provider));const count=Number.isSafeInteger(mode.deviceCount)&&mode.deviceCount>=0?mode.deviceCount:null;card.append(el('p','smart-home-meta',count===null?'设备数量待核对':count+' 台设备'));const known=typeof mode.enabled==='boolean',historical=entry()?.cached||entry()?.status==='error';notice(card,known?(historical?'上次记录：':'')+(mode.enabled?'场景已启用':'场景已停用'):'场景状态待核对。','smart-home-mode-note');
    const expected={modeRef:mode.modeRef,revision:mode.revision},readButton=button(pending?.action==='readSmartHomeDevices'&&pending.modeRef===mode.modeRef?'正在读取设备…':'查看设备','outline full smart-home-devices-button',()=>readDevices(expected,readButton));readButton.disabled=!!pending||!verified||!view.canRead(mode);card.append(readButton);if(mode.canToggle===true){const expectedToggle={modeRef:mode.modeRef,revision:mode.revision,enabled:mode.enabled},toggle=button(mode.enabled===true?'停用场景':'启用场景','primary full smart-home-toggle',()=>mutate('CONFIGURE_SCENE',expectedToggle,toggle));toggle.disabled=!!pending||!verified||!view.canToggle(mode);card.append(toggle);}section.append(card);}
   body.append(section);
  }
  function fences(body,view){const section=el('section','smart-home-section');heading(section,'家居围栏');if(!view.fences)notice(section,'围栏列表尚未完整读取。');else if(!view.fences.length)notice(section,entry()?.cached||entry()?.status==='error'?'上次记录中暂无家居围栏。':'暂无家居围栏记录。');for(const fence of view.fences||[]){const item=el('article','smart-home-fence'),name=el('div','smart-home-fence-name');name.append(icon('map-pin'),el('span','',text(fence.name)||'家居电子围栏'));item.append(name);if(fence.canAssociate===true){const expected={fenceRef:fence.fenceRef,revision:fence.revision},associate=button('关联此围栏','outline full smart-home-associate',()=>mutate('ASSOCIATE_FENCE',expected,associate));associate.disabled=!!pending||!verified||!view.canAssociate(fence);item.append(associate);}section.append(item);}body.append(section);}
  function sceneChoices(body,view){
   if(view.data?.sceneSelectionSupported!==true&&!entry()?.candidates)return;const section=el('section','smart-home-section smart-home-choices');heading(section,'选择联动场景');notice(section,'选择到家或离家时要执行的场景。更改已有联动前，会请你确认。');
   if(view.candidates&&(!view.candidatesFresh||!scenesVerified))notice(section,'以下场景尚未与当前围栏及平台授权核对，请重新读取后选择。');
   if(view.candidatesFresh&&!view.candidates.length)notice(section,'当前平台暂无可读取的已有场景。');
   for(const row of view.candidates||[]){const card=el('article','smart-home-candidate');card.append(el('h4','',text(row.name)||'平台已有场景'),el('p','smart-home-meta',text(row.providerName)||'家居平台'));const expected={candidateRef:row.candidateRef,revision:row.revision},actions=el('div','smart-home-choice-actions');for(const [trigger,label,conflict]of [['COME','到家时执行',row.conflictCome],['LEAVE','离家时执行',row.conflictLeave]]){const choose=button(label,'outline full',()=>selectScene(expected,trigger,choose));choose.disabled=!!pending||!verified||!scenesVerified||!view.canSelect(row,trigger);actions.append(choose);if(conflict===true&&view.canSelect(row,trigger))notice(card,(trigger==='COME'?'到家':'离家')+'关联涉及现有设置，请在确认窗口核对。');}card.append(actions);if(!row.canCome&&!row.canLeave)notice(card,'此场景当前不可关联，可能已关联或资料仍待核对。');section.append(card);}
   feedback(section,scenesFeedback);const refresh=button(pending?.action==='readSmartHomeScenes'?'正在读取平台场景…':'读取可关联场景','outline full',()=>readScenes(refresh));refresh.disabled=!!pending||!verified||!view.canReadScenes;section.append(refresh);body.append(section);
  }
  function devices(body){
   if(!selected){feedback(body,deviceFeedback);return;}
   const section=el('section','smart-home-section smart-home-devices');heading(section,'场景设备');section.append(el('h4','smart-home-selected-name',selected.name));
   const record=entry()?.devices,matching=record?.modeRef===selected.modeRef&&record?.revision===selected.revision,values=matching?rows(record?.data?.devices):null,historical=matching&&(record.cached===true||record.status!=='ok');
   if(historical)notice(section,'本次未能读取，显示上次保存的设备与动作记录。');
   if(!values)notice(section,pending?.action==='readSmartHomeDevices'?'正在获取场景设备…':'设备记录尚未读取成功，请重新查看设备。');else if(!values.length)notice(section,historical?'上次记录中暂无设备。':'此场景暂无设备记录。');
   for(const device of values||[]){const card=el('article','smart-home-device');card.append(el('h4','',text(device.name)||'家居设备'));const actions=rows(device.actions);if(!actions)notice(card,'配置动作尚未完整读取。');else if(!actions.length)notice(card,'暂无配置动作记录。');else{const list=el('ul','smart-home-actions');for(const action of actions)list.append(el('li','',text(action.name)||'配置动作名称未提供'));card.append(list);}section.append(card);}
   notice(section,'这里展示已配置的动作名称。新建平台场景和编辑设备动作需在相应家居平台 App 中完成。');feedback(section,deviceFeedback);body.append(section);
  }
  function fill(body){
   const record=entry(),view=model(record);body.setAttribute('aria-busy',String(!!pending));const hero=el('article','smart-home-hero'),symbol=el('div','smart-home-symbol');symbol.append(icon('home'));hero.append(symbol,el('span','smart-home-eyebrow','车辆与家的联动'),el('h3','','智能家居'),el('p','','查看已关联的平台、场景和家居设备。'));body.append(hero);
   if(view.data&&(record?.cached||record?.status==='error'))notice(body,'本次未能同步，以下为上次保存的智能家居记录。');if(record?.partial===true)notice(body,'部分信息未读取成功，显示已获取的内容。');if(typeof record?.receivedAtUtc==='string'&&Number.isFinite(Date.parse(record.receivedAtUtc)))body.append(el('p','smart-home-time','读取于 '+new Date(record.receivedAtUtc).toLocaleString('zh-CN',{hour12:false})));
   if(view.data){providers(body,view);modes(body,view);sceneChoices(body,view);devices(body);fences(body,view);}else if(!overviewFeedback)notice(body,'尚未读取到智能家居信息，请刷新同步。');feedback(body,overviewFeedback);if(mutationFeedback)feedback(body,{...mutationFeedback,message:'上次设置操作：'+mutationFeedback.message});
   const refresh=button(pending?.action==='readSmartHome'?'正在读取…':'刷新智能家居','outline full smart-home-refresh',()=>read(refresh));refresh.disabled=!!pending;body.append(refresh);
   const more=el('section','smart-home-more');heading(more,'平台绑定与设置');more.append(el('p','','新建平台场景和编辑设备动作需在相应家居平台 App 中完成。创建围栏及平台授权与绑定，请打开上汽大众后进入智能家居。'));const official=button('打开上汽大众','primary full smart-home-official',()=>{if(pending?.kind)return;let id;try{id=call('openOfficial',{feature:'home'},official);}catch(ignored){}if(!id)toast?.('暂时无法打开上汽大众，请稍后重试。');});official.disabled=!!pending?.kind;more.append(official);body.append(more);
  }
  function open(){openDetail('智能家居',body=>{panel=el('div','smart-home-ui');body.append(panel);fill(panel);});if(!pending)read();}
  function receive(event,progress=false){
   if(!pending||event?.id!==pending.id)return;
   const supplied=event.data?.operation,op=!supplied?.id||supplied.id===event.id?supplied:null,stage=event.stage||op?.stage,cancelled=stage==='cancelled'||event.code==='CANCELLED',unknown=stage==='resultUnknown'||typeof event.code==='string'&&event.code.includes('UNCERTAIN'),terminal=['finished','cancelled','error','resultUnknown'].includes(stage)||cancelled||unknown;
   if(!terminal&&(progress||event.progress===true||op?.active===true||['preflight','executing','awaitingConfirmation'].includes(stage))){if(pending.kind)mutationFeedback={failed:false,message:stage==='awaitingConfirmation'?'请在确认窗口中确认或取消本次设置。':'正在提交设置并重新读取，请等待结果。'};else if(pending.action==='readSmartHome')overviewFeedback={failed:false,message:'正在读取智能家居…'};else if(pending.action==='readSmartHomeScenes')scenesFeedback={failed:false,message:'正在读取平台已有场景…'};else deviceFeedback={failed:false,message:'正在读取场景设备…'};render();return;}
   const job=pending;pending=null;const failed=event.ok!==true||stage==='error'||unknown;
   if(job.kind){mutationResult(event,job,cancelled);}
   else if(job.action==='readSmartHome'){
    const view=model(entry());verified=!cancelled&&!failed&&view.fresh;overviewFeedback={failed:!cancelled&&!verified,message:cancelled?'已取消读取智能家居。':!verified?((['NO_ACCOUNT','ACCOUNT_EXPIRED','AUTH_RELOGIN'].includes(event.code)||typeof event.code==='string'&&event.code.startsWith('MOS_RELOGIN_'))?'账号授权未通过，请重新连接账号后再读取智能家居。':(event.code==='MOS_REJECTED'||typeof event.code==='string'&&event.code.startsWith('MOS_REJECTED_'))?'账号续期暂未通过，请稍后重试或重新连接账号。':'智能家居读取未完成，请稍后重试。'):entry()?.partial===true?'智能家居已读取，部分信息仍待核对。':'智能家居已读取。'};
    if(selected&&!view.modes.some(mode=>mode.modeRef===selected.modeRef&&mode.revision===selected.revision)){selected=null;deviceFeedback=null;}
   }else if(job.action==='readSmartHomeScenes'){
    const view=model(entry()),success=!failed&&!cancelled&&view.candidatesFresh&&view.data?.revision===job.revision;scenesVerified=success;scenesFeedback={failed:!cancelled&&!success,message:cancelled?'已取消读取平台场景。':success?'平台已有场景已读取，请选择到家或离家。':'平台场景读取未完成，请刷新后重试。'};
   }else{
    const record=entry()?.devices,success=!failed&&record?.modeRef===job.modeRef&&record?.revision===job.revision&&record.status==='ok'&&record.cached!==true&&rows(record.data?.devices)!==null;
    deviceFeedback={failed:!cancelled&&!success,message:cancelled?'已取消读取场景设备。':success?'场景设备已读取。':'场景设备读取未完成，请刷新后重试。'};
   }
   render();
  }
  return Object.freeze({open,receive});
 }
 root.SmartHomeUI=Object.freeze({create});if(typeof module!=='undefined')module.exports=root.SmartHomeUI;
})(typeof globalThis!=='undefined'?globalThis:this);
