// Local sticker studio. Recipes are saved per pet. Rendered frames stay in memory.
(() => {
  'use strict';

  const SIZE = 480, TAU = 2 * Math.PI;
  const colors = {
    橙色: ['#fff0ce','#ffd59d','#d35820'], 粉色: ['#ffe6ed','#ffbfd3','#d32c58'],
    绿色: ['#e0f8eb','#a0e3d4','#136e67'], 蓝色: ['#e1f7ff','#a9d8fa','#255da6'],
    紫色: ['#f3eaff','#c9b5ff','#7c46c6'], 红色: ['#ffeedb','#ff8f80','#b62c3d'],
    黄色: ['#fff6bf','#ffd761','#d74520'], 夜空: ['#34315f','#746ab0','#ffdb87'],
    白色: ['#ffffff','#ffffff','#8861b6'], 黑色: ['#191628','#080911','#ffc774']
  };
  const poses = {
    挥爪:[3,2,3,2,0,1,0,2], 眨眼:[1,1,0,0,0,0,1,0], 歪头:[0,0,1,0,0,0,1,0],
    点头:[1,0,0,1,1,0,0,0], 摇头:[0,0,1,0,0,0,1,0], 鞠躬:[40,40,21,13,39,13,40,40],
    鼓掌:[2,3,2,0,2,3,2,0], 跳舞:[3,2,0,14,3,2,0,14], 转圈:[37,38,39,4,5,38,37,36],
    比心:[3,3,2,0,1,0,2,3], 飞吻:[15,15,0,1,0,1,0,15], 吐舌:[15,15,0,0,1,0,14,15],
    作揖:[43,43,45,2,1,0,2,43], 大叫:[14,14,0,1,14,0,0,14], 打字:[8,9,8,9,8,9,8,9],
    奔跑:[17,18,19,16,17,18,19,16], 散步:[5,6,7,4,5,6,7,4], 起跳:[22,22,42,40,21,28,41,22],
    跳扑:[29,30,31,24,25,28,41,29], 飞翔:[35,34,35,29,35,34,35,29], 伸懒腰:[20,20,20,13,39,40,21,20],
    打滚:[23,23,46,10,46,23,23,23], 露肚皮:Array(8).fill(23), 睡觉:Array(8).fill(11),
    趴下:[10,10,46,46,21,46,10,10], 潜行:[25,24,25,26,27,24,25,24], 拍打:[26,27,24,26,27,44,45,24],
    嗅嗅:[31,30,31,24,31,31,24,30], 探头:[0,1,0,0,1,0,0,0], 发呆:[0,0,0,1,0,0,0,0],
    跺脚:[36,36,3,36,36,36,3,36], 发抖:[0,0,1,0,0,1,0,0], 吃东西:[15,14,15,0,1,0,14,15],
    坐下:[0,0,1,0,36,0,0,0], 抬头:[32,32,33,34,32,47,12,32]
  };
  const moods = '自然 开心 害羞 心动 流泪 委屈 生气 疑惑 震惊 紧张 酷酷 困倦 调皮 晕乎乎 得意'.split(' ');
  const effects = '无特效 爱心 星星 彩带 音符 火焰 下雨 下雪 泡泡 花瓣 速度线 闪电 问号 感叹号 呼噜'.split(' ');
  const props = { 无道具:'', 小鱼:'🐟', 小球:'🎾', 蛋糕:'🎂', 鲜花:'🌹', 礼物:'🎁', 咖啡:'☕', 红包:'🧧', 星星棒:'🪄' };
  const speeds = { 慢:20, 正常:13, 快:8 };
  const captions = ['收到！','谢谢你','好耶！','辛苦啦','抱抱','想你了','晚安啦','加油呀'];
  const shelves = ['常用','心情','日常','我的'];
  const classics = [
    [3,2,3,2,0,1,0,2], [15,0,1,0,15,0], [8,9,8,9,8,9], [14,14,0,1,0,14], poses.奔跑, poses.睡觉
  ];
  const baiWave = [3,3,0,3,3,0,1,0];
  const classicDelays = [17,21,14,17,11,26];
  const examples = [
    '开心地转圈，再比心，粉色背景', '委屈地趴下，眼泪汪汪，天上下雨', '生气地跺脚，头顶冒火',
    '一脸疑惑地歪头，冒出问号', '害羞地探头，送你一朵花', '疯狂跳舞，周围飘着音符',
    '先愣住，震惊地往左逃跑，速度线', '认真鞠躬，周围闪着星星', '困倦地伸懒腰，然后躺平，紫色背景',
    '开心地打滚，露肚皮，绿色背景', '得意地鼓掌，满天彩带', '调皮地吐舌头，眨眨眼，吹泡泡'
  ];
  const featured = [
    ['收到！','挥爪','自然','橙色','感叹号'], ['贴贴','比心','自然','粉色','爱心'],
    ['在敲了','打字','自然','绿色','无特效'], ['好耶！','起跳','自然','黄色','彩带'],
    ['我先溜了','奔跑','自然','蓝色','速度线'], ['晚安啦','睡觉','自然','夜空','呼噜','慢'],
    ['送你一颗心','转圈 比心','开心','粉色','爱心'], ['哄哄我嘛','趴下','委屈','蓝色','下雨','慢'],
    ['我生气了！','跺脚','生气','红色','火焰'], ['啊？','歪头','疑惑','紫色','问号'],
    ['偷偷想你','探头','害羞','粉色','花瓣','正常','鲜花'], ['嗨起来！','跳舞','开心','黄色','音符','快'],
    ['打扰了','发呆 奔跑','震惊','蓝色','速度线','快','无道具',true], ['谢谢老板','鞠躬','得意','橙色','星星'],
    ['先歇一会','伸懒腰 趴下','困倦','紫色','呼噜','慢'], ['求摸摸','打滚 露肚皮','开心','绿色','爱心'],
    ['太厉害了','鼓掌','得意','黄色','彩带'], ['略略略','吐舌 眨眼','调皮','绿色','泡泡']
  ].map(([caption, moves, mood, color, effect, speed='正常', prop='无道具', left=false], i) => ({
    caption, original:caption, color, effect, speed, prop, left, prompt:examples[i-6] || '',
    beats:moves.split(' ').map(move => ({ move, mood })), classic:i < 6 ? i : null
  }));

  const segmenter = new Intl.Segmenter('zh', { granularity:'grapheme' });
  const letters = s => Array.from(segmenter.segment(s), x => x.segment);
  function limit(input) {
    let result = '', n = 0;
    for (const item of segmenter.segment(input.replace(/[\r\n]+/g,' '))) {
      result += item.segment;
      if (++n === 12) break;
    }
    return result;
  }
  const describe = card => card.beats.map(b => (b.mood === '自然' ? '' : b.mood) + b.move).join(' → ');
  const lengthOf = card => card.classic == null ? card.beats.length * 8 : classics[card.classic].length;
  const delayOf = card => card.classic == null ? speeds[card.speed] : classicDelays[card.classic];
  const valid = card => card && card.classic == null && Array.isArray(card.beats) &&
    card.beats.length >= 1 && card.beats.length <= 3 &&
    card.beats.every(b => b && typeof b.move === 'string' && Object.hasOwn(poses, b.move) && moods.includes(b.mood)) &&
    Object.hasOwn(colors, card.color) && Object.hasOwn(props, card.prop) && effects.includes(card.effect) &&
    Object.hasOwn(speeds, card.speed) && typeof card.left === 'boolean' &&
    ['caption','original','prompt','color','prop','speed'].every(k => typeof card[k] === 'string' && card[k].length <= 1024);

  const sessions = new Map();
  function session(pet) {
    if (!sessions.has(pet)) {
      const collectionName = 'paw.stickers.v1.' + PETS[pet].key;
      let mine = [];
      try {
        const stored = JSON.parse(localStorage.getItem(collectionName) || '[]');
        if (Array.isArray(stored)) mine = stored.filter(valid);
      } catch { showToast('暂时无法读取本机收藏'); }
      const initial = structuredClone(featured);
      sessions.set(pet, {
        key: collectionName, collections:[initial.slice(0,6),initial.slice(6,12),initial.slice(12),mine],
        shelf:0, previous:0, index:[0,0,0,0], edit:null
      });
    }
    return sessions.get(pet);
  }

  // Commit storage before switching selection or dismissing an edit.
  function persist(state, list) {
    try {
      if (list.length) localStorage.setItem(state.key, JSON.stringify(list));
      else localStorage.removeItem(state.key);
      state.collections[3] = list;
      return true;
    } catch {
      showToast('本机保存失败，请检查可用空间后重试');
      return false;
    }
  }

  // Interpret explicit cues locally. Quoted copy never changes a movement.
  function interpret(input, card) {
    const quoted = input.match(/[“"「《]([^”"」》]*)[”"」》]/u);
    let text = input.replace(quoted?.[0] || '', '');
    const aliases = {
      '挥手|招手|打招呼|拜拜':'挥爪', '眨眨眼':'眨眼', '歪着头':'歪头', '点点头':'点头', '摇摇头':'摇头',
      '低头|弯腰|道歉':'鞠躬', '拍手|拍爪':'鼓掌', '蹦迪|跳起舞':'跳舞', '转一圈|转个圈|旋转':'转圈',
      '比个心|比爱心':'比心', '亲亲':'飞吻', '舔鼻子':'吐舌', '拜年':'作揖', '喊叫|汪汪|喵喵':'大叫',
      '敲键盘|写代码|工作':'打字', '逃跑|飞奔|开溜|冲刺|跑起来':'奔跑', '走路|漫步':'散步',
      '跳起来|跳跃|蹦起来':'起跳', '飞扑|扑向':'跳扑', '飞起来':'飞翔', '伸个懒腰':'伸懒腰', '翻滚':'打滚',
      '打盹|入睡':'睡觉', '躺下|躺平|趴着':'趴下', '偷偷走':'潜行', '闻闻':'嗅嗅', '偷看':'探头',
      '愣住|呆住':'发呆', '颤抖':'发抖', '吃饭|干饭':'吃东西', '坐着':'坐下', '仰望':'抬头',
      '难过|伤心|不开心':'委屈', '高兴|快乐|欢快':'开心', '哭|眼泪':'流泪', '愤怒':'生气', '发火|冒火':'火焰',
      '惊讶|吃惊':'震惊', '好奇|困惑':'疑惑', '害怕':'紧张', '困了|犯困':'困倦', '眩晕':'晕乎乎',
      '一朵花|玫瑰|送花':'鲜花', '网球|皮球':'小球', '魔法棒':'星星棒', '飘雪|雪花':'下雪',
      '音乐':'音符', '彩纸|庆祝':'彩带', '雨滴':'下雨', '星光|闪光':'星星', '樱花':'花瓣',
      '打呼':'呼噜', '粉红':'粉色', '薄荷绿':'绿色', '天蓝':'蓝色', '星空|夜晚':'夜空'
    };
    for (const [terms, value] of Object.entries(aliases)) text = text.replace(new RegExp(terms,'g'), value);
    const hits = words => [...text.matchAll(new RegExp(words.join('|'),'g'))]
      .filter(m => !/(?:不要|别|别再|不用)$/.test(text.slice(0,m.index)));
    const moves = hits(Object.keys(poses)).slice(0,3), feelings = hits(moods);
    const color = hits(Object.keys(colors))[0]?.[0], prop = hits(Object.keys(props))[0]?.[0];
    const effect = hits(effects)[0]?.[0];
    const speed = /慢/.test(text) ? '慢' : /快速|快点|飞快|加速|疯狂/.test(text) ? '快' : null;
    const direction = /向左|往左|朝左/.test(text) ? true : /向右|往右|朝右/.test(text) ? false : null;
    const caption = /无配文|去掉配文/.test(text) ? '' : quoted ? limit(quoted[1]) : null;
    if (!moves.length && !feelings.length && !color && !prop && !effect &&
        !speed && direction == null && caption == null) return false;
    if (moves.length) {
      card.beats = moves.map((m, i) => ({
        move:m[0], mood:feelings.filter(f => f.index <= m.index).at(-1)?.[0] ||
          (i === moves.length - 1 ? feelings[0]?.[0] : null) || '自然'
      }));
    } else if (feelings.length) {
      card.beats.forEach(b => { b.mood = feelings[0][0]; });
    }
    card.effect = effect || (moves.length ? { '睡觉':'呼噜','比心':'爱心','奔跑':'速度线','跳舞':'音符' }[moves.at(-1)[0]] || '无特效' : card.effect);
    card.color = color || card.color;
    card.prop = prop || (moves.length ? '无道具' : card.prop);
    card.speed = speed || card.speed;
    card.left = direction ?? card.left;
    card.caption = caption ?? card.caption;
    return true;
  }

  // Eye landmarks from PortraitFit in PawWardrobe.swift, in 320px atlas space.
  // Negative spacing denotes the single visible eye of a side profile.
  const eyes = [
    [
      [181,89,37,-0.23], [181,90,37,-0.23], [176,88,37,-0.23], [172,86,37,-0.23], [267,138,-32,0.05], [266,135,-32,0.05],
      [267,144,-32,0.05], [266,136,-32,0.05], [169,94,41,-0.24], [164,94,41,-0.24], [104,206,44,-0.22], null,
      [221,81,29,-0.26], [240,84,31,-0.22], [176,55,36,-0.17], [174,77,37,-0.18], [268,138,-31,0], [269,136,-30,-0.09],
      [260,171,-28,0], [269,153,-30,0.03], [220,235,-28,0.14], [244,200,24,-0.18], [153,37,-25,-0.59], null,
      [257,160,-31,0.68], [261,209,-29,0.65], [255,171,-31,0.73], [243,222,-27,0.61], [270,265,-27,0.61], [250,203,-28,0.51],
      [253,253,-31,0.82], [261,269,-31,0.75], [247,44,-30,-0.42], [201,106,-25,-0.33], [190,43,-26,-0.35], [203,44,-26,-0.4],
      [172,116,28,0], [219,111,24,-0.08], [246,99,-31,0.19], [274,114,-28,0.14], [275,187,-31,0.35], [277,156,-28,0.21],
      [278,209,-27,0.54], [269,56,-30,-0.1], [253,192,-29,0.72], [260,249,-30,0.73], [260,183,-30,0.12], [255,77,-34,0.16]
    ],
    [
      [124,79,38,-0.08], [124,80,38,-0.08], [127,83,38,-0.18], [125,82,38,-0.18], [287,181,-20,0.1], [287,181,-20,0.1],
      [287,181,-20,0.1], [287,181,-20,0.1], [159,95,46,-0.09], [154,97,46,-0.09], [88,238,43,-0.16], null,
      [225,75,28,-0.11], [274,106,33,-0.11], [151,54,31,-0.17], [166,77,36,-0.13], [287,187,-19,0.09], [268,190,-19,-0.02],
      [273,205,-17,0.12], [282,194,-20,0.1], [224,231,-25,-0.07], [277,230,23,-0.14], [193,36,-20,-0.51], null,
      [257,165,-27,0.59], [264,231,-23,0.42], [255,165,-27,0.59], [250,240,-21,0.49], [268,277,-22,0.38], [256,230,-21,0.45],
      [246,256,-28,0.47], [253,275,-27,0.59], [275,56,-24,-0.42], [220,139,-19,-0.28], [190,34,-20,-0.44], [213,47,-21,-0.52],
      [174,118,29,0], [227,114,27,-0.08], [264,103,-25,0.14], [287,117,-20,0.07], [285,171,-23,0.21], [289,174,-20,0.09],
      [276,225,-20,0.07], [282,85,-22,0.03], [264,196,-24,0.47], [266,249,-27,0.52], [264,173,-27,0.17], [255,68,-30,0.24]
    ],
    [
      [198,93,46,-0.11], [188,96,46,-0.11], [186,94,46,-0.11], [177,92,46,-0.15], [281,180,-25,0.16], [281,176,-25,0.16],
      [271,182,-24,0.14], [281,179,-25,0.16], [183,102,51,-0.11], [176,100,51,-0.02], [227,179,52,-0.13], null,
      [230,80,32,-0.14], [268,104,35,-0.05], [173,56,35,-0.11], [170,86,40,-0.11], [284,177,-23,0.09], [283,178,-23,0.03],
      [270,196,-19,0.14], [284,184,-22,0.14], [207,204,-25,-0.09], [257,228,29,-0.14], [192,48,-20,-0.44], null,
      [258,166,-27,0.59], [266,224,-24,0.56], [253,168,-27,0.72], [242,231,-21,0.56], [270,278,-21,0.59], [262,211,-21,0.4],
      [248,256,-29,0.61], [259,276,-27,0.59], [273,56,-23,-0.42], [218,120,-20,-0.38], [192,35,-20,-0.4], [208,45,-21,-0.44],
      [170,122,27,0], [222,118,25,-0.09], [264,109,-25,0.19], [284,118,-23,0.21], [282,156,-22,0.12], [284,167,-20,0.05],
      [274,209,-20,0.28], [275,62,-24,0.09], [253,194,-27,0.59], [257,246,-28,0.63], [270,182,-25,0.17], [250,71,-28,0.26]
    ]
  ];

  function canvas(w, h = w) {
    const el = document.createElement('canvas');
    el.width = w; el.height = h;
    return el;
  }
  function line(ctx, x, y, dx, dy, color, width=10) {
    ctx.strokeStyle = color; ctx.lineWidth = width; ctx.lineCap = 'round';
    ctx.beginPath(); ctx.moveTo(x,y); ctx.lineTo(x+dx,y+dy); ctx.stroke();
  }
  function oval(ctx, x, y, rx, ry, color) {
    ctx.fillStyle = color; ctx.beginPath(); ctx.ellipse(x,y,rx,ry,0,0,TAU); ctx.fill();
  }
  const glimmer = new Path2D('M 0 -1 C .05 -.26 .27 -.05 .88 0 Q .08 .06 0 1 Q -.08 .06 -.88 0 Q -.08 -.06 0 -1 Z');
  const heart = new Path2D('M 0 -.43 C -.54 -1.3 -1.94 -.39 0 1 C 1.94 -.39 .54 -1.3 0 -.43 Z');
  const drop = new Path2D('M 0 -1 C -.25 -.46 -1.1 .91 0 1 C 1.1 .91 .25 -.46 0 -1 Z');
  function shape(ctx, path, x, y, size, color, angle=0) {
    ctx.save(); ctx.translate(x,y); ctx.rotate(angle); ctx.scale(size,size);
    ctx.fillStyle = color; ctx.fill(path); ctx.restore();
  }
  function symbol(ctx, value, x, y, size, color='', angle=0) {
    ctx.save(); ctx.translate(x,y); ctx.rotate(angle);
    ctx.font = color ? `900 ${size}px "Segoe UI", sans-serif` : `${size}px "Segoe UI Emoji", "Apple Color Emoji", sans-serif`;
    ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    ctx.fillStyle = color || '#342337';
    if (color) {
      ctx.strokeStyle = '#fff'; ctx.lineJoin = 'round'; ctx.lineWidth = size * .105;
      ctx.strokeText(value,0,0);
    }
    ctx.fillText(value,0,0); ctx.restore();
  }

  function face(ctx, mark, mood) {
    if (!mark || mood === '自然') return;
    const [x,y,spread,angle] = mark;
    ctx.save(); ctx.translate(x,y); ctx.rotate(angle);
    ctx.scale(Math.abs(spread),Math.abs(spread));
    if (mood === '酷酷' && spread > 0) line(ctx,-.3,0,.6,0,'#212235',.1);
    for (const side of spread > 0 ? [-1,1] : [0]) {
      const ex = side/2, sign = side || -1;
      if (['开心','害羞','心动','调皮','得意'].includes(mood)) {
        const cheek = ex + sign*.19;
        oval(ctx,cheek,.285,.26,.105,mood === '害羞' ? '#ff5573ba' : '#ff55737e');
        for (const d of [-.1,0,.1]) line(ctx,cheek+d-.025,.33,.05,-.09,'#fff6e9',.032);
        if (mood === '心动') shape(ctx,heart,ex,0,.215,'#ed3863');
      } else if (mood === '委屈' || mood === '流泪') {
        const r = mood === '流泪' ? .28 : .19;
        shape(ctx,drop,ex,.08+r,r,'#53c8ff');
        oval(ctx,ex-.04,.05+r*1.5,.03,.04,'#fff');
      } else if (mood === '酷酷') {
        oval(ctx,ex,0,.405,.28,'#202235'); line(ctx,ex-.2,.02,.12,-.13,'#999daf',.05);
      } else if (mood === '困倦') {
        oval(ctx,ex,.18,.2,.05,'#4c4d9a88');
      } else if (mood === '晕乎乎') {
        ctx.beginPath(); ctx.moveTo(ex,0);
        for (let i=1; i<=36; i++) ctx.lineTo(ex+.007*i*Math.cos(i*.35),.007*i*Math.sin(i*.35));
        ctx.strokeStyle = '#402a53'; ctx.lineWidth = .06; ctx.stroke();
      } else {
        const dy = (mood === '生气' ? -.19 : mood === '紧张' ? .12 : 0)*sign;
        const top = mood === '疑惑' && side > 0 ? -.4 : -.25;
        for (const [ink,w] of [['#fff',.1],['#422734',.06]]) {
          ctx.beginPath(); ctx.moveTo(ex-.21,top-dy/2);
          ctx.quadraticCurveTo(ex,top-(mood === '生气' ? 0 : .13),ex+.21,top+dy/2);
          ctx.strokeStyle = ink; ctx.lineWidth = w; ctx.stroke();
        }
      }
    }
    ctx.restore();
  }

  // Composite at atlas scale with extra room for hats, then fit the visible
  // pixels. Cache the outlined sprites across previews and GIF frames.
  function portrait(art, frame, mood) {
    const key = frame + mood;
    if (art.sprites.has(key)) return art.sprites.get(key);
    const layer = canvas(512), pen = layer.getContext('2d', { willReadFrequently:true });
    pen.save();
    drawDressed(pen,art.pet,frame,256,448,320,1,art.look);
    pen.restore();
    pen.translate(96,146);
    if (mood !== '酷酷' || !art.look[2]) face(pen,eyes[art.pet][frame],mood);
    pen.resetTransform();
    const rgba = pen.getImageData(0,0,512,512).data;
    let l=512, t=512, r=-1, b=-1;
    for (let i=0; i<512*512; i++) {
      if (rgba[i*4+3] < 40) continue;
      const x = i & 511, y = i >> 9;
      l = Math.min(l,x); r = Math.max(r,x); t = Math.min(t,y); b = y;
    }
    if (r < 0) throw new Error('未能读取宠物动作，请重试');
    const output = canvas(r-l+21,b-t+21), edge = output.getContext('2d');
    const dx = 10-l, dy = 10-t;
    for (let i=0; i<12; i++) {
      const a = i*TAU/12;
      edge.drawImage(layer,dx+5*Math.cos(a),dy+5*Math.sin(a));
    }
    edge.globalCompositeOperation = 'source-in';
    edge.fillStyle = 'white'; edge.fillRect(0,0,output.width,output.height);
    edge.globalCompositeOperation = 'source-over';
    edge.drawImage(layer,dx,dy);
    if (art.sprites.size >= 32) art.sprites.delete(art.sprites.keys().next().value);
    art.sprites.set(key,output);
    return output;
  }

  function background(ctx, card, phase) {
    const [top,bottom,ink] = colors[card.color];
    const wash = ctx.createLinearGradient(0,0,0,SIZE);
    wash.addColorStop(0,top); wash.addColorStop(1,bottom);
    ctx.fillStyle = wash; ctx.fillRect(0,0,SIZE,SIZE);
    const pulse = Math.sin(phase);
    const star = (x,y,r,color=ink) => shape(ctx,glimmer,x,y,r,color);
    if (card.classic === 0) {
      for (let i=0; i<3; i++) {
        const a = i*.55+.16, u = Math.cos(a), v = -Math.sin(a);
        line(ctx,349+46*u,132+46*v,(27+6*pulse)*u,(27+6*pulse)*v,ink);
      }
      star(72,125,26+5*pulse); star(48,170,15,'#fff');
    } else if (card.classic === 2) {
      for (const s of [-1,1]) {
        const x = 240+s*(154+pulse*6);
        line(ctx,x,112,s*27,25,ink); line(ctx,x+s*27,137,-s*27,25,ink);
      }
      for (let i=0; i<3; i++) {
        ctx.globalAlpha = .45+.4*Math.cos(phase-i*1.2);
        oval(ctx,357+29*i,273,7.5,7.5,ink);
      }
      ctx.globalAlpha = 1;
    } else if (card.effect === '爱心') {
      const tint = card.classic === 1 ? ink : '#e93a66';
      shape(ctx,heart,75,114-9*pulse,40+3*pulse,tint,-.26);
      shape(ctx,heart,404,157+8*pulse,30-4*pulse,tint,.25);
      shape(ctx,heart,374,75-10*pulse,18,tint,.38);
      star(48,206,15,'#fff');
    } else if (card.effect === '彩带') {
      for (let i=0; i<12; i++) {
        line(ctx,(i<6?51:400)+23*Math.sin(i*2.41),335-(i%6)*49-9*Math.sin(phase+i),
          13*Math.cos(i+phase),-16,[ink,'#fff','#198e83'][i%3]);
      }
      star(100,57,22+3*pulse,'#fff'); star(375,86,26-3*pulse);
    } else if (card.effect === '速度线') {
      ctx.save();
      if (card.left) { ctx.translate(SIZE,0); ctx.scale(-1,1); }
      [111,64,88].forEach((w,i) => line(ctx,46+10*Math.sin(phase+i),91+27*i,w,0,ink));
      star(414,91,19+4*pulse,'#fff'); ctx.restore();
    } else if (card.effect === '呼噜') {
      ctx.fillStyle = ink; ctx.beginPath(); ctx.arc(372,98,44,.02,4.84);
      ctx.quadraticCurveTo(356,114,416,98); ctx.fill();
      star(78,95,24+6*pulse); star(289,110,15-3*pulse,'#fff');
      for (const offset of [0,.5]) {
        const t=(phase/TAU+offset)%1, x=125+93*t, y=137-84*t, s=11+22*t;
        ctx.globalAlpha = Math.sin(Math.PI*t);
        const color = card.color === '夜空' ? '#fff1c9' : ink;
        line(ctx,x,y-s,s,0,color,4+3*t); line(ctx,x+s,y-s,-s,s,color,4+3*t); line(ctx,x,y,s,0,color,4+3*t);
      }
      ctx.globalAlpha = 1;
    } else if (card.effect === '感叹号' || card.effect === '问号') {
      const mark = card.effect === '感叹号' ? '!' : '?';
      symbol(ctx,mark,72,112+6*pulse,91,ink,-.23);
      symbol(ctx,mark,392,78-8*pulse,70,ink,.17);
      symbol(ctx,mark,422,148+5*pulse,40,ink,.4);
    } else if (card.effect === '火焰' || card.effect === '闪电') {
      for (let i=0; i<3; i++) symbol(ctx,card.effect === '火焰' ? '🔥' : '⚡',
        [72,414,387][i],[142,198,74][i]+10*pulse,[80,60,90][i]+6*pulse,'',i*.21-.2);
    } else if (card.effect !== '无特效') {
      for (let i=0; i<16; i++) {
        const p = phase + i*2.31, f = (i*.384+phase/TAU)%1;
        const x = (i%2 ? 409 : 71)+40*Math.sin(i*5.2)+8*Math.sin(p);
        const y = 38+310*(card.effect === '泡泡' ? 1-f : f);
        const r = 7+(i%4)*4;
        switch (card.effect) {
          case '星星': star(x,50+i*20,r+6*Math.cos(p),i%3 ? ink : '#fff'); break;
          case '下雨': line(ctx,x,y,6,-18,'#509ddaca',5); break;
          case '下雪': oval(ctx,x,y,r/2,r/2,'#fff'); break;
          case '音符': if (i%3===0) symbol(ctx,i%2?'♪':'♫',x,55+i*20+12*Math.cos(p),44+i,ink,.25*Math.sin(p)); break;
          case '花瓣':
            ctx.save(); ctx.translate(x,y); ctx.rotate(p); oval(ctx,0,0,6,14,i%3 ? '#ff94b8' : '#fff'); ctx.restore(); break;
          case '泡泡':
            oval(ctx,x,y,r,r,'#fffffe52'); ctx.strokeStyle='#fff'; ctx.lineWidth=3; ctx.stroke();
            oval(ctx,x-r*.34,y-r*.34,r*.19,r*.19,'#fff'); break;
        }
      }
    }
  }

  function motion(move, i, phase) {
    const swing = Math.sin(phase), beat = Math.cos(phase), fast = Math.cos(phase*2);
    let x=0, y=0, tilt=0, scale=1, flip=false;
    switch (move) {
      case '转圈': x=36*swing; y=-24+beat*23; scale=.84+.12*beat; flip=i>=4 && i<=6; tilt=swing*.08; break;
      case '起跳': case '跳扑': {
        const t = ((i+2)%8)/4;
        y=14-(move==='起跳'?68:49)*Math.max(0,4*t*(1-t)); scale=.88;
        x=move==='起跳'?0:44*swing; break;
      }
      case '飞翔': x=38*swing; y=-18*beat; scale=.9; tilt=.09*swing; break;
      case '跳舞': case '鼓掌': x=24*beat; y=-7-11*fast; tilt=.15*beat; flip=i>=4; scale=.93; break;
      case '打滚': tilt=phase; scale=.78; x=-30*swing; break;
      case '露肚皮': tilt=-beat*.13; x=12*beat; break;
      case '歪头': tilt=-.23*beat; x=-14*beat; scale=.91; break;
      case '点头': case '作揖': y=12*fast; tilt=-.036*fast; scale=.95+.03*fast; break;
      case '跺脚': y=-12+14*fast; tilt=-.065*beat; scale=.92; break;
      case '摇头': x=15*fast; tilt=-fast*.09; break;
      case '发抖': x=i%2?-6:6; tilt=-.025*fast; break;
      case '探头': x=78-50*beat; y=28-36*beat; tilt=-.21; scale=.89; break;
      case '奔跑': case '散步': case '潜行': x=(move==='奔跑'?25:15)*swing; y=-4*fast; scale=.92; break;
      case '嗅嗅': case '拍打': x=13*fast; y=-5*fast; break;
      case '鞠躬': case '伸懒腰': tilt=.08*beat; y=6*beat; break;
      case '趴下': case '睡觉': scale=.975+.025*beat; break;
      case '大叫': case '飞吻': case '发呆': case '比心': scale=.946+.054*beat; y=-5*beat; break;
      case '吃东西': case '吐舌': y=-6*fast; tilt=-.044*fast; break;
      default: y=-4*swing; tilt=move==='眨眼'?-.1*beat:0;
    }
    return { x, y, tilt, scale, flip };
  }

  function label(ctx, value) {
    ctx.save(); ctx.translate(240,425);
    ctx.font = '900 60px "Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", sans-serif';
    const metrics = ctx.measureText(value);
    const width = metrics.actualBoundingBoxLeft + metrics.actualBoundingBoxRight || metrics.width;
    const height = metrics.actualBoundingBoxAscent + metrics.actualBoundingBoxDescent || 60;
    const factor = Math.min(1,406/width,76/height);
    ctx.scale(factor,factor);
    const x = (metrics.actualBoundingBoxLeft || 0) - width/2;
    const y = ((metrics.actualBoundingBoxAscent || 50) - (metrics.actualBoundingBoxDescent || 10))/2;
    ctx.lineJoin = 'round'; ctx.lineWidth = 14; ctx.strokeStyle = '#fff';
    ctx.strokeText(value,x,y);
    ctx.lineWidth = 1.5; ctx.fillStyle = ctx.strokeStyle = '#342337';
    ctx.strokeText(value,x,y); ctx.fillText(value,x,y);
    ctx.restore();
  }

  function spriteAt(art, card, step) {
    const beat = card.beats[Math.floor(step/8)];
    const cells = card.classic == null ? poses[beat.move] :
      card.classic===0 && art.pet===0 ? baiWave : classics[card.classic];
    return portrait(art,cells[step%8],beat.mood);
  }

  function draw(ctx, art, card, step, sprite=spriteAt(art,card,step)) {
    const classic = card.classic, i = step%8;
    const { move,mood } = card.beats[Math.floor(step/8)];
    const phase = i*TAU/(classic==null ? 8 : classics[classic].length), pulse = Math.cos(phase);
    const caption = card.caption.trim();
    background(ctx,card,phase);
    const sign = card.left ? -1 : 1;
    const pos = classic == null ? motion(move,i,phase) : {
      x:classic===4 ? 10*Math.sin(phase) : 0,
      y:classic===3 ? -22*Math.max(0,pulse) : classic===2 || classic===5 ? 0 : -5*Math.sin(phase),
      tilt:0, scale:1, flip:false
    };
    const w = classic===4 || classic===5 ? 431 : 404;
    const h = classic===5 ? 220 : caption ? 333 : 392;
    const scale = Math.min(w/sprite.width,h/sprite.height)*pos.scale;
    const cx = 240+sign*pos.x;
    let cy = (caption ? 205 : 240)+pos.y;
    if (classic != null) cy = (caption?371:408)-(h-sprite.height*scale)*.36-sprite.height*scale/2+pos.y;
    ctx.save();
    if (caption) { ctx.beginPath(); ctx.rect(0,0,480,385); ctx.clip(); }
    ctx.translate(cx,cy); ctx.scale((pos.flip?-1:1)*sign*scale,scale); ctx.rotate(pos.tilt);
    ctx.shadowColor = '#39203547'; ctx.shadowBlur = 8; ctx.shadowOffsetY = 6;
    ctx.drawImage(sprite,-sprite.width/2,-sprite.height/2);
    ctx.restore();
    if (classic == null) {
      if (move==='比心') shape(ctx,heart,cx,271-8*pulse,49+7*pulse,'#ee3865',.12*Math.sin(phase));
      if (move==='飞吻') shape(ctx,heart,240+sign*(74+i*14),172-i*11,28+i*2,'#ee3865',-.18);
      if (move==='鼓掌') for (const s of [-1,1]) shape(ctx,glimmer,240+s*82,248-12*pulse,20+9*Math.cos(2*phase),'#ffc600');
      if (move==='转圈') {
        ctx.save(); ctx.setLineDash([35,9,7,9]); ctx.lineDashOffset=-phase*14;
        ctx.beginPath(); ctx.moveTo(52,248); ctx.bezierCurveTo(40,354,456,315,428,228);
        ctx.lineWidth = 5; ctx.strokeStyle = '#ffffffe6'; ctx.stroke(); ctx.restore();
      }
      if (mood==='生气' || mood==='紧张') symbol(ctx,mood==='生气'?'💢':'💦',332,118+6*pulse,54);
      if (props[card.prop]) {
        const ball = card.prop==='小球';
        symbol(ctx,props[card.prop],ball ? 240+sign*(145+40*Math.sin(phase)) : cx+sign*65,
          ball ? 339-86*(1-pulse) : (move==='吃东西'?227:292)+8*pulse,ball ? 70 : 86,'',.1*pulse);
      }
    }
    if (caption) label(ctx,caption);
  }

  let root, state, art, pet, job, pendingDelete;
  let format = 'GIF', timer = 0, step = 0, composing = false;
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  const find = selector => root?.querySelector(selector);
  const control = id => find(`[data-st="${id}"]`);
  const index = () => state.index[state.shelf];
  const collection = () => state.collections[state.shelf];
  const selected = () => collection()[index()];
  const displayed = () => state.edit?.card || selected();
  const pageStart = () => Math.floor(index()/6)*6;
  const escapeHTML = s => String(s).replace(/[&<>"']/g, c =>
    ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[c]);
  function button(id, title, content, cls='', pressed=null, disabled=false) {
    const label = escapeHTML(title);
    return `<button type="button" class="st-btn ${cls}${pressed ? ' selected' : ''}"
      data-st="${id}" data-tip="${label}" aria-label="${label}"
      ${pressed==null ? '' : `aria-pressed="${pressed}"`} ${disabled?'disabled':''}>${content}</button>`;
  }
  const tool = (id, title, glyph, cls='', disabled=false) =>
    button(id,title,icon(glyph,17),'icon-btn '+cls,null,disabled);
  const chips = (label, items, current, prefix, glyphs=[]) =>
    `<div class="st-chips well" role="group" aria-label="${label}">${items.map((item,i) =>
      button(prefix+i,item,(glyphs[i]?icon(glyphs[i],14):'')+item,'',current===i)).join('')}</div>`;

  function formats() {
    const bar = document.getElementById('sticker-format');
    if (!bar) return;
    bar.classList.add('st-formats','glass');
    bar.setAttribute('role','group'); bar.setAttribute('aria-label','导出格式');
    bar.innerHTML = ['GIF','JPG'].map((name,i) => button('format'+i,i?'静态 JPG':'循环 GIF',
      icon(i?'image':'play',15)+name,'',name===format)).join('');
    bar.onclick = e => {
      const id = e.target.closest('[data-st]')?.dataset.st;
      if (!id || !root) return;
      format = id==='format0' ? 'GIF' : 'JPG';
      formats(); footer(); repaint();
      if (!e.detail) bar.querySelector('[aria-pressed="true"]')?.focus();
    };
  }

  function gallery() {
    const mine = state.shelf===3, page = pageStart(), visible = collection().slice(page,page+6);
    const info = mine && visible.length===1;
    const card = selected();
    return `<div class="st-heading">
      ${chips('表情分类',shelves.slice(0,state.collections[3].length ? 4 : 3),state.shelf,'shelf')}
      ${button('edit','自定义表情',icon('wand',15)+'自定义','glass st-custom')}
    </div>
    <div class="st-gallery"><div class="st-grid${info?' st-single':''}" role="group" aria-label="表情预设">
      ${visible.map((item,i) => {
        const n = page+i, label = item.caption || describe(item);
        return `<div class="st-tile">
          ${button('pick'+n,label,'<canvas width="480" height="480"></canvas>','st-pick',index()===n)}
          ${tool('copy'+n,'复制「'+label+'」'+format,'copy','st-direct',!!job)}
        </div>`;
      }).join('')}
      ${info ? `<div class="st-info">${card.beats.map(({move,mood},i) =>
        `<div><b>${i+1}</b><strong>${move}</strong>${mood}</div>`).join('')}
        <span>${[card.color,card.effect,card.prop].filter(s=>!s.startsWith('无')).join(' · ')}</span>
      </div>` : ''}
    </div></div>`;
  }

  function picker(field, title, values, value, glyph) {
    return `<label class="st-picker well">${icon(glyph,15)}
      <select data-field="${field}" aria-label="${title}" data-tip="${title}">
        ${values.map(v => `<option${v===value?' selected':''}>${v}</option>`).join('')}
      </select>${icon('chevron-right',14)}</label>`;
  }

  function controls(card) {
    const n = card.beats.length;
    return `<div class="st-controls">
      <div class="st-row st-order"><strong>动作顺序</strong><span>${n}/3</span>
        ${tool('add','添加动作','plus','',n===3)}</div>
      ${card.beats.map(({move,mood},i) => `<div class="st-row">
        <span class="st-leading">${i+1}</span>
        ${picker('move'+i,`第 ${i+1} 个动作`,Object.keys(poses),move,'walk')}
        ${picker('mood'+i,`第 ${i+1} 个表情`,moods,mood,'smile')}
        ${tool('remove'+i,`移除第 ${i+1} 个动作`,'minus','',n===1)}
      </div>`).join('')}
      <div class="st-colors" role="group" aria-label="背景颜色"><span class="st-leading">${icon('palette',17)}</span>
        ${Object.entries(colors).map(([name,[a,b]],i) => button('color'+i,name,
          `<span style="background:linear-gradient(${a},${b})">${name===card.color?icon('check',16):''}</span>`,
          'st-color'+(name==='夜空'||name==='黑色'?' st-deep':''),name===card.color)).join('')}
      </div>
      <div class="st-row">${picker('effect','特效',effects,card.effect,'sparkles')}
        ${picker('prop','道具',Object.keys(props),card.prop,'gift')}</div>
      <div class="st-row"><span class="st-leading">${icon('timer',16)}</span>
        ${chips('播放节奏',Object.keys(speeds),Object.keys(speeds).indexOf(card.speed),'speed')}
        ${button('flip','左右翻转',icon('arrow-left-right',18),'icon-btn',card.left)}</div>
    </div>`;
  }

  function editor() {
    const edit = state.edit;
    const writer = `<div class="st-writer">
      <label for="st-prompt">写下动作、颜色和配文</label>
      <textarea id="st-prompt" class="well" maxlength="160" spellcheck="false"
        placeholder="开心地挥爪，粉色背景，配文“早上好”"></textarea>
      <div class="st-ideas">${[0,3,5,8].map(i => button('idea'+i,examples[i],examples[i],'glass')).join('')}</div>
    </div>`;
    return `<div class="st-heading">${chips('编辑方式',['选动作','写描述'],edit.writing?1:0,'mode',['sliders','pencil'])}
      ${tool('cancel','取消编辑','x')}</div>
      <div class="st-editor">${edit.writing ? writer : controls(edit.card)}</div>`;
  }

  function footer() {
    const editing = !!state.edit, mine = state.shelf===3;
    let status = displayed().classic == null ? describe(displayed()) : '480 × 480 像素 · 本机生成';
    let actions;
    const pages = Math.ceil(collection().length/6);
    if (pendingDelete) {
      status = '删除「'+(pendingDelete.caption || describe(pendingDelete))+'」？';
      actions = button('keep','取消删除','取消','glass st-custom')+
        button('delete','确认删除','删除','confirm-action st-custom');
    } else if (editing) {
      const name = state.edit.writing ? '生成预览' : mine ? '应用' : '存到我的';
      if (state.edit.writing) status = '可组合 1–3 个动作，配文放在引号里';
      actions = button('apply',name,name,'primary',null,state.edit.writing && !state.edit.card.prompt.trim());
    } else {
      const disabled = !!job || !art?.ready;
      if (job) status = job.delivering ? '正在处理 '+job.format+'…' : '正在生成 '+job.format+'…';
      actions = (mine && pages>1 ? `<div class="st-pagebar glass">${tool('prev','上一页表情','chevron-left')}
          ${pageStart()/6+1} / ${pages}${tool('next','下一页表情','chevron-right')}</div>` : '') +
        `<div class="st-pagebar glass">${mine ? tool('trash','删除这张表情','trash') : ''}
        ${tool('save','另存为 '+format,'download','',disabled)}</div>`+
        button('copy','复制 '+format,icon('copy',17)+'复制 '+format,'primary',null,disabled);
    }
    find('.st-footer').innerHTML = `<span class="st-status" role="status">${escapeHTML(status)}</span>${actions}`;
    root.querySelectorAll('.st-direct').forEach(btn => {
      btn.disabled = !!job || !art?.ready || !!pendingDelete;
      const label = btn.dataset.tip.replace(/(GIF|JPG)$/u, format);
      btn.dataset.tip = label; btn.setAttribute('aria-label',label);
    });
  }

  function closeMenu() {
    const menu = find('.st-menu');
    if (!menu || menu.hidden) return false;
    menu.hidden = true; control('quick').setAttribute('aria-expanded','false');
    return true;
  }
  function outside(event) {
    if (!event.target.closest?.('.st-menu, .st-quick')) closeMenu();
  }
  function updateCaption() {
    const value = displayed().caption, input = find('.st-input');
    if (input.value !== value) input.value = value;
    find('.st-count').textContent = letters(value).length+'/12';
    const clear = control('clear');
    clear.innerHTML = icon(value?'x':'rotate-ccw',15);
    clear.dataset.tip = value?'去掉配文':'恢复默认配文';
    clear.setAttribute('aria-label',clear.dataset.tip);
    clear.disabled = input.disabled || (!value && !selected().original);
    control('original').disabled = value===selected().original;
    control('blank').disabled = !value;
  }
  function setCaption(input) {
    const value = limit(input);
    if (state.shelf===3 && !state.edit) {
      const list = collection().slice();
      list[index()] = { ...selected(),caption:value };
      if (!persist(state,list)) { updateCaption(); return; }
    } else displayed().caption = value;
    updateCaption();
    const tile = control('pick'+index());
    if (tile) {
      const label = value || describe(displayed());
      tile.dataset.tip = label; tile.setAttribute('aria-label',label);
      const copy = control('copy'+index());
      copy.dataset.tip = '复制「'+label+'」'+format; copy.setAttribute('aria-label',copy.dataset.tip);
    }
    repaint(false);
  }

  function layout(focus='') {
    const locked = !!state.edit?.writing;
    composing = false;
    root.innerHTML = `<div class="st-main">
      <section class="st-left" aria-label="预览">
        <div class="st-picture well">
          <canvas class="st-preview" role="img" width="480" height="480"></canvas>
          <div class="st-loading" role="status" hidden></div>
        </div>
        <div class="st-caption well">
          ${button('quick','选择常用配文',icon('message-circle',16)+icon('chevron-right',11),'st-quick',null,locked)}
          <input type="text" class="st-input" placeholder="添加配文" aria-label="表情配文"
            autocomplete="off" spellcheck="false" ${locked ? 'disabled':''}>
          <span class="st-count"></span>${tool('clear','去掉配文','x')}
          <div class="st-menu glass" role="group" aria-label="选择常用配文" hidden>
            ${button('original','恢复默认配文','恢复默认')+button('blank','去掉配文','去掉配文')}
            ${captions.map((s,i)=>button('text'+i,s,s)).join('')}
          </div>
        </div>
      </section>
      <section class="st-panel panel" aria-label="${state.edit?'自定义表情':'选择表情'}">${state.edit?editor():gallery()}</section>
    </div><div class="st-footer"></div>`;
    const prompt = find('#st-prompt');
    if (prompt) prompt.value = state.edit.card.prompt;
    control('quick').setAttribute('aria-expanded','false');
    updateCaption(); footer(); repaint();
    if (focus) (focus==='prompt' ? prompt : control(focus))?.focus({preventScroll:true});
  }

  function loading(error) {
    const box = find('.st-loading');
    if (!box) return;
    box.hidden = !!art?.ready;
    if (!box.hidden) box.innerHTML = error ?
      '暂时无法读取宠物动作'+button('retry','重新加载','重试','glass st-custom') : '正在读取动作…';
  }
  function play() {
    clearTimeout(timer);
    if (!root || !art?.ready || document.hidden) return;
    const card = displayed(), target = find('.st-preview');
    step %= lengthOf(card);
    draw(target.getContext('2d'),art,card,step);
    target.setAttribute('aria-label',PETS[pet].name+' · '+(card.caption || describe(card)));
    if (format==='GIF' && !reduce.matches) {
      timer = setTimeout(() => {
        step++;
        try { play(); } catch { failArt(); }
      },delayOf(card)*10);
    }
  }
  function failArt() {
    if (!root || !art) return;
    art.ready = false; art.failed = true;
    clearTimeout(timer); loading(true); footer();
  }
  function repaint(reset=true, all=reset) {
    clearTimeout(timer);
    if (reset) step=0;
    loading(art?.failed);
    if (!art?.ready) return;
    try {
      play();
      root.querySelectorAll('.st-pick canvas').forEach((tile,i) => {
        if (all || pageStart()+i===index()) draw(tile.getContext('2d'),art,collection()[pageStart()+i],0);
      });
    } catch { failArt(); }
  }
  async function loadArt() {
    const current = art = { pet, look:getLook(pet).slice(), sprites:new Map(), ready:false };
    clearTimeout(timer); loading(); footer();
    try {
      await ensurePetArt(current.pet,current.look);
      if (art !== current) return;
      current.ready = true;
      repaint(); footer();
    } catch { if (art===current) failArt(); }
  }
  function refresh() {
    if (!root) return;
    if (!art || art.failed || String(getLook(pet)) !== String(art.look)) { loadArt(); return; }
    if (!art.ready) return;
    art.sprites.clear(); repaint(false,true);
  }

  async function deliver(card, action) {
    if (job || !art?.ready) return;
    const request = job = { format, cancelled:false, delivering:false };
    const source = art, snapshot = structuredClone(card);
    footer();
    try {
      const target = canvas(SIZE), ctx = target.getContext('2d',{willReadFrequently:true});
      let blob;
      if (request.format==='GIF') {
        // Pin all poses before yielding. Opening the wardrobe mid-export can
        // evict individual garment sheets from the shared atlas cache.
        const sprites = Array.from({length:lengthOf(snapshot)},(_,i) => spriteAt(source,snapshot,i));
        blob = await window.PawGIF(SIZE,SIZE,sprites.length,delayOf(snapshot),i => {
          if (request.cancelled) throw new Error();
          draw(ctx,source,snapshot,i,sprites[i]);
          return ctx.getImageData(0,0,SIZE,SIZE).data;
        });
      } else {
        draw(ctx,source,snapshot,0);
        blob = await new Promise(resolve => target.toBlob(resolve,'image/jpeg',.95));
      }
      if (request.cancelled) return;
      if (!blob) throw new Error('生成表情失败，请重试');
      request.delivering = true;
      if (root) footer();
      if (await deliverSticker(blob,action)) showToast((action==='copy'?'已复制 ':'已保存 ')+request.format);
    } catch (error) {
      if (!request.cancelled) showToast(error?.message || '导出表情失败，请重试');
    } finally {
      job = null;
      if (root) footer();
    }
  }

  function changeEdit(edit) {
    state.edit = edit;
    renderLookBar();
    formats(); layout();
  }
  function saveEdit() {
    const { card, writing } = state.edit;
    if (writing) {
      if (!interpret(card.prompt.trim(),card)) { showToast('试试「挥爪、跳舞、比心」等动作'); return; }
      state.edit.writing = false; layout(); return;
    }
    const mine = state.shelf===3, list = state.collections[3].slice();
    if (mine) list[index()] = card;
    else {
      card.original = card.caption;
      list.unshift(card);
    }
    if (!persist(state,list)) return;
    if (!mine) {
      state.previous = state.shelf;
      state.shelf = 3; state.index[3] = 0;
    }
    changeEdit(null);
    showToast(mine?'已更新表情':'已存到「我的」');
  }
  function removeCard() {
    if (!pendingDelete || pendingDelete!==selected() || state.shelf!==3) return;
    const list = collection().filter(item => item!==pendingDelete);
    if (!persist(state,list)) return;
    pendingDelete = null;
    state.index[3] = Math.max(0,Math.min(index(),list.length-1));
    if (!list.length) state.shelf = state.previous;
    layout();
  }

  function click(event) {
    const btn = event.target.closest('[data-st]');
    if (!btn || !root.contains(btn) || btn.disabled || composing) return;
    const id = btn.dataset.st, key = id.replace(/\d+$/,''), n = Number(id.slice(key.length));
    const focus = event.detail ? '' : id;
    const edit = state.edit;
    if (key==='quick') {
      if (pendingDelete) { pendingDelete=null; footer(); }
      const menu = find('.st-menu');
      menu.hidden = !menu.hidden;
      btn.setAttribute('aria-expanded',String(!menu.hidden)); return;
    }
    closeMenu();
    if (key==='delete') { removeCard(); return; }
    pendingDelete = null;
    switch (key) {
      case 'retry': loadArt(); return;
      case 'pick': state.index[state.shelf] = n; break;
      case 'shelf':
        if (n!==3) state.previous = n;
        state.shelf = n; break;
      case 'prev': case 'next': {
        const total = Math.ceil(collection().length/6);
        state.index[3] = ((pageStart()/6+(key==='prev'?-1:1)+total)%total)*6; break;
      }
      case 'trash': pendingDelete = selected(); footer(); control('keep').focus(); return;
      case 'keep': footer(); control('trash')?.focus(); return;
      case 'text': case 'original': case 'blank': case 'clear':
        setCaption(key==='text' ? captions[n] : key==='blank' || (key==='clear' && displayed().caption) ? '' : selected().original);
        footer(); if (focus) control('quick').focus(); return;
      case 'copy': case 'save': deliver(key==='copy' && id!=='copy' ? collection()[n] : selected(),key); return;
      case 'edit': changeEdit({ card:{...structuredClone(selected()), classic:null},writing:false }); return;
      case 'cancel': changeEdit(null); return;
      case 'apply': saveEdit(); return;
      case 'mode': edit.writing = n===1; layout(n===1?'prompt':focus); return;
      case 'idea': edit.card.prompt = examples[n]; layout('prompt'); return;
      case 'add': edit.card.beats.push({ move:'眨眼',mood:'自然' }); break;
      case 'remove': edit.card.beats.splice(n,1); break;
      case 'color': edit.card.color = Object.keys(colors)[n]; break;
      case 'speed': edit.card.speed = Object.keys(speeds)[n]; break;
      case 'flip': edit.card.left = !edit.card.left; break;
      default: return;
    }
    layout(focus);
  }

  function input(event) {
    const target = event.target;
    if (composing || event.isComposing || !root?.contains(target)) return;
    if (target.matches('.st-input')) {
      if (pendingDelete) { pendingDelete=null; footer(); }
      setCaption(target.value);
    } else if (target.id==='st-prompt' && state.edit?.writing) {
      state.edit.card.prompt = target.value;
      control('apply').disabled = !target.value.trim();
    }
  }
  function choice(event) {
    const field = event.target.dataset.field, card = state.edit?.card;
    if (!field || !card || !root?.contains(event.target)) return;
    if (field==='effect' || field==='prop') card[field] = event.target.value;
    else {
      const beat = card.beats[Number(field.slice(-1))];
      if (beat) beat[field.slice(0,-1)] = event.target.value;
    }
    repaint(); footer();
  }

  function escape() {
    if (!root) return false;
    if (composing) return true;
    if (closeMenu()) { control('quick').focus(); return true; }
    if (pendingDelete) { pendingDelete=null; footer(); control('trash')?.focus(); return true; }
    if (state.edit) { changeEdit(null); return true; }
    if (job) { if (!job.delivering) job.cancelled=true; return true; }
    if (document.activeElement===find('.st-input')) { document.activeElement.blur(); return true; }
    return false;
  }
  function resume() { if (root) repaint(); }
  function beginComposition() { composing = true; }
  function endComposition(event) { composing = false; input(event); }
  function leave() {
    clearTimeout(timer);
    document.removeEventListener('pointerdown',outside,true);
    document.removeEventListener('visibilitychange',resume);
    reduce.removeEventListener('change',resume);
    if (root) {
      root.onclick = root.oninput = root.onchange = null;
      root.removeEventListener('compositionstart',beginComposition);
      root.removeEventListener('compositionend',endComposition);
    }
    root = art = state = pendingDelete = null;
    composing = false;
  }
  function render(which) {
    const host = document.getElementById('stickers-studio');
    if (root && host===root && pet===which && find('.st-preview')) { formats(); refresh(); return; }
    leave();
    if (!host) return;
    root = host; pet = which; state = session(pet);
    root.onclick = click; root.oninput = input; root.onchange = choice;
    root.addEventListener('compositionstart',beginComposition);
    root.addEventListener('compositionend',endComposition);
    document.addEventListener('pointerdown',outside,true);
    document.addEventListener('visibilitychange',resume);
    reduce.addEventListener('change',resume);
    formats(); layout(); loadArt();
  }
  window.PawStickers = { render,leave,refresh,escape,hasDraft:which => !!sessions.get(which)?.edit };
})();
