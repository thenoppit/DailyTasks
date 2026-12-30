import SwiftUI
import AppKit

//  DailyTasks — daily to-do list in the macOS menu bar.
//  Restyled with the shared "Stardew × Mole" tokens from Theme.swift (the
//  same file as SymbolMenuBar's, so the two apps stay visual siblings).
//  This app's own accent is SOFT SKY BLUE (Symbol Salad is amber, Timber is
//  leafy green). Data model, tasks.json format and all behaviour unchanged.

struct Task: Codable, Identifiable {
    var id: String
    var text: String
    var missed: Bool
    var created: Date

    // Tolerate tasks saved by older versions (no `missed` flag).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        missed = try c.decodeIfPresent(Bool.self, forKey: .missed) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date()
    }

    init(id: String, text: String, missed: Bool, created: Date) {
        self.id = id
        self.text = text
        self.missed = missed
        self.created = created
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, missed, created
    }
}

struct StoreData: Codable {
    var date: String
    var tasks: [Task]
}

final class TaskStore: ObservableObject {
    @Published var tasks: [Task] = []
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

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(StoreData.self, from: data) {
            // Any task still open when the day rolls over becomes MISSED at midnight.
            let wasNewDay = stored.date != today
            tasks = stored.tasks.map { t in
                var t = t
                if wasNewDay && !t.missed { t.missed = true }
                return t
            }
            save()
            return
        }
        tasks = []
        save()
    }

    func save() {
        let data = StoreData(date: today, tasks: tasks)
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

    /// Called periodically so open tasks roll over to MISSED at midnight.
    func tick() {
        if let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode(StoreData.self, from: data),
           stored.date != today {
            tasks = tasks.map { t in
                var t = t
                t.missed = true
                return t
            }
            save()
        }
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

    var openTasks: [Task] { store.tasks.filter { !store.isMissed($0) } }
    var missedTasks: [Task] { store.tasks.filter { store.isMissed($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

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

            Divider()
                .overlay(Theme.cream.opacity(0.10))

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.sky).frame(width: 8, height: 8)
                        Text("OPEN — DUE BY MIDNIGHT (\(openTasks.count))")
                            .font(Theme.body(10, .heavy))
                            .tracking(0.6)
                            // creamFaint read as barely-there at 10pt heavy;
                            // creamDim keeps the quiet tone but legible.
                            .foregroundColor(Theme.creamDim)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if openTasks.isEmpty {
                        Text("Nothing open. Add a task above.")
                            .font(Theme.body(12))
                            .foregroundColor(Theme.creamFaint)
                    } else {
                        ForEach(openTasks) { task in
                            TaskRow(task: task, missed: false, onRemove: { store.remove(task) })
                        }
                    }

                    if !missedTasks.isEmpty {
                        HStack(spacing: 6) {
                            Circle().fill(Theme.berry).frame(width: 8, height: 8)
                            Text("MISSED (\(missedTasks.count))")
                                .font(Theme.body(10, .heavy))
                                .tracking(0.6)
                                .foregroundColor(Theme.berry)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        ForEach(missedTasks) { task in
                            TaskRow(task: task, missed: true, onRemove: { store.remove(task) })
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text("Everything is due by midnight — tap × when done")
                    .font(Theme.body(11))
                    .foregroundColor(Theme.creamDim)
                Spacer()
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 14)
        .frame(width: 360, height: 460)
        .background(Theme.panelGradient)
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
            HStack {
                Text("My Day")
                    .font(Theme.display(20, .bold))
                    .foregroundColor(Theme.cream)
                Spacer()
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

    private func addTask() {
        store.add(text: text)
        text = ""
    }

    private func dateString() -> String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Date())
    }
}

// MARK: - Task row

struct TaskRow: View {
    let task: Task
    let missed: Bool
    let onRemove: () -> Void

    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            Text(task.text)
                .font(Theme.body(13, .medium))
                .foregroundColor(missed ? Theme.berry : Theme.cream)
                .lineLimit(2)
            Spacer()
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(Theme.symbol(12, .bold))
                    .foregroundColor(hovered ? Theme.berry : Theme.creamFaint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove task")
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusCard)
                .fill(missed ? Theme.berry.opacity(0.16)
                             : (hovered ? Theme.surfaceHi : Theme.surface.opacity(0.8)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusCard)
                .strokeBorder(missed ? Theme.berry.opacity(0.55)
                                    : (hovered ? Theme.stroke.opacity(0.5) : Theme.stroke.opacity(0.3)),
                              lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusCard))
        .onHover { hovered = $0 }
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

#if !HARNESS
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