// The window. Everything it does is in MaxiCloud.swift, shared with the command line

import SwiftUI

@MainActor
struct ContentView: View {
	@ObservedObject var maxi: Maxi
	@State private var showDirect = false
	@State private var showFiles = false

	private func size(_ n: Int64) -> String {
		return ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
	}

	private func note(_ text: String) -> some View {
		return Text(text).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
	}

	private var stopped: Bool {
		return maxi.phase == .idle || maxi.phase == .failed
	}

	private var installed: Bool {
		return maxi.files.contains { $0.name == "_osfull_.img" }
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 14) {
			Text(banner).font(.system(size: 11, design: .monospaced)).fixedSize()
			if stopped && !installed {
				Text("""
					mAxI.cloud can run on a Silicon Mac. When you click on Start:

					•  Around 35 GB of data is downloaded from downloads.maxi.cloud. The download can be interrupted and resumed.
					•  Everything goes in one folder, which needs about 40 GB of space: \(maxi.dir.path)
					•  No administrator password is asked, and nothing else changes on this Mac.
					""").fixedSize(horizontal: false, vertical: true)
			}
			Text(maxi.status).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
			if maxi.phase == .downloading && maxi.total > 0 {
				ProgressView(value: Double(min(maxi.done, maxi.total)), total: Double(maxi.total))
				note("\(size(maxi.done)) of \(size(maxi.total))")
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
				Button("Console log") { NSWorkspace.shared.open(maxi.console) }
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
		.sheet(isPresented: $showDirect) { directSheet }
	}

	@ViewBuilder private var access: some View {
		HStack {
			Text("Direct access on this Mac")
			Spacer()
			Button(maxi.direct.isEmpty ? "Turn on…" : "Turn off…") { showDirect = true }
				.disabled(maxi.direct.isEmpty && maxi.domains.isEmpty)
		}
		if !maxi.direct.isEmpty {
			note("On: \(maxi.direct.joined(separator: ", ")) go straight to the virtual machine.")
		} else if maxi.domains.isEmpty {
			note("Available when maxi.cloud is running and its setup is done.")
		} else {
			note("Off: \(maxi.domains.joined(separator: ", ")) go through the internet, even from this Mac.")
		}
		Toggle("Reachable from the local network", isOn: Binding(get: { maxi.lan }, set: { maxi.setLan($0) }))
		if maxi.lan {
			note("Phones and computers of your network can use https://\(lanIP() ?? "the IP of this Mac"). This Mac listens on the ports 80, 443 and 9400 to 9608 while maxi.cloud is running.")
		}
	}

	private var fileList: some View {
		VStack(alignment: .leading, spacing: 6) {
			note(maxi.dir.path)
			ForEach(maxi.files, id: \.name) { file in
				HStack(alignment: .firstTextBaseline) {
					Text(file.name).font(.system(.callout, design: .monospaced))
					Text(file.use).font(.callout).foregroundColor(.secondary)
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
	}
}

// The VM lives in this process: closing the window or quitting powers it off properly first
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
	func applicationDidFinishLaunching(_ notification: Notification) {
		// --stop from a terminal
		Cli.onSignals([SIGTERM]) { NSApp.terminate(nil) }
	}

	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
		return true
	}

	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		if Maxi.shared.vm == nil {
			return .terminateNow
		}
		Task { @MainActor in
			await Maxi.shared.stop()
			// Already stopping (Stop button): wait for the end
			while Maxi.shared.vm != nil {
				try? await Task.sleep(nanoseconds: 500_000_000)
			}
			NSApp.reply(toApplicationShouldTerminate: true)
		}
		return .terminateLater
	}
}

struct MaxiCloudApp: App {
	@NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

	var body: some Scene {
		WindowGroup("maxi.cloud") {
			ContentView(maxi: Maxi.shared)
		}
		.windowResizability(.contentSize)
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
