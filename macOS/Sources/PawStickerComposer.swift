import Foundation

/// A small, editable score. It contains no photos, rendered frames or executable instructions.
struct PawStickerScene: Codable, Hashable, Sendable {
    enum Move: String, Codable, CaseIterable, Sendable {
        case wave = "挥爪", wink = "眨眼", tilt = "歪头", nod = "点头", shake = "摇头"
        case bow = "鞠躬", clap = "鼓掌", dance = "跳舞", spin = "转圈", heart = "比心"
        case kiss = "飞吻", lick = "吐舌", beg = "作揖", call = "大叫", type = "打字"
        case sprint = "奔跑", stroll = "散步", leap = "起跳", pounce = "跳扑", fly = "飞翔"
        case stretch = "伸懒腰", roll = "打滚", belly = "露肚皮", sleep = "睡觉", lie = "趴下"
        case sneak = "潜行", bat = "拍打", sniff = "嗅嗅", peek = "探头", stare = "发呆"
        case stomp = "跺脚", shiver = "发抖", eat = "吃东西", sit = "坐下", lookUp = "抬头"
    }
    enum Mood: String, Codable, CaseIterable, Sendable {
        case plain = "自然", joy = "开心", shy = "害羞", loving = "心动", cry = "流泪", sad = "委屈"
        case angry = "生气", confused = "疑惑", shocked = "震惊", nervous = "紧张", cool = "酷酷"
        case tired = "困倦", cheeky = "调皮", dizzy = "晕乎乎", proud = "得意"
    }
    enum Effect: String, Codable, CaseIterable, Sendable {
        case none = "无", hearts = "爱心", stars = "星星", party = "彩带", music = "音符"
        case fire = "火焰", rain = "下雨", snow = "下雪", bubbles = "泡泡", petals = "花瓣"
        case speed = "速度线", lightning = "闪电", question = "问号", surprise = "感叹号", sleep = "呼噜"
    }
    enum Palette: String, Codable, CaseIterable, Sendable {
        case honey = "橙色", pink = "粉色", mint = "绿色", ice = "蓝色", lilac = "紫色"
        case cherry = "红色", lemon = "黄色", night = "夜空", white = "白色", dark = "黑色"
    }
    enum Prop: String, Codable, CaseIterable, Sendable {
        case none = "无", fish = "小鱼", ball = "小球", cake = "蛋糕", flower = "鲜花"
        case gift = "礼物", coffee = "咖啡", envelope = "红包", star = "星星棒"
    }
    enum Tempo: String, Codable, CaseIterable, Sendable {
        case slow = "慢", regular = "正常", fast = "快"
        var delay: Double { self == .fast ? 0.08 : (self == .slow ? 0.20 : 0.13) }
    }
    struct Beat: Codable, Hashable, Sendable {
        var move: Move
        var mood: Mood
    }
    var beats: [Beat]
    var effect: Effect
    var palette: Palette
    var prop: Prop
    var tempo: Tempo
    var left: Bool

    // The raw values are part of saved sticker recipes. Translate only for display.
    static func label(_ raw: String) -> String {
        PawL10n.isEnglish ? englishLabels[raw] ?? raw : raw
    }

    private static let englishLabels = [
        "挥爪":"Wave", "眨眼":"Wink", "歪头":"Head tilt", "点头":"Nod", "摇头":"Shake head",
        "鞠躬":"Bow", "鼓掌":"Clap", "跳舞":"Dance", "转圈":"Spin", "比心":"Heart",
        "飞吻":"Kiss", "吐舌":"Tongue out", "作揖":"Beg", "大叫":"Shout", "打字":"Type",
        "奔跑":"Run", "散步":"Walk", "起跳":"Jump", "跳扑":"Pounce", "飞翔":"Fly",
        "伸懒腰":"Stretch", "打滚":"Roll", "露肚皮":"Belly up", "睡觉":"Sleep", "趴下":"Lie down",
        "潜行":"Sneak", "拍打":"Swipe", "嗅嗅":"Sniff", "探头":"Peek", "发呆":"Stare",
        "跺脚":"Stomp", "发抖":"Shiver", "吃东西":"Eat", "坐下":"Sit", "抬头":"Look up",
        "自然":"Neutral", "开心":"Happy", "害羞":"Shy", "心动":"Loving", "流泪":"Tearful",
        "委屈":"Sad", "生气":"Angry", "疑惑":"Confused", "震惊":"Shocked", "紧张":"Nervous",
        "酷酷":"Cool", "困倦":"Sleepy", "调皮":"Cheeky", "晕乎乎":"Dizzy", "得意":"Proud",
        "无":"None", "爱心":"Hearts", "星星":"Stars", "彩带":"Confetti", "音符":"Music",
        "火焰":"Flames", "下雨":"Rain", "下雪":"Snow", "泡泡":"Bubbles", "花瓣":"Petals",
        "速度线":"Speed lines", "闪电":"Lightning", "问号":"Question", "感叹号":"Surprise", "呼噜":"Zzz",
        "橙色":"Orange", "粉色":"Pink", "绿色":"Green", "蓝色":"Blue", "紫色":"Purple",
        "红色":"Red", "黄色":"Yellow", "夜空":"Night", "白色":"White", "黑色":"Black",
        "小鱼":"Fish", "小球":"Ball", "蛋糕":"Cake", "鲜花":"Flower", "礼物":"Gift",
        "咖啡":"Coffee", "红包":"Red packet", "星星棒":"Wand", "慢":"Slow", "正常":"Normal", "快":"Fast"
    ]

    var description: String {
        beats.map { beat in
            let mood = beat.mood == .plain ? "" : Self.label(beat.mood.rawValue) + PawL10n.tr("", " ")
            return mood + Self.label(beat.move.rawValue)
        }.joined(separator: " → ")
    }
}

struct PawStickerCard: Codable, Hashable, Identifiable, Sendable {
    enum Art: Codable, Hashable, Sendable {
        case classic(PawSticker)
        case scene(PawStickerScene)
    }
    let id: String
    var art: Art
    let prompt: String
    let original: String
    var caption: String

    init(_ item: PawSticker, caption: String? = nil) {
        id = "classic-\(item.id)"
        art = .classic(item)
        prompt = ""
        original = item.caption
        self.caption = caption ?? item.caption
    }

    init(scene: PawStickerScene, prompt: String, caption: String, id: String = UUID().uuidString) {
        self.id = id
        self.art = .scene(scene)
        self.prompt = prompt
        original = caption
        self.caption = caption
    }

    var title: String {
        switch art {
        case .classic(let item): return item.caption
        case .scene(let scene): return scene.description
        }
    }
    var delay: Double {
        switch art {
        case .classic(let item): return item.delay
        case .scene(let scene): return scene.tempo.delay
        }
    }
    var fileTitle: String {
        let text = PawSticker.clean(caption).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return text.isEmpty || text.utf8.count > 180 || text.contains("\0") ? PawSticker.clean(title) : text
    }

    static var ideas: [(String, String)] { PawL10n.isEnglish ? englishIdeas : chineseIdeas }

    private static let englishIdeas = [
        ("Happy spin, then a finger heart on pink", "For you"),
        ("Lie down in the rain with sad tears", "Hug me"),
        ("Angry stomp with flames", "Grrr!"),
        ("Tilt your head, confused, with a question mark", "Huh?"),
        ("Shy peek with a flower", "Miss you"),
        ("Dance fast with music notes", "Let’s dance"),
        ("Stare in shock, then run to the left with speed lines", "Oops!"),
        ("Bow with twinkling stars", "Thanks!"),
        ("Sleepy stretch, then lie down on purple", "Break time"),
        ("Happy roll, then belly up on green", "Pet me"),
        ("Proud clap with confetti", "Bravo!"),
        ("Cheeky tongue out, then wink with bubbles", "Hehe")
    ]
    private static let chineseIdeas = [
        ("开心地转圈，再比心，粉色背景", "送你一颗心"),
        ("委屈地趴下，眼泪汪汪，天上下雨", "哄哄我嘛"),
        ("生气地跺脚，头顶冒火", "我生气了！"),
        ("一脸疑惑地歪头，冒出问号", "啊？"),
        ("害羞地探头，送你一朵花", "偷偷想你"),
        ("疯狂跳舞，周围飘着音符", "嗨起来！"),
        ("先愣住，震惊地往左逃跑，速度线", "打扰了"),
        ("认真鞠躬，周围闪着星星", "谢谢老板"),
        ("困倦地伸懒腰，然后躺平，紫色背景", "先歇一会"),
        ("开心地打滚，露肚皮，绿色背景", "求摸摸"),
        ("得意地鼓掌，满天彩带", "太厉害了"),
        ("调皮地吐舌头，眨眨眼，吹泡泡", "略略略"),
    ]
    @MainActor private static var cached: (english: Bool, cards: [PawStickerCard])?
    @MainActor static var featured: [PawStickerCard] {
        let english = PawL10n.isEnglish
        if let cached, cached.english == english { return cached.cards }
        let cards = PawSticker.allCases.map { PawStickerCard($0) }
        + ideas.enumerated().compactMap { index, entry -> PawStickerCard? in
            guard let card = PawStickerComposer.local(entry.0), case .scene(let scene) = card.art else { return nil }
            return PawStickerCard(scene: scene, prompt: entry.0, caption: entry.1, id: "idea-\(index)")
        }
        cached = (english, cards)
        return cards
    }
}

extension String {
    fileprivate func has(_ terms: String) -> Bool {
        terms.split(separator: "|").contains { contains($0) }
    }
}

enum PawStickerComposer {
    typealias Move = PawStickerScene.Move
    typealias Mood = PawStickerScene.Mood
    typealias Beat = PawStickerScene.Beat
    typealias Effect = PawStickerScene.Effect
    typealias Palette = PawStickerScene.Palette
    typealias Prop = PawStickerScene.Prop
    typealias Tempo = PawStickerScene.Tempo

    // Direct cues also work on older Macs and keep explicit actions and quoted text intact.
    private static let movement: [(Move, String)] = [
        (.wave, "挥爪|挥手|打招呼|招手|再见|拜拜|招财|挥挥|摆手|wave|bye|hello"),
        (.wink, "眨眼|眨眨眼|抛媚眼|眨一只眼|wink|blink"), (.tilt, "歪头|歪着头|歪脑袋|歪歪头|歪了歪头|tilt"),
        (.nod, "点头|点点头|同意|nod"), (.shake, "摇头|摇摇头|拒绝|不同意|shake head"),
        (.bow, "鞠躬|道歉|磕头|低头|弯腰|bow"), (.clap, "鼓掌|拍手|拍爪|拍巴掌|拍拍手|clap"),
        (.dance, "跳舞|尬舞|摇摆|蹦迪|扭屁股|蹦跶|扭动|扭一扭|舞蹈|跳起舞|dance|dancing"),
        (.spin, "转圈|转个圈|转一圈|转两圈|转一转|旋转|原地转|兜圈|spin|twirl"),
        (.heart, "比心|比个心|比爱心|做个心|比了个心|比个爱心|finger heart|🫶"),
        (.kiss, "飞吻|亲亲|亲一口|亲一下|么么哒|吻你|kiss"), (.lick, "吐舌|伸舌|舔|略略|tongue|lick"),
        (.beg, "作揖|拜年|祈祷|双手合十|许愿|拜托|求求|抱拳|beg|pray"),
        (.call, "大叫|喊叫|吼|呼喊|喵喵|汪汪|叫唤|张嘴|大笑|咆哮|尖叫|meow|bark|shout"),
        (.type, "打字|敲键盘|敲代码|码字|工作|加班|写代码|typing|coding|keyboard"),
        (.sprint, "奔跑|跑|开溜|溜走|狂奔|飞奔|冲刺|冲出去|疾驰|run|sprint|dash"),
        (.stroll, "走路|散步|走过|慢走|漫步|走开|走来|摇尾巴|walk"),
        (.pounce, "跳扑|扑向|扑过去|扑上去|扑倒|扑球|飞扑|追球|追着|抓住|pounce|chase"),
        (.leap, "起跳|跳起来|跳起|蹦起来|跳跃|跳高|跳一下|蹦蹦|蹦跳|跳一跳|跳到|原地跳|跳两下|jump|bounce"),
        (.fly, "起飞|飞翔|飞天|飞起来|飞到|升空|fly|soar"),
        (.stretch, "伸懒腰|伸个懒腰|伸展|伸腰|拉伸|stretch"), (.roll, "打滚|滚来滚去|翻滚|翻跟头|翻个跟头|滚一圈|roll"),
        (.belly, "露肚|肚皮朝天|露出肚|四脚朝天|仰躺|belly"), (.sleep, "睡|打盹|打瞌睡|晚安|打呼|做梦|zzz|sleep|nap"),
        (.lie, "趴下|趴着|趴在|趴地|躺下|躺平|瘫倒|瘫着|趴倒|卧倒|躺着|躺倒|lie down|flop"),
        (.sneak, "潜行|蹑手蹑脚|偷偷走|匍匐|sneak"), (.bat, "拍打|拍球|抓挠|伸爪|出拳|挥拳|一巴掌|swipe"),
        (.sniff, "嗅|闻闻|闻一闻|sniff"), (.peek, "探头|探出|探个头|探脑袋|冒头|偷看|躲猫猫|peek"),
        (.stare, "发呆|愣住|发愣|呆住|放空|凝视|盯着|石化|stare"),
        (.stomp, "跺脚|跺爪|踩地|踩奶|stomp"), (.shiver, "发抖|颤抖|抖动|瑟瑟|哆嗦|打颤|shiver|tremble"),
        (.eat, "吃|啃|干饭|喝|咬|馋|eat|drink"), (.sit, "坐下|坐着|正坐|坐好|蹲坐|sit"),
        (.lookUp, "抬头|仰头|仰望|往上看|望天|look up"),
    ]
    private static let feelings: [(Mood, String)] = [
        (.cry, "哭|落泪|流泪|眼泪|泪汪汪|泪目|泪水|痛哭|哭泣|cry|tears|😭|🥹"),
        (.angry, "生气|愤怒|不爽|恼火|气鼓鼓|发火|气愤|暴怒|气炸|炸毛|气呼呼|气死|超凶|凶狠|angry|mad|😡"),
        (.sad, "委屈|可怜|伤心|难过|失落|沮丧|忧伤|悲伤|委委屈屈|不开心|撅嘴|难受|sad|🥺|😢"),
        (.shy, "害羞|脸红|羞涩|腼腆|不好意思|含羞|shy|blush|☺️"),
        (.nervous, "紧张|害怕|瑟瑟|惊恐|慌|尴尬|心虚|恐惧|吓|冒汗|流汗|冷汗|scared|nervous|😰"),
        (.shocked, "震惊|吃惊|惊讶|目瞪口呆|惊呆|瞪大|惊喜|惊吓|惊慌|shock|surpris|😱"),
        (.confused, "迷惑|疑惑|困惑|问号|不解|懵|茫然|好奇|纳闷|confus|curious|🤔|❓"),
        (.cool, "酷酷|耍酷|冷酷|墨镜|高冷|帅气|cool|😎"), (.dizzy, "晕|眩|转晕|头昏|dizzy|😵"),
        (.tired, "犯困|好困|困了|困得|累|疲惫|困倦|哈欠|无力|没精神|打盹|tired|sleepy|😴"),
        (.loving, "心动|深情|爱意|星星眼|爱心眼|爱你|喜欢|花痴|撒娇|loving|love|😍|🥰"),
        (.cheeky, "调皮|俏皮|坏笑|搞怪|得瑟|鬼脸|淘气|捣蛋|cheeky|😜"),
        (.proud, "骄傲|得意|自信|傲娇|proud"), (.joy, "笑|开心|高兴|兴奋|欢快|快乐|兴高采烈|愉快|喜悦|乐呵|乐得|欢呼|欢乐|happy|joy|laugh|smile|😊|😂"),
    ]
    private static let effects: [(Effect, String)] = [
        (.none, "无特效|不要特效|去掉特效|不加特效|干净背景"), (.snow, "下雪|飘雪|雪花|snow|❄"),
        (.rain, "下雨|雨天|雨滴|淋雨|雨中|rain"), (.fire, "冒火|火焰|喷火|着火|火苗|燃烧|烈火|fire|🔥"),
        (.music, "音符|音乐|music|🎵"), (.party, "彩带|彩纸|庆祝|礼花|彩屑|烟花|confetti|🎉"),
        (.bubbles, "泡泡|气泡|bubble|🫧"), (.petals, "花瓣|樱花|落花|花雨|petal|🌸"),
        (.lightning, "闪电|打雷|雷电|雷劈|lightning|⚡"), (.speed, "速度线|风一样|残影|speed lines"),
        (.question, "问号|？？|❓|question mark"), (.surprise, "感叹号|❗|exclamation mark"), (.sleep, "呼噜|zzz"),
        (.hearts, "撒爱心|爱心|桃心|红心|小心心|满屏心|冒心|粉红心|hearts|💕|❤️"), (.stars, "闪光|星星|星光|闪闪|闪亮|闪耀|星点|sparkle|stars|✨"),
    ]
    private static let props: [(Prop, String)] = [
        (.ball, "小球|皮球|足球|网球|毛线球|玩球|追球|拍球|扑球|ball|🎾"),
        (.cake, "蛋糕|生日|cake|🎂"), (.fish, "小鱼|吃鱼|鱼干|鲜鱼|fish|🐟"),
        (.flower, "鲜花|玫瑰|一朵花|送花|花束|flower|🌹"), (.gift, "礼物|礼盒|gift|🎁"),
        (.coffee, "咖啡|奶茶|拿铁|coffee|☕"), (.envelope, "红包|压岁钱|🧧|red packet"), (.star, "魔法棒|星星棒|仙女棒|wand"),
    ]
    private static let colors: [(Palette, String)] = [
        (.night, "夜空|星空|夜晚|深蓝色|night"), (.pink, "粉色|粉红|粉背景|粉粉|粉底|pink"),
        (.honey, "橙色|橘色|暖色|orange"), (.mint, "绿色|浅绿|薄荷绿|绿底|青色|green"),
        (.lilac, "紫色|淡紫|紫底|purple"), (.cherry, "红色|红底|大红|red background"),
        (.lemon, "黄色|黄底|金色|yellow"), (.ice, "蓝色|蓝底|天蓝|blue"),
        (.white, "白色|白底|纯白|white"), (.dark, "黑色|黑底|纯黑|black"),
    ]

    private static func hits<T>(_ source: String, _ vocabulary: [(T, String)]) -> [T] {
        // Use the longest phrase at each position and skip explicit negations.
        var matches: [(Range<String.Index>, T)] = []
        for (item, terms) in vocabulary {
            for term in terms.split(separator: "|") {
                guard let range = source.range(of: term) else { continue }
                let before = source[..<range.lowerBound]
                if ["不想", "不要", "别", "不要再", "不用", "别再", "不需要", "别让它", "不要让它"].contains(where: before.hasSuffix) { continue }
                if term.first?.isASCII == true {
                    if before.last?.isASCII == true && before.last?.isLetter == true { continue }
                    let after = source[range.upperBound...].first
                    if after?.isASCII == true && after?.isLetter == true
                        && !["ing", "ning", "ed", "s"].contains(where: source[range.upperBound...].hasPrefix)
                    {
                        continue
                    }
                }
                matches.append((range, item))
            }
        }
        matches.sort { a, b in a.0.lowerBound == b.0.lowerBound ? a.0.upperBound > b.0.upperBound : a.0.lowerBound < b.0.lowerBound
        }
        var last = source.startIndex
        return matches.compactMap { r, value in
            guard r.lowerBound >= last else { return nil }
            last = r.upperBound
            return value
        }
    }

    struct Request {
        let prompt: String
        let text: String
        let caption: String?
        let steps: [Beat]
        let mood: Mood?
        let effect: Effect?
        let prop: Prop?
        let palette: Palette?
        let tempo: Tempo?
        let left: Bool
        init(_ input: String) {
            let trimmed = String(input.prefix(160)).trimmingCharacters(in: .whitespacesAndNewlines)
            prompt = trimmed
            var body = trimmed
            let noWords = body.lowercased().has(
                "不加字|不要文字|不要配文|不要字|去掉文字|不带字|无文字|无配文|无字|不加文字|不配字|不带文字|不加配文|不要字幕|纯图|no text|no caption")
            let patterns = [
                #"(?:(?:配文|配字|写上|字样|台词|文字|字幕|说|caption)\s*[:：为是]?\s*)?[「“『"]([^」”』"]*)[」”』"]"#,
                #"caption\s*:?\s*['‘]([^'’]*)['’]"#,
                #"(?:配文|配字|写上|字样|台词|文字|字幕|caption)\s*[:：为是]?\s*([^，,。\n]+)"#,
            ]
            var quote: String?
            for pattern in patterns {
                if let match = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive).firstMatch(
                    in: body, range: NSRange(body.startIndex..., in: body)),
                    let whole = Range(match.range, in: body), let phrase = Range(match.range(at: 1), in: body)
                {
                    quote = PawSticker.clean(String(body[phrase]))
                    body.removeSubrange(whole)
                    break
                }
            }
            caption = noWords ? "" : quote
            let text = body.lowercased()
            self.text = text
            let mood = hits(text, feelings).first
            self.mood = mood
            let groups = text.replacingOccurrences(
                of: #"然后|接着|随后|最后|再(?!见)|，|,|。|；|;|then"#, with: "|", options: .regularExpression
            ).split(separator: "|")
            var found: [Beat] = []
            for group in groups {
                let local = String(group)
                let feeling = hits(local, feelings).first ?? mood ?? .plain
                let actionText = local.replacingOccurrences(of: "泪汪汪", with: "泪").replacingOccurrences(of: "吃惊", with: "惊讶")
                for move in hits(actionText, movement) where found.last?.move != move && found.count < 3 {
                    found.append(Beat(move: move, mood: feeling))
                }
            }
            steps = found
            effect = hits(text, effects).first
            prop = hits(text, props).first
            palette = hits(text, colors).first
            tempo = text.has("慢慢|缓慢|慢动作|慢一点|轻轻|慢悠悠|slow") ? .slow : (text.has("疯狂|快速|飞快|快点|加速|急速|猛地|超快|fast|quick") ? .fast : nil)
            left = text.has("向左|往左|朝左|从右到左|to the left|leftward")
        }

        func build(
            suggested: [Beat] = [], decoration: Effect? = nil, object: Prop? = nil,
            tone: Palette? = nil, speed: Tempo? = nil, words: String? = nil
        ) -> PawStickerCard? {
            let feeling = mood ?? suggested.first?.mood ?? .plain
            let base: [Beat]
            if !steps.isEmpty {
                base = steps.map { Beat(move: $0.move, mood: $0.mood == .plain ? feeling : $0.mood) }
            } else if !suggested.isEmpty {
                base = suggested.prefix(3).map { Beat(move: $0.move, mood: mood ?? $0.mood) }
            } else {
                guard mood != nil || effect != nil || prop != nil else { return nil }
                let action: Move
                switch feeling {
                case .angry: action = .stomp
                case .cry, .sad: action = .lie
                case .loving: action = .heart
                case .shy: action = .peek
                case .nervous: action = .shiver
                case .tired: action = .sleep
                case .joy: action = .dance
                case .shocked: action = .call
                case .cheeky: action = .lick
                default: action = prop == .ball ? .pounce : .tilt
                }
                base = [Beat(move: action, mood: feeling)]
            }
            let move = base[0].move
            let fallback = defaults(base.contains(where: { $0.move == .heart }) ? .heart : move, feeling)
            let scene = PawStickerScene(
                beats: base, effect: effect ?? decoration ?? fallback.0,
                palette: palette ?? tone ?? fallback.1, prop: prop ?? object ?? .none,
                tempo: tempo ?? speed ?? (move == .sleep ? .slow : .regular), left: left)
            let proposed = PawSticker.clean(words ?? "")
            return PawStickerCard(scene: scene, prompt: prompt, caption: caption ?? (proposed.isEmpty ? fallback.2 : proposed))
        }
    }

    private static func defaults(_ move: Move, _ mood: Mood) -> (Effect, Palette, String) {
        switch mood {
        case .angry: return (.fire, .cherry, PawL10n.tr("气鼓鼓！", "Grrr!"))
        case .cry, .sad: return (.rain, .ice, PawL10n.tr("呜呜呜", "Boo-hoo"))
        case .confused: return (.question, .lilac, PawL10n.tr("怎么啦？", "What’s up?"))
        case .loving, .shy: return (.hearts, .pink, PawL10n.tr("贴贴", "Hugs"))
        case .nervous: return (.lightning, .lilac, PawL10n.tr("有点慌", "Uh-oh"))
        case .shocked: return (.surprise, .lemon, PawL10n.tr("什么！", "What?!"))
        case .tired: return (.sleep, .night, PawL10n.tr("好困呀", "So sleepy"))
        case .dizzy: return (.stars, .lilac, PawL10n.tr("晕乎乎", "Dizzy"))
        default: break
        }
        switch move {
        case .spin, .dance: return (.music, .lilac, PawL10n.tr("摇起来！", "Let’s dance"))
        case .kiss, .heart: return (.hearts, .pink, PawL10n.tr("爱你呀", "Love you"))
        case .sleep: return (.sleep, .night, PawL10n.tr("晚安啦", "Good night"))
        case .sprint, .pounce, .fly: return (.speed, .ice, PawL10n.tr("冲呀！", "Let’s go!"))
        case .eat, .sniff: return (.stars, .honey, PawL10n.tr("好香呀", "Yum!"))
        case .clap, .leap, .roll: return (.party, .lemon, PawL10n.tr("好耶！", "Yay!"))
        case .wave, .nod: return (.stars, .mint, PawL10n.tr("收到！", "Got it!"))
        case .bow, .beg: return (.stars, .pink, PawL10n.tr("拜托啦", "Please?"))
        case .shake: return (.surprise, .cherry, PawL10n.tr("不要嘛", "No thanks"))
        case .type: return (.speed, .mint, PawL10n.tr("忙着呢", "Busy!"))
        case .lie, .belly: return (.bubbles, .ice, PawL10n.tr("躺平啦", "Time out"))
        default: return (.stars, .honey, mood == .joy ? PawL10n.tr("开心！", "Hooray!") : PawL10n.tr("嘿嘿", "Hehe"))
        }
    }

    static func local(_ input: String) -> PawStickerCard? { Request(input).build() }

    static func compose(_ input: String, useModel: Bool = true) async throws -> PawStickerCard {
        let request = Request(input)
        guard !request.text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty else {
            throw PetFailure(PawL10n.tr("写下动作或心情，比如「委屈地趴下」。", "Describe a move or mood, like “lie down looking sad”."))
        }
        try Task.checkCancellation()
        guard let result = request.build() else { throw PetFailure(PawL10n.tr("试试更具体的动作或表情，比如「害羞地探头送花」。", "Try a specific action such as “a shy peek with a flower”.")) }
        return result
    }
}
