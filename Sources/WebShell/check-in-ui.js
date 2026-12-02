(function(root){
 'use strict';
 const today=()=>new Intl.DateTimeFormat('sv-SE',{timeZone:'Asia/Shanghai',year:'numeric',month:'2-digit',day:'2-digit'}).format(new Date());
 function model(record){const data=record?.data||{},sameDay=data.checkedDay===today(),fresh=record?.status==='ok'&&sameDay,signed=sameDay&&data.signedToday===true;return {fresh,signed,balance:record?.status==='ok'&&Number.isSafeInteger(data.availableBeans)&&data.availableBeans>=0?data.availableBeans:null,count:sameDay&&Number.isSafeInteger(data.signCount)&&data.signCount>=0?data.signCount:null,award:signed&&Number.isSafeInteger(data.awardedBeans)&&data.awardedBeans>0?data.awardedBeans:null,pending:record?.submittedDay===today()&&!signed,message:typeof record?.message==='string'?record.message:''};}
 function create({el,icon,page,call,state,idle=()=>true}){
  let pending=null,signature='',preferencePending=null;const attempted=new Set();
  const host=el('section','page subpage checkin-page');host.id='check-in';
  const header=el('header','page-header'),back=el('button','icon-button back-button');back.type='button';back.setAttribute('aria-label','返回我的');back.append(icon('arrow-right'));back.onclick=()=>page('account');
  const heading=el('div');heading.append(el('h1','','签到领 V 豆'),el('p','','每天一点，积攒小欢喜'));header.append(back,heading);
  const hero=el('article','glass checkin-hero'),symbol=el('span','checkin-symbol','V'),eyebrow=el('small','','可用 V 豆'),balance=el('strong','checkin-balance','—'),note=el('p','checkin-balance-note'),balanceCopy=el('div','checkin-balance-copy');balanceCopy.append(eyebrow,balance,note);hero.append(symbol,balanceCopy);
  const card=el('article','glass checkin-card'),status=el('h2'),copy=el('p'),submit=el('button','primary full checkin-submit','今日签到'),feedback=el('p','checkin-feedback');submit.type='button';feedback.setAttribute('role','status');feedback.setAttribute('aria-live','polite');
  const refresh=el('button','outline full checkin-refresh','刷新签到与余额');refresh.type='button';
  const request=action=>{if(pending)return;if(!state().auth?.accountLoggedIn){page('account');return;}pending=call(action,{},null)||null;render();};
  submit.onclick=()=>request('submitCheckIn');refresh.onclick=()=>request('readCheckIn');card.append(status,copy,submit,feedback);
  const automatic=el('article','glass checkin-auto'),autoLabel=el('label'),autoCopy=el('span'),toggle=el('input');toggle.type='checkbox';toggle.setAttribute('role','switch');toggle.setAttribute('aria-label','打开软件自动签到');autoCopy.append(el('b','','打开软件自动签到'),el('small','','每天核对一次，完成后弹窗提醒'));autoLabel.append(autoCopy,toggle);automatic.append(autoLabel);toggle.onchange=()=>{if(preferencePending)return;preferencePending=call('saveCheckInPreference',{autoEnabled:toggle.checked})||null;render();};
  const rules=el('article','glass checkin-rules');rules.append(el('h2','','签到说明'),el('p','','签到奖励以当日活动为准。领取后会重新核对签到状态和余额；V 豆到账可能稍有延迟。'),el('p','','切换账号后显示对应账号的签到与 V 豆，与你当前选择哪辆车无关。'),el('p','','自动签到每天尝试一次。若网络异常或结果待确认，不会反复提交；可在这里刷新核对。'));host.append(header,hero,card,refresh,automatic,rules);root.document.querySelector('main').append(host);
  const entry=el('button','glass checkin-entry'),entryCopy=el('span'),entryTitle=el('b','','签到领 V 豆'),entryDetail=el('small','','查看签到和余额');entry.type='button';entryCopy.append(entryTitle,entryDetail);entry.append(el('span','checkin-entry-symbol','V'),entryCopy,icon('chevron-right'));entry.onclick=open;root.document.querySelector('#account .account-status').after(entry);
  function open(){render();page('check-in');if(!pending)request('readCheckIn');}
  function render(){
   const record=state().checkIn,m=model(record),auth=!!state().auth?.accountLoggedIn,prefs=state().checkInPreferences,key=JSON.stringify([record,pending,auth,prefs,preferencePending,today()]);if(key===signature){maybeAuto();return;}signature=key;
   toggle.checked=prefs?.autoEnabled===true;toggle.disabled=!!preferencePending||!prefs;
   balance.textContent=m.balance===null?'—':m.balance.toLocaleString('zh-CN');note.textContent=m.balance===null?'刷新后查看余额':'可在官方 V 豆商城使用';
   status.textContent=m.signed?'今日已签到':m.pending?'签到结果待确认':m.fresh?'今天还未签到':'查看今日签到状态';
   copy.textContent=(m.count===null?'登录同一上汽大众账号即可领取当天奖励。':'已签到 '+m.count.toLocaleString('zh-CN')+' 天')+(m.award===null?'':' · 本次奖励 '+m.award+' V 豆');
   submit.disabled=!!pending||m.signed||m.pending||!m.fresh||!auth;submit.hidden=m.pending;submit.textContent=pending?'正在核对…':m.signed?'明天再来':'今日签到';
   refresh.disabled=!!pending;refresh.textContent=pending?'正在读取…':m.pending?'核对签到结果':'刷新签到与余额';
   feedback.textContent=m.message;feedback.hidden=!m.message;entryDetail.textContent=pending?'正在核对今日签到…':m.signed?'今日已签到'+(m.balance===null?'':' · '+m.balance.toLocaleString('zh-CN')+' V 豆'):m.balance===null?'查看签到和余额':m.balance.toLocaleString('zh-CN')+' V 豆';maybeAuto();
  }
  function maybeAuto(){const s=state(),key=(s.auth?.phoneLabel||'current')+today();if(pending||preferencePending||!idle()||!s.auth?.accountLoggedIn||s.auth.requiresReauth||s.checkInPreferences?.autoEnabled!==true||s.checkIn?.autoAttemptDay===today()||attempted.has(key))return;attempted.add(key);request('autoCheckIn');}
  function receive(event,progress){if(progress)return;if(event.id===preferencePending){preferencePending=null;signature='';}if(event.id===pending){pending=null;signature='';}}
  return {open,render,receive,maybeAuto};
 }
 const api={create,model};if(typeof module==='object')module.exports=api;root.CheckInUI=api;
})(typeof globalThis!=='undefined'?globalThis:this);
