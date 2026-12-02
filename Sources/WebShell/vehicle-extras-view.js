(function(root,factory){const api=factory();if(typeof module==='object'&&module.exports)module.exports=api;else root.VehicleExtrasView=api;})(typeof globalThis!=='undefined'?globalThis:this,function(){
 'use strict';
 // Labels describe returned fields. Coded statuses deliberately retain their values.
 const names={configMap:'设置项目',configType:'设置项目',configValue:'设置原值',isSupport:'支持标记',showFlag:'展示标记',supported:'是否支持',shown:'是否展示',enabled:'是否开启',taskList:'预约列表',taskId:'预约编号',temp:'温度原值',temperatureCelsius:'设定温度（℃）',hour:'小时',minute:'分钟',weeks:'星期',repeatFlag:'重复标记',stopFlag:'暂停标记',executionTime:'预约执行时间',vipOverStatus:'服务到期标记',model:'车型',series:'车系',authUserCounts:'获授权用车人数',modelImg:'车型图片地址',bigImgUrl:'车辆大图地址',isCopUserCredentialAuditing:'企业用户资料审核标记',isCopVehicleCredentialAuditing:'企业车辆资料审核标记',energyType:'动力类型',role:'车辆角色',beginTime:'服务开始时间',endTime:'服务到期时间',status:'状态',isActivated:'激活标记',isInternet:'互联服务标记',isVehicleCertified:'车辆认证标记',isDefault:'默认车辆',activateDeadline:'激活截止时间',memberStatus:'会员状态',equityExist:'权益标记',property:'车辆属性',vehicleUsage:'车辆用途',serviceResetting:'服务重置标记',activatedStatus:'激活状态',verifyStatus:'认证状态',name:'名称',title:'名称',productName:'服务名称',serviceName:'服务名称',benefitName:'权益名称',cardName:'权益卡名称',description:'说明',desc:'说明',content:'内容',message:'提示',remark:'备注',startTime:'开始时间',endDate:'到期日期',startDate:'开始日期',expireTime:'到期时间',expiryTime:'到期时间',validFrom:'有效期开始',validTo:'有效期结束',validity:'有效期',valid:'有效标记',available:'可用标记',count:'数量',total:'总数',remaining:'剩余数量',used:'已用数量',unit:'单位',type:'类型',code:'编号',state:'状态',licenseState:'服务状态',isExpired:'到期标记',isValid:'有效标记',isActive:'启用标记',isEnabled:'启用标记',price:'价格',amount:'金额',balance:'余额',items:'项目',list:'列表',records:'记录',data:'内容',cards:'权益卡',benefits:'权益',licenses:'服务',products:'产品',services:'服务',details:'详情',vendor:'钥匙提供方',deviceStatus:'钥匙状态',isSimValid:'SIM 有效标记',bindTime:'绑定时间',timeStamp:'位置记录时间',locationLng:'经度',locationLat:'纬度',coordinateValid:'坐标有效',mapAvailable:'可查看地图',navigationAvailable:'可导航',warningName:'提醒名称',warningLevel:'提醒等级',warningTime:'提醒时间',updateTime:'更新时间',updatedAt:'更新时间',createTime:'创建时间',receivedAtUtc:'读取时间'};
 const coded=new Set(['energyType','role','status','memberStatus','property','vehicleUsage','activatedStatus','verifyStatus','type','state','licenseState','deviceStatus','warningLevel']);
 const timed=key=>/(?:Time|Date|At|Deadline)$/.test(key)||['timeStamp','validFrom','validTo','receivedAtUtc'].includes(key);
 function label(key){return Object.hasOwn(names,key)?names[key]:'补充参数 · '+key;}
 function value(key,input){
  if(input===null||input===undefined||input===''||input==='null')return '暂未获取';
  if(typeof input==='boolean')return input?'是':'否';
  if(key==='configType'){const title=({3:'离车提醒',5:'智能闭锁提醒',4:'电动尾门',9:'手动锁车升窗',14:'蓝牙连接开尾门',15:'洗车模式',23:'手动与智能锁车升窗',24:'锁车提示音'})[input];return title?title+'（'+input+'）':'补充设置 '+String(input)+'（含义待确认）';}
  if(timed(key)){
   let ms=null;if(typeof input==='number'&&input>=1e9&&input<1e13)ms=input<1e11?input*1000:input;
   else if(typeof input==='string'&&/^\d{10}(?:\d{3})?$/.test(input))ms=Number(input)*(input.length===10?1000:1);
   else if(typeof input==='string'&&/^\d{4}-\d\d-\d\d(?:T|$)/.test(input))return input.includes('T')?input.replace('T',' '):input;
   if(ms!==null&&Number.isFinite(ms))return new Date(ms).toISOString().replace('T',' ').replace('.000Z',' UTC');
  }
  if(coded.has(key))return '原值 '+String(input)+'（含义待确认）';
  return String(input);
 }
 // Walk every retained leaf, including false, zero, empty arrays and new fields.
 function rows(data){
  const out=[];
  function walk(item,path,key){
   if(item&&typeof item==='object'){
    const entries=Object.entries(item);
    if(!entries.length){out.push({path,title:path.join(' / ')||'记录',value:Array.isArray(item)?'暂无记录':'暂无信息',key});return;}
    for(const [child,v]of entries)walk(v,[...path,Array.isArray(item)?'第 '+(Number(child)+1)+' 项':label(child)],Array.isArray(item)?key:child);
   }else out.push({path,title:path.join(' / ')||'记录',value:value(key,item),key});
  }
  walk(data,[],'');return out;
 }
 function count(data){return data==null?0:rows(data).filter(row=>row.value!=='暂未获取'&&row.value!=='暂无记录'&&row.value!=='暂无信息').length;}
 function summary(record){
  const n=count(record?.data);
  if(record?.cached)return n+' 项已保存 · 更新未成功';
  if(record?.status==='error')return '暂未获取';
  if(!record)return '尚未同步';
  return n?n+' 项信息':'暂无记录';
 }
 return Object.freeze({label,value,rows,count,summary});
});
