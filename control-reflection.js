/* Live, room-scoped closing reflection. Uses the same session as the workshop. */
(() => {
'use strict';
const root=document.createElement('main'), launch=document.createElement('div');
root.id='reflection-screen'; root.hidden=true; launch.id='reflection-launch'; launch.hidden=true;
const launchButton=document.createElement('button');launchButton.textContent='Launch closing reflection';
launch.append(launchButton);app.before(launch);app.after(root);
const style=document.createElement('style');style.textContent=
'#reflection-screen[hidden],#reflection-launch[hidden]{display:none!important}'+
'#reflection-launch{max-width:1050px;margin:20px auto 0;padding:0 20px;display:flex;justify-content:flex-end}'+
'#reflection-screen{width:100%;max-width:1100px;margin:auto;padding:20px 16px 48px}'+
'#reflection-screen h1{font-size:clamp(28px,5vw,54px);line-height:1.1;margin:6px 0 12px}'+
'#reflection-screen h2{font-size:clamp(22px,3.4vw,37px);line-height:1.25;margin:4px 0 12px}'+
'#reflection-screen h3{font-size:clamp(19px,2.7vw,26px);margin:0 0 9px;line-height:1.35}'+
'.rf-cn{font-size:.88em;color:var(--gold);margin:0 0 16px;line-height:1.5}'+
'.rf-top{display:flex;justify-content:space-between;align-items:center;gap:10px;margin-bottom:16px}'+
'.rf-question{border-top:1px solid var(--line);padding:22px 0;margin:0}.rf-question:first-of-type{border-top:0}'+
'.rf-scale{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:7px;margin:12px 0 3px}'+
'.rf-scale label{cursor:pointer;margin:0;display:block;position:relative}.rf-scale input{position:absolute;opacity:0;inset:0;width:100%;height:100%;margin:0;cursor:pointer}'+
'.rf-scale span{display:grid;place-items:center;border:1px solid var(--line);border-radius:12px;background:#101c2e;height:60px;font-size:24px;font-weight:800;color:var(--ink)}'+
'.rf-scale input:checked+span{border-color:var(--mint);background:var(--mint);color:#10251f}.rf-scale input:focus-visible+span{outline:3px solid var(--gold);outline-offset:3px}'+
'.rf-endpoints{display:flex;justify-content:space-between;color:var(--muted);font-size:12px;gap:12px;font-weight:700}.rf-endpoints span:last-child{text-align:right}'+
'.rf-field{width:100%;min-height:92px;background:#101a2a;color:var(--ink);border:1px solid var(--line);border-radius:12px;padding:12px;font:inherit;resize:vertical;display:block}.rf-field:focus{outline:2px solid var(--mint)}'+
'.rf-buttonrow{display:flex;gap:9px;flex-wrap:wrap;align-items:center;justify-content:center;margin-top:18px}'+
'.rf-results-nav{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:7px;margin:12px 0 20px}.rf-results-nav button{padding:10px 6px;min-height:48px}.rf-results-nav .selected{background:var(--mint);color:#10251f}'+
'.rf-bars{display:grid;gap:10px;margin:24px 0}.rf-bar{display:grid;grid-template-columns:24px minmax(0,1fr) 64px;align-items:center;gap:12px;font-weight:700}.rf-track{background:#0c1524;border:1px solid var(--line);height:28px;border-radius:6px;overflow:hidden}.rf-track i{display:block;height:100%;background:linear-gradient(90deg,#a797ff,#63f4c1);border-radius:4px}'+
'.rf-cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr));gap:12px;margin-top:20px}.rf-answer{padding:18px;background:#101b2c;border:1px solid var(--line);border-radius:13px;font-size:clamp(17px,2.3vw,26px);white-space:pre-wrap;overflow-wrap:anywhere;line-height:1.4;min-height:68px}'+
'.rf-count{font-size:clamp(40px,8vw,84px);font-weight:900;line-height:1;color:var(--mint)}.rf-error{color:#ffb2a7;min-height:1em;margin:10px 0}.rf-small{color:var(--muted);font-size:13px;line-height:1.4}.rf-privacy{background:#101a2a;border-radius:10px;padding:12px 14px;color:var(--muted);font-size:13px}'+
'@media(max-width:600px){#reflection-screen{padding:12px 10px 40px}.rf-scale span{height:54px}.rf-question{padding:17px 0}.rf-top{margin-bottom:8px}}';
document.head.append(style);
const q=[
 {title:"Am I technology’s master, or its slave?",cn:"我现在是科技的主人，还是它的奴隶？"},
 {title:"In Christ, we have freedom — even in our digital lives. What are your thoughts?",cn:"在基督里我们得着自由，在数字世界里也是如此。你有什么想法？"},
 {title:"I will try to glorify Christ in the way I use my phone. What is one step I can take?",cn:"我愿意努力在使用手机的方式上荣耀基督。我可以采取什么实际行动？"}
];
let info=null, signature='', context='', pending=false, active=false, tab=0,page=0;
function showError(message){const node=document.getElementById('rf-error');if(node)node.textContent=message||'';else if(message)alert(message);}
function escRf(value){return String(value??'').replace(/[&<>"']/g,x=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));}
function b(label,action,cls='secondary',disabled=false){return '<button type="button" class="'+cls+'" data-rf="'+action+'"'+(disabled?' disabled':'')+'>'+label+'</button>'}
function heading(title,cn){return '<h1>'+title+'</h1><div class="rf-cn">'+cn+'</div>'}
function question(i){return '<h3>'+ (i+1)+'. '+q[i].title+'</h3><div class="rf-cn">'+q[i].cn+'</div>'}
function playerForm(){return '<section class="panel">'+heading('Closing reflection','结束反思')+
 '<p class="rf-privacy">Your answers will be shown without your name. Please answer honestly, avoid names or identifying details, and skip any question you prefer not to answer.<br>答案将匿名展示。请勿填写姓名或个人身份资料；你可以跳过任何问题。</p>'+
 '<form id="rf-form"><div class="rf-question">'+question(0)+'<div class="rf-scale" role="radiogroup" aria-label="Technology control, 1 to 5">'+[1,2,3,4,5].map(i=>'<label><input type="radio" name="rating" value="'+i+'"><span>'+i+'</span></label>').join('')+'</div><div class="rf-endpoints"><span>1 · Slave / 奴隶</span><span>5 · Master / 主人</span></div></div>'+
 '<div class="rf-question">'+question(1)+'<p class="rf-small">Colossians 1:13–14 / 歌罗西书 1:13–14 — rescued from the dominion of darkness; redeemed in Christ.</p><textarea class="rf-field" name="thought" maxlength="500" aria-label="Your thoughts" placeholder="Your thoughts… / 你的想法…"></textarea></div>'+
 '<div class="rf-question">'+question(2)+'<textarea class="rf-field" name="step" maxlength="500" aria-label="One practical step" placeholder="One practical step… / 一个实际行动…"></textarea></div>'+
 '<button class="full" type="submit" id="rf-submit">Submit anonymously / 匿名提交</button><div class="rf-error" id="rf-error" role="alert"></div></form></section>'}
function responseCards(items){const per=6,pages=Math.max(1,Math.ceil(items.length/per));page=Math.min(page,pages-1);return (items.length?'<p class="rf-small">'+items.length+' anonymous responses · Page '+(page+1)+' / '+pages+'</p><div class="rf-cards">'+items.slice(page*per,page*per+per).map(t=>'<div class="rf-answer">'+escRf(t)+'</div>').join('')+'</div>':'<p class="muted">No written responses.</p>')+(pages>1?'<div class="rf-buttonrow">'+b('Previous','previous','secondary',page===0)+b('Next responses','more','secondary',page===pages-1)+'</div>':'')}
function chart(ratings){const total=ratings.reduce((a,x)=>a+Number(x),0);return '<div class="rf-endpoints"><span>1 · Slave / 奴隶</span><span>5 · Master / 主人</span></div><div class="rf-bars">'+ratings.map((n,i)=>'<div class="rf-bar"><span>'+(i+1)+'</span><div class="rf-track"><i style="width:'+(total?100*n/total:0)+'%"></i></div><span>'+n+' · '+(total?Math.round(100*n/total):0)+'%</span></div>').join('')+'</div><p class="rf-small">'+total+' ratings submitted; skipped answers are excluded.</p>'}
function hostScreen(){
 if(info.phase==='open')return '<section class="panel center">'+heading('Closing reflection','结束反思')+'<p class="lead" style="margin:0 auto 28px">Three short questions are now on everyone’s phone.</p><div class="rf-count">'+info.received+' / '+info.count+'</div><p class="muted">submitted / 已提交</p><div class="progress"><i style="width:'+(info.count?100*info.received/info.count:0)+'%"></i></div><p class="rf-small">Answers will remain hidden until you reveal them.</p><div class="rf-buttonrow">'+b('Close &amp; reveal anonymous results','reveal','full')+'</div><div class="rf-error" id="rf-error" role="alert"></div></section>';
 let ratings=info.ratings||[0,0,0,0,0];let items=tab===1?info.thoughts||[]:info.steps||[];
 return '<section class="panel">'+heading('Anonymous reflections','匿名反思')+'<p class="rf-small">'+info.received+' / '+info.count+' submitted · No names attached.</p><div class="rf-results-nav">'+['1 · Control','2 · Freedom','3 · Commitment'].map((x,i)=>b(x,'tab'+i,tab===i?'selected':'secondary')).join('')+'</div>'+question(tab)+(tab===0?chart(ratings):responseCards(items))+'<div class="rf-buttonrow">'+(tab<2?b('Next question →','tab'+(tab+1),'full'):b('Back to game results','back','secondary'))+'</div><div class="rf-error" id="rf-error" role="alert"></div></section>';
}
function paint(force=false){
 const canLaunch=st&&['results','lobby'].includes(st.phase)&&(mode==='host'||(mode==='player'&&info&&info.phase!=='waiting'));
 launch.hidden=!canLaunch||active;launchButton.textContent=mode==='player'?'Open reflection questions':info&&info.phase!=='waiting'?'View closing reflection':'Launch closing reflection';
 if(!active||!info||info.phase==='waiting'){root.hidden=true;app.hidden=false;return;}
 root.hidden=false;app.hidden=true;const sig=JSON.stringify([mode,info,tab,page]);
 if(!force&&sig===signature)return;signature=sig;
 root.innerHTML='<div class="rf-top"><span class="tag">Reflection · '+escRf(room)+'</span>'+(mode==='host'?b('Back to game','back','quiet'):'')+'</div>'+
 (mode==='host'?hostScreen():info.phase==='closed'||info.submitted?'<section class="panel center"><div class="rf-count">✓</div>'+heading(info.submitted?'Thank you.':'Reflection complete.','谢谢你。')+'<p class="lead" style="margin:auto">'+(info.submitted?'Your answers have been submitted anonymously.':'Submissions are closed.')+'</p><p class="muted">Look at the projector.</p></section>':playerForm());
}
async function rpc(action,data={}){
 const res=await fetch(cfg.url+'/rest/v1/rpc/control_reflection',{method:'POST',headers:{apikey:cfg.key,...(cfg.key.split('.').length===3?{Authorization:'Bearer '+cfg.key}:{}),'Content-Type':'application/json'},body:JSON.stringify({p_action:action,p_room:room,p_token:token,p_data:data})});
 const j=await res.json();if(!res.ok)throw Error(j.message||'Connection failed');return j;
}
function syncContext(){const key=st&&room&&token?mode+':'+room+':'+token:'';if(key!==context){context=key;info=null;signature='';active=false;tab=0;page=0;paint(true)}return key}
async function update(action='state',data={}){
 const key=syncContext();if(!key)return;
 if(pending){if(action!=='state'){await new Promise(resolve=>setTimeout(resolve,150));if(key===syncContext())return update(action,data);}return;}
 pending=true;
 try{const j=await rpc(action,data);if(key!==syncContext())return;info=j;
  if(mode==='player'&&j.phase!=='waiting')active=true;
  if(mode==='host'&&action==='open'){active=true;tab=0;page=0;}
  if(mode==='host'&&action==='reveal'){active=true;tab=0;page=0;}
  paint();
 }catch(e){if(action!=='state')showError(e.message);}
 finally{pending=false;const submit=document.getElementById('rf-submit');if(submit)submit.disabled=false;launchButton.disabled=false;}
}
launchButton.addEventListener('click',()=>{if(info&&info.phase!=='waiting'){active=true;paint(true);window.scrollTo(0,0);return;}if(mode!=='host')return;launchButton.disabled=true;update('open').then(()=>{if(active)window.scrollTo(0,0)});});
root.addEventListener('submit',e=>{if(e.target.id!=='rf-form')return;e.preventDefault();const data=new FormData(e.target);const submit=document.getElementById('rf-submit');submit.disabled=true;showError('');update('submit',{rating:data.get('rating')||'',thought:data.get('thought')||'',step:data.get('step')||''}).then(()=>{if(info?.submitted)window.scrollTo(0,0)});});
root.addEventListener('click',e=>{const button=e.target.closest('[data-rf]');if(!button||button.disabled)return;const action=button.dataset.rf;if(action==='back'){active=false;paint(true);window.scrollTo(0,0);return;}if(action==='reveal'){if(info.received<info.count&&!confirm('Close submissions and reveal the anonymous results now?'))return;update('reveal');return;}if(action.startsWith('tab')){tab=Number(action.slice(3));page=0;paint(true);window.scrollTo(0,0);return;}if(action==='previous'||action==='more'){page+=action==='more'?1:-1;paint(true);}});
setInterval(()=>{if(!syncContext())return;paint();if(['lobby','results'].includes(st.phase))update();},1200);
syncContext();paint();
})();
