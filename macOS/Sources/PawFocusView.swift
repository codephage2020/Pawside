import AppKit
import SwiftUI

private enum DiaryMetric: Int, CaseIterable, Identifiable {
    case focusMinutes, playCount
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .focusMinutes: return PawL10n.tr("专注分钟", "Focus")
        case .playCount: return PawL10n.tr("日常互动", "Play")
        }
    }
    var unit: String {
        switch self {
        case .focusMinutes: return PawL10n.tr("分钟", "min")
        case .playCount: return PawL10n.tr("次", "plays")
        }
    }
    var tint: Color {
        switch self {
        case .focusMinutes: return PawTheme.mint
        case .playCount: return PawTheme.accent
        }
    }
}

struct PawFocusView: View {
    @ObservedObject var state: AppState
    @PawViewState private var metric: DiaryMetric = .focusMinutes
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    private var clock: String { state.activeFocus == nil ? "\(state.focusMinutes):00" : state.focusClockText }
    private var clockAction: String {
        guard let focus = state.activeFocus else { return PawL10n.tr("开始专注", "Start Focus") }
        return focus.paused ? PawL10n.tr("继续专注", "Resume") : PawL10n.tr("暂停专注", "Pause")
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 610
            HStack(spacing: 18) {
                focusScene(compact: compact)
                    .frame(width: min(490, (proxy.size.width - 62) * 0.45))
                VStack(spacing: 16) {
                    today(compact: compact)
                    week
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 72).padding(.bottom, 20)
        }
        .frame(maxWidth: 1150, maxHeight: 780)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func focusScene(compact: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: compact ? 12 : 20) {
            HStack(spacing: 8) {
                if let lead = state.primarySlot {
                    PetAvatarView(member: lead.member, record: lead.record, size: 32)
                }
                Text(state.hasSquad ? PawL10n.tr("小队陪你专注", "Focusing with Squad") : PawL10n.tr("\(state.rosterTitle)陪你专注", "Focusing with \(state.rosterTitle)"))
                    .font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            .padding(.leading, 5).padding(.trailing, 14).frame(height: 42)
            .pawGlass(in: Capsule(), scenic: true)

            Spacer(minLength: 0)
            GeometryReader { proxy in
                let diameter = max(1, min(proxy.size.width - 76, proxy.size.height, 300))
                HStack(spacing: 0) {
                    if state.activeFocus == nil { step(-5) }
                    Spacer(minLength: 0)
                    dial(diameter: diameter)
                    Spacer(minLength: 0)
                    if state.activeFocus == nil { step(5) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxHeight: compact ? 230 : 292)
            Spacer(minLength: 0)

            if state.activeFocus == nil {
                quickStarts
            } else {
                Button { state.onEndFocus?() } label: {
                    Label(PawL10n.tr("结束本轮", "End Session"), systemImage: "stop.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PawTheme.danger)
                        .padding(.horizontal, 18).frame(height: 44)
                }
                .buttonStyle(PawToolStyle())
                .pawGlass(in: Capsule(), interactive: true, scenic: true)
                .accessibilityIdentifier("focus.stop")
            }
        }
        .foregroundStyle(PawTheme.ink)
        .padding(.vertical, compact ? 20 : 28)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            PawTheme.solid.overlay {
                if !opaque, contrast == .standard, let sky = NSImage(named: scheme == .dark ? "Night" : "Day") {
                    Image(nsImage: sky).resizable().scaledToFill()
                }
            }.clipShape(shape)
        }
        .overlay(shape.strokeBorder(PawTheme.glassEdge, lineWidth: 1).allowsHitTesting(false))
        .shadow(color: PawTheme.glassShade.opacity(0.65), radius: 12, y: 5)
    }

    private func step(_ delta: Int) -> some View {
        let next = state.focusMinutes + delta
        return PawTool(icon: delta > 0 ? "plus" : "minus",
                       label: delta > 0 ? PawL10n.tr("增加 5 分钟", "Add 5 minutes") : PawL10n.tr("减少 5 分钟", "Subtract 5 minutes"), size: 34) {
            state.focusMinutes = next
            PawHaptics.tick()
        }
        .pawGlass(in: Circle(), interactive: true, scenic: true)
        .disabled(!(5...60).contains(next))
        .accessibilityIdentifier(delta > 0 ? "focus.more" : "focus.less")
    }

    private func dial(diameter: CGFloat) -> some View {
        let running = state.isFocusing
        let idle = state.activeFocus == nil
        let progress = idle ? 0 : state.focusProgress
        return Button {
            PawHaptics.press()
            if idle { state.onStartFocus?(state.focusMinutes) }
            else { state.onToggleFocus?() }
        } label: {
            ZStack {
                Circle().strokeBorder(PawTheme.ink.opacity(0.12), lineWidth: 5)
                    .padding(12)
                Circle().inset(by: 14.5)
                    .trim(from: 0, to: CGFloat(progress))
                    .stroke(PawTheme.mint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduced ? nil : .linear(duration: 0.3), value: progress)
                ForEach(0..<12, id: \.self) { tick in
                    Capsule().fill(PawTheme.ink.opacity(tick % 3 == 0 ? 0.64 : 0.30))
                        .frame(width: 1.5, height: tick % 3 == 0 ? 7 : 4)
                        .offset(y: 25 - diameter / 2)
                        .rotationEffect(.degrees(Double(tick) * 30))
                }
                VStack(spacing: 8) {
                    Text(clock)
                        .font(.system(size: diameter * 0.19, weight: .semibold, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.75).lineLimit(1)
                        .frame(width: diameter * 0.72)
                    Label(clockAction, systemImage: running ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PawTheme.mint)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
        }
        .buttonStyle(PawToolStyle())
        .pawGlass(in: Circle(), interactive: true, scenic: true)
        .accessibilityLabel(clockAction)
        .accessibilityValue(clock)
        .accessibilityIdentifier("focus.clock")
    }

    private var quickStarts: some View {
        HStack(spacing: 2) {
            ForEach([15, 25, 45, 60], id: \.self) { mins in
                Button {
                    state.focusMinutes = mins
                    PawHaptics.press()
                    state.onStartFocus?(mins)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "play.fill").font(.system(size: 9))
                        Text(PawL10n.tr("\(mins) 分", "\(mins) min")).font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(PawToolStyle())
                .pawHint(PawL10n.tr("开始 \(mins) 分钟专注", "Focus for \(mins) minutes"))
                .accessibilityIdentifier("focus.start.\(mins)")
            }
        }
        .padding(5)
        .pawGlass(in: Capsule(), scenic: true)
        .frame(maxWidth: 340)
    }

    private func today(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 15 : 21) {
            HStack {
                Text(PawL10n.tr("今天", "Today")).font(.system(size: 17, weight: .bold))
                Spacer()
                let playing = state.activeToy == .bubbles
                Button { state.playOrStop(.bubbles) } label: {
                    Label(playing ? PawL10n.tr("收起泡泡", "Stop bubbles") : PawL10n.tr("吹泡泡", "Bubbles"), systemImage: playing ? "stop.fill" : "bubbles.and.sparkles")
                }
                .buttonStyle(PawSoftButtonStyle(active: playing, tint: PawTheme.mint,
                                                softFill: PawTheme.mintSoft, compact: true))
                .help(PawL10n.tr("轻晃鼠标吹出泡泡", "Move the pointer gently to blow bubbles"))
            }
            HStack(spacing: 8) {
                count("timer", "\(state.todayStats.minutes)", PawL10n.tr("专注分钟", "Focus (min)"), PawTheme.mint)
                count("bubbles.and.sparkles", "\(state.todayStats.catches)", PawL10n.tr("扑泡泡", "Catches"), PawTheme.mint)
                count("heart.fill", "\(state.todayStats.pets)", PawL10n.tr("摸摸头", "Pats"), PawTheme.accent)
                count("fork.knife", "\(state.todayStats.snacks)", PawL10n.tr("喂零食", "Treats"), PawTheme.gold)
            }
        }
        .foregroundStyle(PawTheme.ink)
        .padding(compact ? 17 : 22)
        .background(LiquidGlassSurface(radius: 26))
    }

    private func count(_ icon: String, _ value: String, _ title: String, _ tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .frame(height: 20).foregroundStyle(tint)
            Text(value).font(.system(size: 24, weight: .semibold, design: .rounded).monospacedDigit())
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }

    private var week: some View {
        let week = state.weekStats
        let values = week.map { metric == .focusMinutes ? $0.minutes : $0.playCount }
        let total = values.reduce(0, +)
        let peak = values.max() ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(PawL10n.tr("近 7 天", "Past 7 days")).font(.system(size: 17, weight: .bold))
                    Text(dateRangeLabel(week)).font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                }
                Spacer(minLength: 4)
                NeuSegmentedPicker(items: DiaryMetric.allCases, selection: $metric,
                                   title: { $0.title }, tint: metric.tint, compact: true, floatingGlass: true)
                    .frame(width: 164)
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text("\(total)").font(.system(size: 25, weight: .semibold, design: .rounded).monospacedDigit())
                Text(metric.unit).font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.muted)
                if total == 0 {
                    Spacer(minLength: 2)
                    Text(metric == .focusMinutes ? PawL10n.tr("完成一轮后计入时长", "Minutes count after a session ends") : PawL10n.tr("记录扑泡泡、摸头和喂食次数", "Bubble catches, pats and treats"))
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                }
            }
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(week.indices, id: \.self) { index in
                    dayColumn(week[index], value: values[index], peak: peak)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(PawL10n.tr("近七天\(metric.title)", "\(metric.title) over the past week"))
        }
        .foregroundStyle(PawTheme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LiquidGlassSurface(radius: 26))
    }

    /// Daily totals are discrete. Keep each number next to its date and
    /// use the same baseline for days with activity and days without it.
    private func dayColumn(_ day: PawDay, value: Int, peak: Int) -> some View {
        let isToday = Calendar.current.isDateInToday(day.id)
        let label = dayLabel(day.id)
        let detail = metric == .focusMinutes
            ? PawL10n.tr("\(day.rounds) 轮专注，共 \(value) 分钟", "Focus sessions: \(day.rounds), \(value) min total")
            : PawL10n.tr("扑泡泡 \(day.catches) 次，摸摸头 \(day.pets) 次，喂零食 \(day.snacks) 次", "\(day.catches) catches, \(day.pets) pats, \(day.snacks) treats")
        return VStack(spacing: 8) {
            GeometryReader { proxy in
                let height = max(1, proxy.size.height - 22)
                let width = min(30, proxy.size.width * 0.58)
                let bar = max(0, min(1, CGFloat(value) / CGFloat(max(1, peak)))) * height
                ZStack(alignment: .bottom) {
                    Capsule().fill(PawTheme.well.opacity(0.70))
                        .frame(width: width, height: height)
                        .overlay(Capsule().strokeBorder(PawTheme.border.opacity(0.55), lineWidth: 0.6))
                    if value > 0 {
                        RoundedRectangle(cornerRadius: min(width / 2, bar / 2), style: .continuous)
                            .fill(LinearGradient(colors: [metric.tint, metric.tint.opacity(0.73)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: width, height: max(2, bar))
                            .overlay(Capsule().strokeBorder(PawTheme.glassEdge.opacity(0.42), lineWidth: 0.8))
                    } else {
                        Capsule().fill(isToday ? metric.tint : PawTheme.muted.opacity(0.55))
                            .frame(width: width * 0.48, height: 2)
                            .padding(.bottom, 6)
                    }
                    if peak > 0 {
                        Text("\(value)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(value == peak ? metric.tint : PawTheme.ink)
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .offset(y: -bar - 5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .animation(reduced ? nil : .easeOut(duration: 0.22), value: metric)
            }
            Text(label)
                .font(.system(size: 12, weight: isToday ? .bold : .medium))
                .foregroundStyle(isToday ? metric.tint : PawTheme.muted)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .help("\(label) · \(detail)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(detail)
    }

    private func dateRangeLabel(_ week: [PawDay]) -> String {
        guard let first = week.first?.id, let last = week.last?.id else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: PawL10n.isEnglish ? "en_US" : "zh_CN")
        f.dateFormat = PawL10n.tr("M月d日", "MMM d")
        return "\(f.string(from: first)) – \(f.string(from: last))"
    }

    private func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return PawL10n.tr("今天", "Today") }
        let f = DateFormatter()
        f.locale = Locale(identifier: PawL10n.isEnglish ? "en_US" : "zh_CN")
        f.dateFormat = "E"
        return f.string(from: date)
    }
}
