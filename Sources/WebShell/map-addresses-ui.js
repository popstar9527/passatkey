(function(root){
 'use strict';
 function create({el,icon,state,call,openDetail}){
  let panel=null,pending=null,feedback='';
  const button=(label,cls,handler)=>{const b=el('button',cls,label);b.type='button';b.onclick=handler;return b;};
  const owns=()=>!!(panel&&document.getElementById('detail-dialog')?.open&&document.getElementById('detail-body')?.contains(panel));
  const safe=value=>typeof value==='string'&&value.length<=2048?value:'';
  function view(){
   const record=state()?.mapAddresses,data=record?.data,rows=data?.addresses;
   const valid=data?.readOnly===true&&['ok','empty'].includes(data?.status)&&Array.isArray(rows)&&rows.length<=2&&rows.every(row=>row&&['home','company'].includes(row.type)&&(row.name===null||typeof row.name==='string'&&row.name.length<=2048)&&(row.address===null||typeof row.address==='string'&&row.address.length<=2048))&&new Set(rows.map(row=>row.type)).size===rows.length&&(data.status==='empty'?rows.length===0:rows.length>0);
   return {record,rows:valid?rows:null,historical:record?.cached===true||record?.status==='error'};
  }
  function render(){
   if(!owns())return;panel.replaceChildren();const v=view();panel.setAttribute('aria-busy',String(!!pending));
   const hero=el('div','map-addresses-hero');hero.append(icon('map-pin'),el('h3','','常用地址'),el('p','','查看你在上汽大众保存的家和公司。'));panel.append(hero);
   if(v.historical&&v.rows)panel.append(el('p','map-addresses-note','本次未能同步，显示上次保存的地址。'));
   const time=v.record?.receivedAtUtc;if(typeof time==='string'&&Number.isFinite(Date.parse(time)))panel.append(el('p','map-addresses-time','同步于 '+new Date(time).toLocaleString('zh-CN',{hour12:false})));
   for(const [type,title,symbol]of [['home','家','home'],['company','公司','map-pin']]){
    const card=el('article','map-address-card'),row=v.rows?.find(x=>x.type===type),copy=el('div');copy.append(el('h4','',title));
    if(row){copy.append(el('b','',safe(row.name)||title),el('p','',safe(row.address)||'暂未提供详细地址'));}
    else copy.append(el('p','',v.rows?(v.historical?'上次未设置':'尚未设置'):'同步后查看地址'));
    card.append(icon(symbol),copy);panel.append(card);
   }
   const status=el('p','map-addresses-note',feedback);status.setAttribute('role','status');panel.append(status);
   const refresh=button(pending?'正在同步…':'同步常用地址','primary full',()=>read(refresh));refresh.disabled=!!pending;panel.append(refresh);
   panel.append(el('p','map-addresses-note','打开上汽大众后，在地图页设置地址或使用导航。'));
   const official=button('打开上汽大众','outline full',()=>call('openOfficial',{feature:'location'},official));official.disabled=!!pending;panel.append(official);
  }
  function read(node){
   if(pending)return;feedback='';let id;try{id=call('readMapAddresses',{},node);}catch(ignored){}
   if(!id){feedback='暂时无法同步，请稍后重试。';render();return;}
   pending=id;feedback='正在同步常用地址…';render();
  }
  function open(){openDetail('常用地址',body=>{panel=el('div','map-addresses-ui');body.append(panel);});render();if(!pending)read();}
  function receive(event,progress=false){
   if(!pending||event?.id!==pending)return;
   const op=event.data?.operation,stage=event.stage||(op?.id===event.id?op.stage:null),terminal=['finished','cancelled','error','resultUnknown'].includes(stage);
   if(!terminal&&(progress||event.progress===true||['preflight','executing','awaitingConfirmation'].includes(stage))){render();return;}
   pending=null;const v=view();feedback=event.ok===true&&stage!=='error'&&stage!=='cancelled'&&stage!=='resultUnknown'&&v.rows&&!v.historical?(v.rows.length?'常用地址已同步。':'还没有设置常用地址。'):stage==='cancelled'?'已取消同步。':'本次未能同步，请稍后重试。';render();
  }
  function entries(parent){const b=button('','glass service-entry',open),copy=el('span');copy.append(el('b','','常用地址'),el('small','','查看家与公司地址'));b.append(icon('map-pin'),copy,icon('chevron-right'));parent.append(b);}
  return Object.freeze({open,receive,entries,render});
 }
 root.MapAddressesUI=Object.freeze({create});
})(typeof globalThis!=='undefined'?globalThis:this);
