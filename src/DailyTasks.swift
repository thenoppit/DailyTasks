import SwiftUI
import AppKit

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

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var popover: NSPopover!
    let store = TaskStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = nil
            btn.title = "✅"  // emoji color always renders in the menu bar
            btn.action = #selector(togglePopover)
            btn.target = self
            btn.sendAction(on: .leftMouseUp)
        }

        popover = NSPopover()
        popover.behavior = .transient
        let view = ContentView(store: store)
        let controller = NSHostingController(rootView: view)
        popover.contentViewController = controller
        popover.contentSize = NSSize(width: 360, height: 460)
    }

    @objc func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let btn = statusItem.button {
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct ContentView: View {
    @ObservedObject var store: TaskStore
    @State private var text = ""
    @State private var refreshCounter = 0

    var openTasks: [Task] { store.tasks.filter { !store.isMissed($0) } }
    var missedTasks: [Task] { store.tasks.filter { store.isMissed($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            HStack(spacing: 8) {
                TextField("Add a task…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { addTask() }

                Button(action: addTask) {
                    Text("Add")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
                .background(Color(red: 0.42, green: 0.26, blue: 0.85))
                .clipShape(RoundedRectangle(cornerRadius: 9))
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Circle().fill(Color(red: 0.13, green: 0.75, blue: 0.72)).frame(width: 8, height: 8)
                        Text("OPEN — DUE BY MIDNIGHT (\(openTasks.count))")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if openTasks.isEmpty {
                        Text("Nothing open. Add a task above.").font(.caption).foregroundColor(.secondary)
                    } else {
                        ForEach(openTasks) { task in
                            taskRow(task, missed: false)
                        }
                    }

                    if !missedTasks.isEmpty {
                        HStack(spacing: 6) {
                            Circle().fill(Color(red: 0.96, green: 0.27, blue: 0.27)).frame(width: 8, height: 8)
                            Text("MISSED (\(missedTasks.count))")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(.red)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        ForEach(missedTasks) { task in
                            taskRow(task, missed: true)
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Text("Everything is due by midnight — tap × when done")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 14)
        .frame(width: 360, height: 460)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [Color(red: 0.055, green: 0.07, blue: 0.13),
                                             Color(red: 0.10, green: 0.09, blue: 0.20)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
                store.tick()
                refreshCounter += 1
            }
        }
        .refreshTick(refreshCounter)
        .environment(\.colorScheme, .dark)
    }

        var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("My Day")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundColor(Color(red: 0.85, green: 0.78, blue: 1.0))
                Spacer()
                Text("\(openTasks.count) left")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color(red: 0.42, green: 0.26, blue: 0.85))
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            Text(dateString())
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.top, 14)
    }

    func taskRow(_ task: Task, missed: Bool) -> some View {
        HStack(spacing: 10) {
            Text(task.text)
                .font(.body)
                .foregroundColor(missed ? .red : .primary)
                .lineLimit(2)
            Spacer()
            Button(action: { store.remove(task) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove task")
        }
        .padding(10)
        .background(missed ? Color(red: 0.35, green: 0.12, blue: 0.14) : Color(NSColor.controlBackgroundColor))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(missed ? Color.red.opacity(0.55) : Color.clear, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10))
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

@main
struct DailyTasksApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // LSUIElement in Info.plist keeps this out of the Dock.
        Settings { EmptyView() }
    }
}
