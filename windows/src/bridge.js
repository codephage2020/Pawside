'use strict';
const linkOptions=[
  ['bridgeEnabled','sparkles','开启本机连接','仅限当前电脑，关闭时清空任务和回复'],
  ['bridgeInteractive','hand','允许提问和留言','你选择收件任务，回复仅发给对应助手'],
  ['bridgeCodex','keyboard','Codex 搭子','开启交互后，可跟踪任务、补充要求'],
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
  $('#bridge-options').innerHTML=linkOptions.map(optionRow).join('');
  for (const name of ['Codex','通用 MCP','桌面钩子','Claude Code']) {
    $('#bridge-config').append(linkButton(name,()=>{
      const path=appState.cliPath;
      if(!path) return showToast('正在读取程序位置');
      let text;
      if(name==='Codex') text='[mcp_servers.pawtrio]\ncommand = '+JSON.stringify(path)+'\nargs = ["mcp"]';
      else if(name==='通用 MCP') text=JSON.stringify({mcpServers:{pawtrio:{command:path,args:['mcp']}}},null,2);
      else {
        const hooks={}, desktop=name==='桌面钩子';
        const events=desktop?['UserPromptSubmit','PreToolUse','PostToolUse','Stop','Interrupt','SessionEnd']:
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
    if(c.kind==='task'&&c.queued)row.append(linkNode('small',c.queued+' 条补充等待助手领取'));
    if(c.allowInput||c.kind==='task'||c.kind==='listen'){
      const input=existing||linkNode('input');
      input.maxLength=c.kind==='ask'?500:240;
      input.placeholder=c.kind==='task'?'补充本轮要求':'输入回复';
      input.disabled=c.queued>=5;
      const submit=()=>{if(input.value.trim()&&!input.disabled&&reply({text:input.value.trim()}))input.value='';};
      input.onkeydown=e=>{if(e.key==='Enter'&&!e.isComposing&&e.keyCode!==229)submit();};
      const line=linkNode('div','','line');
      line.append(input,linkButton('发送',submit));row.append(line);
      if(focused)input.focus();
    }
  }
  renderBridge();
}
