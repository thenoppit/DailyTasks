import SwiftUI
import AppKit

//  DailyTasks — daily to-do list in the macOS menu bar.
//  Restyled with the shared "Stardew × Mole" tokens from Theme.swift (the
//  same file as SymbolMenuBar's, so the two apps stay visual siblings).
//  This app's own accent is SOFT SKY BLUE (Symbol Salad is amber, Timber is
//  leafy green). Data model, tasks.json format and all behaviour unchanged.

/// Layout constants shared by the views and the SelfTest pins, so the
/// hover-clamp geometry (§1) is tested against the real numbers, not
/// copies of them.
enum DTLayout {
    static let panelWidth: CGFloat = 360
    static let panelPadding: CGFloat = 14
    /// Horizontal slack inside the scroll view for the hover scale. The row
    /// scales up by `rowHoverScale`; the overflow per side must fit inside
    /// this inset or the scroll view's clip eats the row's edges — the §1
    /// bug was a row exactly as wide as its clip, so any scale > 1.0 lost
    /// both sides.
    static let listInset: CGFloat = 3
    static let rowHoverScale: CGFloat = 1.012
    /// Meadow band: 32x3 grid at 10pt cells.
    static let meadowWidth: CGFloat = 320
    static let meadowHeight: CGFloat = 30

    static var rowWidth: CGFloat { panelWidth - 2 * panelPadding - 2 * listInset }
    /// Horizontal overflow per side when a row is hovered.
    static var hoverOverflow: CGFloat { rowWidth * (rowHoverScale - 1) / 2 }
}

struct Task: Codable, Identifiable {
    var id: String
    var text: String
    var missed: Bool
    /// Completion. Additive: tasks saved before this existed decode as
    /// not-done, so the live tasks.json keeps loading untouched.
    var done: Bool
    var created: Date

    // Tolerate tasks saved by older versions (no `missed`, no `done`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        missed = try c.decodeIfPresent(Bool.self, forKey: .missed) ?? false
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
    }

    init(id: String, text: String, missed: Bool, done: Bool = false, created: Date) {
        self.id = id
        self.text = text
        self.missed = missed
        self.done = done
        self.created = created
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, missed, done, created
    }
}

struct StoreData: Codable {
    var date: String
    var tasks: [Task]
    /// Consecutive days on which at least one task was completed. Ends on
    /// `lastCountedDay`, so a rollover can tell whether yesterday counted
    /// without doing any date arithmetic of its own.
    var streak: Int
    var lastCountedDay: String?

    init(date: String, tasks: [Task], streak: Int = 0, lastCountedDay: String? = nil) {
        self.date = date
        self.tasks = tasks
        self.streak = streak
        self.lastCountedDay = lastCountedDay
    }

    // Tolerant: a store written before the streak existed has neither key.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(String.self, forKey: .date)
        tasks = try c.decodeIfPresent([Task].self, forKey: .tasks) ?? []
        streak = try c.decodeIfPresent(Int.self, forKey: .streak) ?? 0
        lastCountedDay = try c.decodeIfPresent(String.self, forKey: .lastCountedDay)
    }

    private enum CodingKeys: String, CodingKey {
        case date, tasks, streak, lastCountedDay
    }
}

final class TaskStore: ObservableObject {
    @Published var tasks: [Task] = []
    @Published var streak: Int = 0
    @Published var lastCountedDay: String? = nil
    /// Set when a load or tick actually rolled the day over, so the panel can
    /// say so out loud instead of silently reshuffling the list underneath
    /// the user. Cleared by `acknowledgeRollover()`.
    @Published var rolledOverFrom: String? = nil
    private let fileURL: URL

    init() {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent()
        fileURL = parent.appendingPathComponent("tasks.json")
        load()
    }

    private var today: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// The single rollover path. Both `load()` and `tick()` go through here so
    /// the two can no longer drift apart — the old pair disagreed about
    /// whether an already-missed task should be re-marked.
    ///
    /// Returns true when the day actually changed, so callers can skip a
    /// pointless write.
    @discardableResult
    private func rollOverIfNeeded(_ stored: StoreData) -> Bool {
        guard stored.date != today else { return false }
        let from = stored.date

        // Done tasks are finished, and this is a *daily* list, so they clear.
        // Incomplete ones carry forward as MISSED — which is what bounds the
        // pile: without the done flag it could only ever grow.
        var carried: [Task] = []
        for t in stored.tasks where !t.done {
            var t = t
            if !t.missed { t.missed = true }
            carried.append(t)
        }
        tasks = carried

        // A streak is consecutive days with at least one completion, so it
        // survives only if something was actually finished on the day that
        // just ended. `stored.date` IS that day, so this needs no calendar
        // arithmetic and no wall-clock guessing.
        if lastCountedDay != from { streak = 0 }

        rolledOverFrom = from
        return true
    }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(StoreData.self, from: data) {
            tasks = stored.tasks
            streak = stored.streak
            lastCountedDay = stored.lastCountedDay
            rollOverIfNeeded(stored)
            save()
            return
        }
        tasks = []
        streak = 0
        lastCountedDay = nil
        save()
    }

    func save() {
        let data = StoreData(date: today, tasks: tasks,
                             streak: streak, lastCountedDay: lastCountedDay)
        if let encoded = try? JSONEncoder().encode(data) {
            try? encoded.write(to: fileURL)
        }
    }

    func isMissed(_ t: Task) -> Bool { t.missed }

    func add(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        tasks.append(Task(id: UUID().uuidString, text: trimmed, missed: false, created: Date()))
        save()
    }

    func remove(_ t: Task) {
        tasks.removeAll { $0.id == t.id }
        save()
    }

    /// Complete / un-complete a task. Completing the *first* one of a day
    /// extends the streak; later ones the same day leave it alone. Un ticking
    /// does not retract the streak — the day did happen.
    func toggleDone(_ t: Task) {
        guard let idx = tasks.firstIndex(where: { $0.id == t.id }) else { return }
        tasks[idx].done.toggle()
        if tasks[idx].done, lastCountedDay != today {
            streak += 1
            lastCountedDay = today
        }
        save()
    }

    /// Drop the finished ones. Separate from rollover so the list can be
    /// tidied mid-day instead of waiting for midnight.
    func clearDone() {
        tasks.removeAll { $0.done }
        save()
    }

    func acknowledgeRollover() { rolledOverFrom = nil }

    /// Called periodically so open tasks roll over to MISSED at midnight.
    /// Now a no-op unless the day actually changed: the old version decoded
    /// and re-encoded tasks.json on every fire whether or not anything had
    /// happened, in an app that is meant to run all day.
    func tick() {
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(StoreData.self, from: data) else { return }
        guard rollOverIfNeeded(stored) else { return }
        save()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    var iconAnimator: IconAnimator!
    let store = TaskStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            // Pixel checkbox — template image, auto-tinted, crisp at 1x/2x.
            // Rests on the final (ticked) frame of the tick animation.
            btn.image = PixelIcon.menuIcon(PixelIcon.checkTick.last!)
            btn.title = ""
            btn.action = #selector(togglePopover)
            btn.target = self
            btn.sendAction(on: .leftMouseUp)
        }

        // The tick draws itself in only while the panel is open, then holds.
        // Idle = no timer, no redraws.
        iconAnimator = IconAnimator(
            button: statusItem.button,
            frames: PixelIcon.checkTick.map { PixelIcon.menuIcon($0) },
            interval: 0.16,
            holdLast: true
        )
        iconAnimator?.applyResting()

        popover = NSPopover()
        popover.behavior = .transient
        let view = ContentView(store: store)
        let controller = NSHostingController(rootView: view)
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: 360, height: 460)
        popover.delegate = self
    }

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            iconAnimator?.applyResting()
        } else if let btn = statusItem.button {
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
            iconAnimator?.start()
        }
    }

    // Outside clicks close a transient popover without touching
    // togglePopover(); this is the reliable place to park the icon.
    func popoverDidClose(_ notification: Notification) {
        iconAnimator?.applyResting()
    }
}

struct ContentView: View {
    @ObservedObject var store: TaskStore
    @State private var text = ""
    @State private var refreshCounter = 0
    @State private var addHovered = false
    // @FocusState, not @State: .focused() takes a FocusState<Bool>.Binding,
    // and a plain @State Bool only gives a Binding<Bool>.
    @FocusState private var inputFocused: Bool

    // One publisher for the view's whole life. The old raw
    // Timer.scheduledTimer in onAppear was never invalidated and was
    // re-created on every popover open — a slow leak in an app that runs
    // all day. autoconnect() cancels the subscription when the view goes
    // away, so reopening the panel can no longer stack timers.
    private let tickTimer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    // Three buckets now, not two. `done` is what makes the split meaningful:
    // before it, "open" and "missed" were the only states and finishing a
    // task meant deleting it.
    var openTasks: [Task] { store.tasks.filter { !$0.missed && !$0.done } }
    var missedTasks: [Task] { store.tasks.filter { $0.missed && !$0.done } }
    var doneTasks: [Task] { store.tasks.filter { $0.done } }

    /// True when every outstanding task is finished — the moment worth
    /// celebrating. An empty list does not count.
    private var allClear: Bool {
        !store.tasks.isEmpty && openTasks.isEmpty && missedTasks.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
                .padding(.horizontal, DTLayout.listInset)

            if let from = store.rolledOverFrom {
                rolloverBanner(from)
                    .padding(.horizontal, DTLayout.listInset)
            }

            HStack(spacing: 8) {
                TextField("Add a task…", text: $text)
                    .textFieldStyle(.plain)
                    .font(Theme.body(13, .medium))
                    .foregroundStyle(Theme.cream)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: Theme.radiusCard).fill(Theme.surface))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusCard)
                            .strokeBorder(inputFocused ? Theme.sky : Theme.stroke.opacity(0.6),
                                          lineWidth: inputFocused ? 1.5 : 1)
                    )
                    .focused($inputFocused)
                    .onSubmit { addTask() }

                Button(action: addTask) {
                    Text("Add")
                        .font(Theme.display(13, .bold))
                        .foregroundColor(Theme.bgBottom)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.radiusCard)
                                .fill(Theme.sky.opacity(addHovered ? 1.0 : 0.88))
                        )
                        .scaleEffect(addHovered ? 1.03 : 1.0)
                }
                .buttonStyle(.plain)
                .onHover { addHovered = $0 }
                .animation(.easeOut(duration: 0.12), value: addHovered)
            }
            .padding(.horizontal, DTLayout.listInset)

            Divider()
                .overlay(Theme.cream.opacity(0.10))
                .padding(.horizontal, DTLayout.listInset)

            // §2: a sliver of farm between the input and the list — the
            // tasks grow from this horizon. Fixed, not scrolled, and quiet:
            // the tasks are the hero.
            Image(nsImage: PixelArt.cached("meadow", PixelArt.meadow,
                                           palette: PixelArt.meadowPalette,
                                           pointWidth: DTLayout.meadowWidth))
                .interpolation(.none)
                .resizable()
                .frame(width: DTLayout.meadowWidth, height: DTLayout.meadowHeight)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, DTLayout.listInset)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    sectionHeader(text: "OPEN — DUE BY MIDNIGHT (\(openTasks.count))",
                                  icon: PixelArt.sun, palette: PixelArt.sunPalette)

                    if openTasks.isEmpty {
                        Text(doneTasks.isEmpty
                             ? "Nothing open. Add a task above."
                             : "All clear. Nice.")
                            .font(Theme.body(12))
                            .foregroundColor(Theme.creamFaint)
                    } else {
                        ForEach(openTasks) { task in
                            TaskRow(task: task, missed: false,
                                     onToggleDone: { store.toggleDone(task) },
                                     onRemove: { store.remove(task) })
                        }
                    }

                    if !missedTasks.isEmpty {
                        sectionHeader(text: "MISSED (\(missedTasks.count))",
                                      icon: PixelArt.cloud, palette: PixelArt.cloudPalette)

                        ForEach(missedTasks) { task in
                            TaskRow(task: task, missed: true,
                                     onToggleDone: { store.toggleDone(task) },
                                     onRemove: { store.remove(task) })
                        }
                    }

                    if !doneTasks.isEmpty {
                        HStack(spacing: 6) {
                            sectionHeader(text: "DONE (\(doneTasks.count))",
                                          icon: PixelArt.tickIcon,
                                          palette: PixelArt.tickIconPalette)
                            Spacer()
                            Button("Clear") { store.clearDone() }
                                .font(Theme.body(10, .semibold))
                                .buttonStyle(RowPressStyle())
                                .foregroundColor(Theme.creamFaint)
                        }

                        ForEach(doneTasks) { task in
                            TaskRow(task: task, missed: task.missed,
                                     onToggleDone: { store.toggleDone(task) },
                                     onRemove: { store.remove(task) })
                        }
                    }

                    if allClear { celebration }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DTLayout.listInset)
            }

            HStack {
                Text("Tick a task when it's done · × removes it")
                    .font(Theme.body(11))
                    .foregroundColor(Theme.creamDim)
                Spacer()
            }
            .padding(.horizontal, DTLayout.listInset)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, DTLayout.panelPadding)
        .frame(width: DTLayout.panelWidth, height: 460)
        .background(
            ZStack {
                Rectangle().fill(Theme.panelGradient)
                dustTexture
            }
        )
        // §2: Stardew's stepped frame in miniature — a carved line just
        // inside the edge, a fainter groove-light inside that. Two tiers,
        // nothing heavier: the tasks are the hero.
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusPanel)
                .strokeBorder(Theme.stroke.opacity(0.55), lineWidth: 1)
                .padding(2.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusPanel - 3)
                .strokeBorder(Theme.cream.opacity(0.07), lineWidth: 1)
                .padding(5)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusPanel))
        .onReceive(tickTimer) { _ in
            store.tick()
            refreshCounter += 1
        }
        .refreshTick(refreshCounter)
        .environment(\.colorScheme, .dark)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text("My Day")
                    .font(Theme.display(20, .bold))
                    .foregroundColor(Theme.cream)
                Spacer()
                // Shown only once the streak is real. A "0 day streak" on
                // first run is noise, not encouragement.
                if store.streak > 0 { streakChip }
                Text("\(openTasks.count) left")
                    .font(Theme.display(11, .bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.sky.opacity(0.18)))
                    .foregroundColor(Theme.sky)
                    .clipShape(Capsule())
            }
            Text(dateString())
                .font(Theme.body(11, .medium))
                .foregroundColor(Theme.creamFaint)
        }
        .padding(.top, 14)
    }

    /// Consecutive days with at least one task finished, marked with the
    /// app's own pixel checkmark rather than an SF Symbol.
    private var streakChip: some View {
        HStack(spacing: 4) {
            Image(nsImage: PixelIcon.coloredIcon(PixelIcon.check,
                                                 color: NSColor(Theme.amber),
                                                 pointWidth: 11))
                .interpolation(.none)
                .resizable()
                .frame(width: 11, height: 10)
            Text("\(store.streak)")
                .font(Theme.display(11, .bold))
                .foregroundColor(Theme.amber)
            Text(store.streak == 1 ? "day" : "days")
                .font(Theme.body(10, .medium))
                .foregroundColor(Theme.amber.opacity(0.85))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(Theme.amber.opacity(0.15)))
    }

    /// §2: the section's colour dot became a pixel state icon — sun for
    /// OPEN, rain cloud for MISSED, the app's tick for DONE.
    private func sectionHeader(text: String, icon: [String],
                               palette: [Character: NSColor],
                               label: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: PixelArt.cached(text, icon, palette: palette, pointWidth: 14))
                .interpolation(.none)
                .resizable()
                .frame(width: 14, height: 14)
            Text(text)
                .font(Theme.body(10, .heavy))
                .tracking(0.6)
                // creamFaint read as barely-there at 10pt heavy; creamDim
                // keeps the quiet tone but legible.
                .foregroundColor(label ?? Theme.creamDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The day rolled over while the panel was shut. Said out loud — without
    /// this the tasks simply sit in a red pile and nothing explains why.
    private func rolloverBanner(_ from: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "moon.stars")
                .font(Theme.symbol(11, .semibold))
                .foregroundColor(Theme.berry)
            Text("New day — \(openTasks.count + missedTasks.count) carried over from \(from)")
                .font(Theme.body(11, .medium))
                .foregroundColor(Theme.cream)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button(action: { store.acknowledgeRollover() }) {
                Image(systemName: "xmark")
                    .font(Theme.symbol(10, .bold))
                    .foregroundColor(Theme.creamFaint)
                    .padding(3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: Theme.radiusChip).fill(Theme.berry.opacity(0.14)))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusChip)
                .strokeBorder(Theme.berry.opacity(0.40), lineWidth: 1)
        )
    }

    /// The all-clear moment: a one-shot pixel burst behind the message.
    /// It plays once when the list arrives empty of outstanding work, then
    /// stops — no clock keeps running behind it.
    private var celebration: some View {
        ZStack {
            PixelBurst()
            HStack(spacing: 6) {
                Image(nsImage: PixelIcon.coloredIcon(PixelIcon.check,
                                                     color: NSColor(Theme.leaf),
                                                     pointWidth: 13))
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 13, height: 12)
                Text(store.streak > 0
                     ? "Everything done — \(store.streak)-day streak"
                     : "Everything done")
                    .font(Theme.body(11, .semibold))
                    .foregroundColor(Theme.leaf)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.leaf.opacity(0.14)))
        }
        .padding(.top, 2)
    }

    private func addTask() {
        store.add(text: text)
        text = ""
    }

    private func dateString() -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Date())
    }

    /// §2: dust in the woodshed — a static, deterministic scatter of 1–2px
    /// cream flecks over the panel gradient. 26 rects per body pass, no
    /// timer, no state: painted once per layout and costs nothing.
    private var dustTexture: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x5EEDD2A5
            func next() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFF) / 255
            }
            for i in 0..<26 {
                let x = next() * (size.width - 2)
                let y = next() * (size.height - 2)
                let s: CGFloat = (i % 4 == 0) ? 2 : 1
                let a: Double = (i % 3 == 0) ? 0.05 : 0.03
                ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)),
                         with: .color(Theme.cream.opacity(a)))
            }
        }
        .allowsHitTesting(false)
    }
}

/// Eight squares flying outward and fading. One-shot `onAppear`, never a
/// repeating timer: once `go` is true the layer is static and costs nothing.
private struct PixelBurst: View {
    @State private var go = false

    private let seeds: [(dx: CGFloat, dy: CGFloat, tint: Color)] = [
        (-1.00, -0.60, Theme.amber), (1.00, -0.70, Theme.sky),
        (-1.20,  0.20, Theme.leaf),  (1.20,  0.30, Theme.berry),
        (-0.70,  0.90, Theme.sky),   (0.70,  1.00, Theme.amber),
        (0.00,  -1.10, Theme.leaf),  (0.00,  1.10, Theme.berry),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(seeds.enumerated()), id: \.offset) { _, s in
                Rectangle()
                    .fill(s.tint)
                    .frame(width: 4, height: 4)
                    .scaleEffect(go ? 0.35 : 1.0)
                    .opacity(go ? 0 : 0.9)
                    .offset(x: go ? s.dx * 28 : 0, y: go ? s.dy * 22 : 0)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeOut(duration: 0.55)) { go = true }
        }
    }
}

// MARK: - Task row

/// Press feedback for rows and chips. Deliberately small — this fires on
/// every row in the list, so a big squash would read as noisy.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// The pixel checkbox: PixelArt's bevelled Stardew frame — an empty box,
/// then the tick drawing itself stroke by stroke (the same walk as the
/// menu-bar icon, in a richer frame).
///
/// Playback is a handful of one-shot `asyncAfter` hops, not a repeating
/// timer. A row that is never tapped schedules nothing at all, which is the
/// whole point in an app that runs all day.
struct PixelCheckBox: View {
    enum Tint { case open, missed, done }

    let isDone: Bool
    let tint: Tint
    let action: () -> Void

    @State private var step = 0

    /// Rendered once per tint and cached: 9×9 pixels at 4x is a trivial
    /// bitmap, but rebuilding it on every body pass across every row is not.
    private static var cache: [String: [NSImage]] = [:]
    private static func frames(_ t: Tint) -> [NSImage] {
        let key = "\(t)"
        if let hit = cache[key] { return hit }
        let color: NSColor = {
            switch t {
            case .open:   return NSColor(Theme.sky)
            case .missed: return NSColor(Theme.berry)
            case .done:   return NSColor(Theme.leaf)
            }
        }()
        // §2: the Stardew stepped frame — lit top/left tier, shaded
        // bottom/right tier, flat paper inside — instead of a flat outline.
        let pal = PixelArt.boxPalette(tint: color)
        let made = (0..<4).map { n in
            PixelArt.cached("box-\(t)-\(n)", PixelArt.boxFrame(n),
                            palette: pal, pointWidth: 18)
        }
        cache[key] = made
        return made
    }

    /// Which frame to draw. A done task at rest holds the finished tick;
    /// during playback the frames walk up to it. Without the `step == 0`
    /// branch, every task decoded as done from disk would render as an empty
    /// box until someone tapped it twice.
    private var shown: Int {
        let last = 3   // PixelArt.boxFrame walks 0...3, like Theme's frames.
        guard isDone else { return 0 }
        return step == 0 ? last : min(step, last)
    }

    var body: some View {
        Button(action: {
            let wasDone = isDone
            action()
            if wasDone {
                // Un-ticked: back to the empty box, and reset the frame
                // counter so the next tick plays from the start rather than
                // snapping straight to the finished tick.
                step = 0
            } else {
                play()
            }
        }) {
            Image(nsImage: frame)
                .interpolation(.none)
                .resizable()
                .frame(width: 18, height: 18)
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel(isDone ? "Mark not done" : "Mark done")
    }

    /// The one image actually drawn. Built once per body pass — the earlier
    /// version indexed `frames(boxTint)` twice, which is two dictionary hits
    /// and a cache miss path for nothing.
    private var frame: NSImage {
        let imgs = Self.frames(boxTint)
        return imgs[min(shown, imgs.count - 1)]
    }

    /// While a task is being completed the box is still the section's colour;
    /// once done it turns leaf-green.
    private var boxTint: Tint { isDone ? .done : tint }

    private func play() {
        // Seed frame 1 synchronously. `action()` has already flipped
        // isDone, so without this the box would snap to the finished tick
        // and then animate backwards through the strokes.
        step = 1
        for s in 2..<4 {
            let target = s
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(target - 1) * 0.07) {
                withAnimation(.easeOut(duration: 0.05)) { step = target }
            }
        }
    }
}

struct TaskRow: View {
    let task: Task
    let missed: Bool
    let onToggleDone: () -> Void
    let onRemove: () -> Void

    @State private var hovered = false
    @State private var removeHovered = false

    private var done: Bool { task.done }

    var body: some View {
        HStack(spacing: 10) {
            PixelCheckBox(isDone: done, tint: missed ? .missed : .open,
                          action: onToggleDone)

            Text(task.text)
                .font(Theme.body(13, .medium))
                .strikethrough(done, color: Theme.creamFaint)
                .foregroundColor(done ? Theme.creamFaint
                                    : (missed ? Theme.berry : Theme.cream))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 6)

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(Theme.symbol(12, .bold))
                    // Only lights up when actually pointed at, so a list of
                    // twenty rows isn't twenty red crosses.
                    .foregroundColor(removeHovered ? Theme.berry : Theme.creamFaint)
                    .padding(4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .onHover { removeHovered = $0 }
            .accessibilityLabel("Remove task")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(rowFill)
        .overlay(rowStroke)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard))
        // §1: hover scales the row a touch. The list carries
        // DTLayout.listInset of horizontal slack inside the scroll view, so
        // the scaled row never touches the clip edges — the old bug was a
        // row exactly as wide as its clip, so any scale above 1.0 was eaten
        // on both sides.
        .scaleEffect(hovered ? DTLayout.rowHoverScale : 1.0)
        .animation(.easeOut(duration: 0.16), value: hovered)
        .onHover { hovered = $0 }
    }

    private var rowFill: some View {
        RoundedRectangle(cornerRadius: Theme.radiusCard)
            .fill(done ? Theme.leaf.opacity(0.10)
                  : missed ? Theme.berry.opacity(0.16)
                  : (hovered ? Theme.surfaceHi : Theme.surface.opacity(0.8)))
    }

    private var rowStroke: some View {
        RoundedRectangle(cornerRadius: Theme.radiusCard)
            .strokeBorder(done ? Theme.leaf.opacity(0.42)
                            : missed ? Theme.berry.opacity(0.55)
                            : (hovered ? Theme.stroke.opacity(0.5) : Theme.stroke.opacity(0.3)),
                          lineWidth: hovered ? 1.4 : 1)
    }
}

private struct RefreshTickModifier: ViewModifier {
    let tick: Int
    init(_ tick: Int) { self.tick = tick }
    func body(content: Content) -> some View {
        // Reading `tick` forces a re-evaluate on each timer fire
        let _ = tick
        return content
    }
}

private extension View {
    func refreshTick(_ tick: Int) -> some View {
        modifier(RefreshTickModifier(tick))
    }
}

#if !HARNESS && !SELFTEST
//  The HARNESS compile condition (-D HARNESS) lets a headless render tool
//  build these sources and snapshot ContentView for visual QA without
//  launching the real menu-bar app. Normal builds are unaffected.
@main
struct DailyTasksApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // LSUIElement in Info.plist keeps this out of the Dock.
        Settings { EmptyView() }
    }
}
#endif