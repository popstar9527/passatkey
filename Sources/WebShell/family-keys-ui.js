(function(root){
 'use strict';
 const text=value=>typeof value==='string'&&value.length<=512?value.trim():'';
 const opaque=value=>typeof value==='string'&&value.length>0&&value.length<=512&&!/[\x00-\x20\x7f]/.test(value)?value:null;
 function model(record){
  const data=record?.data,rows=Array.isArray(data?.familyKeys)&&data.familyKeys.length<=512&&data.familyKeys.every(row=>row&&typeof row==='object'&&!Array.isArray(row))?data.familyKeys:null;
  const revision=opaque(data?.revision),fresh=record?.status==='ok'&&record.cached!==true&&rows!==null,refs=new Set(),duplicates=new Set();
  for(const row of rows||[]){const ref=opaque(row.recordRef);if(refs.has(ref))duplicates.add(ref);if(ref)refs.add(ref);}
  const rawCards=data?.cards,cardRefs=new Set();let cards=data?.cardsReadStatus==='AVAILABLE'&&Array.isArray(rawCards)&&rawCards.length>0&&rawCards.length<=512?rawCards:null;
  if(cards)for(const card of cards){const ref=opaque(card?.cardRef);if(!card||typeof card!=='object'||Array.isArray(card)||!ref||card.revision!==revision||cardRefs.has(ref)){cards=null;break;}cardRefs.add(ref);}
  return {rows,fresh,revision,cards:cards||[],canGift:row=>fresh&&!!revision&&row.canPrepareGift===true&&!!opaque(row.recordRef)&&!duplicates.has(row.recordRef)&&row.revision===revision&&!!cards};
 }
 function create({el,icon,state,call,openDetail,toast}){
  let panel=null,pending=null,readFeedback='',readFailed=false,giftFeedback=null,recordsVerified=false;const drafts=new Map(),errors=new Map(),expandedGifts=new Set();
  const entry=()=>state()?.digitalVehicle?.familyKeys;
  const owns=()=>!!(panel&&root.document?.getElementById('detail-dialog')?.open&&root.document?.getElementById('detail-body')?.contains(panel));
  const button=(label,cls,handler)=>{const b=el('button',cls,label);b.type='button';b.onclick=handler;return b;};
  function render(){if(!owns())return;panel.replaceChildren();fill(panel);}
  function read(node){
   if(pending)return;
   recordsVerified=false;let id;try{id=call('readIngeek',{section:'familyKeys'},node);}catch(ignored){}
   if(!id){readFailed=true;readFeedback='尚未开始读取，请稍后重试。';render();return;}
   pending={id,action:'readIngeek'};readFailed=false;readFeedback='正在读取亲情钥匙…';render();
  }
  function draft(ref){if(!drafts.has(ref))drafts.set(ref,{note:'',cardRef:'',positionSharing:false});return drafts.get(ref);}
  function prepareGift(row,inputs,node){
   if(pending)return;
   const values={note:String(inputs.note.value),cardRef:String(inputs.card.value),positionSharing:inputs.position.checked===true};drafts.set(row.recordRef,values);errors.delete(row.recordRef);
   const view=model(entry()),latest=view.rows?.find(candidate=>candidate.recordRef===row.recordRef&&candidate.revision===row.revision),card=view.cards.find(candidate=>candidate.cardRef===values.cardRef);
   let error='';if(!recordsVerified||!latest||!view.canGift(latest))error='请先刷新并核对这把钥匙的赠送资格。';
   else if(values.note.length>140)error='赠送备注最多填写140个字符。';
   else if(!card)error='请选择当前可用的赠送卡片。';
   if(error){errors.set(row.recordRef,error);if(!recordsVerified||!latest||!view.canGift(latest))giftFeedback={failed:true,message:error};render();return;}
   let id;try{id=call('prepareFamilyGift',{recordRef:latest.recordRef,revision:view.revision,cardRef:card.cardRef,note:values.note,positionSharing:values.positionSharing},node);}catch(ignored){}
   if(!id){giftFeedback={failed:true,message:'本次赠送尚未提交，请稍后重试。'};render();return;}
   pending={id,action:'prepareFamilyGift',recordRef:latest.recordRef};giftFeedback={failed:false,message:'请在确认窗口中确认或取消本次赠送。'};render();
  }
  function giftForm(parent,row,view){
   if(!recordsVerified||!view.canGift(row))return;
   const values=draft(row.recordRef),editor=el('details','family-gift-editor'),summary=el('summary','family-gift-entry');summary.append(icon('key'),el('span','','赠送给家人'),icon('chevron-right'));editor.append(summary);editor.open=expandedGifts.has(row.recordRef)||errors.has(row.recordRef);editor.ontoggle=()=>{if(editor.open)expandedGifts.add(row.recordRef);else expandedGifts.delete(row.recordRef);};const form=el('section','family-gift-form');form.append(el('p','family-gift-note','选一张卡片，生成图片后即可送给家人。'));
   const inputs={},noteLabel=el('label','family-gift-label'),noteHeading=el('span','family-gift-label-heading'),counter=el('small','family-gift-counter',values.note.length+' / 140');noteHeading.append(el('span','','赠送备注（选填）'),counter);inputs.note=el('input','family-gift-input');inputs.note.type='text';inputs.note.maxLength=140;inputs.note.placeholder='给家人的话';inputs.note.value=values.note;inputs.note.setAttribute('aria-label','赠送备注');noteLabel.append(noteHeading,inputs.note);form.append(noteLabel);
   const cardLabel=el('label','family-gift-label');cardLabel.append(el('span','','赠送卡片'));inputs.card=el('select','family-gift-select');inputs.card.setAttribute('aria-label','赠送卡片');const empty=el('option','','请选择卡片');empty.value='';inputs.card.append(empty);for(const card of view.cards){const option=el('option','',text(card.title)||'亲情钥匙卡片');option.value=card.cardRef;inputs.card.append(option);}inputs.card.value=view.cards.some(card=>card.cardRef===values.cardRef)?values.cardRef:'';cardLabel.append(inputs.card);form.append(cardLabel);
   const positionLabel=el('label','family-gift-position');inputs.position=el('input');inputs.position.type='checkbox';inputs.position.checked=values.positionSharing===true;inputs.position.setAttribute('aria-label','与家人共享车辆位置');positionLabel.append(inputs.position,el('span','','与家人共享车辆位置'));form.append(positionLabel);
   const error=el('p','family-gift-error',errors.get(row.recordRef)||'');error.hidden=!errors.has(row.recordRef);error.setAttribute('role','alert');form.append(error);
   const clear=()=>{errors.delete(row.recordRef);error.textContent='';error.hidden=true;};
   inputs.note.oninput=()=>{draft(row.recordRef).note=String(inputs.note.value);counter.textContent=draft(row.recordRef).note.length+' / 140';clear();};
   inputs.card.onchange=()=>{draft(row.recordRef).cardRef=String(inputs.card.value);clear();};inputs.position.onchange=()=>{draft(row.recordRef).positionSharing=inputs.position.checked===true;clear();};
   for(const input of Object.values(inputs))input.disabled=!!pending;
   const expected={recordRef:row.recordRef,revision:row.revision};
   const submit=button(pending?.action==='prepareFamilyGift'&&pending.recordRef===row.recordRef?'正在生成赠送图片…':'生成赠送图片','primary full family-gift-submit',()=>prepareGift(expected,inputs,submit));submit.disabled=!!pending;form.append(submit);editor.append(form);parent.append(editor);
  }
  function fill(body){
   const record=entry(),view=model(record),rows=view.rows;body.setAttribute('aria-busy',String(!!pending));
   const hero=el('article','family-hero'),symbol=el('div','family-symbol');symbol.append(icon('users'));hero.append(symbol,el('span','family-eyebrow','给家人的专属钥匙'),el('h3','','亲情钥匙'));
   hero.append(el('p','','在这里查看家人的钥匙记录。'));body.append(hero);
   if(record?.cached||record?.status==='error')body.append(el('p','family-notice','本次未能同步，以下为上次保存的记录。'));
   if(typeof record?.receivedAtUtc==='string'&&Number.isFinite(Date.parse(record.receivedAtUtc)))body.append(el('p','family-time','读取于 '+new Date(record.receivedAtUtc).toLocaleString('zh-CN',{hour12:false})));
   const list=el('section','family-records'),heading=el('div','family-heading');heading.append(el('h3','','家人的钥匙'),el('small','',rows?rows.length+' 把':'待同步'));list.append(heading);
   if(!rows)list.append(el('p','family-empty',pending?.action==='readIngeek'?'正在获取钥匙记录…':'亲情钥匙尚未读取成功，请刷新查看。'));
   else if(!rows.length)list.append(el('p','family-empty',record?.cached||record?.status==='error'?'上次记录中暂无亲情钥匙。':'暂无亲情钥匙。'));
   for(const row of rows||[]){
    const card=el('article','family-record'),head=el('div','family-record-head');head.append(icon('key'),el('h4','',text(row.name)||'亲情钥匙'),el('span','family-status',['待领取','已领取'].includes(row.status)?row.status:'状态待核对'));card.append(head);
    const note=text(row.note);if(note)card.append(el('p','family-note',note));const vehicle=text(row.vehicleName);if(vehicle)card.append(el('p','family-vehicle',vehicle));
    if(typeof row.positionSharing==='boolean')card.append(el('p','family-vehicle','位置共享：'+(row.positionSharing?'已开启':'未开启')));
    giftForm(card,row,view);list.append(card);
   }
   body.append(list);
   if(giftFeedback){const p=el('p','family-feedback family-gift-feedback'+(giftFeedback.failed?' is-error':''),giftFeedback.message);p.setAttribute('role',giftFeedback.failed?'alert':'status');body.append(p);}
   if(readFeedback){const p=el('p','family-feedback'+(readFailed?' is-error':''),readFeedback);p.setAttribute('role',readFailed?'alert':'status');body.append(p);}
   const refresh=button(pending?.action==='readIngeek'?'正在读取…':'刷新亲情钥匙','outline full',()=>read(refresh));refresh.disabled=!!pending;body.append(refresh);
   const more=el('section','family-more');more.append(el('h3','','更多钥匙服务'),el('p','','亲情钥匙的购买和更多授权管理，请打开上汽大众后在爱车页查看钥匙服务。'));
   const official=button('打开上汽大众','primary full',()=>{if(pending?.action==='prepareFamilyGift')return;let id;try{id=call('openOfficial',{feature:'key'},official);}catch(ignored){}if(!id)toast?.('暂时无法打开上汽大众，请稍后重试。');});official.disabled=pending?.action==='prepareFamilyGift';more.append(official);body.append(more);
  }
  function open(){openDetail('亲情钥匙',body=>{panel=el('div','family-keys-ui');body.append(panel);fill(panel);});if(!pending)read();}
  function receive(event,progress=false){
   if(!pending||event?.id!==pending.id)return;
   const supplied=event.data?.operation,op=!supplied?.id||supplied.id===event.id?supplied:null,stage=event.stage||op?.stage,cancelled=stage==='cancelled'||event.code==='CANCELLED',unknown=stage==='resultUnknown'||typeof event.code==='string'&&event.code.includes('UNCERTAIN');
   const terminal=['finished','cancelled','error','resultUnknown'].includes(stage)||cancelled||unknown;
   if(!terminal&&(progress||event.progress===true||op?.active===true||['preflight','executing','awaitingConfirmation'].includes(stage))){if(pending.action==='prepareFamilyGift')giftFeedback={failed:false,message:stage==='awaitingConfirmation'?'请在确认窗口中确认或取消本次赠送。':'正在生成赠送图片，请等待结果。'};else readFeedback='正在读取亲情钥匙…';render();return;}
   const job=pending;pending=null;
   if(job.action==='prepareFamilyGift'){
    const failed=event.ok!==true||stage==='error'||unknown;giftFeedback={failed:!cancelled&&failed,message:cancelled?'已取消本次亲情钥匙赠送。':failed?'赠送结果尚未确认，请先刷新钥匙记录后核对。':'赠送图片已生成，等待家人领取。请在弹窗查看。'};if(!cancelled)recordsVerified=false;
   }else{
    const fresh=model(entry()).fresh;readFailed=event.ok!==true||stage==='error'||unknown||!fresh;recordsVerified=!cancelled&&!readFailed;
    readFeedback=cancelled?'已取消读取亲情钥匙。':readFailed?'亲情钥匙读取未完成，请稍后重试。':'亲情钥匙已同步。';
   }
   render();
  }
  return Object.freeze({open,receive});
 }
 root.FamilyKeysUI=Object.freeze({create});if(typeof module!=='undefined')module.exports=root.FamilyKeysUI;
})(typeof globalThis!=='undefined'?globalThis:this);
