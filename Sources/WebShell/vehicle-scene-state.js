(function(root,factory){
 'use strict';
 const api=factory(typeof module==='object'&&module.exports?require('./vehicle-view.js'):root.VehicleView);
 if(typeof module==='object'&&module.exports)module.exports=api;
 if(root)root.VehicleSceneState=api;
})(typeof globalThis!=='undefined'?globalThis:this,function(V){
 'use strict';
 const titles=Object.freeze({frontLeftDoor:'左前门',frontRightDoor:'右前门',rearLeftDoor:'左后门',rearRightDoor:'右后门',trunk:'尾厢',hood:'引擎盖',frontLeftWindow:'左前车窗',frontRightWindow:'右前车窗',rearLeftWindow:'左后车窗',rearRightWindow:'右后车窗','0x030105000B':'天窗'});
 const validStamp=(stamp,now)=>Number.isFinite(stamp)&&stamp>0&&stamp<=now+300000;
 function select(state={},now=Date.now()){
  const groups=V.positionGroups(state.snapshot||{},state.digitalVehicle?.telemetry),parts={};
  for(const group of groups)for(const row of group.list){
   const dated=validStamp(row.updatedAtMs,now),known=dated&&typeof row.active==='boolean',stale=known&&(now-row.updatedAtMs>60000||state.digitalVehicle?.telemetry?.status==='error');
   parts[row.key]={...row,title:titles[row.key]||row.title,active:known?row.active:null,value:row.supported===false?'本车不支持':known?row.value:'状态未知',state:known?(row.active?'warn':'good'):'neutral',stale,updatedAtMs:dated?row.updatedAtMs:null,kind:group.id};
  }
  const telemetry=state.digitalVehicle?.telemetry;
  const read=key=>{const f=V.telemetryField({},telemetry,key);return f?.valid===true&&f.supported===true&&validStamp(f.updatedAtMs,now)?f:null;};
  const cabin=read('temperatureInside'),left=read('acLeftTemp'),right=read('acRightTemp'),air=read('acOpenState');
  const airOn=air?.value===1?true:air?.value===2?false:null,airFresh=!!air&&now-air.updatedAtMs<=60000&&telemetry?.status!=='error';
  return {parts,climate:{cabin:typeof cabin?.value==='number'&&Number.isFinite(cabin.value)?cabin.value:null,cabinAt:cabin?.updatedAtMs??null,left:typeof left?.value==='number'&&Number.isFinite(left.value)?left.value:null,right:typeof right?.value==='number'&&Number.isFinite(right.value)?right.value:null,on:airOn,fresh:airFresh,flow:airOn===true&&airFresh,updatedAtMs:air?.updatedAtMs??null},operation:V.operation(state.operation,now)};
 }
 function demonstration(parts,key){
  const next=Object.fromEntries(Object.entries(parts).map(([id,value])=>[id,{...value}]));
  if(Object.hasOwn(next,key))next[key]={...next[key],active:next[key].active!==true,value:'动画演示',stale:false};
  return next;
 }
 function preferences(value){return {theme:['system','light','dark'].includes(value?.theme)?value.theme:'system',vehicleView:['model','photo'].includes(value?.vehicleView)?value.vehicleView:'model',motion:['system','reduced'].includes(value?.motion)?value.motion:'system'};}
 return Object.freeze({select,demonstration,preferences,titles});
});
