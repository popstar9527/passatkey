(function(root){
 'use strict';
 const titles={trips:'行程记录',health:'健康报告',maintenance:'维修保养',manual:'保养手册',recentReservation:'当前预约'};
 const number=value=>typeof value==='number'&&Number.isFinite(value)&&value>=0?value.toLocaleString('zh-CN',{maximumFractionDigits:1}):'—';
 const when=value=>{if(!value)return '时间未提供';const time=Date.parse(value);return Number.isFinite(time)?new Date(time).toLocaleString('zh-CN',{hour12:false}):String(value);};
 const duration=value=>typeof value==='number'&&Number.isFinite(value)&&value>=0?(value>=60?`${Math.floor(value/60)} 小时 ${value%60} 分钟`:`${value} 分钟`):'—';
 const known=value=>typeof value==='number'&&Number.isFinite(value)&&value>=0;
 const maintenanceOperation=value=>{const text=typeof value==='string'?value.trim():'';return ({'换':'更换','检':'检查','洁':'清洁'})[text]||(/^[A-Za-z0-9_.-]+$/.test(text)?'操作说明待核对':text||'操作说明暂未提供');};
 const tripKey=(trip,index)=>typeof trip.tripId==='string'&&trip.tripId?trip.tripId:String(trip.tripTimestampUtc||'unknown')+'|'+index;
 function chartModel(trips,limit=20){
  const points=trips.slice(0,limit).map((trip,index)=>({trip,index,key:tripKey(trip,index),distance:known(trip.mileageKm)?trip.mileageKm:null})).reverse();
  const largest=points.reduce((n,p)=>p.distance===null?n:Math.max(n,p.distance),0),power=10**Math.floor(Math.log10(largest||1)),scaled=largest/power;
  const ceiling=largest===0?1:(scaled<=1?1:scaled<=2?2:scaled<=5?5:10)*power;
  return {points,ceiling,ticks:Array.from({length:5},(_,i)=>ceiling*(4-i)/4)};
 }
 const day=value=>{const stamp=Date.parse(value);return Number.isFinite(stamp)?new Date(stamp).toLocaleDateString('zh-CN',{month:'2-digit',day:'2-digit'}):'日期未提供';};
 const healthCategories=[['ENGINE','发动机'],['BRAKE','制动系统'],['TIRE','轮胎'],['LIGHTING','车灯']];
 function healthModel(data){
  const display=data?.display,unknown=()=>({state:'unknown',count:null,summary:'历史报告提醒暂无法核对',categories:healthCategories.map(([id,title])=>({id,title,count:null,state:'unknown',items:[]}))});
  if(!display||display.source!=='historicalVehicleHealthReport'||display.verified!==true||!Array.isArray(display.categories)||display.categories.length!==4||!['noWarnings','warnings'].includes(display.summaryState))return unknown();
  const counts=value=>Number.isSafeInteger(value)&&value>=0&&value<=256,groups=new Map();
  for(const category of display.categories){
   if(!category||!healthCategories.some(([id])=>id===category.id)||groups.has(category.id)||!counts(category.count)||!Array.isArray(category.items)||category.items.length!==category.count||category.state!==(category.count===0?'noWarnings':'warnings'))return unknown();
   for(const item of category.items)if(!item||typeof item.title!=='string'||!item.title.trim()||item.title.trim().length>200)return unknown();
   groups.set(category.id,category);
  }
  const total=display.categories.reduce((sum,category)=>sum+category.count,0);
  if(!counts(display.warningCount)||display.warningCount!==total||display.summaryState!==(total===0?'noWarnings':'warnings'))return unknown();
  return {state:display.summaryState,count:total,summary:total===0?'以下四项暂无异常提醒':'以下四项有 '+total+' 条提醒',categories:healthCategories.map(([id,title])=>{const group=groups.get(id);return {id,title,count:group.count,state:group.state,items:group.items.map(item=>({title:item.title.trim()}))};})};
 }
 function create({el,icon,page,call,state}){
  let section='trips',type='shortTerm',pendingId=null,limit=20,lastError='',maintenanceHasPlan=false;
  const selected={shortTerm:null,cyclic:null},scrollPosition={shortTerm:null,cyclic:null};
  const manualExpanded=new Set(),manualRows=new Map();
  let chartViewport=null,restoreChartLayout=null,healthMore=null,healthMoreExpanded=false,maintenanceMore=null,maintenanceExpanded=false;
  const document=root.document,host=el('section','page subpage records-page');host.id='vehicle-records';
  const header=el('header','page-header'),back=el('button','icon-button back-button');back.type='button';back.setAttribute('aria-label','返回服务');back.append(icon('arrow-right'));back.onclick=()=>['manual','recentReservation'].includes(section)?open('maintenance'):page('services');
  const heading=el('div'),title=el('h1'),sub=el('p');heading.append(title,sub);header.append(back,heading);host.append(header);
  const tabs=el('div','records-tabs'),body=el('div','records-body'),refresh=el('button','outline full records-refresh','刷新记录');refresh.type='button';refresh.onclick=fetch;
  const feedback=el('p','records-feedback');feedback.setAttribute('role','status');feedback.setAttribute('aria-live','polite');host.append(tabs,body,refresh,feedback);document.querySelector('main').append(host);
  const mileageForm=el('form','glass records-mileage-form'),mileageLabel=el('label','','按仪表里程查询'),mileageInput=el('input','records-mileage-input'),mileageSubmit=el('button','primary','查询保养建议'),mileageError=el('p','records-mileage-error');
  mileageInput.id='maintenance-instrument-mileage';mileageInput.type='text';mileageInput.inputMode='numeric';mileageInput.maxLength=6;mileageInput.autocomplete='off';mileageInput.placeholder='填写仪表上的当前里程（公里）';mileageInput.setAttribute('aria-describedby','maintenance-mileage-help maintenance-mileage-error');mileageLabel.setAttribute('for',mileageInput.id);mileageSubmit.type='submit';mileageError.id='maintenance-mileage-error';mileageError.setAttribute('role','status');mileageError.hidden=true;
  const mileageHelp=el('p','records-mileage-help','仅用于查询保养建议，不会修改车辆里程。');mileageHelp.id='maintenance-mileage-help';
  mileageForm.append(mileageLabel,mileageInput,mileageHelp,mileageSubmit,mileageError);
  // Keep the complete query action above the fixed navigation while entering mileage.
  function revealMileageQuery(){
   if(document.activeElement!==mileageInput||!host.classList?.contains('active'))return;
   const viewport=root.visualViewport,bottom=(viewport?viewport.offsetTop+viewport.height:root.innerHeight)-118;
   const bounds=mileageForm.getBoundingClientRect();
   if(bounds.bottom>bottom)root.scrollBy({top:bounds.bottom-bottom,behavior:'instant'});
  }
  mileageInput.onfocus=()=>{if(typeof root.requestAnimationFrame==='function')root.requestAnimationFrame(revealMileageQuery);};
  root.visualViewport?.addEventListener('resize',revealMileageQuery);
  mileageForm.onsubmit=event=>{event?.preventDefault();if(pendingId)return;const value=String(mileageInput.value||'').trim();if(!/^[0-9]{1,6}$/.test(value)){mileageError.textContent='请输入 0 至 999999 的整数里程。';mileageError.hidden=false;mileageInput.setAttribute('aria-invalid','true');return;}mileageError.hidden=true;mileageInput.setAttribute('aria-invalid','false');fetch(undefined,Number(value));};
  const key=()=>section==='trips'?type:section;
  const record=()=>state().vehicleRecords?.[key()];
  function fetch(rangeStart,instrumentMileage){if(pendingId)return;if(!(state().auth?.vehicleConnected||state().auth?.accountLoggedIn)){page('account');return;}lastError='';const params={section,tripType:type};if(section==='manual'){const start=Number.isSafeInteger(rangeStart)?rangeStart:record()?.data?.requestedRangeStart;if(Number.isSafeInteger(start)&&start>=0&&start<=1000000)params.rangeStart=start;}if(section==='maintenance'&&Number.isSafeInteger(instrumentMileage)&&instrumentMileage>=0&&instrumentMileage<=999999)params.currentMileage=instrumentMileage;pendingId=call('vehicleRecords',params,refresh)||null;render();}
  function open(which){if(!titles[which])return;if(which==='maintenance'&&section!==which){mileageInput.value='';mileageError.hidden=true;mileageInput.setAttribute('aria-invalid','false');}section=which;limit=20;lastError='';render();page('vehicle-records');restoreChartLayout?.();if(!record())fetch();}
  function metric(parent,label,value,unit=''){const node=el('div','records-metric');node.append(el('span','',label));const n=el('b','',value);if(unit)n.append(el('small','',unit));node.append(n);parent.append(node);}
  function empty(message,copy){const card=el('article','glass records-empty');card.append(icon(section==='trips'?'clock':section==='health'?'heart-rate-monitor':'settings'),el('h2','',message),el('p','',copy));body.append(card);}
  function renderTrips(data){
   const trips=Array.isArray(data.trips)?data.trips:[];
   if(!trips.length){empty('暂无行程记录','车辆产生新行程后，稍后回来刷新。');return;}
   const model=chartModel(trips,limit);let chosen=model.points.find(p=>p.key===selected[type]);
   if(!chosen){chosen=model.points[model.points.length-1];selected[type]=chosen.key;scrollPosition[type]=null;}
   const card=el('article','glass records-chart-card'),top=el('div','records-chart-heading'),copy=el('div');copy.append(el('h2','','行程里程'),el('p','','点击柱形，查看这次行程'));top.append(copy,el('span','records-chart-unit','公里'));card.append(top);
   const chart=el('div','records-chart'),axis=el('div','records-chart-axis');axis.setAttribute('aria-hidden','true');model.ticks.forEach(t=>axis.append(el('span','',number(t))));
   const viewport=el('div','records-chart-viewport');viewport.setAttribute('role','group');viewport.setAttribute('aria-label','行程里程图，可左右滑动并选择记录');viewport.tabIndex=0;
   const plot=el('div','records-chart-plot');plot.style.minWidth=Math.max(1,model.points.length)*44+'px';plot.style.gridTemplateColumns='repeat('+model.points.length+', minmax(44px, 1fr))';
   for(const point of model.points){
    const active=point.key===chosen.key,button=el('button','records-chart-column'+(active?' is-selected':'')+(point.distance===null?' is-unknown':point.distance===0?' is-zero':''));button.type='button';button.setAttribute('aria-pressed',String(active));button.setAttribute('aria-label',when(point.trip.tripTimestampUtc)+'，行驶里程'+(point.distance===null?'未提供':number(point.distance)+'公里'));button.title=when(point.trip.tripTimestampUtc);
    const rail=el('span','records-bar-rail'),fill=el('span','records-bar-fill'),value=el('span','records-bar-value',point.distance===null?'—':number(point.distance));fill.style.height=point.distance===null?'0':point.distance/model.ceiling*100+'%';value.style.bottom=point.distance===null?'18px':'calc('+point.distance/model.ceiling*100+'% + 4px)';rail.append(fill,value);button.append(rail,el('span','records-bar-date',day(point.trip.tripTimestampUtc)));
    button.onclick=()=>{selected[type]=point.key;scrollPosition[type]=viewport.scrollLeft;render();};plot.append(button);
   }
   viewport.append(plot);chart.append(axis,viewport);card.append(chart,el('p','records-chart-caption','已显示 '+model.points.length+' / '+trips.length+' 条记录 · 左右滑动查看更多'));body.append(card);
   const viewType=type;let restoring=true;chartViewport=viewport;
   const restore=()=>{
    if(chartViewport!==viewport||section!=='trips'||type!==viewType||viewport.clientWidth<=0)return;
    const desired=scrollPosition[viewType];viewport.scrollLeft=desired===null?Math.max(0,viewport.scrollWidth-viewport.clientWidth):desired;restoring=false;
   };
   viewport.onscroll=()=>{if(!restoring&&chartViewport===viewport&&type===viewType&&viewport.clientWidth>0)scrollPosition[viewType]=viewport.scrollLeft;};
   restoreChartLayout=()=>{restore();if(typeof root.requestAnimationFrame==='function')root.requestAnimationFrame(restore);};
   restoreChartLayout();
   const trip=chosen.trip,details=el('article','glass records-trip records-selected-trip'),head=el('div','section-heading');head.append(el('h2','','所选行程'),el('small','',when(trip.tripTimestampUtc)));details.append(head);details.setAttribute('aria-live','polite');details.setAttribute('aria-atomic','true');
   const values=el('div','records-metrics');metric(values,'行驶里程',number(trip.mileageKm),'公里');metric(values,'平均油耗',data.scalingVerified===true?number(trip.averageFuelConsumptionLPer100Km):'—','L/100km');metric(values,'行驶时长',duration(trip.travelTimeMinutes));metric(values,'平均车速',number(trip.averageSpeedKmh),'km/h');details.append(values);body.append(details);
   if(trips.length>limit){const more=el('button','outline full','查看更多记录');more.type='button';more.onclick=()=>{limit+=20;render();};body.append(more);}
  }
  function renderHealth(data){
   const model=healthModel(data),card=el('article','glass records-health records-health-overview is-'+model.state),top=el('div','records-health-heading'),heading=el('div');heading.append(el('span','records-health-eyebrow','历史记录'),el('h2','','历史健康报告'));top.append(icon('heart-rate-monitor','records-hero-icon'),heading);card.append(top);
   card.append(el('p','record-age',data.reportDateRaw?'报告日期 '+when(data.reportDateRaw):'报告日期暂未提供'));body.append(card);
   const summary=el('article','glass records-health-status is-'+model.state);summary.setAttribute('role','status');summary.append(icon(model.state==='noWarnings'?'circle-check':'alert-circle'),el('p','records-health-summary',model.summary));body.append(summary);
   const groups=el('div','records-health-groups');groups.setAttribute('role','group');groups.setAttribute('aria-label','历史报告四类提醒详情');
   for(const category of model.categories){
    const group=el('article','glass records-health-group is-'+category.state),head=el('div','records-health-group-heading'),count=el('b','records-health-count',category.count===null?'—':String(category.count));group.setAttribute('data-health-category',category.id);count.setAttribute('aria-label',category.title+'，'+(category.count===null?'历史提醒暂无法核对':'历史提醒 '+category.count+' 条'));count.append(el('small','','条'));head.append(icon({ENGINE:'engine',BRAKE:'alert-circle',TIRE:'gauge',LIGHTING:'bulb'}[category.id]),el('h3','',category.title),count);group.append(head);
    if(category.items.length){const list=el('ul','records-health-items');for(const item of category.items)list.append(el('li','',item.title));group.append(list);}
    else group.append(el('p','records-health-group-empty',category.state==='unknown'?'报告提醒暂无法核对':'暂无异常提醒'));
    groups.append(group);
   }
   body.append(groups);
   body.append(el('p','records-health-delay','健康报告更新存在延迟，请同时留意车内仪表提示。'),el('p','records-health-history-note','仅反映所选历史报告，不代表车辆当前状态。'));
   const more=el('details','glass records-health-more');healthMore=more;more.open=healthMoreExpanded;more.ontoggle=()=>{if(healthMore===more)healthMoreExpanded=more.open;};more.append(el('summary','','报告详情'));const values=el('div','records-metrics');metric(values,'异常提醒',model.count===null?'—':String(model.count),'条');metric(values,'报告里程',number(data.mileageKm),'公里');more.append(values);body.append(more);
  }
  function renderMaintenance(data){
   const content=Array.isArray(data.content)?data.content:[];
   if(data.queryBasis==='userInstrumentMileage'&&Number.isSafeInteger(data.requestedMileageKm)&&data.requestedMileageKm>=0&&data.requestedMileageKm<=999999)body.append(el('p','records-notice','按你填写的 '+number(data.requestedMileageKm)+' 公里查询，仅用于保养建议。'));
   if(!known(data.nextDay)&&!known(data.nextMileage)&&!data.name&&!data.recommend&&!content.length){empty('暂无保养计划','稍后刷新，或在上汽大众中查看保养建议。');return;}
   const intervals=[['时间',data.nextDay,'天'],['里程',data.nextMileage,'公里']].filter(([,value])=>known(value));
   if(intervals.length){const overview=el('article','records-maintenance-overview');overview.append(el('h2','','距离下次整车保养（推荐）'));const values=el('div','records-maintenance-countdown');for(const [label,value,unit]of intervals){const metric=el('div'),valueNode=el('b','',number(value));metric.setAttribute('aria-label',label+' '+number(value)+unit);metric.append(valueNode,el('small','',unit));values.append(metric);}overview.append(values);if(intervals.length===1)overview.append(el('p','records-maintenance-interval-note',known(data.nextDay)?'剩余公里数暂未提供':'剩余天数暂未提供'));body.append(overview);}
   else body.append(el('p','records-maintenance-interval-note','保养项目已取得，剩余天数和公里数暂未提供。'));
   maintenanceHasPlan=true;
   const card=el('article','glass records-maintenance-plan'),heading=el('div','records-maintenance-plan-heading'),manual=el('button','records-manual-entry','保养手册');manual.type='button';manual.disabled=!!pendingId;manual.append(icon('chevron-right'));manual.onclick=()=>{if(!pendingId)open('manual');};heading.append(el('h2','','保养计划推荐'),manual);card.append(heading,el('h3','records-maintenance-plan-name',data.name||'当前保养建议'));
   if(data.recommend)card.append(el('p','records-maintenance-copy',data.recommend));
   const replacements=content.filter(item=>maintenanceOperation(item.operate)==='更换'),checks=content.filter(item=>maintenanceOperation(item.operate)==='检查'),others=content.filter(item=>!['更换','检查'].includes(maintenanceOperation(item.operate)));
   const items=(parent,rows,badge)=>{const list=el('div','records-maintenance-items');for(const item of rows){const row=el('div','records-maintenance-item'+((item.name||'').length>18?' is-wide':''));row.setAttribute('aria-label',(item.name||'保养项目')+'，'+maintenanceOperation(item.operate));if(badge)row.append(el('span','records-maintenance-badge',badge));row.append(el('span','',item.name||'保养项目'));if(!badge)row.append(el('small','',maintenanceOperation(item.operate)));list.append(row);}parent.append(list);};
   if(replacements.length){card.append(el('h4','records-maintenance-group-title',replacements.length+'项更换'));items(card,replacements,'换');}
   if(checks.length){const details=el('details','records-maintenance-checks');maintenanceMore=details;details.open=maintenanceExpanded;details.ontoggle=()=>{if(maintenanceMore===details)maintenanceExpanded=details.open;};const summary=el('summary');summary.append(icon('shield-check'),el('span','',checks.length+'项专业检测'),el('b','','查看详情'));details.append(summary);items(details,checks,'检');card.append(details);}
   if(others.length){card.append(el('h4','records-maintenance-group-title','其他保养项目'));items(card,others,null);}
   if(!content.length)card.append(el('p','records-maintenance-copy','项目明细暂未提供。'));
   if(data.norm)card.append(el('p','records-maintenance-norm',data.norm));body.append(card);
  }
  function renderRecentReservation(data){
   if(data?.readOnly!==true||!['notProvided','record','incomplete','noActiveReservation'].includes(data.contentState)){empty('暂时无法显示最近预约','预约资料尚未核对完整，请刷新后重试。');return;}
   if(data.contentState==='noActiveReservation'){if(data.queryScope!=='active'){empty('预约信息需要刷新','请刷新后查看当前预约。');return;}empty('暂无进行中的预约','当前爱车没有待服务或服务中的预约。');return;}
   if(data.contentState==='incomplete'){empty('预约信息暂不完整','暂时无法确认最近一次预约，请稍后刷新，或在上汽大众的维修保养页核对。');return;}
   if(data.contentState==='notProvided'){empty('暂未取得最近预约内容','如需查看全部预约，请在上汽大众的维修保养页查看历史记录。');return;}
   if(data.queryScope!=='active'){empty('预约信息需要刷新','旧版记录尚未核对，请刷新后查看当前预约。');return;}
   const record=data.record,valid=value=>value===null||typeof value==='string'&&value.length<=2048;
   if(!record||!['itemName','date','period','remark','faultDesc'].every(key=>valid(record[key]))||![record.itemName,record.date,record.period].some(value=>typeof value==='string'&&value.trim())){empty('暂时无法显示最近预约','预约资料尚未核对完整，请刷新后重试。');return;}
   const card=el('article','glass records-reservation'),head=el('div','records-reservation-heading');head.append(icon('clock'),el('h2','',record.itemName||'服务预约'));card.append(head);
   const fields=el('dl','records-reservation-fields');
   for(const [label,value]of [['预约日期',record.date],['预约时段',record.period],['预约状态','待核对'],['问题描述',record.faultDesc],['预约备注',record.remark]]){
    if(!value&&['问题描述','预约备注'].includes(label))continue;
    const row=el('div');row.append(el('dt','',label),el('dd','',value||'暂未提供'));fields.append(row);
   }
   card.append(fields);body.append(card,el('p','records-notice','这里只展示当前进行中的预约，不包含完整历史记录。'));
  }
  function renderManual(data){
   const value=v=>v===null||typeof v==='string'&&v.length<=2048;
   const plans=data?.plans,total=data?.totalCount;
   const valid=data?.readOnly===true&&Array.isArray(plans)&&plans.length<=256&&(total===null||Number.isSafeInteger(total)&&total>=plans.length)&&plans.every(plan=>plan&&['name','norm','recommend'].every(k=>value(plan[k]))&&(plan.content===null||Array.isArray(plan.content)&&plan.content.length<=128&&plan.content.every(item=>item&&value(item.name)&&value(item.operate))));
   if(!valid){empty('暂时无法显示保养手册','保养项目尚未读取完整，请刷新后重试。');return;}
   if(!plans.length){empty(total===0?'暂无保养项目':'暂未读到保养项目',total===0?'车辆服务暂未提供保养项目。':'请刷新后重试。');return;}
   const start=data.requestedRangeStart,ranged=Number.isSafeInteger(start)&&start>=0&&start===data.startIndex&&data.requestedRangeCount===10&&plans.length<=10&&(total===null||start+plans.length<=total);
   const header=el('article','glass records-manual-heading');header.append(icon('settings','records-hero-icon'),el('h2','','保养周期与项目'),el('p','',ranged&&total!==null?'第 '+(start+1)+(plans.length===1?'':'–'+(start+plans.length))+' 项 · 共 '+total+' 项':total===null?'已读取 '+plans.length+' 个保养计划':'已读取 '+plans.length+' / '+total+' 个保养计划'));
   if(data.partial===true&&!ranged){const more=el('button','outline full records-manual-more','从首个周期查看');more.type='button';more.disabled=!!pendingId;more.onclick=()=>fetch(0);header.append(more);}
   if(ranged&&total!==null){const pager=el('div','records-manual-pager');for(const [label,next,disabled]of [['上一组',Math.max(0,start-10),start===0],['下一组',start+plans.length,start+plans.length>=total]]){const button=el('button','outline',label);button.type='button';button.disabled=!!pendingId||disabled;button.onclick=()=>{if(!button.disabled)fetch(next);};pager.append(button);}header.append(pager);}body.append(header);
   for(const [index,plan]of plans.entries()){
    const card=el('details','glass records-plan-items records-manual-plan'),summary=el('summary'),rowKey=JSON.stringify([data.startIndex,index,plan.name]);manualRows.set(rowKey,card);card.open=manualExpanded.has(rowKey);card.ontoggle=()=>{if(manualRows.get(rowKey)!==card)return;if(card.open)manualExpanded.add(rowKey);else manualExpanded.delete(rowKey);};summary.append(el('span','records-manual-index',String((Number.isSafeInteger(data.startIndex)?data.startIndex:0)+index+1).padStart(2,'0')),el('span','',plan.name?.trim()||'保养计划 '+(index+1)),icon('chevron-right','records-manual-chevron'));card.append(summary);
    const content=el('div','records-manual-content');if(plan.recommend?.trim())content.append(el('p','records-plan-name',plan.recommend));if(plan.norm?.trim())content.append(el('p','record-age',plan.norm));
    if(plan.content===null)content.append(el('p','record-age','项目明细暂未提供。'));
    else if(!plan.content.length)content.append(el('p','record-age','此周期暂无项目明细。'));
    else for(const item of plan.content){const row=el('div','detail-row');row.append(el('span','',item.name?.trim()||'保养项目'),el('b','',maintenanceOperation(item.operate)));content.append(row);}
    card.append(content);body.append(card);
   }
  }
  function render(){
   if(healthMore)healthMoreExpanded=healthMore.open;healthMore=null;host.setAttribute('data-record-section',section);
   if(maintenanceMore)maintenanceExpanded=maintenanceMore.open;maintenanceMore=null;
   maintenanceHasPlan=false;
   for(const [key,row] of manualRows){if(row.open)manualExpanded.add(key);else manualExpanded.delete(key);}
   chartViewport=null;restoreChartLayout=null;manualRows.clear();
   title.textContent=titles[section];back.setAttribute('aria-label',['manual','recentReservation'].includes(section)?'返回保养计划':'返回服务');sub.textContent=section==='trips'?'每一程，都有记录':section==='health'?'查看车辆上次健康报告':section==='manual'?'查看各个保养周期的项目':section==='recentReservation'?'查看当前爱车的服务预约':'为下一程做好准备';tabs.replaceChildren();body.replaceChildren();
   if(section==='trips'){tabs.setAttribute('aria-label','行程类型');for(const [value,label] of [['shortTerm','自启动后'],['cyclic','自上次加油起']]){const tab=el('button',value===type?'chosen':'',label);tab.type='button';tab.disabled=!!pendingId;tab.setAttribute('aria-pressed',String(value===type));tab.onclick=()=>{type=value;limit=20;lastError='';render();if(!record())fetch();};tabs.append(tab);}}
   tabs.hidden=section!=='trips';const r=record(),data=r?.data;refresh.disabled=!!pendingId;refresh.textContent=pendingId?'正在读取…':'刷新记录';host.setAttribute('aria-busy',String(!!pendingId));
   const needsMileage=section==='maintenance'&&!data&&!pendingId&&(r?.code==='RECORDS_BUSINESS_522114'||r?.businessCode==='522114'||r?.message==='请填写仪表上的当前里程，再查询保养建议。');
   if(needsMileage){const intro=el('article','records-maintenance-intro'),symbol=el('span','records-maintenance-symbol');symbol.append(icon('settings'));intro.append(symbol,el('h2','','查看爱车保养建议'),el('p','','填写仪表上的当前里程，查看对应的保养项目。'));body.append(intro);}
   else if(!r){empty(pendingId?'正在读取记录':lastError?'暂时无法读取':'尚未读取记录',pendingId?'请稍候。':lastError||'连接账号后，读取爱车的记录。');}
   else if(r.status==='error'&&!data){empty('暂时无法读取',r.message||'请稍后重试。');}
   else if(data){if(r.cached||lastError)body.append(el('p','records-notice','刷新未成功，显示上次保存的记录。'));if(section==='trips')renderTrips(data);if(section==='health')renderHealth(data);if(section==='maintenance')renderMaintenance(data);if(section==='manual')renderManual(data);if(section==='recentReservation')renderRecentReservation(data);}
   else empty('暂无记录','服务暂未提供这项记录。');
   if(section==='maintenance'){mileageInput.disabled=!!pendingId;mileageSubmit.disabled=!!pendingId;body.append(mileageForm);for(const [destination,label,cls]of [['manual','查看保养手册','records-manual-entry'],['recentReservation','当前预约','records-reservation-entry']]){if(destination==='manual'&&maintenanceHasPlan)continue;const entry=el('button','outline full '+cls,label);entry.type='button';entry.disabled=!!pendingId;entry.onclick=()=>{if(!pendingId)open(destination);};body.append(entry);}}
   feedback.textContent=pendingId?'正在读取服务器记录':needsMileage?'':lastError|| (r?.status==='error'?(r.message||'本次读取未完成'):r?.receivedAtUtc?'读取于 '+when(r.receivedAtUtc):'');
   feedback.hidden=!feedback.textContent;
  }
  function entries(parent){for(const [key,label,copy,ic] of [['trips','行程记录','自启动后与自上次加油起','clock'],['health','健康报告','查看上次车辆报告','heart-rate-monitor'],['maintenance','维修保养','保养计划与服务预约','settings']]){const button=el('button','glass service-entry'),text=el('span');button.type='button';text.append(el('b','',label),el('small','',copy));button.append(icon(ic),text,icon('chevron-right'));button.onclick=()=>open(key);parent.append(button);}}
  function receive(event,progress){if(event.id===pendingId&&!progress){pendingId=null;lastError=event.ok===false?(event.message||'本次读取未完成，请稍后重试。'):'';}}
  return Object.freeze({open,render,entries,receive});
 }
 root.VehicleRecordsUI=Object.freeze({create,number,duration,when,chartModel,tripKey,day,healthModel,maintenanceOperation});
 if(typeof module!=='undefined')module.exports=root.VehicleRecordsUI;
})(typeof globalThis!=='undefined'?globalThis:this);
