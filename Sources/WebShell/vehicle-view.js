(function(root,factory){
 'use strict';
 const api=factory(typeof module==='object'&&module.exports?require('./vehicle-data.js'):root.VehicleData);
 if(typeof module==='object'&&module.exports)module.exports=api;
 if(root)root.VehicleView=api;
})(typeof globalThis!=='undefined'?globalThis:this,function(D){
 'use strict';
 const fmt=v=>Number(v).toLocaleString('zh-CN',{maximumFractionDigits:1});
 const shortTime=value=>{
  if(!value || (typeof value!=='number'&&!/^\d{4}[-/.]\d\d[-/.]\d\d(?:[T ]\d\d:\d\d(?::\d\d)?)?$/.test(String(value))))return '时间未提供';
  const s=typeof value==='number'?D.formatTime(value):String(value).replace('T',' ');
  return s.replace(/（.*$/,'').replace(/\//g,'.').slice(0,16);
 };
 function body(snapshot,kind){
  const fs=D.fields(snapshot).filter(f=>D.definition(f).kind===kind);
  const suffix=kind==='window'?['0001','0003','0005','0007','000B']:['0002','0005','0008','000B','000E','0011'];
  const supported=suffix.map(x=>D.get(snapshot,(kind==='window'?'0x030105':'0x030104')+x)).filter(f=>!f||D.validity(f).kind!=='unsupported');
  const closed=kind==='window'?'window_closed':'door_closed',opened=kind==='window'?'window_open':'door_open';
  const open=supported.filter(f=>f&&D.first(f,'textId')===opened&&D.validity(f).kind==='valid');
  const known=supported.filter(f=>f&&[closed,opened].includes(D.first(f,'textId'))&&D.validity(f).kind==='valid');
  return {fields:fs,value:!supported.length?'本车不支持':open.length?(kind==='window'?'有车窗未关':'有部位未关'):known.length&&known.length===supported.length?(kind==='window'?'已关窗':'已关门'):'状态未知',state:open.length?'warn':known.length&&known.length===supported.length?'good':'neutral',complete:known.length>0&&known.length===supported.length};
 }
 function lock(snapshot){
  // A hood's unlocked record must never make all four side doors look unlocked.
  // The actual Chinese SDK includes the four side doors AND the trunk;
  // single-field fixture mutations proved that the hood/safe-lock are excluded.
  const codes=['0001','0004','0007','000A','000D'];
  const fs=codes.map(x=>D.get(snapshot,'0x030104'+x)).filter(f=>!f||D.validity(f).kind!=='unsupported');
  if(!fs.length)return {fields:codes.map(x=>D.get(snapshot,'0x030104'+x)),value:'本车不支持',state:'neutral'};
  if(fs.some(f=>f&&D.validity(f).kind==='valid'&&D.first(f,'value')==='3'&&D.first(f,'textId')==='door_unlocked'))return {fields:fs.filter(Boolean),value:'未锁车',state:'warn'};
  const known=fs.every(f=>f&&D.validity(f).kind==='valid'&&
    ((D.first(f,'value')==='2'&&D.first(f,'textId')==='door_locked')||
     (D.first(f,'value')==='3'&&D.first(f,'textId')==='door_unlocked')));
  if(!known)return {fields:fs.filter(Boolean),value:'状态未知',state:'neutral'};
  const locked=fs.every(f=>D.first(f,'value')==='2');
  return {fields:fs,value:locked?'已锁车':'未锁车',state:locked?'good':'warn'};
 }
 function cards(snapshot){
  const list=[],all=D.fields(snapshot);
  if(!all.length)return list;
  const add=(id,title,value,category,icon,fields,state='neutral',note='')=>list.push({id,title,value,category,icon,fields:fields.filter(Boolean),state,note});
  const measured=(code,title,category,icon,unit)=>{
   const f=D.get(snapshot,code),n=D.numeric(f);
   const valid=n!==null&&n>=0&&(code!=='0x030103000A'||n<=100);
   add(code,title,!valid?'暂未获取':fmt(n)+(unit||D.first(f,'unit')?' '+(unit||D.first(f,'unit')):''),category,icon,[f]);
  };
  measured('0x0301030005','预计续航','energy','gauge');
  measured('0x030103000A','燃油余量','energy','fuel');
  measured('0x0101010002','总里程','energy','gauge','km');
  measured('0x0301030004','车速','energy','gauge');
  const engine=D.get(snapshot,'0x0301030007');add('engine','动力类型',D.first(engine,'textId')==='engine_type_gasoline'?'汽油':'暂未获取','energy','car',[engine]);
  const locks=lock(snapshot),closures=body(snapshot,'closure'),windows=body(snapshot,'window');
  add('locks','门锁',locks.value,'body','lock',all.filter(f=>['lock','safe-lock'].includes(D.definition(f).kind)),locks.state);
  add('closures','车门与舱盖',closures.value,'body','car',closures.fields,closures.state);
  add('windows','车窗',windows.value,'body','window',all.filter(f=>['window','window-opening'].includes(D.definition(f).kind)),windows.state);
  for(const [code,title,meaning,value,ic] of [['0x0301030001','手刹','parking_brake_active','已拉起','lock'],['0x0301010001','驻车灯','status_parking_light_off','已关闭','bulb']]){
   const f=D.get(snapshot,code);add(code,title,D.first(f,'textId')===meaning&&D.validity(f).kind==='valid'?value:'状态未知','body',ic,[f]);
  }
  const tyres=all.filter(f=>D.category(f)==='tyres'),hasTyres=tyres.some(f=>D.validity(f).kind==='valid');add('tyres','胎压',hasTyres?'查看读数':'暂未获取','tyres','tire',tyres,'neutral',hasTyres?'各轮读数以各项更新时间为准。':'车辆暂未提供有效胎压，不能显示为 0。');
  const temp=D.get(snapshot,'0x0301020001'),tn=D.numeric(temp);
  add('temperature','车外温度',tn!==null&&D.first(temp,'unit')==='dK'&&D.first(temp,'textId')==='temperature_outside_valid'?fmt(Math.round((tn/10-273.15)*10)/10)+' °C':'暂未获取','other','sun',[temp]);
  const oils=all.filter(f=>D.category(f)==='fluids');
  const levels=oils.filter(f=>D.first(f,'textId')==='oil.level'&&D.first(f,'unit')==='%'&&D.numeric(f)!==null);
  add('oil','机油液位',levels.length&&new Set(levels.map(f=>D.numeric(f))).size===1?fmt(D.numeric(levels[0]))+' %':'待确认','fluids','droplet',oils,'neutral','该百分比不能用来计算发动机内的机油总量。');
  for(const [prefix,title] of [['oil','换油保养'],['inspection','检查保养']]){
   const fs=all.filter(f=>D.first(f,'textId').startsWith('interval.'+prefix+'.'));
   if(fs.length)add('service-'+prefix,title,'待确认','other','settings',fs,'neutral','保养提醒正在核对，请以车内仪表提示为准。');
  }
  const remaining=all.filter(f=>!list.some(c=>c.fields.includes(f))&&D.definition(f).kind!=='metadata');
  if(remaining.length)add('more','其他车辆信息','查看详情','other','database',remaining);
  return list;
 }
 // SDK names and enum meanings below are restricted to the observed official vehicle rules.
 const sdkDefinitions=Object.freeze({
  power:{title:'车辆电源',category:'energy',icon:'power',kind:'power'},
  temperatureInside:{title:'车内温度',category:'other',icon:'snowflake',kind:'number',unit:'°C'},
  temperatureOutside:{title:'车外温度',category:'other',icon:'sun',kind:'number',unit:'°C',code:'0x0301020001',card:'temperature'},
  voltage:{title:'电瓶电压',category:'energy',icon:'power',kind:'number',unit:'V'},
  remainL:{title:'剩余油量',category:'energy',icon:'fuel',kind:'number',unit:'L'},
  totalMileage:{title:'总里程',category:'energy',icon:'gauge',kind:'number',unit:'km',code:'0x0101010002',card:'0x0101010002'},
  // These two range readings have no verified equivalent consumer. Keep each
  // sample intact; recency alone must not establish a cross-source mapping.
  continuationMileage:{title:'车辆续航读数',category:'energy',icon:'gauge',kind:'number',unit:'km'},
  maxWindLevel:{title:'最大风速',category:'other',icon:'snowflake',kind:'number'},
  currentWindLevel:{title:'当前风速',category:'other',icon:'snowflake',kind:'number'},
  acRightTemp:{title:'右侧空调温度',category:'other',icon:'snowflake',kind:'number',unit:'°C'},
  acLeftTemp:{title:'左侧空调温度',category:'other',icon:'snowflake',kind:'number',unit:'°C'},
  acSwitch:{title:'空调制冷开关',category:'other',icon:'snowflake',kind:'switch'},
  acAutoSwitch:{title:'空调自动模式',category:'other',icon:'snowflake',kind:'switch'},
  acOpenState:{title:'空调开关状态',category:'other',icon:'snowflake',kind:'airState'},
  acAutoCycle:{title:'自动循环',category:'other',icon:'snowflake',kind:'switch'},
  acInternalCycle:{title:'内循环',category:'other',icon:'snowflake',kind:'switch'},
  acExternalCycle:{title:'外循环',category:'other',icon:'snowflake',kind:'switch'},
  positionP:{title:'驻车挡位',category:'energy',icon:'car',kind:'parkingGear'},
  burglarAlarm:{title:'车辆设防',category:'body',icon:'lock',kind:'alarm'},
  vehicleGear:{title:'车辆挡位',category:'energy',icon:'car',kind:'gear'},
  leftSeatVentilation:{title:'左侧座椅通风',category:'other',icon:'snowflake',kind:'level'},
  rightSeatVentilation:{title:'右侧座椅通风',category:'other',icon:'snowflake',kind:'level'},
  leftSeatHeat:{title:'左侧座椅加热',category:'other',icon:'sun',kind:'level'},
  rightSeatHeat:{title:'右侧座椅加热',category:'other',icon:'sun',kind:'level'},
  heatedSteeringWheel:{title:'方向盘加热',category:'other',icon:'sun',kind:'switch'},
  chargeStatus:{title:'充电状态',category:'energy',icon:'power',kind:'charge'}
 });
 const sdkGroups=Object.freeze([
  {id:'locks',title:'门锁',category:'body',icon:'lock',kind:'lock',members:[['frontLeftLock','左前门锁','0x0301040001'],['frontRightLock','右前门锁','0x0301040007'],['rearLeftLock','左后门锁','0x0301040004'],['rearRightLock','右后门锁','0x030104000A'],[null,'尾门锁','0x030104000D']]},
  {id:'closures',title:'车门与舱盖',category:'body',icon:'car',kind:'door',members:[['frontLeftDoor','左前门','0x0301040002'],['frontRightDoor','右前门','0x0301040008'],['rearLeftDoor','左后门','0x0301040005'],['rearRightDoor','右后门','0x030104000B'],['trunk','尾门','0x030104000E'],['hood','引擎盖','0x0301040011']]},
  {id:'windows',title:'车窗',category:'body',icon:'window',kind:'window',members:[['frontLeftWindow','左前车窗','0x0301050001'],['frontRightWindow','右前车窗','0x0301050005'],['rearLeftWindow','左后车窗','0x0301050003'],['rearRightWindow','右后车窗','0x0301050007'],[null,'天窗','0x030105000B']]}
 ]);
 const sdkStamp=field=>typeof field?.updatedAtMs==='number'&&Number.isFinite(field.updatedAtMs)&&field.updatedAtMs>0?field.updatedAtMs:null;
 const sdkKnown=field=>field?.supported===true&&field.valid===true&&sdkStamp(field)!==null&&typeof field.value==='number'&&Number.isFinite(field.value);
 function sdkDisplay(field,definition){
  let value='状态未知',state='neutral';if(!sdkKnown(field))return {value,state};
  const n=field.value,mode=definition.kind;
  if(mode==='number'&&typeof n==='number'&&Number.isFinite(n))value=fmt(n)+(definition.unit?' '+definition.unit:'');
  else if(mode==='switch')value=field.state==='ON_STATE'?'已开启':field.state==='OFF_STATE'?'已关闭':'状态未知';
  else if(mode==='airState')value=n===1?'已开启':n===2?'已关闭':'状态未知';
  else if(mode==='alarm')value=field.state==='ON_STATE'?'已设防':field.state==='OFF_STATE'?'未设防':'状态未知';
  else if(mode==='power')value=({0:'已关闭',1:'附件供电',2:'已通电',3:'正在启动'})[n]||'状态未知';
  else if(mode==='parkingGear')value=n===0?'P 挡':n===1?'非 P 挡':'状态未知';
  else if(mode==='gear')value=({0:'P 挡',1:'N 挡',2:'D 挡',3:'R 挡',4:'S 挡',7:'其他挡位'})[n]||'状态未知';
  else if(mode==='level'&&Number.isInteger(n)&&n>=0&&n<=3)value=n+' 档';
  else if(mode==='charge')value=({0:'未充电',1:'充电枪未通电',2:'充电中',3:'充电完成'})[n]||'状态未知';
  return {value,state};
 }
 function groupPosition(snapshot,telemetry,key,title,code,kind){
  const cloud=D.get(snapshot,code),live=key&&telemetryField(snapshot,telemetry,key,code);let active=null,updatedAtMs=cloud?D.times(cloud).uploadedAtMs:null;
  if(live?.supported===false||!live&&cloud&&D.validity(cloud).kind==='unsupported')return {key:key||code,title,code,value:'本车不支持',state:'neutral',supported:false,active:null,updatedAtMs:live?sdkStamp(live):updatedAtMs};
  if(live&&live.supported===true){
   updatedAtMs=sdkStamp(live);if(sdkKnown(live))active=live.state==='ON_STATE'?true:live.state==='OFF_STATE'?false:null;
  }else if(cloud&&D.validity(cloud).kind==='valid'){
   const text=D.first(cloud,'textId'),raw=D.first(cloud,'value');
   if(kind==='lock')active=text==='door_unlocked'&&raw==='3'?true:text==='door_locked'&&raw==='2'?false:null;
   else active=text===(kind==='window'?'window_open':'door_open')?true:text===(kind==='window'?'window_closed':'door_closed')?false:null;
  }
  return {key:key||code,title,code,value:active===null?'状态未知':kind==='lock'?(active?'未上锁':'已上锁'):kind==='window'?(active?'未关窗':'已关窗'):(active?'已打开':'已关闭'),state:active===null?'neutral':active?'warn':'good',active,updatedAtMs};
 }
 function dataCards(snapshot,telemetry){
  const result=cards(snapshot).map(card=>({...card,fields:card.fields.slice(),liveFields:[],list:[]})),incoming=telemetry?.fields&&typeof telemetry.fields==='object'?telemetry.fields:{};
  const ensure=(id,title,category,icon)=>{let card=result.find(c=>c.id===id);if(!card){card={id,title,value:'状态未知',category,icon,fields:[],liveFields:[],list:[],state:'neutral',note:''};result.push(card);}return card;};
  const supported=key=>incoming[key]?.supported===true;
  const attach=(card,key)=>{const source=incoming[key];if(source?.supported===true)card.liveFields.push({...source,key});};
  // Every original field stays available, including metadata that the compact cards omit.
  const leftover=D.fields(snapshot).filter(field=>!result.some(card=>card.fields.includes(field)));
  if(leftover.length)ensure('more','其他车辆信息','other','database').fields.push(...leftover);
  const grouped=new Set();
  for(const group of sdkGroups){
   if(!group.members.some(([key])=>key&&supported(key)))continue;
   const card=ensure(group.id,group.title,group.category,group.icon);card.list=group.members.map(([key,title,code])=>groupPosition(snapshot,telemetry,key,title,code,group.kind));
   for(const [key] of group.members)if(key){grouped.add(key);attach(card,key);}
   const applicable=card.list.filter(row=>row.supported!==false),active=applicable.some(row=>row.active===true),complete=applicable.length>0&&applicable.every(row=>row.active!==null);
   const sides=card.list.slice(0,4).filter(row=>row.supported!==false),sideComplete=sides.length>0&&sides.every(row=>row.active===false);
   const partial=sideComplete&&!complete&&['lock','window'].includes(group.kind);
   card.value=!applicable.length?'本车不支持':active?(group.kind==='lock'?'未锁车':group.kind==='window'?'有车窗未关':'有部位未关'):complete?(group.kind==='lock'?'已锁车':group.kind==='window'?'已关窗':'已关门'):partial?(group.kind==='lock'?'四门已锁':'四窗已关'):'状态未知';
   card.state=active?'warn':complete?'good':'neutral';card.note=partial?(group.kind==='lock'?'尾门锁状态暂未获取':'天窗状态暂未获取'):'';card.updatedAtMs=Math.max(0,...card.list.map(row=>row.updatedAtMs||0))||null;
  }
  for(const [key,field] of Object.entries(incoming)){
   if(field?.supported!==true||grouped.has(key))continue;const definition=Object.hasOwn(sdkDefinitions,key)?sdkDefinitions[key]:null;
   if(!definition){attach(ensure('sdk-records','其他车辆记录','other','database'),key);continue;}
   const id=definition.card||'sdk-'+key,existing=result.find(c=>c.id===id),card=ensure(id,definition.title,definition.category,definition.icon);attach(card,key);
   const chosen=telemetryField(snapshot,telemetry,key,definition.code);
   if(chosen){Object.assign(card,sdkDisplay(chosen,definition));card.updatedAtMs=sdkStamp(chosen);card.note='';}
   else if(!existing)card.value='状态未知';
   card.list=[{key,title:definition.title,value:card.value,state:card.state,updatedAtMs:card.updatedAtMs??(definition.code?D.times(D.get(snapshot,definition.code)).uploadedAtMs:null)}];
  }
  // Only compare known gear readings from the same vehicle sample. Keep both
  // original readings in details rather than choosing one as the actual gear.
  const parking=incoming.positionP,gear=incoming.vehicleGear;
  if(sdkKnown(parking)&&sdkKnown(gear)&&sdkStamp(parking)===sdkStamp(gear)&&
     [0,1].includes(parking.value)&&[0,1,2,3,4].includes(gear.value)&&
     (parking.value===0)!==(gear.value===0)){
   const readings=[['positionP',parking],['vehicleGear',gear]].map(([key,field])=>({
    key,title:sdkDefinitions[key].title,...sdkDisplay(field,sdkDefinitions[key]),updatedAtMs:sdkStamp(field)
   }));
   for(const id of ['sdk-positionP','sdk-vehicleGear']){
    const card=result.find(c=>c.id===id);if(!card)continue;
    card.value='待确认';card.state='warn';card.note='挡位读数不一致，请以车内仪表为准。';
    card.list=readings.map(row=>({...row}));
   }
  }
  const raw=result.find(card=>card.id==='sdk-records');if(raw){raw.value='查看原始记录';raw.note='';}
  return result;
 }
 function key(data,now=Date.now()){
  if(!Array.isArray(data)||!data.length)return {title:'尚无数字钥匙',state:'neutral',detail:'连接账号后查看你的钥匙',expires:''};
  const x=data.find(x=>x.deviceStatus==='ACTIVATED')||data[0],expired=Number(x.expireTime)>0&&Number(x.expireTime)<=now;
  const activated=x.deviceStatus==='ACTIVATED';
  return {title:expired?'钥匙已到期':activated?'账号钥匙已激活':'钥匙待激活',state:expired?'warn':activated?'good':'neutral',detail:'本机尚未连接蓝牙钥匙',expires:Number(x.expireTime)>0?shortTime(x.expireTime).slice(0,10):'',record:x};
 }
 const operationStages=Object.freeze({preflight:'正在检查',awaitingConfirmation:'等待你的确认',executing:'正在处理',finished:'已结束',cancelled:'已取消',error:'未完成',resultUnknown:'结果待确认'});
 const digitalOperationTitles={engineOn:'启动引擎',engineOff:'关闭引擎',acOn:'开启空调',acOff:'关闭空调',temperature:'设置空调温度',windowsOpen:'打开车窗',windowsClose:'关闭车窗',trunkOpen:'打开尾门',trunkClose:'关闭尾门',quickCool:'快速降温',quickHeat:'快速升温'};
 const operationTitles=Object.freeze({...digitalOperationTitles,...Object.fromEntries(Object.entries(digitalOperationTitles).map(([key,value])=>['sdk-'+key,value])),prepareSmartHomeSelectScene:'关联平台家居场景',readMapAddresses:'同步常用地址',readSmartHomeScenes:'读取平台已有场景',prepareSmartHomeToggle:'调整家居场景',prepareSmartHomeAssociate:'关联家居围栏',readSmartHome:'读取智能家居',readSmartHomeDevices:'读取场景设备',readIngeek:'读取车辆信息',connectDigital:'连接车辆服务',saveSetting:'修改车辆设置',saveClimateBooking:'保存空调预约',changeClimateBooking:'调整空调预约',prepareFamilyGift:'准备亲情钥匙赠送',changeSharedKey:'管理共享钥匙',createSharedKey:'创建共享钥匙邀请',read:'同步云端车况',requestUpdate:'请求车辆更新',extras:'同步服务信息',lock:'远程上锁',unlock:'远程解锁',flash:'闪灯寻车',honk:'闪灯鸣笛',readAlerts:'读取车辆提醒',saveAlert:'修改车辆提醒',vehicleRecords:'读取车辆记录'});
 const millis=value=>typeof value==='number'&&Number.isFinite(value)?value:typeof value==='string'&&/^\d{4}-\d\d-\d\dT/.test(value)&&Number.isFinite(Date.parse(value))?Date.parse(value):null;
 function operation(record,now=Date.now()){
  if(!record||typeof record!=='object'||!Object.keys(record).length)return null;
  const stage=Object.hasOwn(operationStages,record.stage)?record.stage:['finished','cancelled','error','resultUnknown'].includes(record.result)?record.result:'resultUnknown';
  const active=['preflight','awaitingConfirmation','executing'].includes(stage);
  const started=millis(record.startedAtMs??record.startedAt??record.startedAtUtc);
  const ended=millis(record.finishedAtMs??record.finishedAt??record.finishedAtUtc??record.updatedAtMs??record.updatedAt??record.updatedAtUtc);
  const duration=active&&started!==null?Math.max(0,now-started):Number.isFinite(record.elapsedMs)?Math.max(0,record.elapsedMs):started!==null&&ended!==null?Math.max(0,ended-started):null;
  const seconds=duration===null?null:Math.floor(duration/1000);
  const elapsed=seconds===null?'耗时未提供':seconds<60?seconds+' 秒':Math.floor(seconds/60)+' 分 '+seconds%60+' 秒';
  return {id:String(record.id||''),title:String(record.title||record.label||operationTitles[record.command]||operationTitles[record.action]||'车辆操作'),stage,label:operationStages[stage],active,started,elapsed,
   state:stage==='error'?'error':stage==='resultUnknown'?'warn':active?'active':'neutral',
   message:String(record.resultType==='unchanged'?(record.action==='requestUpdate'?'车辆更新请求已结束，云端尚未出现新车况。':'已同步云端，车辆尚未上报新车况。'):record.message||record.resultMessage||((typeof record.result==='string')?record.result:'')||(stage==='awaitingConfirmation'?'请在安全确认窗口中完成操作，或选择取消。':stage==='executing'?'请等待本次结果，请勿重复提交。':stage==='resultUnknown'?'尚未确认车辆执行结果，请核对车辆状态。':stage==='finished'?'请以结果说明和车辆实际状态为准。':stage==='cancelled'?'本次操作已取消。':'')),raw:record};
 }
 function syncOutcome(before,after){
  const previous=D.summary(before).capturedAtLatest,next=D.summary(after).capturedAtLatest;
  if(!D.fields(after).length)return {updated:false,message:'同步完成，云端尚未返回车况。'};
  if(previous&&(!next||next<=previous))return {updated:false,message:'已同步云端，车辆尚未上报新车况。'};
  return {updated:!!next,message:next?'已读取云端车况，请留意车辆采集时间。':'已读取云端记录，车辆采集时间待确认。'};
 }
 function connectionHint(connection){
  if(connection?.reason==='otherDevice')return '车辆服务已在其他设备连接，自动刷新已暂停；重新连接后恢复。';
  if(connection?.reason==='expired')return '车辆服务授权已过期，重新连接后恢复自动刷新。';
  return '车辆连接已失效，重新连接后恢复自动刷新。';
 }
 function telemetryField(snapshot,telemetry,key,code){
  const field=telemetry?.fields?.[key],stamp=field?.updatedAtMs;
  if(!field||!Number.isFinite(stamp)||stamp<=0)return null;
  const cloud=code&&D.get(snapshot,code),cloudTime=cloud?D.times(cloud).uploadedAtMs:null;
  return cloudTime!==null&&cloudTime!==false&&cloudTime>=stamp?null:field;
 }
 function liveGroup(snapshot,telemetry,keys,kind){
  const prefix=kind==='window'?'0x030105':'0x030104';
  const suffix=kind==='window'?['0001','0003','0005','0007']:kind==='lock'?['0001','0007','0004','000A']:['0002','0008','0005','000B','000E','0011'];
  const fields=keys.map((key,i)=>telemetryField(snapshot,telemetry,key,prefix+suffix[i]));
  if(!fields.some(Boolean))return null;
  const active=fields.some(f=>f?.valid&&f.supported&&f.state==='ON_STATE'),complete=fields.every(f=>f?.valid&&f.supported&&['ON_STATE','OFF_STATE'].includes(f.state));
  const value=kind==='window'?(active?'有车窗未关':complete?'已关窗':'状态未知'):kind==='lock'?(active?'未锁车':complete?'已锁车':'状态未知'):(active?'有车门未关':complete?'已关门':'状态未知');
  return {value,state:active?'warn':complete?'good':'neutral',updatedAtMs:Math.max(...fields.map(f=>f?.updatedAtMs||0))};
 }
 function vehicleDetails(snapshot,telemetry){
  const all=dataCards(snapshot,telemetry),byId=id=>all.find(card=>card.id===id);
  const summary=[['locks','门锁','lock'],['closures','车门与舱盖','car-door'],['windows','车窗','window']].map(([id,title,icon])=>byId(id)||{id,title,icon,value:'状态未知',state:'neutral',fields:[]});
  const positions=sdkGroups.find(group=>group.id==='closures').members.map(([key,title,code])=>groupPosition(snapshot,telemetry,key,title,code,'door'));
  // VSR engine_type and outside temperature cannot establish engine running,
  // cabin temperature, or battery voltage. These wait for a verified live feed.
  const live=[{id:'engineRunning',title:'引擎运行',icon:'engine'},{id:'cabinTemperature',title:'车内温度',icon:'snowflake'},{id:'batteryVoltage',title:'电瓶电压',icon:'power'}].map(item=>({...item,value:'待实时数据',state:'neutral'}));
  const power=telemetryField(snapshot,telemetry,'power');if(power){live[0].title='车辆电源';Object.assign(live[0],sdkDisplay(power,sdkDefinitions.power));live[0].updatedAtMs=sdkStamp(power);}
  for(const [index,key,unit] of [[1,'temperatureInside',' °C'],[2,'voltage',' V']]){const f=telemetryField(snapshot,telemetry,key);if(f){live[index].value=f.valid&&f.supported&&typeof f.value==='number'?fmt(f.value)+unit:'状态未知';live[index].updatedAtMs=f.updatedAtMs;}}
  return {summary,positions,live,freshness:D.fresh(snapshot),capturedAt:D.summary(snapshot).capturedAtLatest,telemetry};
 }
 function measurements(snapshot,telemetry){
  const choose=(key,code)=>{const live=key&&telemetryField(snapshot,telemetry,key,code);return live?.supported===true?sdkKnown(live)?live.value:null:D.numeric(D.get(snapshot,code));};
  const range=choose(null,'0x0301030005'),mileage=choose('totalMileage','0x0101010002'),fuel=choose(null,'0x030103000A');
  return {range:range!==null&&range>=0?range:null,mileage:mileage!==null&&mileage>=0?mileage:null,fuel:fuel!==null&&fuel>=0&&fuel<=100?fuel:null};
 }
 function latestSampleTime(snapshot,telemetry,now=Date.now()){
  const times=[D.summary(snapshot).uploadedAtLatest,...Object.values(telemetry?.fields||{}).filter(f=>f?.supported===true).map(sdkStamp)].filter(t=>Number.isFinite(t)&&t>0&&t<=now+300000);
  return times.length?Math.max(...times):null;
 }
 // Use the rows that actually determine the displayed card, not every retained
 // source or the last network response. A newer member cannot freshen the rest.
 function cardSampleTime(card,now=Date.now()){
  const stamps=card?.list?.length?card.list.filter(row=>row.supported!==false).map(row=>row.updatedAtMs):[
   ...(card?.fields||[]).map(field=>D.times(field).uploadedAtMs),
   ...(card?.liveFields||[]).map(sdkStamp)
  ];
  const times=stamps.filter(at=>Number.isFinite(at)&&at>0&&at<=now+300000);
  const oldestAtMs=times.length?Math.min(...times):null,newestAtMs=times.length?Math.max(...times):null;
  return {oldestAtMs,newestAtMs,missingTime:times.length<stamps.length,
   mixedTime:oldestAtMs!==newestAtMs,stale:oldestAtMs!==null&&now-oldestAtMs>60000};
 }
 function positionGroups(snapshot,telemetry){return sdkGroups.map(group=>({id:group.id,list:group.members.map(([key,title,code])=>groupPosition(snapshot,telemetry,key,title,code,group.kind))}));}
 function serviceConnections(state){
  const auth=state?.auth||{},digital=state?.digitalVehicle?.connection;
  const carNet=auth.vehicleConnected===true,digitalReady=digital?.connected===true&&digital.requiresReconnect!==true;
  return {carNet,digital:digitalReady,readable:carNet||digitalReady,needsConnection:auth.accountLoggedIn===true&&!carNet&&!digitalReady};
 }
 return Object.freeze({cards,dataCards,body,lock,key,shortTime,operation,syncOutcome,vehicleDetails,measurements,latestSampleTime,cardSampleTime,telemetryField,connectionHint,serviceConnections,positionGroups,isProgress:event=>event?.progress===true});
});
