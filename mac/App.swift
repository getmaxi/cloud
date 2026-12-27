// The window. Everything it does is in MaxiCloud.swift, shared with the command line

import SwiftUI
import Combine

// Choice of the access from the local network, always on for now
let showLan = false

// slate-950 of the web site
let slate950 = NSColor(srgbRed: 2 / 255, green: 6 / 255, blue: 24 / 255, alpha: 1)
let white75 = Color.white.opacity(0.75)

extension View {
	func slate() -> some View {
		return foregroundColor(.white).background(Color(nsColor: slate950)).preferredColorScheme(.dark)
	}
}

// Messages of the VM, updated while it is open
@MainActor
struct ConsoleView: View {
	let maxi: Maxi
	@Environment(\.dismiss) private var dismiss
	@State private var text = ""

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text("Console of the system").font(.headline)
			ScrollViewReader { scroll in
				ScrollView {
					Text(text.isEmpty ? "Nothing yet: the system is not started." : text)
						.font(.system(size: 11, design: .monospaced))
						.foregroundColor(white75)
						.textSelection(.enabled)
						.frame(maxWidth: .infinity, alignment: .leading)
					Color.clear.frame(height: 1).id("end")
				}
				.onChange(of: text) { _ in scroll.scrollTo("end") }
			}
			HStack {
				Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([maxi.console]) }
					.disabled(text.isEmpty)
				Spacer()
				Button("Close") { dismiss() }
					.keyboardShortcut(.cancelAction)
			}
		}
		.padding(20)
		.frame(width: 800, height: 520)
		.slate()
		.task {
			while !Task.isCancelled {
				let new = maxi.consoleText()
				if new != text {
					text = new
				}
				try? await Task.sleep(nanoseconds: 1_000_000_000)
			}
		}
	}
}

@MainActor
struct ContentView: View {
	@ObservedObject var maxi: Maxi
	@Environment(\.openWindow) private var openWindow
	@State private var showDirect = false
	@State private var showFiles = false
	@State private var showConsole = false

	private func size(_ n: Int64) -> String {
		return ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
	}

	private func note(_ text: String) -> some View {
		return Text(text).font(.callout).foregroundColor(white75).fixedSize(horizontal: false, vertical: true)
	}

	private var stopped: Bool {
		return maxi.phase == .idle || maxi.phase == .failed
	}

	private var installed: Bool {
		return maxi.image != nil
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text(banner).font(.system(size: 11, design: .monospaced)).fixedSize()
			if stopped && !installed {
				Text("""
					mAxI.cloud can run on a Silicon Mac. When you click on Start:

					•  Around 40 GB of data is downloaded from downloads.maxi.cloud. The download can be interrupted and resumed.
					•  Everything goes in one folder, which needs about 45 GB of space: \(maxi.dir.path)
					•  No administrator password is asked, and nothing else changes on this Mac.
					""").fixedSize(horizontal: false, vertical: true)
			}
			Text(maxi.status).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
			if maxi.phase == .downloading && maxi.total > 0 {
				ProgressView(value: Double(min(maxi.done, maxi.total)), total: Double(maxi.total))
				HStack {
					note("\(maxi.done * 100 / maxi.total)% (\(size(maxi.done)) of \(size(maxi.total)))")
					Spacer()
					if !maxi.remaining.isEmpty {
						note("Estimated time remaining: \(maxi.remaining)")
					}
				}
				.monospacedDigit()
			} else if maxi.phase == .downloading || maxi.phase == .starting || maxi.phase == .stopping {
				ProgressView().progressViewStyle(.linear)
			}
			if !maxi.warning.isEmpty {
				Text(maxi.warning).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
			}
			HStack {
				if stopped {
					Button("Start maxi.cloud") {
						Task {
							await maxi.start()
							if maxi.phase == .running {
								maxi.openBrowser()
							}
						}
					}
					.keyboardShortcut(.defaultAction)
					.disabled(maxi.check() != nil)
				}
				if maxi.phase == .running {
					Button("Open in the browser") { maxi.openBrowser() }
						.keyboardShortcut(.defaultAction)
				}
				if maxi.phase == .running || maxi.phase == .starting {
					Button("Stop") { Task { await maxi.stop() } }
				}
				Spacer()
				Button("Console") { showConsole = true }
			}
			if installed {
				Divider()
				access
			}
			DisclosureGroup("Files on this Mac: \(size(maxi.files.reduce(0) { $0 + $1.size }))", isExpanded: $showFiles) {
				fileList
			}
		}
		.padding(20)
		.frame(width: 580)
		.slate()
		.sheet(isPresented: $showDirect) { directSheet }
		.sheet(isPresented: $showConsole) { ConsoleView(maxi: maxi) }
		.onAppear { AppDelegate.openWindow = { openWindow(id: windowID) } }
	}

	@ViewBuilder private var access: some View {
		HStack {
			Text("Direct access from this Mac")
			Spacer()
			Button(maxi.direct.isEmpty ? "Turn on…" : "Turn off…") {
				showDirect = true
			}
			.disabled(maxi.direct.isEmpty && maxi.domains.isEmpty)
		}
		if !maxi.direct.isEmpty {
			note("On: \(maxi.direct.joined(separator: ", ")) You can access your cloud directly.")
		} else {
			note("Off: When you access your cloud from this Mac, connection goes to the Internet and comes back here. To avoid this unnecessary round-trip, turn on 'Direct access from this Mac'. This doesn't change how your cloud can be accessed from another computer.")
		}
		if showLan {
			Toggle("Reachable from the local network", isOn: Binding(get: { maxi.lan }, set: { maxi.setLan($0) }))
		}
		if showLan && maxi.lan {
			note("Phones and computers of your network can use https://\(lanIP() ?? "the IP of this Mac"). This Mac listens on the ports 80, 443 and 9400 to 9608 while maxi.cloud is running.")
		}
	}

	private var fileList: some View {
		VStack(alignment: .leading, spacing: 6) {
			note(maxi.dir.path)
			ForEach(maxi.files, id: \.name) { file in
				HStack(alignment: .firstTextBaseline) {
					Text(file.name).font(.system(.callout, design: .monospaced))
					Text(file.use).font(.callout).foregroundColor(white75)
					Spacer()
					Text(size(file.size)).font(.callout).monospacedDigit()
				}
			}
			note("To remove maxi.cloud and its data: turn the direct access off, stop, then delete this folder and the app.")
			Button("Show in Finder") { NSWorkspace.shared.open(maxi.dir) }
				.disabled(maxi.files.isEmpty)
		}
		.padding(.top, 8)
	}

	// What is done and the exact commands, before the password window of macOS
	private var directSheet: some View {
		let on = maxi.direct.isEmpty
		let list = on ? maxi.domains : maxi.direct
		return VStack(alignment: .leading, spacing: 14) {
			Text(on ? "Turn on the direct access" : "Turn off the direct access").font(.headline)
			Text(Direct.explain(list, on: on)).fixedSize(horizontal: false, vertical: true)
			note("Commands run as administrator:")
			Text(resolverScript(list, on: on))
				.font(.system(size: 11, design: .monospaced))
				.textSelection(.enabled)
				.fixedSize(horizontal: false, vertical: true)
				.padding(8)
				.frame(maxWidth: .infinity, alignment: .leading)
				.background(Color.secondary.opacity(0.12))
			HStack {
				Spacer()
				Button("Cancel") { showDirect = false }
					.keyboardShortcut(.cancelAction)
				Button("Continue") {
					showDirect = false
					Task { await maxi.setDirect(list, on: on) }
				}
				.keyboardShortcut(.defaultAction)
			}
		}
		.padding(20)
		.frame(width: 560)
		.slate()
	}
}

let windowID = "main"

// The VM lives in this process: closing the window only hides it, quitting powers the VM off properly first
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
	// Only SwiftUI can create its window again after it was closed: set by ContentView
	static var openWindow: (() -> Void)?
	private var tray: NSStatusItem?
	private var phase: AnyCancellable?

	func applicationDidFinishLaunching(_ notification: Notification) {
		// --stop from a terminal. Not with terminate(), which an open sheet prevents
		Cli.onSignals([SIGTERM]) { Task { await self.poweroff(); exit(0) } }
		let tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
		tray.menu = NSMenu()
		tray.menu?.delegate = self
		self.tray = tray
		phase = Maxi.shared.$phase.sink { [weak self] phase in self?.trayIcon(phase == .running) }
	}

	// Cloud in the menu bar: green when the VM is running, red when it is not
	private func trayIcon(_ running: Bool) {
		let text = running ? "maxi.cloud is running" : "maxi.cloud is not running"
		let color = NSImage.SymbolConfiguration(paletteColors: [running ? .systemGreen : .systemRed])
		tray?.button?.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: text)?.withSymbolConfiguration(color)
		tray?.button?.toolTip = text
	}

	private var window: NSWindow? {
		return NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.hasPrefix(windowID) == true }
	}

	// Each time the menu opens
	func menuNeedsUpdate(_ menu: NSMenu) {
		menu.removeAllItems()
		menu.addItem(withTitle: window == nil ? "Show the window" : "Hide the window", action: #selector(toggleWindow), keyEquivalent: "").target = self
	}

	@objc private func toggleWindow() {
		if let window = window {
			window.close()
			return
		}
		AppDelegate.openWindow?()
		NSApp.activate(ignoringOtherApps: true)
	}

	private func poweroff() async {
		await Maxi.shared.stop()
		// Already stopping (Stop button): wait for the end
		while Maxi.shared.vm != nil {
			try? await Task.sleep(nanoseconds: 500_000_000)
		}
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		return false
	}

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		if Maxi.shared.vm == nil {
			return .terminateNow
		}
		Task { @MainActor in
			await poweroff()
			NSApp.reply(toApplicationShouldTerminate: true)
		}
		return .terminateLater
	}
}

struct MaxiCloudApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

	var body: some Scene {
		Window("maxi.cloud", id: windowID) {
			ContentView(maxi: Maxi.shared)
		}
		.windowStyle(.hiddenTitleBar)
		.windowResizability(.contentSize)
		.commands {
			CommandGroup(replacing: .appInfo) {
				Button("About maxi.cloud") { about() }
			}
		}
	}

	// Standard panel of macOS. Its own line "Version 1.0 (1)" is replaced by the credits: app, and image once it is downloaded
	private func about() {
		var text = "MacOS App: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")"
		if let image = Maxi.shared.image {
			text += "\nSystem: \(image.dropFirst(imagePrefix.count).dropLast(".img".count))"
		}
		let style = NSMutableParagraphStyle()
		style.alignment = .center
		let credits = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
		NSApp.orderFrontStandardAboutPanel(options: [.applicationVersion: "", .version: "", .credits: credits])
		NSApp.activate(ignoringOtherApps: true)
	}
}

@main
enum Main {
	@MainActor
	static func main() {
		if Cli.wanted {
			Cli.run()
		} else {
			// The folder of --dir is not a document to open: there would be no window
			UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
			MaxiCloudApp.main()
		}
	}
}
