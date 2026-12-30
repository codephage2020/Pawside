'use strict';
const linkOptions=[
  ['bridgeEnabled','sparkles','开启本机连接','仅限当前电脑，关闭时清空任务和回复'],
  ['bridgeInteractive','hand','允许提问和留言','你选择收件任务，回复仅发给对应助手'],
  ['bridgeCodex','keyboard','Codex','开启交互后，可跟踪任务、补充要求'],
  ['bridgeControls','monitor','允许控制桌宠','本地助手可以切换伙伴、玩具和专注'],
  ['bridgeQuiet','timer','静默接收','保留任务卡片，隐藏桌面提示'],
  ['inputBuddy','walk','输入法搭子','本地响应中英文键盘布局切换'],
  ['shareInput','keyboard','共享键盘语言','向已连接助手提供当前布局的语言类别']
];
function linkNode(tag,label,cls) {
  const el=document.createElement(tag);
  if (label) el.textContent=label;
  if (cls) el.className=cls;
  return el;
}
function linkButton(label,handler) {
  const el=linkNode('button',label,'well');
  el.addEventListener('click',handler);
  return el;
}
async function copyLink(text) {
  try { await navigator.clipboard.writeText(text); showToast('已复制'); }
  catch {
    const preview=$('#bridge-preview');
    preview.value=text;preview.hidden=false;preview.focus();preview.select();
    showToast('按 Ctrl + C 复制选中的内容');
  }
}
function initBridge() {
  initMarket();
  $('#bridge-options').innerHTML=linkOptions.map(optionRow).join('');
  for (const name of ['Codex','通用 MCP','桌面钩子','Claude Code']) {
    $('#bridge-config').append(linkButton(name,()=>{
      const path=appState.cliPath;
      if(!path) return showToast('正在读取程序位置');
      let text;
      if(name==='Codex') text='[mcp_servers.pawside]\ncommand = '+JSON.stringify(path)+'\nargs = ["mcp"]';
      else if(name==='通用 MCP') text=JSON.stringify({mcpServers:{pawside:{command:path,args:['mcp']}}},null,2);
      else {
        const hooks={}, desktop=name==='桌面钩子';
        const events=desktop?['SessionStart','UserPromptSubmit','PreToolUse','PostToolUse','PreModelRequest','PostModelRequest','PreCompact','PostCompact','SubagentStart','SubagentStop','PermissionRequest','Stop','Interrupt','SessionEnd']:
          ['UserPromptSubmit','PreToolUse','PostToolUse','Stop','PermissionRequest','SessionEnd'];
        for(const event of events) hooks[event]=[{hooks:[{type:'command',
          command:'"'+path.replaceAll('\\','/')+'" hook '+(desktop?'codex-desktop':'claude'),timeout:3}]}];
        text=JSON.stringify({hooks},null,2);
      }
      const preview=$('#bridge-preview');
      preview.value=text;preview.hidden=false;
      copyLink(text);
    }));
  }
}
let bridgeCards=[];
function renderBridge(){
  for (const b of all('#bridge-options button')) b.setAttribute('aria-checked',String(!!appState[b.dataset.opt]));
  $('#bridge-status').textContent=appState.bridgeEnabled?(appState.bridgeQuiet?'静默接收':'本机已开启'):'连接已关闭';
  const host=$('#bridge-cards');
  if (!appState.bridgeEnabled||!bridgeCards.length){
    host.replaceChildren(linkNode('p',appState.bridgeEnabled?'等待助手发来进度、问题或留言邀请。':'开启本机连接后，在左侧复制助手配置。','bridge-empty'));
  }
}
function updateBridgeCards(cards) {
  bridgeCards=cards;
  const host=$('#bridge-cards');
  for(const node of [...host.children]) if(!cards.some(c=>c.id===node.dataset.id)) node.remove();
  for(const c of cards) {
    let row=[...host.children].find(n=>n.dataset.id===c.id);
    const data=JSON.stringify(c);
    if(row?.snapshot===data) continue;
    if(!row) {row=linkNode('article','','well');row.dataset.id=c.id;host.append(row);}
    row.snapshot=data;
    const existing=row.querySelector('input');
    const focused=document.activeElement===existing;
    const reply=payload=>send({cmd:'bridgeReply',id:c.id,type:'reply',...payload});
    const header=linkNode('div','','line');
    header.append(linkNode('strong',c.source+(c.kind==='task'?' · '+c.id.slice(-4):'')),linkNode('span','','spacer'),
      linkButton(c.kind==='task'?'停止跟随':'关闭',()=>reply({type:'dismiss'})));
    row.replaceChildren(header);
    if(c.title)row.append(linkNode('h3',c.title));
    row.append(linkNode('p',c.prompt||c.label||'等待你的留言'));
    if(c.detail)row.append(linkNode('small',c.detail));
    if(typeof c.progress==='number'){
      const p=linkNode('progress');p.value=c.progress;p.max=1;row.append(p,linkNode('small',Math.round(c.progress*100)+'%'));
    }
    const actions=linkNode('div','','line');
    for(const a of c.actions||[])actions.append(linkButton(a.label,()=>reply({choice:a.id})));
    for(const a of c.suggestions||[])actions.append(c.copyOnPick?linkButton(a.label,()=>copyLink(a.label)):linkNode('span',a.label));
    if(actions.children.length)row.append(actions);
    if(c.kind==='draft'){
      row.append(linkNode('p',c.draft),linkButton('复制草稿',()=>copyLink(c.draft)),linkNode('small','草稿将在 5 分钟后清除'));
    }
    if(c.kind==='task'){
      row.append(linkNode('small',[(c.direct?'活跃会话直投':'任务队列'),c.receipt].filter(Boolean).join(' · ')));
    }
    if(c.kind==='task'&&c.queued)row.append(linkNode('small',c.queued+' 条补充等待助手领取'));
    if(c.allowInput||c.kind==='task'||c.kind==='listen'){
      const input=existing||linkNode('input');
      input.maxLength=c.kind==='ask'?500:240;
      input.placeholder=c.kind==='task'?'补充本轮要求':'输入回复';
      input.disabled=!!c.sending||c.queued>=5;
      const submit=()=>{
        if(input.value.trim()&&!input.disabled&&reply({text:input.value.trim()})){
          input.value='';
          if(c.kind==='task'&&c.direct) input.disabled=true;
        }
      };
      input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing&&e.keyCode!==229)submit();};
      const line=linkNode('div','','line');
      line.append(input,linkButton('发送',submit));row.append(line);
      if(focused)input.focus();
    }
  }
  renderBridge();
}

let marketData=null, marketDetail='', removing='';
const builtInOptions={'studio.codex':'bridgeCodex','studio.input':'inputBuddy'};
const actionTitles={type:'拍键盘',greet:'挥爪',jump:'跳跃',stretch:'伸懒腰',lick:'舔爪',belly:'翻肚皮',snack:'吃零食',petting:'摸摸',nap:'打盹',chase:'追逐',think:'歪头',ask:'提问',clear:'清除',working:'工作',thinking:'思考',waiting:'等待',success:'成功',error:'错误',say:'说话'};
function marketCommand(op,fields={}){
  return send({cmd:'market',type:'market',op,...fields});
}
function initMarket(){
  function switchTab(open){
    $('#tasks-tab').setAttribute('aria-pressed',String(!open));
    $('#market-tab').setAttribute('aria-pressed',String(open));
    $('#market').hidden=!open;
    $('#bridge-cards').hidden=open;
    $('#bridge-feed').scrollTop=0;
    if(open)marketCommand('show');
  }
  $('#tasks-tab').onclick=()=>switchTab(false);
  $('#market-tab').onclick=()=>switchTab(true);
  $('#market-search').oninput=$('#market-filter').onchange=()=>{
    marketDetail=removing='';
    if(marketData?.preview)marketCommand('cancel');
    renderMarket();
  };
  const refresh=source=>marketCommand('refresh',{source});
  $('#market-refresh').onclick=()=>refresh(marketData?.source||'codephage2020/Pawside/plugin');
  $('#market-change').onclick=()=>refresh($('#market-source').value.trim());
  $('#market-official').onclick=()=>refresh('codephage2020/Pawside/plugin');
}
function updateMarket(data){
  const source=$('#market-source');
  if(data.source!==marketData?.source)source.value=data.source;
  marketData=data;
  for(const [id,opt] of Object.entries(builtInOptions)){
    const b=$('#bridge-options [data-opt="'+opt+'"]');
    if(b){b.disabled=!data.installed[id];b.title=b.disabled?'请在插件市场安装':'';}
  }
  if(!data.installed[marketDetail])marketDetail=removing='';
  renderMarket();
}
function showRules(row,info,review){
  const p=info.plugin,id=p.id;
  const heading=linkNode('div','','line');
  heading.append(linkNode('strong',p.name),linkNode('small','v'+p.version));
  row.append(heading,linkNode('p',p.summary),linkNode('small',info.entry.author+' · '+id),linkNode('small',info.source),linkNode('small','SHA-256 · '+info.entry.sha256));
  if(p.bundleID){
    row.append(linkNode('p','应用规则仅匹配本机前台进程名。原应用标识为 '+p.bundleID));
    if(!review){
      const line=linkNode('div','','line'),input=linkNode('input');
      input.placeholder='应用文件名，如 Code.exe';input.value=info.exe||'';input.maxLength=180;
      line.append(input,linkButton('保存绑定',()=>marketCommand('bind',{id,exe:input.value.trim()})));
      row.append(line);
    }
  }
  if(p.rules.some(r=>r.trigger==='inputSource')){
    row.append(linkNode('p','本机匹配键盘布局，语言共享由左侧开关控制。'));
    if(!review){
      const opts=linkNode('div','','line');
      const change=fields=>marketCommand('badge',{id,badge:info.badge,showName:info.showName,duration:info.duration||1.8,...fields});
      opts.append(linkButton(info.badge?'隐藏语言标记':'显示语言标记',()=>change({badge:!info.badge})));
      if(info.badge){
        opts.append(linkButton(info.showName?'隐藏布局名称':'附上布局名称',()=>change({showName:!info.showName})));
        const slider=linkNode('input'),value=linkNode('small',(info.duration||1.8)+' 秒');
        slider.type='range';slider.min=.5;slider.max=5;slider.step=.1;slider.value=info.duration||1.8;
        slider.setAttribute('aria-label','语言标记停留时间');
        slider.oninput=()=>value.textContent=slider.value+' 秒';
        slider.onchange=()=>change({duration:Number(slider.value)});
        opts.append(slider,value);
      }
      row.append(opts);
    }
  }
  if(p.rules.some(r=>!r.trigger))row.append(linkNode('p','开启本机连接后，助手可触发以下外部事件。'));
  if(id==='studio.codex')row.append(linkNode('p','请开启「本机连接」「允许提问和留言」和「Codex」，并配置桌面钩子。直投仅发送你在任务卡片提交的补充。'));
  for(const r of p.rules){
    const line=linkNode('div','','line market-rule');
    const label=r.label||({activate:'切到应用',typing:'打字',inputSource:'切换键盘 · '+(r.language==='*'?'其他':r.language)})[r.trigger]||r.event;
    line.append(linkNode('span',label),linkNode('span','','spacer'));
    const change=fields=>marketCommand('rule',{id,event:r.event,...fields});
    if(!review&&marketData.motions.includes(r.action)){
      const menu=linkNode('select');menu.setAttribute('aria-label',label+'动作');
      for(const action of marketData.motions)menu.add(new Option(actionTitles[action],action));
      menu.value=info.actions[r.event]||r.action;
      menu.onchange=()=>change({action:menu.value});
      line.append(menu);
    }else line.append(linkNode('small',actionTitles[r.action]||r.action));
    if(!review&&(r.trigger!=='codex'||marketData.mutable.includes(r.event))){
      const muted=!!info.muted[r.event];
      line.append(linkButton(muted?'启用':'停用',()=>change({enabled:muted})));
    }
    row.append(line);
    if(r.text)row.append(linkNode('small',[r.text,...(r.choices||[])].join(' · ')));
  }
}
function renderMarket(){
  const host=$('#market-list'),data=marketData;
  if(!data)return;
  host.replaceChildren();
  $('#market-status').textContent=data.busy?'正在获取并校验…':data.notice;
  for(const b of all('#market-origin button,#market-refresh'))b.disabled=data.busy;
  const back=()=>{marketDetail=removing='';renderMarket();};
  if(data.preview){
    const info=data.preview,{id,sha256}=info.entry;
    const row=linkNode('article','','well');
    row.append(linkNode('h3','核对插件与规则'));
    showRules(row,info,true);
    const actions=linkNode('div','','line');
    actions.append(linkButton('取消',()=>marketCommand('cancel')),linkButton(data.installed[id]?'确认更新':'确认安装',()=>marketCommand('install',{id,sha256})));
    row.append(actions);host.append(row);return;
  }
  if(data.installed[marketDetail]){
    const id=marketDetail,info=data.installed[id];
    const row=linkNode('article','','well');
    row.append(linkButton('返回列表',back));
    showRules(row,info,false);
    const actions=linkNode('div','','line');
    actions.append(linkButton(removing===id?'确认卸载':'卸载插件',()=>{
      if(removing!==id){removing=id;renderMarket();return;}
      const name=builtInOptions[id];
      if(name&&appState[name])send({cmd:'toggleOption',name});
      marketCommand('remove',{id});
    }),linkButton('返回列表',back));
    row.append(actions);host.append(row);return;
  }
  const filter=$('#market-filter').value,term=$('#market-search').value.trim().toLowerCase();
  const entries=new Map(data.list.map(e=>[e.id,e]));
  for(const p of Object.values(data.installed))if(!entries.has(p.entry.id)||filter==='已安装')entries.set(p.entry.id,p.entry);
  for(const e of entries.values()){
    const {id,sha256}=e,info=data.installed[id],state=data.states[id];
    if(filter==='已安装'&&!info||filter==='可更新'&&state!=='update'||!['全部','已安装','可更新',e.category].includes(filter))continue;
    if(![id,e.name,e.author,e.summary].join(' ').toLowerCase().includes(term))continue;
    const row=linkNode('article','','well'),line=linkNode('div','','line');
    line.append(linkNode('strong',e.name),linkNode('small',e.category),linkNode('span','','spacer'),linkNode('small',info?(info.enabled?'已启用':'已停用'):'可安装'));
    row.append(line,linkNode('p',e.summary),linkNode('small',e.author+' · v'+(info?.entry.version||e.version)));
    const actions=linkNode('div','','line');
    if(info){
      actions.append(linkButton('管理规则',()=>{marketDetail=id;renderMarket();}),linkButton(info.enabled?'停用':'启用',()=>{
        const name=builtInOptions[id];
        if(name)send({cmd:'toggleOption',name});
        else marketCommand('enable',{id,enabled:!info.enabled});
      }));
    }
    if(state==='available'||state==='update')actions.append(linkButton(info?'更新至 '+e.version:'查看并安装',()=>marketCommand('review',{id,sha256})));
    if(state==='conflict'||state==='newer')actions.append(linkNode('small',state==='newer'?'已安装更新版本':'来源或版本冲突'));
    row.append(actions);host.append(row);
  }
  if(!host.children.length)host.append(linkNode('p','没有匹配的插件','bridge-empty'));
  for(const b of host.querySelectorAll('button'))b.disabled=data.busy;
}
