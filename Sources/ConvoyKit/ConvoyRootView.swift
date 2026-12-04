import SwiftUI
import SceneKit
#if canImport(ConvoyCore)
import ConvoyCore
#endif

private enum Theme {
    static let ink = Color(red: 0.055, green: 0.11, blue: 0.13)
    static let panel = Color(red: 0.09, green: 0.16, blue: 0.18)
    static let mint = Color(red: 0.38, green: 0.91, blue: 0.79)
    static let amber = Color(red: 1, green: 0.75, blue: 0.39)
    static let muted = Color(red: 0.65, green: 0.72, blue: 0.69)
}

@MainActor
public struct ConvoyRootView: View {
    @StateObject private var session: GameSession
    @Environment(\.scenePhase) private var scenePhase
    public init() { _session = StateObject(wrappedValue: GameSession()) }
    init(session: GameSession) { _session = StateObject(wrappedValue: session) }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                sceneSurface.ignoresSafeArea().accessibilityHidden(true)
                if session.phase == .ready { menu }
                else {
                    Color.clear.contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { session.drag(translation: $0.translation.width, width: geometry.size.width) }
                            .onEnded { _ in session.endDrag() })
                        .accessibilityLabel("Игровое поле. Ведите пальцем влево или вправо")
                    gameHUD
                    if session.overdrive > 0 {
                        RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.amber.opacity(0.5), lineWidth: 4)
                            .ignoresSafeArea().allowsHitTesting(false)
                    }
                    if session.damageFlash {
                        Color.red.opacity(0.17).ignoresSafeArea().allowsHitTesting(false)
                    }
                    if session.phase == .paused { pauseOverlay }
                    if session.phase == .won || session.phase == .lost { resultOverlay }
                }
            }
            .foregroundStyle(.white)
            .font(.system(.body, design: .rounded))
            .sheet(isPresented: $session.showSettings, onDismiss: { session.saveSettings() }) { settings }
            .sheet(isPresented: $session.showWorkshop) { workshop }
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in if phase != .active { session.pause() } }
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 430, maxWidth: 560, minHeight: 740, idealHeight: 860)
        #endif
    }

    @ViewBuilder private var sceneSurface: some View {
        #if os(macOS)
        if let image = session.snapshotImage {
            Image(nsImage: image).resizable()
        } else { liveScene }
        #else
        liveScene
        #endif
    }

    private var liveScene: some View {
        SceneView(scene: session.world.scene, pointOfView: session.world.camera,
                  options: [.rendersContinuously], preferredFramesPerSecond: 60,
                  antialiasingMode: .multisampling2X)
    }

    private var menu: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Theme.ink.opacity(0.93), location: 0),
                                   .init(color: Theme.ink.opacity(0.1), location: 0.42),
                                   .init(color: Theme.ink.opacity(0.05), location: 0.57),
                                   .init(color: Theme.ink, location: 0.81)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "shield.lefthalf.filled").foregroundStyle(Theme.mint)
                        Text("OUTPOST / 07").tracking(2).font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                    Spacer()
                    iconButton("gearshape", label: "Настройки") { session.showSettings = true }
                }
                .padding(.top, 10)
                Text("ПОСЛЕДНИЙ\nКОНВОЙ")
                    .font(.system(size: 43, weight: .black, design: .rounded))
                    .tracking(-1.6).lineSpacing(-3)
                    .padding(.top, 24)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Rectangle().fill(Theme.amber).frame(width: 23, height: 2)
                    Text("СОБЕРИ ОТРЯД. ПРОБЕЙСЯ К СВОИМ.")
                        .font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1)
                        .foregroundStyle(Theme.amber)
                }.padding(.top, 13)
                Spacer(minLength: 30)
                HStack {
                    tag("01", color: Theme.mint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ШОССЕ «ПЕПЕЛ»").font(.system(size: 16, weight: .heavy))
                        Text("Орда • 50 сек до босса").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Image(systemName: "sun.haze.fill").font(.title2).foregroundStyle(Theme.amber)
                }
                .padding(16).background(Theme.panel.opacity(0.96), in: RoundedRectangle(cornerRadius: 16))
                HStack(spacing: 0) {
                    stat("ОТРЯД", value: "\(6 + session.progress.armor)", icon: "person.3.fill")
                    Spacer()
                    stat("РЕКОРД", value: "\(session.progress.bestScore)", icon: "flag.checkered")
                    Spacer()
                    stat("ДЕТАЛИ", value: "\(session.progress.credits)", icon: "hexagon.fill")
                }.padding(.vertical, 21).padding(.horizontal, 5)
                primaryButton("В БОЙ", subtitle: "Операция 01", icon: "arrow.right") { session.start() }
                Button { session.showWorkshop = true } label: {
                    HStack {
                        Image(systemName: "wrench.and.screwdriver")
                        Text("Мастерская")
                        Spacer()
                        Text("Усилить отряд").font(.system(size: 11)).foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }.font(.system(size: 13, weight: .semibold)).padding(.vertical, 18)
                }.buttonStyle(.plain)
                HStack {
                    Circle().fill(Theme.mint).frame(width: 5, height: 5)
                    Text("MVP 0.2  /  HORDE").tracking(1.4)
                    Spacer()
                    Text("ОДИН ПАЛЕЦ. ЦЕЛЫЙ ОТРЯД.").tracking(0.6)
                }.font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(Theme.muted)
                    .padding(.bottom, 10)
            }.padding(.horizontal, 25)
        }
    }

    private var gameHUD: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(session.bossHP == nil ? "ШОССЕ «ПЕПЕЛ»" : "СТРАЖ ДОРОГИ")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced)).tracking(1.2)
                    Text(session.bossHP == nil ? "НАТИСК \(session.stage) / 4" : "БОСС / ТЯЖЁЛЫЙ МЕХ")
                        .font(.system(size: 8, weight: .medium, design: .monospaced)).foregroundStyle(Theme.muted)
                }
                Spacer()
                iconButton("pause.fill", label: "Пауза") { session.pause() }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12))
                    Capsule().fill(session.bossHP == nil ? Theme.mint : Color(red: 0.96, green: 0.36, blue: 0.44))
                        .frame(width: max(0, geo.size.width * (session.bossHP ?? session.routeProgress)))
                }
            }.frame(height: 4)
            HStack(spacing: 10) {
                hudStat("person.3.fill", value: "\(session.squad)", label: "ОТРЯД", color: Theme.mint)
                hudStat("bolt.fill", value: "\(session.power)", label: "МОЩЬ", color: Theme.amber)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(String(format: "%05d", session.score)).font(.system(size: 19, weight: .bold, design: .monospaced))
                    Text("ОРУЖИЕ · \(session.weapon) УР.").font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
            }
            if session.bossHP != nil {
                Text("УКЛОНЯЙТЕСЬ ОТ КРАСНОЙ ПОЛОСЫ")
                    .font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(Theme.amber)
            }
            HStack {
                if session.combo > 2 {
                    Text("\(session.combo) В СЕРИИ").font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundStyle(Theme.amber)
                }
                Spacer()
                if session.overdrive > 0 {
                    Text("ФОРСАЖ · \(Int(ceil(session.overdrive)))с")
                        .font(.system(size: 12, weight: .black, design: .monospaced)).foregroundStyle(Theme.amber)
                } else if session.threat > 0.35 {
                    Text("ПРОРЫВ!").font(.system(size: 12, weight: .black, design: .monospaced)).foregroundStyle(.red)
                }
            }.allowsHitTesting(false)
            Spacer()
            if !session.toast.isEmpty {
                Text(session.toast).font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(session.toastIsDamage ? Color(red: 1, green: 0.48, blue: 0.5) : Theme.mint)
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .background(Theme.ink.opacity(0.9), in: Capsule())
                    .allowsHitTesting(false)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        ForEach(0..<3) { index in
                            Image(systemName: "chevron.up.square.fill")
                                .foregroundStyle(index < session.specialists ? Theme.amber : .white.opacity(0.25))
                        }
                    }
                    Text("СПЕЦИАЛИСТЫ").font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                    Text("←  ВЕДИТЕ ОТРЯД  →").font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .padding(.top, 7)
                }.allowsHitTesting(false)
                Spacer()
                Button { session.ability() } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "bolt.horizontal.circle.fill").font(.system(size: 28))
                        Text(session.cooldown > 0 ? "\(Int(ceil(session.cooldown))) СЕК" : "ИМПУЛЬС")
                            .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    }
                    .foregroundStyle(session.cooldown > 0 ? Theme.muted : Theme.ink)
                    .frame(width: 83, height: 78)
                    .background(session.cooldown > 0 ? Theme.panel : Theme.amber, in: RoundedRectangle(cornerRadius: 19))
                    .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.12)))
                }.buttonStyle(.plain).disabled(session.cooldown > 0)
                    .accessibilityLabel(session.cooldown > 0 ? "Импульс перезаряжается" : "Активировать импульс")
            }.padding(.bottom, 12)
        }
        .padding(.horizontal, 22).padding(.top, 12)
        .background(alignment: .top) {
            LinearGradient(colors: [Theme.ink.opacity(0.97), Theme.ink.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 235).ignoresSafeArea(edges: .top).allowsHitTesting(false)
        }
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Theme.ink.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .frame(height: 170).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }

    private var pauseOverlay: some View {
        overlayCard {
            Image(systemName: "pause.circle").font(.system(size: 42)).foregroundStyle(Theme.mint)
            Text("ПЕРЕДЫШКА").font(.system(size: 29, weight: .black))
            Text("Отряд ждёт вашего сигнала.").font(.system(size: 13)).foregroundStyle(Theme.muted)
            primaryButton("ПРОДОЛЖИТЬ", icon: "play.fill") { session.resume() }
            Button("Завершить забег") { session.menu() }.buttonStyle(.plain).font(.system(size: 13))
                .padding(.top, 4)
        }
    }

    private var resultOverlay: some View {
        let won = session.phase == .won
        return overlayCard {
            Text(won ? "ОПЕРАЦИЯ ВЫПОЛНЕНА" : "СИГНАЛ ПОТЕРЯН")
                .font(.system(size: 10, weight: .heavy, design: .monospaced)).tracking(2).foregroundStyle(Theme.amber)
            Image(systemName: won ? "checkmark.shield.fill" : "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 48)).foregroundStyle(won ? Theme.mint : Theme.amber)
            Text(won ? "ПУТЬ СВОБОДЕН" : "МЫ ВЕРНЁМСЯ")
                .font(.system(size: 27, weight: .black)).minimumScaleFactor(0.7).lineLimit(1)
            Text(won ? "Конвой может двигаться дальше." : "Соберите больше бойцов и используйте импульс.")
                .font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            HStack {
                stat("ОЧКИ", value: "\(session.score)", icon: "flag.checkered")
                Spacer()
                stat("ЦЕЛИ", value: "\(session.kills)", icon: "scope")
                Spacer()
                stat("ДЕТАЛИ", value: "+\(session.reward)", icon: "hexagon.fill")
            }.padding(.vertical, 10)
            primaryButton("ЕЩЁ ОДИН ЗАБЕГ", icon: "arrow.clockwise") { session.start() }
            Button("В убежище") { session.menu() }.buttonStyle(.plain).font(.system(size: 13))
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text("НАСТРОЙКИ").font(.system(size: 24, weight: .black))
                Spacer(); iconButton("xmark", label: "Закрыть") { session.showSettings = false }
            }
            Toggle("Звуковые эффекты", isOn: $session.progress.sound).tint(Theme.mint)
            #if os(iOS)
            Toggle("Вибрация", isOn: $session.progress.haptics).tint(Theme.mint)
            #endif
            Text("Собирайте цепочки +1, расстреливайте янтарные ящики для усиления оружия и синие стены для спасения пулемётчиков. Бочки взрывают толпу. Каждые 22 убийства включают форсаж. Импульс перезаряжается 10 секунд. Уходите с красной полосы и не подпускайте мехов: один удар забирает 9 бойцов.")
                .font(.system(size: 14)).foregroundStyle(Theme.muted).lineSpacing(5)
            Spacer(minLength: 0)
        }.padding(28).foregroundStyle(.white).background(Theme.ink)
            .frame(minWidth: 340, minHeight: 350).presentationDetents([.medium])
    }

    private var workshop: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("МАСТЕРСКАЯ").font(.system(size: 24, weight: .black))
                Spacer(); iconButton("xmark", label: "Закрыть") { session.showWorkshop = false }
            }
            Label("\(session.progress.credits) деталей", systemImage: "hexagon.fill")
                .foregroundStyle(Theme.amber).font(.system(size: 18, weight: .bold))
            Image(systemName: "person.3.sequence.fill").font(.system(size: 40)).foregroundStyle(Theme.mint)
            Text("Резервный отряд").font(.system(size: 22, weight: .heavy))
            Text("+1 боец в начале каждого забега. Улучшение \(session.progress.armor) из 6. Детали выдаются после победы или поражения.")
                .font(.system(size: 14)).foregroundStyle(Theme.muted).lineSpacing(4)
            primaryButton(session.progress.armor >= 6 ? "МАКСИМАЛЬНЫЙ УРОВЕН" : "УЛУЧШИТЬ · \(session.progress.upgradeCost)", icon: "plus") {
                session.upgrade()
            }.disabled(!session.progress.canUpgrade).opacity(session.progress.canUpgrade ? 1 : 0.45)
            if !session.progress.canUpgrade && session.progress.armor < 6 {
                Text("Не хватает \(session.progress.upgradeCost - session.progress.credits) деталей")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }.padding(28).foregroundStyle(.white).background(Theme.ink)
            .frame(minWidth: 340, minHeight: 480).presentationDetents([.medium, .large])
    }

    private func overlayCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            Theme.ink.opacity(0.83).ignoresSafeArea()
            VStack(spacing: 20, content: content)
                .padding(26).frame(maxWidth: 365)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 26))
                .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.1)))
                .padding(20)
        }
    }
    private func tag(_ title: String, color: Color) -> some View {
        Text(title).font(.system(size: 20, weight: .black, design: .monospaced)).foregroundStyle(color)
            .frame(width: 44, height: 44).background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
    private func iconButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold))
                .frame(width: 42, height: 42).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
    private func primaryButton(_ text: String, subtitle: String? = nil, icon: String,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(text).font(.system(size: 16, weight: .black)).tracking(0.4)
                    if let subtitle { Text(subtitle).font(.system(size: 10, weight: .medium)).opacity(0.65) }
                }
                Spacer()
                Image(systemName: icon).font(.system(size: 20, weight: .bold))
            }
            .foregroundStyle(Theme.ink).padding(.horizontal, 21).frame(height: 66)
            .background(Theme.amber, in: RoundedRectangle(cornerRadius: 17))
        }.buttonStyle(.plain)
    }
    private func stat(_ label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.system(size: 8, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(Theme.muted)
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Theme.mint)
                Text(value).font(.system(size: 18, weight: .bold, design: .monospaced))
            }
        }
    }
    private func hudStat(_ icon: String, value: String, label: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(value).font(.system(size: 22, weight: .heavy, design: .monospaced))
                Text(label).font(.system(size: 7, weight: .bold, design: .monospaced)).foregroundStyle(Theme.muted)
            }
        }.padding(.horizontal, 12).padding(.vertical, 8)
            .background(Theme.ink.opacity(0.8), in: RoundedRectangle(cornerRadius: 12))
    }
}
