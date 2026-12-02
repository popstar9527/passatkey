(function(root){
 'use strict';
 const dated=f=>Number.isFinite(f?.updatedAtMs)&&f.updatedAtMs>0&&f.updatedAtMs<=Date.now()+300000;
 const sampleTime=f=>dated(f)?'车辆记录于 '+new Date(f.updatedAtMs).toLocaleString('zh-CN',{hour12:false}):'车辆记录时间待确认';
 const kinds={engine:{title:'引擎',icon:'engine',cap:'engine',actions:[['engineOn','启动引擎'],['engineOff','关闭引擎']]},windows:{title:'车窗',icon:'window',cap:'windows',actions:[['windowsOpen','打开车窗'],['windowsClose','关闭车窗']]},tailgate:{title:'尾门',icon:'car',cap:'trunkOpen',actions:[['trunkOpen','打开尾门'],['trunkClose','关闭尾门','trunkClose']]},climate:{title:'空调',icon:'snowflake',cap:'airCondition',actions:[['acOn','开启空调'],['acOff','关闭空调']]},temperature:{title:'空调温度',icon:'snowflake',cap:'airCondition'},cool:{title:'快速降温',icon:'snowflake',cap:'quickClimate',actions:[['quickCool','开始降温']]},heat:{title:'快速升温',icon:'sun',cap:'quickClimate',actions:[['quickHeat','开始升温']]}};
 function create({el,icon,state,call,openDetail,toast}){
  let active=null,pending=null,panel=null,temperatureDraft=null,lastViewData='';const results=Object.create(null);
  const current=()=>state().digitalVehicle||{};
  const viewData=()=>{const d=current(),f=d.telemetry?.fields||{};return JSON.stringify({active,connected:d.connection?.connected,reconnect:d.connection?.requiresReconnect,controls:d.controls,range:d.temperatureRange,warning:d.preferences?.remoteControlWarning,climateState:d.climateState,telemetryStatus:d.telemetry?.status,power:f.power,cabin:f.temperatureInside,setpoint:f.acLeftTemp,rightSetpoint:f.acRightTemp,air:f.acOpenState});};
  const button=(text,style,handler)=>{const node=el('button',style,text);node.type='button';node.onclick=handler;return node;};
  const ownsDialog=()=>!!(panel&&root.document?.getElementById('detail-dialog')?.open&&root.document?.getElementById('detail-body')?.contains(panel));
  const validRange=range=>range?.valid===true&&[range.min,range.max,range.step].every(value=>typeof value==='number'&&Number.isFinite(value))&&range.min<=range.max&&range.step>0;
  const validTemperature=(value,range)=>validRange(range)&&typeof value==='number'&&Number.isFinite(value)&&value>=range.min&&value<=range.max&&Math.abs((value-range.min)/range.step-Math.round((value-range.min)/range.step))<1e-7;
  function send(command,node,extra={}){
   if(pending)return;const definition=kinds[active],d=current(),action=definition?.actions?.find(item=>item[0]===command),cap=command==='temperature'&&active==='temperature'?definition.cap:action?(action[2]||definition.cap):null;
   if(!cap||!d.connection?.connected||d.connection?.requiresReconnect||d.controls?.[cap]!==true){toast('当前操作暂不可用，请刷新车辆信息后重试。');return;}
   if(command==='temperature'&&!validTemperature(extra.temperatureCelsius,d.temperatureRange)){toast('请选择范围内的空调温度。');return;}
   const id=call('digitalCommand',{command,...extra},node);if(id){pending={id,command,key:active,startedAt:Date.now(),stage:'preflight'};results[active]={message:'正在准备操作，请在确认窗口中确认或取消。',failed:false};render();}
  }
  function feedback(body){
   if(pending&&pending.key!==active){const note=el('p','remote-feedback',kinds[pending.key].title+'操作正在进行，请等待结果。');note.setAttribute('role','status');body.append(note);}
   const result=results[active];if(result?.message){const node=el('div','remote-feedback'+(result.failed?' failed':''));node.setAttribute('role','status');
    if(pending?.key===active){const stages=el('div','remote-progress-stages'),execution=pending.controlPhase==='checking'?'核对车况':pending.controlPhase==='sending'?'发送指令':'等待车辆';for(const [phase,label]of [['preflight','检查连接'],['awaitingConfirmation','确认操作'],['executing',execution]])stages.append(el('span',pending.stage===phase?'current':'',label));node.append(stages);}
    node.append(el('p','remote-progress-copy',result.message));if(pending?.key===active){node.append(el('small','remote-elapsed'),el('small','remote-wait-note',''));}body.append(node);tick();}
  }
  function tick(){if(!pending||!ownsDialog())return;const elapsed=Math.max(0,Math.floor((Date.now()-pending.startedAt)/1000));for(const node of panel.querySelectorAll('.remote-elapsed'))node.textContent='已等待 '+elapsed+' 秒';for(const node of panel.querySelectorAll('.remote-wait-note'))node.textContent=elapsed>=15?(pending.controlPhase==='checking'?'最新车况仍未返回，尚未发送控车指令。':pending.stage==='executing'?'车辆响应较慢，仍在核对结果。关闭页面后可在操作记录中继续查看。':'正在准备操作或等待确认，尚未确认发送。'):'';}
  root.setInterval?.(tick,1000);
  function render(){if(!active||!ownsDialog())return;const editing=root.document?.activeElement?.tagName==='INPUT'&&panel.contains(root.document.activeElement);panel.replaceChildren();fill(panel);if(editing){const input=panel.querySelector?.('input');if(input&&!input.disabled)input.focus({preventScroll:true});}}
  function fill(body){lastViewData=viewData();const definition=kinds[active],d=current(),connected=d.connection?.connected&&!d.connection?.requiresReconnect,available=connected&&(definition.actions?definition.actions.some(([, ,cap])=>d.controls?.[cap||definition.cap]===true):d.controls?.[definition.cap]===true);
    const hero=el('div','remote-hero');hero.append(icon(definition.icon),el('h3','',definition.title));if(!['climate','temperature','cool','heat'].includes(active))body.append(hero);
    if(active==='engine'){const f=d.telemetry?.fields?.power;body.append(el('p','remote-status',f?.valid&&f?.supported&&dated(f)?({0:'车辆电源已关闭',1:'附件正在供电',2:'车辆已通电',3:'车辆正在启动'}[f.value]||'车辆电源状态待确认'):'车辆电源状态待确认'),el('p','record-age',sampleTime(f)));}
    if(['climate','temperature','cool','heat'].includes(active)){
     const f=d.telemetry?.fields?.temperatureInside,air=d.telemetry?.fields?.acOpenState,airFresh=air?.valid===true&&air.supported===true&&dated(air)&&Date.now()-air.updatedAtMs<=60000&&d.telemetry?.status!=='error',actualFlow=airFresh&&air.value===1,preview=active==='cool'||active==='heat';
     const status=el('div','remote-climate-dashboard effect-'+(active==='heat'?'heat':active==='cool'?'cool':'neutral')),visual=el('div','remote-climate-visual'),car=el('img','remote-climate-car');car.src='media/passat-top-cutout.webp';car.alt='车辆俯视示意';visual.append(car);
     if(preview||actualFlow){const flow=el('div','remote-airflow');flow.setAttribute('aria-hidden','true');for(let i=0;i<8;i++){const particle=el('i');particle.setAttribute('style','--air-lane:'+i%4+';--air-delay:'+i);flow.append(particle);}visual.append(flow);}
     const reading=el('div','remote-climate-reading');reading.append(el('small','','车内温度'),el('strong','',f?.supported&&f?.valid&&dated(f)&&typeof f.value==='number'&&Number.isFinite(f.value)?f.value+'°':'—'),el('span','',d.climateState==='on'?'空调已开启':d.climateState==='off'?'空调已关闭':'空调状态待更新'));status.append(visual,reading);body.append(status,el('p','record-age',sampleTime(f)));
     if(preview)body.append(el('p','remote-effect-label',(active==='heat'?'暖风':'冷风')+'效果示意 · 点击下方操作并确认后发送'));
     else if(actualFlow)body.append(el('p','remote-effect-label','出风示意 · 以车辆实际运行状态为准'));
     const left=d.telemetry?.fields?.acLeftTemp,right=d.telemetry?.fields?.acRightTemp,target=el('p','remote-target-preview'),known=value=>value?.supported===true&&value.valid===true&&dated(value)&&validTemperature(value.value,d.temperatureRange);
     if(known(left)||known(right))target.append(el('span','','车辆记录设定'),el('b','',[known(left)?'左 '+left.value+'°':null,known(right)?'右 '+right.value+'°':null].filter(Boolean).join(' / ')));else target.append(el('span','','车辆设定温度暂未获取'));body.append(target);
     const link=button('空调预约','outline full',()=>{root.document.getElementById('detail-dialog').close();root.PassatUI.showClimate();});body.append(link);
    }
    if(!connected){body.append(el('p','connection-note','连接车辆服务后，查看本车可用的操作。'));const connect=button('连接车辆服务','primary full',()=>call('connectDigital',{},connect));connect.disabled=!!pending;body.append(connect);feedback(body);return;}
    if(!available)body.append(el('p','connection-note','当前车辆尚未返回此项操作的可用配置，请刷新车辆信息后查看。'));
    if(d.preferences?.remoteControlWarning!==false)body.append(el('p','remote-warning','操作前，请确认车辆停放安全，车内无人员或宠物。'));
    if(active==='temperature'){
     const range=d.temperatureRange,form=el('div','remote-temperature-form'),label=el('label','','设置温度（℃）'),input=el('input');input.type='number';input.disabled=!!pending;input.inputMode='decimal';input.setAttribute('aria-label','设置空调温度');
     const limits=validRange(range);
     if(limits){input.min=range.min;input.max=range.max;input.step=range.step;input.placeholder=range.min+'–'+range.max;}
     const f=d.telemetry?.fields?.acLeftTemp;if(temperatureDraft!==null)input.value=temperatureDraft;else if(f?.supported===true&&f.valid&&validTemperature(f.value,range))input.value=f.value;input.oninput=()=>{temperatureDraft=input.value;};
     const stepper=el('div','remote-temperature-stepper');for(const [change,name]of [[-1,'降低设定温度'],[1,'提高设定温度']]){const step=button(change<0?'−':'＋','',()=>{if(pending||!limits||!available)return;const before=String(input.value).trim()?Number(input.value):range.min,value=Math.min(range.max,Math.max(range.min,Math.round((before-range.min)/range.step+change)*range.step+range.min));input.value=String(Number(value.toFixed(4)));temperatureDraft=input.value;});step.setAttribute('aria-label',name);step.disabled=!!pending||!limits||!available;if(change<0)stepper.append(step,input);else stepper.append(step);}label.append(stepper);form.append(label,el('p','remote-target-preview','选择目标温度，确认发送后才会调整车辆。'));
     const save=button('设置温度','primary full',()=>{const value=Number(input.value);if(!String(input.value).trim()||!validTemperature(value,range)){toast('请选择范围内的空调温度。');return;}temperatureDraft=input.value;send('temperature',save,{temperatureCelsius:value});});save.disabled=!available||!limits||!!pending;form.append(save);if(limits)form.append(el('p','connection-note',range.min+'–'+range.max+'℃ · 每次 '+range.step+'℃'));body.append(form);
    }else{const actions=el('div','remote-actions');for(const [command,title,actionCap]of definition.actions||[]){const node=button(title,'outline',()=>send(command,node));node.disabled=!connected||!!pending||d.controls?.[actionCap||definition.cap]!==true;actions.append(node);}body.append(actions);}
    if(['climate','temperature','cool','heat'].includes(active)){
     const shortcuts=el('div','remote-climate-shortcuts');for(const [key,label,ic]of [['temperature','设定温度','snowflake'],['cool','快速降温','snowflake'],['heat','快速升温','sun']]){const b=button(' ',active===key?'selected':'',()=>show(key));b.append(icon(ic),el('span','',label));b.setAttribute('data-control-navigation','true');b.disabled=!!pending;shortcuts.append(b);}body.append(shortcuts);
    }
    feedback(body);
  }
  function show(key){if(!Object.hasOwn(kinds,key))return false;if(key==='temperature'&&active!=='temperature'&&pending?.key!=='temperature')temperatureDraft=null;active=key;openDetail(kinds[key].title,body=>{panel=el('div','remote-control-detail');body.append(panel);fill(panel);});return true;}
  function receive(event,progress){
   if(!pending||event?.id!==pending.id){if(event?.data?.digitalVehicle&&lastViewData!==viewData())render();return;}const supplied=event.data?.operation,operation=!supplied?.id||supplied.id===event.id?supplied:null,stage=event.stage||operation?.stage,terminal=['finished','cancelled','error','resultUnknown'].includes(stage),continuing=progress||event.progress===true||!terminal&&(operation?.active===true||['preflight','awaitingConfirmation','executing'].includes(stage));
   const cancelled=stage==='cancelled'||event.code==='CANCELLED',failed=!continuing&&!cancelled&&(event.ok!==true||stage==='resultUnknown');
   if(stage)pending.stage=stage;if(['checking','sending','waiting'].includes(operation?.controlPhase))pending.controlPhase=operation.controlPhase;results[pending.key]={message:event.message||(continuing?'正在处理，请等待结果。':cancelled?'本次操作已取消。':failed?'操作结果尚未确认，请查看记录并核对车辆状态。':'本次操作已结束，请核对车辆状态。'),failed};
   if(!continuing)pending=null;render();
  }
  return Object.freeze({show,receive});
 }
 root.RemoteControlsUI=Object.freeze({create,kinds});
})(typeof globalThis!=='undefined'?globalThis:this);
