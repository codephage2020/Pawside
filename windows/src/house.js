'use strict';
const $ = s => document.querySelector(s);
const all = s => [...document.querySelectorAll(s)];
const pages = [
  ['home','home','草地'], ['pets','paw','伙伴'], ['wardrobe','shirt','衣橱'],
  ['stickers','smile','表情'], ['focus','timer','专注'], ['settings','settings','设置'], ['bridge','sparkles','AI 互联']
];
const toys = [
  ['bubbles','bubbles','吹泡泡','轻晃鼠标吹出泡泡'],
  ['feather','feather','逗猫羽毛','移动鼠标逗一逗伙伴'],
  ['fetch','ball','抛接球','甩动鼠标把球抛出去']
];
const activityIcons = ['tongue','stretch','jump','rotate-ccw','snack','heart'];
const editors = { wardrobe:PawWardrobe, stickers:PawStickers };
let currentPage='home', editPet=0, editorChosen=false;
let toastTimer, tipTimer, tipOwner=null;
let nativeJob=null, ticket=0;
let zoom=1;

function send(message) {
  const host=window.chrome?.webview;
  if (!host) return false;
  // Use a string so WebView2 never adds its own whitespace or escapes.
  host.postMessage(JSON.stringify(message));
  return true;
}
function showToast(message) {
  if (!message) return;
  const el=$('#toast');
  const parent=$('dialog[open]') || document.body;
  if (el.parentNode!==parent) parent.append(el);
  el.textContent=message;
  el.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer=setTimeout(()=>el.classList.remove('show'),2650);
}
function deliverSticker(blob,action) {
  if (!blob || !blob.size || Math.ceil(blob.size/3)*4>22*1024*1024) return Promise.reject(new Error('图片过大，请精简动作后再试'));
  if (nativeJob) return Promise.reject(new Error('有一张图片正在导出，请稍候'));
  if (!window.chrome?.webview) return Promise.reject(new Error('请在爪爪窗口内导出图片'));
  return new Promise((resolve,reject) => {
    const reader=new FileReader();
    nativeJob={ ticket:++ticket, resolve, reject };
    reader.onerror=()=>finishSticker({stickerResult:ticket,status:'invalid'});
    reader.onload=()=>{
      try {
        send({cmd:'sticker', ticket, action, format:blob.type==='image/gif'?'gif':'jpg',
          data:reader.result.slice(reader.result.indexOf(',')+1)});
      } catch { finishSticker({stickerResult:ticket,status:'invalid'}); }
    };
    reader.readAsDataURL(blob);
  });
}
function finishSticker({stickerResult,status}) {
  if (!nativeJob || nativeJob.ticket!==stickerResult) return;
  const job=nativeJob;
  nativeJob=null;
  if (status==='ok' || status==='cancel') return job.resolve(status==='ok');
  const errors={extension:'文件后缀与图片格式不符，请重新选择名称', write:'图片保存失败，请选择可写入的文件夹',
    clipboard:'剪贴板暂时不可用，请重试或另存图片',invalid:'图片生成失败，请重新导出'};
  job.reject(new Error(errors[status] || '导出失败，请重试'));
}

function tool(glyph,label,attr='',size=19,cls='') {
  return `<button class="icon-btn ${cls}" aria-label="${label}" data-tip="${label}" ${attr}>${icon(glyph,size)}</button>`;
}
function relabel(btn,label,glyph) {
  btn.setAttribute('aria-label',label);
  btn.dataset.tip=label;
  if (glyph && glyph!==btn.dataset.glyph) {
    btn.dataset.glyph=glyph;
    btn.innerHTML=icon(glyph);
  }
}
function pressed(button,value) { button.setAttribute('aria-pressed',String(!!value)); }
function avatar(id,full=false) {
  const size=full?406:96;
  return `<canvas aria-hidden="true" class="${full?'portrait':'bust'}" data-avatar="${id}" width="${size}" height="${size}"></canvas>`;
}
function hideTip() {
  clearTimeout(tipTimer);
  $('#tip').hidden=true;
  tipOwner=null;
}
function tipFor(el,input) {
  if (el===tipOwner) return;
  hideTip();
  if (!el || el.disabled) return;
  tipOwner=el;
  tipTimer=setTimeout(()=>{
    if (!el.isConnected || !el.offsetWidth) return;
    const text=el.dataset.tip;
    if (!text) return;
    const tip=$('#tip'), parent=$('dialog[open]') || document.body;
    if (tip.parentNode!==parent) parent.append(tip);
    tip.textContent=text;
    tip.hidden=false;
    const r=el.getBoundingClientRect();
    const w=tip.offsetWidth, h=tip.offsetHeight;
    tip.style.left=Math.max(7, Math.min(innerWidth/zoom-w-7,(r.left+r.width/2)/zoom-w/2))+'px';
    tip.style.top=(r.bottom/zoom+h+12<innerHeight/zoom?r.bottom/zoom+7:r.top/zoom-h-7)+'px';
  }, input==='focus'?120:290);
}
document.addEventListener('pointerover',e=>tipFor(e.target.closest('[data-tip]')));
document.addEventListener('focusin',e=>tipFor(e.target.matches(':focus-visible')?e.target.closest('[data-tip]'):null,'focus'));
document.addEventListener('focusout',hideTip);
document.addEventListener('scroll',hideTip,true);
document.addEventListener('pointerdown',e=>{
  hideTip();
  if (!e.target.closest('#team')) teamMenu(false);
});
window.addEventListener('blur',()=>{hideTip(); teamMenu(false);});
document.addEventListener('pointerout',e=>{if (!e.relatedTarget) hideTip();});
function initTop() {
  all('button[data-ico]').forEach(el=>relabel(el,el.getAttribute('aria-label'),el.dataset.ico));
  $('#nav').innerHTML='<span id="indicator"></span>'+pages.map(([page,glyph,title],i)=>
    tool(glyph,title,`data-page-link="${page}" aria-keyshortcuts="Control+${i+1}"`,22)).join('');
  all('#nav button').forEach((el,i)=>el.dataset.tip+='   Ctrl+'+(i+1));
  $('#quick').innerHTML=tool('speaker','叫声','data-do="sound"')+tool('eye','桌面宠物','data-do="visibility"');
  $('#team-menu').innerHTML=`<div class="line"><b>桌面成员</b><div class="spacer"></div>
    <button class="well" data-mask="7">${icon('users',16)}全队</button></div>`+
    PETS.map(p=>`<div class="line">
    <button class="member" data-mask="${1<<p.id}" data-tip="只让${p.name}上桌面">
      ${avatar(p.id)}<span>${p.name}<small>${p.breed}</small></span></button>
    ${tool('plus','加入桌面',`data-member="${p.id}"`,17,'membership')}</div>`).join('');
  $('#dock').innerHTML=`<div class="glass" role="group" aria-label="场景">
    ${tool('arrow-left-right','换班','data-do="shift"')}
    ${tool('cursor','停靠','data-do="corner"')}
    ${tool('contrast','日夜','data-do="sky"')}</div>
    <div class="glass" role="group" aria-label="互动">
    ${tool('hand','打招呼','data-do="greet"')}
    ${[6,5,1,4,2,3].map(id=>tool(activityIcons[id-1],ACTIVITIES[id-1].title,`data-activity="${id}"`)).join('')}</div>
    <div class="glass" role="group" aria-label="桌面玩具">
    ${toys.map(([key,glyph,title])=>tool(glyph,title,`data-toy="${key}"`)).join('')}</div>`;
  $('#meadow-canvas').addEventListener('click',e=>{
    const canvas=e.currentTarget;
    const rect=canvas.getBoundingClientRect();
    meadow.act=0;
    meadow.firefly={x:(e.clientX-rect.left)*canvas.clientWidth/rect.width,
      y:(e.clientY-rect.top)*canvas.clientHeight/rect.height,born:performance.now()/1000,caughtAt:0};
    wakeStage();
  });
}
function teamMenu(open) {
  const menu=$('#team-menu');
  if (open===!menu.hidden) return;
  menu.hidden=!open;
  $('#team-btn').setAttribute('aria-expanded',String(open));
  if (open) drawAllAvatars();
}
function changeRoster(mask,close=true) {
  if (close) teamMenu(false);
  if (!mask) return showToast('桌面至少留一位伙伴，点右上角的眼睛可以全部隐藏');
  if (mask===appState.rosterMask && !appState.desktopHidden) return;
  send({cmd:'setRosterMask',value:mask});
}
function initPets() {
  $('#pet-tools').innerHTML=`<button data-mask="7">${icon('users',17)}全队</button>`+
    tool('arrow-left-right','换班','data-do="shift"');
  $('#pets').innerHTML=PETS.map(({id,name,breed})=>`<article class="panel pet-card" data-pet="${id}">
    ${tool('plus','加入桌面',`data-member="${id}"`,16,'membership')}
    <button class="full-pet" data-details="${id}" aria-label="查看${name}的动作、叫声和姿势">
      ${avatar(id,true)}<b>${name} ${icon('chevron-right',16)}</b><small>${breed}</small>
    </button>
    <div class="pet-row glass">
      ${tool('monitor','只让'+name+'上桌面',`data-mask="${1<<id}"`)}
      ${tool('shirt','给'+name+'换装',`data-to="wardrobe" data-id="${id}"`)}
      ${tool('smile','做'+name+'的表情',`data-to="stickers" data-id="${id}"`)}
      ${tool('sound','专属叫声',`data-details="${id}" data-tab="voice"`)}
      ${tool('grid','姿势图鉴',`data-details="${id}" data-tab="frames"`)}
    </div></article>`).join('');
}
function renderRoster() {
  const names=rosterTitle(), ids=activePetIds();
  const stack=`<span class="stack">${ids.map(i=>avatar(i)).join('')}</span>`;
  const team=$('#team-btn');
  team.innerHTML=stack+names+icon('down',15);
  team.setAttribute('aria-label','切换桌面成员，当前'+names);
  $('#focus-pet').innerHTML=stack+(ids.length===3?'全队':names)+'陪你专注';
  all('[data-mask]').forEach(b=>pressed(b,+b.dataset.mask===appState.rosterMask));
  all('[data-member]').forEach(b=>{
    const id=+b.dataset.member, active=ids.includes(id), last=active && ids.length===1;
    pressed(b,active);
    relabel(b,last?'当前唯一的桌面伙伴':active?'让'+PETS[id].name+'休息':'让'+PETS[id].name+'上桌面',active?'check':'plus');
    b.setAttribute('aria-disabled',String(last));
  });
  all('.pet-card').forEach(c=>c.classList.toggle('active',ids.includes(+c.dataset.pet)));
  drawAllAvatars();
}
function renderQuick() {
  const s=appState;
  const sound=$('[data-do=sound]'), eye=$('[data-do=visibility]');
  relabel(sound,s.quiet?'开启招呼和调音量时的叫声':'关闭招呼和调音量时的叫声',s.quiet?'muted':'speaker');
  relabel(eye,s.desktopHidden?'显示桌面宠物':'隐藏桌面宠物',s.desktopHidden?'hidden':'eye');
  pressed(eye,s.desktopHidden);
  const nextCorner=['左下角停靠','右下角停靠','跟随鼠标'];
  relabel($('[data-do=corner]'),nextCorner[s.corner],['cursor','left','right'][s.corner]);
  relabel($('[data-do=sky]'),['切换到白天','切换到星夜','跟随当地时间'][s.skyMode],['contrast','sun','moon'][s.skyMode]);
  all('[data-do=shift]').forEach(el=>{
    el.disabled=s.isShifting;
    relabel(el,'换班给'+PETS[(activePetIds()[0]+1)%3].name+(s.shiftNextText?' · '+s.shiftNextText:''));
  });
  const active=toys.find(([name])=>name===s.activeToy);
  all('[data-toy]').forEach(b=>{
    const [name,glyph,label]=toys.find(([name])=>name===b.dataset.toy);
    const on=s.activeToy===name;
    const title=on?'收起'+label:label;
    pressed(b,on);
    relabel(b,title);
    if (b.id==='catch') b.innerHTML=icon(glyph,15)+(on?'收起泡泡':'吹泡泡');
  });
  const running=$('#running-toy');
  running.hidden=!active;
  if (active && running.dataset.kind!==s.activeToy) {
    running.dataset.kind=s.activeToy;
    running.innerHTML=active[3]+' · Esc 收起'+tool('x','收起玩具','data-do="put-away"',16);
  }
  const focus=$('[data-page-link=focus]');
  if (s.focus.active && currentPage!=='focus') {
    if (!$('#mini-clock')) focus.innerHTML='<span id="mini-clock"></span>';
    $('#mini-clock').textContent=s.focus.clock;
    focus.dataset.tip=s.focus.paused?'专注已暂停':'查看专注进度';
  } else if ($('#mini-clock')) {
    focus.innerHTML=icon('timer',22); focus.dataset.tip='专注   Ctrl+5';
  }
}
function renderLookBar() {
  if (!editors[currentPage]) return;
  const picker=$('#page-'+currentPage+' .picker');
  if (!picker.children.length) picker.innerHTML=PETS.map(p=>
    `<button class="icon-btn" data-edit="${p.id}" aria-label="${p.name}" data-tip="${p.name}">${avatar(p.id)}</button>`
  ).join('')+'<b></b>';
  picker.querySelector('b').textContent=PETS[editPet].name;
  picker.querySelectorAll('button').forEach((el,id)=>{
    pressed(el,id===editPet);
    const draft=currentPage==='stickers' && PawStickers.hasDraft(id);
    el.toggleAttribute('data-draft',draft);
    el.dataset.tip=PETS[id].name+(draft?' · 编辑中':'');
  });
  drawAllAvatars();
}
function goPage(page,pet) {
  const index=pages.findIndex(([id])=>page===id);
  if (index<0) return;
  hideTip();
  teamMenu(false);
  if ($('#details').open) $('#details').close();
  if (editors[currentPage] && currentPage!==page) editors[currentPage].leave();
  if (editors[page]) {
    if (PETS[pet]) editPet=pet;
    else if (!editorChosen) editPet=activePetIds()[0];
    editorChosen=true;
  }
  currentPage=page;
  document.body.dataset.page=page;
  all('.page').forEach(el=>el.toggleAttribute('data-shown',el.id==='page-'+page));
  all('#nav button').forEach((el,i)=>{
    if (i===index) el.setAttribute('aria-current','page');
    else el.removeAttribute('aria-current');
  });
  $('#indicator').style.transform=`translateX(calc(${index*100}% + ${index*2}px))`;
  renderQuick();
  if (editors[page]) {
    editors[page].render(editPet);
    renderLookBar();
  }
  if (page==='focus') renderFocus();
  if (page==='settings') renderSettings();
  if (page==='bridge') {renderBridge();marketCommand('show');}
  drawAllAvatars();
  wakeStage();
}

// Focus and weekly history are read directly from the native journal.
const counters=[
  ['minutes','timer','专注分钟'],['catches','bubbles','扑泡泡'],['pets','heart','摸摸头'],['snacks','snack','喂零食']
];
let chartKey='';
function initFocus() {
  $('#ticks').innerHTML=Array.from({length:12},(_,i)=>
    `<path d="M120 17v${i%3===0?8:5}" transform="rotate(${i*30} 120 120)"/>`).join('');
  $('#presets').innerHTML=[15,25,45,60].map(m=>
    `<button data-start="${m}" aria-label="开始 ${m} 分钟专注">${icon('play',12)}${m} 分</button>`).join('');
  $('#counters').innerHTML=counters.map(([key,glyph,title])=>
    `<div>${icon(glyph,19)}<b id="stat-${key}"></b>${title}</div>`).join('');
}
function renderFocus() {
  const f=appState.focus;
  const clock=f.active?f.clock:String(customMinutes).padStart(2,'0')+':00';
  const action=f.active?(f.paused?'继续专注':'暂停专注'):'开始专注';
  $('#focus-scene').classList.toggle('running',f.active);
  $('#clock').textContent=clock;
  $('#clock').classList.toggle('long',clock.length>5);
  $('#dial').setAttribute('aria-label',action+' '+clock);
  $('#dial-text').innerHTML=icon(f.active&&!f.paused?'pause':'play',15)+action;
  $('#progress').setAttribute('stroke-dasharray',(f.progress*100)+' 100');
  $('#presets').hidden=f.active;
  $('#end').hidden=!f.active;
  $('[data-do=less]').disabled=customMinutes<=5;
  $('[data-do=more]').disabled=customMinutes>=180;
  for (const [key] of counters) $('#stat-'+key).textContent=appState.today[key];
  const week=appState.week, key=chartMetric+JSON.stringify(week);
  if (key===chartKey || !week.length) return;
  chartKey=key;
  const minutes=chartMetric==='minutes',unit=minutes?'分钟':'次';
  const total=week.reduce((sum,x)=>sum+x[chartMetric],0);
  const max=Math.max(1,...week.map(d=>d[chartMetric]));
  all('[data-metric]').forEach(btn=>pressed(btn,btn.dataset.metric===chartMetric));
  $('#period').textContent=week[0].shortDate+' — '+week[week.length-1].shortDate;
  $('#total').innerHTML=`<b>${total}</b>${unit}`;
  $('#week-hint').textContent=minutes?(total?'今天完成 '+appState.today.rounds+' 轮':'完成一轮后计入时长'):'扑泡泡、摸头和喂食';
  $('#chart').innerHTML=week.map(d=>{
    const value=d[chartMetric];
    const desc=d.shortDate+' · '+value+' '+unit;
    return `<div tabindex="0" role="img" aria-label="${desc}" data-tip="${desc}"
      class="day ${d.isToday?'current':''} ${value?'has':''}">
      <span class="well track"><i style="${value?'height:'+100*value/max+'%':''}"></i></span>${d.label}</div>`;
  }).join('');
}
function startFocus(minutes) {
  if (appState.focus.active) return;
  customMinutes=minutes;
  send({cmd:'startFocus',minutes});
}

// The left column contains choices, the right column immediate switches.
const choices=[
  ['corner','停靠位置',[[0,'跟随鼠标','cursor'],[1,'左下角','left'],[2,'右下角','right']]],
  ['size','宠物大小',[[1,'迷你'],[0,'适中'],[2,'放大']]],
  ['tempo','动作速度',[[1,'悠闲'],[0,'舒缓'],[2,'原速']]],
  ['shiftStyle','换班动作',[[0,'随机','sparkles'],[1,'对峙','fire'],[2,'友好','heart'],[3,'催醒','alarm']]],
  ['shiftAutoMinutes','自动换班',[[0,'关闭'],[15,'15 分钟'],[30,'30 分钟'],[60,'1 小时'],[120,'2 小时']]]
];
const switches=[
  ['pawCursorEnabled','paw','爪爪指针','文字、链接、调整大小等指针随桌宠切换'],
  ['highFrameRate','monitor','高帧率跟随','按屏幕刷新率调节，最高 120 Hz'],
  ['expandedMotion','walk','动作扩帧','步行、奔跑和转身增加 12 张过渡原画'],
  ['outlined','copy','白色描边'],
  ['keyboard','keyboard','打字时拍键盘','只在本机响应按键节奏'],
  ['optionTouch','hand','按住 Alt 与桌宠互动','左键摸头，右键换班或选玩具'],
  ['allowSpin','rotate-ccw','滚动时翻跟头'],
  ['quiet','speaker','调节音量时叫一声'],
  ['shiftAnimateOnSwitch','arrow-left-right','切换单只宠物时播放换班动画'],
  ['shiftSoundEnabled','sound','换班时播放叫声']
];
function optionRow([key,glyph,label,desc]) {
  return `<button class="switch" role="switch" data-opt="${key}">
    ${icon(glyph,20)}<span>${label}${desc?' <small>'+desc+'</small>':''}</span><i aria-hidden="true"></i></button>`;
}
function optionGroup([key,title,options]) {
  return `<div><div class="label">${title}<span class="spacer"></span>
    ${key==='shiftStyle'?tool('arrow-left-right','立即换班','data-do="shift"',16):''}
    ${key==='shiftAutoMinutes'?'<small id="countdown"></small>':''}</div>
    <div class="segments well" role="group" aria-label="${title}">${options.map(([value,label,glyph])=>
      `<button data-field-key="${key}" data-value="${value}" aria-label="${label}"
         data-tip="${key==='shiftStyle'?SHIFT_DESCS[value]:label}">
        ${glyph?icon(glyph,17):''}${key==='shiftStyle'&&value!==0?'':label}</button>`).join('')}</div></div>`;
}
function initSettings() {
  for (const [i,el] of all('#preferences button').entries()) {
    el.insertAdjacentHTML('afterbegin',icon(i?'hand':'monitor',17));
  }
  $('#choices').innerHTML=choices.map(optionGroup).join('');
  $('#switches').innerHTML=switches.map(optionRow).join('');
  $('#interaction-options').innerHTML='<h2>偏好</h2>'+
    optionGroup(['skyMode','草地光线',[[0,'跟随时间','contrast'],[1,'白天','sun'],[2,'星夜','moon']]])+
    optionRow(['autoGlasses','glasses','专注时自动戴眼镜','保留你在衣橱选好的眼镜'])+
    optionRow(['autostart','power','登录 Windows 时启动','启动后常驻任务栏通知区域'])+
    `<div class="label">爪印预览</div><div class="line well" id="pointer">${PETS.map(p=>
      `<img src="/portraits/${p.key}-paw.png" alt="${p.name}的爪印" data-tip="${p.name}">`).join('')}</div>`;
  $('#guide').innerHTML='<h2>快捷操作</h2>'+[
    ['快捷玩耍盘','Alt + P'],['摸一摸桌面宠物','Alt + 左键'],['换班与玩具菜单','Alt + 右键'],
    ['收起玩具','Esc'],['切换页面','Ctrl + 1 – 7'],['设置','Ctrl + ,'],['收起窗口，保留桌宠','Ctrl + W']
  ].map(([name,key])=>`<div class="line">${name}<div class="spacer"></div><kbd>${key}</kbd></div>`).join('')+
    '<small>单击任务栏通知区域的爪印，可以重新打开窗口。</small>';
}
function renderSettings() {
  all('[data-field-key]').forEach(b=>pressed(b,appState[b.dataset.fieldKey]===+b.dataset.value));
  all('[data-opt]').forEach(b=>{
    const key=b.dataset.opt;
    b.setAttribute('aria-checked',String(key==='quiet'?!appState.quiet:!!appState[key]));
    if (key==='autostart') b.hidden=appState.portable;
  });
  $('#profile-label').textContent=appState.portable?'预览版 4 · 便携版 · 本机独立存储':'预览版 4 · 安装版';
  $('#countdown').textContent=appState.shiftNextText;
}
function choosePreference(key) {
  all('[data-pref]').forEach(el=>pressed(el,el.dataset.pref===key));
  all('.settings-body').forEach(el=>el.hidden=el.id!=='prefs-'+key);
}
function setOption(key,value) {
  if (appState[key]===value) return;
  const name=key==='skyMode'?'Sky':key[0].toUpperCase()+key.slice(1);
  send({cmd:'set'+name,value});
}

const detailTabs=[['showcase','动作','walk'],['voice','叫声','sound'],['frames','姿势','grid']];
function openDetails(pet,tab='showcase') {
  detailPet=pet;
  detailAction=detailActivity=detailFrameGroup=0;
  const p=PETS[pet];
  $('#detail-pet').innerHTML=avatar(pet)+`<div><b>${p.name}</b><small>${p.breed}</small></div>`;
  $('#detail-tabs').innerHTML=detailTabs.map(([k,title,g])=>
    `<button data-dtab="${k}">${icon(g,16)}${title}</button>`).join('');
  $('#details').showModal();
  drawAllAvatars();
  renderDetails(tab);
}
function renderDetails(tab) {
  detailTab=tab;
  detailAutoplay=false;
  all('[data-dtab]').forEach(b=>pressed(b,b.dataset.dtab===tab));
  const el=$('#detail-body');
  if (tab==='showcase') {
    el.innerHTML=`<canvas id="detail-canvas" aria-label="动作预览"></canvas>
      <div class="segments well">${BASE_ACTIONS.map((label,i)=>
        `<button data-action="${i}">${label}</button>`).join('')}</div>
      <div class="line">${tool('play','自动轮播动作','data-do="autoplay"',18,'glass')}
      ${ACTIVITIES.map(a=>tool(activityIcons[a.id-1],a.title,`data-act="${a.id}"`,19,'glass')).join('')}
      </div>`;
    updateDetailActionButtons();
    wakeStage();
  } else if (tab==='voice') {
    const v=appState.voices[detailPet];
    el.innerHTML=`<div class="voice">
      <h2>${PETS[detailPet].name}的叫声</h2>
      <small>${v.custom?'自定义录音':'内置原声'} · ${v.duration.toFixed(2)} 秒</small>
      <button class="well" id="waveform" data-voice="Play" aria-label="试听叫声">${v.bars.map((n,i)=>
        `<i style="height:${Math.min(100,Math.max(6,n))}%;animation-delay:-${i*107}ms"></i>`).join('')}</button>
      <div class="line">
        <button data-voice="Play" class="primary">${icon('play',16)}试听</button>
        <button data-voice="Import" class="glass">${icon('upload',16)}选择录音</button>
        <button data-voice="Reset" class="glass" ${v.custom?'':'disabled'}>恢复原声</button>
      </div></div>
      <div class="line"><small>支持 WAV、MP3、M4A 等录音，选好片段后保存在这台电脑。</small></div>`;
  } else {
    el.innerHTML=`<div class="segments well">${FRAME_GROUPS.slice(0,appState.expandedMotion?5:4).map((g,i)=>
      `<button data-frame="${i}">${g.title.split(' · ')[1]}</button>`).join('')}</div><div id="frames"></div>`;
    selectFrames(detailFrameGroup);
  }
}
function updateDetailActionButtons() {
  all('[data-action]').forEach(b=>pressed(b,!detailActivity && +b.dataset.action===detailAction));
  const btn=$('[data-do=autoplay]');
  if (btn) relabel(btn,detailAutoplay?'停止轮播':'自动轮播动作',detailAutoplay?'pause':'play');
}
function selectFrames(group) {
  detailFrameGroup=group;
  all('[data-frame]').forEach(b=>pressed(b,+b.dataset.frame===group));
  $('#frames').innerHTML=FRAME_GROUPS[group].names.map(name=>
    `<figure><canvas width="224" height="224"></canvas><figcaption>${name}</figcaption></figure>`).join('');
  drawFrames();
}
function drawFrames() {
  all('#frames canvas').forEach((canvas,i)=>{
    const ctx=canvas.getContext('2d');
    ctx.clearRect(0,0,224,224);
    drawDressed(ctx,detailPet,detailFrameGroup*12+i+(detailFrameGroup===4?2:0),112,212,218);
  });
}
let confirmCallback, voiceTimer;
function confirmAction(title,message,verb,callback) {
  $('#confirm h2').textContent=title;
  $('#confirm p').textContent=message;
  $('[data-do=accept]').textContent=verb;
  confirmCallback=callback;
  $('#confirm').showModal();
}
for (const modal of all('dialog')) {
  modal.addEventListener('close',()=>{
    if (modal.id==='details') {
      detailPet=null;
      detailAutoplay=false;
      $('#detail-body').replaceChildren();
    }
    hideTip();
    if (modal.contains($('#tip'))) document.body.append($('#tip'));
    if (modal.contains($('#toast'))) document.body.append($('#toast'));
  });
  modal.addEventListener('click',e=>{
    if (e.target!==modal) return;
    const r=modal.getBoundingClientRect();
    if (e.clientX<r.left || e.clientX>r.right || e.clientY<r.top || e.clientY>r.bottom) modal.close();
  });
}

const commands={
  team:()=>teamMenu($('#team-menu').hidden),
  'focus-pet':()=>teamMenu(true),
  sound:()=>send({cmd:'toggleOption',name:'quiet'}),
  visibility:()=>send({cmd:'toggleHidden'}),
  shift:()=>send({cmd:'shiftNext'}),
  corner:()=>setOption('corner',(appState.corner+1)%3),
  sky:()=>setOption('skyMode',(appState.skyMode+1)%3),
  greet:()=>{triggerStage(7);send({cmd:'greet'});},
  'put-away':()=>send({cmd:'toggleToy',name:'none'}),
  cross:()=>goPage(currentPage==='wardrobe'?'stickers':'wardrobe',editPet),
  close:()=>$('#details').close(),
  autoplay:()=>{
    detailAutoplay=!detailAutoplay;
    detailAutoTimer=performance.now()/1000;
    detailActivity=0;
    updateDetailActionButtons();
  },
  less:()=>{customMinutes=Math.max(5,customMinutes-5);renderFocus();},
  more:()=>{customMinutes=Math.min(180,customMinutes+5);renderFocus();},
  dial:()=>appState.focus.active?send({cmd:'toggleFocus'}):startFocus(customMinutes),
  stop:()=>confirmAction('结束本轮专注？','提前结束会清除本轮倒计时。本轮时长将不计入今天的记录。','结束本轮',
      ()=>{if (appState.focus.active) send({cmd:'endFocus'});}),
  quit:()=>confirmAction('退出爪爪？','桌面宠物和托盘图标会一起关闭。下次打开会保留当前搭配。','退出爪爪',
      ()=>send({cmd:'quitApp'})),
  dismiss:()=>$('#confirm').close(),
  accept:()=>{$('#confirm').close(); confirmCallback?.(); confirmCallback=null;}
};
document.addEventListener('click',e=>{
  const b=e.target.closest('button');
  if (!b || b.disabled) return;
  hideTip();
  const d=b.dataset;
  if (d.do) return commands[d.do]?.();
  if (d.pageLink) return goPage(d.pageLink);
  if (d.to) return goPage(d.to,+d.id);
  if (d.edit!=null) return goPage(currentPage,+d.edit);
  if (d.member!=null) return changeRoster(appState.rosterMask^(1<<Number(d.member)),false);
  if (d.mask) return changeRoster(+d.mask);
  if (d.toy) return send({cmd:'toggleToy',name:d.toy});
  if (d.activity) {
    triggerStage(+d.activity);
    return send({cmd:'triggerActivity',activity:+d.activity});
  }
  if (d.details!=null) return openDetails(+d.details,d.tab);
  if (d.dtab) return renderDetails(d.dtab);
  if (d.frame!=null) return selectFrames(+d.frame);
  if (d.action!=null || d.act) {
    detailAutoplay=false;
    detailAction=Number(d.action || 0);
    detailActivity=Number(d.act || 0);
    detailActStart=performance.now()/1000;
    updateDetailActionButtons();
    if (detailAction===6) send({cmd:'voicePlay',pet:detailPet});
    if (detailActivity) send({cmd:'triggerActivity',activity:detailActivity,pet:detailPet});
    return;
  }
  if (d.voice) {
    if (d.voice==='Play') {
      const wave=$('#waveform');
      wave.classList.add('playing');
      clearTimeout(voiceTimer);
      voiceTimer=setTimeout(()=>wave.classList.remove('playing'),appState.voices[detailPet].duration*1000);
    }
    return send({cmd:'voice'+d.voice,pet:detailPet});
  }
  if (d.start) return startFocus(+d.start);
  if (d.metric) {chartMetric=d.metric;return renderFocus();}
  if (d.pref) return choosePreference(d.pref);
  if (d.fieldKey) return setOption(d.fieldKey,+d.value);
  if (d.opt) return send({cmd:'toggleOption',name:d.opt});
});
document.addEventListener('keydown',e=>{
  if (e.target.closest?.('input,textarea,select') || e.isComposing || e.keyCode===229 || $('dialog[open]')) return;
  if (e.key==='Escape') {
    hideTip();
    if (!$('#team-menu').hidden) {
      teamMenu(false);
      $('#team-btn').focus();
    } else if (currentPage==='stickers' && PawStickers.escape()) {
      e.preventDefault();
      return;
    } else if (appState.activeToy!=='none') commands['put-away']();
    else if (currentPage!=='home') goPage('home');
    else send({cmd:'hideWindow'});
    e.preventDefault();
    return;
  }
  if (!e.ctrlKey || e.altKey || e.repeat) return;
  if (/^[1-7]$/.test(e.key)) goPage(pages[Number(e.key)-1][0]);
  else if (e.key===',') goPage('settings');
  else if (e.key.toLowerCase()==='w') send({cmd:'hideWindow'});
  else return;
  e.preventDefault();
});
function updateTheme() {
  const night=isNightNow();
  if (document.documentElement.dataset.night===String(night)) return;
  const root=document.documentElement;
  root.dataset.theme=night?'dark':'light';
  root.dataset.night=String(night);
}
function applyState(s) {
  if (s?.market) updateMarket(s.market);
  if (s?.bridgeCards) return updateBridgeCards(s.bridgeCards);
  if (s?.stickerResult!=null) return finishSticker(s);
  if (s?.openPage) {
    if ($('#confirm').open) $('#confirm').close();
    return goPage(s.openPage,activePetIds()[0]);
  }
  if (!s || !s.rosterMask || !s.focus) return;
  const prev=appState;
  appState=s;
  if (prev.expandedMotion!==s.expandedMotion && detailPet!==null && detailTab==='frames') {
    if (!s.expandedMotion && detailFrameGroup===4) detailFrameGroup=0;
    renderDetails('frames');
  }
  const rosterChanged=prev.rosterMask!==s.rosterMask;
  const lookChanged=JSON.stringify(prev.looks)!==JSON.stringify(s.looks);
  const changed=lookChanged || rosterChanged || prev.autoGlasses!==s.autoGlasses ||
    prev.focus.active!==s.focus.active || prev.focus.paused!==s.focus.paused;
  updateTheme();
  if (rosterChanged) {
    renderRoster();
    if (!editors[currentPage]) editorChosen=false;
  }
  if (changed) {
    drawAllAvatars();
    if (detailPet!==null && detailTab==='frames') drawFrames();
    editors[currentPage]?.refresh();
  }
  if (detailPet!==null && detailTab==='voice' &&
      JSON.stringify(prev.voices[detailPet])!==JSON.stringify(s.voices[detailPet])) renderDetails('voice');
  renderQuick();
  if (currentPage==='focus') renderFocus();
  if (currentPage==='settings') renderSettings();
  if (currentPage==='bridge') renderBridge();
  if (s.toast) showToast(s.toast);
  wakeStage();
}
function fitWindow() {
  zoom=Math.min(1,innerWidth/840,innerHeight/540);
  if (!(zoom>0)) return;
  document.body.style.zoom=zoom;
  document.body.style.width=innerWidth/zoom+'px';
  document.body.style.height=innerHeight/zoom+'px';
  hideTip();
  wakeStage();
}
function init() {
  initTop();
  initPets();
  initSettings();
  initBridge();
  initFocus();
  updateTheme();
  fitWindow();
  renderRoster();
  goPage('home');
  window.addEventListener('resize',fitWindow);
  document.addEventListener('visibilitychange',()=>{
    if (document.hidden) return;
    send({cmd:'sync'});
    updateTheme();
    wakeStage();
  });
  setInterval(()=>{if (!document.hidden) updateTheme();},60000);
  window.chrome?.webview?.addEventListener('message',event=>applyState(event.data));
  send({cmd:'ready'});
  loadImg('day','/meadow/Day.png');
  loadImg('night','/meadow/Night.png');
  for (const pet of PETS) loadBase(pet.id,0);
}
init();
