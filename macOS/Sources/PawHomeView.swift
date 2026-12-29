import AppKit
import SwiftUI

/// The meadow keeps the center clear for the pets, including at minimum size.
struct PawHomeView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @PawViewState private var playing: PhotoActivity?
    private let activities: [PhotoActivity] = [.petting, .snack, .stretch, .lick, .belly, .jump]
    var body: some View {
        ZStack(alignment: .bottom) {
            MeadowStageView(
                pets: state.assignedSlots.map(\.slot),
                skyMode: state.stageSky,
                focusCalm: state.isFocusing,
                revision: state.stageRevision,
                activity: state.lastStageActivity,
                activityNonce: state.stageActivityNonce,
                topSafeInset: 72,
                bottomSafeInset: 82,
                clipRadius: 0
            )
            .ignoresSafeArea()

            PawGlassGroup(spacing: 6) {
                HStack(spacing: 14) {
                    placementBar
                    activityBar
                    toyBar
                }
            }
            .padding(.bottom, 20)
        }
        .onDisappear { state.endMeadowDemo() }
        .task(id: state.stageActivityNonce) {
            guard let action = playing else { return }
            do { try await Task.sleep(for: .seconds(action.duration)) } catch { return }
            playing = nil
        }
    }

    private var placementBar: some View {
        let spot = PawPlacement(rawValue: state.corner) ?? .follow
        return HStack(spacing: 2) {
            MeadowKey(icon: state.hasSquad ? "person.2" : "arrow.left.arrow.right",
                      title: state.hasSquad ? "编辑小队" : "换下一只", selected: state.isShifting) {
                state.shiftToNext()
            }
            Menu {
                ForEach(PawPlacement.allCases) { option in
                    Button {
                        state.onSetCorner?(option.rawValue)
                    } label: {
                        Label(option.title, systemImage: spot == option ? "checkmark" : option.icon)
                    }
                }
            } label: {
                Image(systemName: spot.icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(PawTheme.ink)
                    .contentShape(Circle())
            }
            .menuStyle(.button).buttonStyle(PawToolStyle()).menuIndicator(.hidden)
            .pawHint("桌面位置 · \(spot.title)")
            MeadowKey(icon: state.stageSky.icon, title: "光线 · \(state.stageSky.title)") {
                let next = (state.stageSky.rawValue + 1) % StageSkyMode.allCases.count
                state.stageSky = StageSkyMode(rawValue: next) ?? .auto
            }
            .contextMenu {
                ForEach(StageSkyMode.allCases) { mode in
                    Button { state.stageSky = mode } label: {
                        Label(mode.title, systemImage: mode == state.stageSky ? "checkmark" : mode.icon)
                    }
                }
            }
        }
        .padding(6)
        .pawGlass(in: Capsule(), scenic: true)
    }

    private var activityBar: some View {
        HStack(spacing: 4) {
            MeadowKey(icon: "hand.wave", title: state.desktopHidden ? "显示并打招呼" : "打招呼") {
                state.onGreet?()
            }
            ForEach(activities, id: \.rawValue) { activity in
                MeadowKey(icon: activity.icon, title: activity.title, selected: playing == activity,
                          gesture: activity) {
                    playing = activity
                    state.triggerActivity(activity, onDesktop: !state.desktopHidden)
                }
                .accessibilityIdentifier("meadow.gesture.\(activity.rawValue)")
                .accessibilityHint(state.desktopHidden ? "仅在草坪上互动" : "草坪和桌面同步互动")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .pawGlass(in: Capsule(), scenic: true)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: playing)
    }

    private var toyBar: some View {
        HStack(spacing: 2) {
            ForEach(ActiveToy.choices, id: \.self) { toy in
                let active = state.activeToy == toy
                MeadowKey(icon: active ? "stop.fill" : toy.icon,
                          title: active ? "停止\(toy.title)" : toy.title,
                          selected: active, tint: PawTheme.mint) {
                    state.playOrStop(toy)
                }
                .accessibilityIdentifier("meadow.toy.\(toy)")
                .accessibilityHint(state.desktopHidden ? "开始时显示桌宠" : "再次点击收起")
            }
        }
        .padding(6)
        .pawGlass(in: Capsule(), scenic: true)
    }
}

/// A short, immediate hover label disambiguates less familiar pet gestures.
private struct MeadowKey: View {
    let icon: String
    let title: String
    var selected = false
    var tint = PawTheme.accent
    var gesture: PhotoActivity? = nil
    var action: () -> Void

    var body: some View {
        Button {
            PawHaptics.press()
            action()
        } label: {
            Group {
                if let gesture, [.lick, .stretch, .belly, .jump].contains(gesture) {
                    PetGestureGlyph(gesture: gesture)
                        .stroke(style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                        .frame(width: 24, height: 24)
                } else {
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .medium))
                        .symbolVariant(selected ? .fill : .none)
                }
            }
            .foregroundStyle(selected ? tint : PawTheme.ink)
            .frame(width: 40, height: 40)
            .background {
                if selected { NeuCircleInset(depth: 2.4, fill: PawTheme.glassSelection) }
            }
        }
        .buttonStyle(PawToolStyle())
        .pawHint(title, style: .floating)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Twenty-four point line drawings for actions without a matching system symbol.
struct PetGestureGlyph: Shape {
    let gesture: PhotoActivity

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func line(_ points: (CGFloat, CGFloat)...) {
            for (i, xy) in points.enumerated() {
                let point = CGPoint(x: xy.0, y: xy.1)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
        }
        func curve(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat) {
            p.addQuadCurve(to: .init(x: x, y: y), control: .init(x: cx, y: cy))
        }
        switch gesture {
        case .lick:
            line((3, 10), (4, 3), (9, 6))
            curve(15, 6, 12, 5)
            line((15, 6), (20, 3), (21, 10))
            curve(17, 18, 23, 16)
            line((3, 10), (3, 11))
            curve(7, 18, 2, 16)
            line((8, 11), (8.1, 11.2))
            line((16, 11), (16.1, 11.2))
            line((10, 15), (14, 15), (14, 18.5))
            curve(10, 18.5, 12, 23)
            line((10, 18.5), (10, 15))
        case .belly:
            line((3, 14), (3, 9), (6, 11), (9, 9), (10, 14))
            curve(3, 14, 6.5, 20)
            line((9, 16), (11, 18))
            curve(20, 15, 20, 20)
            line((20, 15), (20, 12))
            curve(16.5, 12, 18, 9)
            line((16.5, 12), (15.5, 13), (14, 11))
            curve(11, 11, 12.5, 8)
            line((20, 16), (22, 14))
            line((10, 5), (11, 6))
            line((15, 6), (16, 4.5))
        case .stretch:
            line((2, 18), (9, 18))
            curve(16, 12, 13, 18)
            line((16, 12), (19, 18), (22, 18), (20, 9))
            curve(15, 8, 18, 5)
            line((15, 8), (10, 12), (9, 9), (6, 11), (3, 10), (4, 15), (6, 15))
            line((19, 8), (21, 6))
            curve(18, 4, 22, 2)
        case .jump:
            line((3, 19), (7, 13))
            curve(11, 11, 8, 11)
            line((11, 11), (14, 8), (13, 4), (17, 6), (20, 4), (21, 9))
            curve(17, 12, 21, 12)
            line((17, 12), (21, 12))
            curve(21, 15, 23, 13.5)
            line((21, 15), (16, 15), (12, 18), (9, 18), (7, 21))
            line((7, 13), (5, 13))
            curve(3, 9, 1, 13)
        default: break
        }
        return p.applying(.init(scaleX: rect.width / 24, y: rect.height / 24))
    }
}
