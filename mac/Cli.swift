// Command line of the app: MaxiCloud.app/Contents/MacOS/MaxiCloud --help

import Foundation
import CoreImage

enum Cli {
	static let args = CommandLine.arguments
	static let headless = has("--headless")
	static let help = """
		Usage: MaxiCloud.app/Contents/MacOS/MaxiCloud [option]
		maxi.cloud for macOS. Without option: the app with its window

		--start            Download what is missing, start in the background, show the address
		--headless         The same in this terminal, Ctrl-C to power off
		--stop             Power off properly
		--status           State, addresses, and all the files on this Mac
		--direct on|off    This Mac goes straight to the VM for the names of your cloud (sudo, once)

		--no-lan           With --start or --headless: not reachable from the local network
		--dir folder       Other folder than ~/Library/Application Support/maxi.cloud
		--test             No hardware check
		"""

	static func has(_ name: String) -> Bool {
		return args.contains(name)
	}

	static func value(_ name: String) -> String? {
		guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
		return args[i + 1]
	}

	static var wanted: Bool {
		return ["--start", "--headless", "--stop", "--status", "--direct", "--help"].contains(where: has)
	}

	@MainActor
	static func run() {
		// Progress visible at once, also in maxi.log
		setvbuf(stdout, nil, _IONBF, 0)
		if has("--help") {
			print(help)
			exit(0)
		}
		let maxi = Maxi.shared
		if headless {
			// Started by --start: survives the end of the terminal
			signal(SIGHUP, SIG_IGN)
			setsid()
			onSignals([SIGTERM, SIGINT]) { stopAndExit() }
		}
		Task { @MainActor in
			if has("--stop") {
				await stop(maxi)
			} else if has("--status") {
				await status(maxi)
			} else if has("--direct") {
				await direct(maxi, value("--direct") ?? "")
			} else if headless {
				await start(maxi)
			} else {
				await startBackground(maxi)
			}
		}
		// Virtualization.framework works on the main queue. The timer keeps the loop alive when there is nothing else
		Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in }
		RunLoop.main.run()
	}

	// Kept for the life of the program
	@MainActor private static var signals: [DispatchSourceSignal] = []

	@MainActor
	static func onSignals(_ list: [Int32], _ action: @escaping @MainActor () -> Void) {
		for number in list {
			signal(number, SIG_IGN)
			let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
			source.setEventHandler { Task { @MainActor in action() } }
			source.resume()
			signals.append(source)
		}
	}

	@MainActor
	private static func stopAndExit() {
		if Maxi.shared.vm == nil {
			print("\nStopped, start again to resume")
			exit(1)
		}
		// Exits once the VM is off (stopped)
		Task { @MainActor in await Maxi.shared.stop() }
	}

	// Prints the status when it changes, and the progress on a terminal
	@MainActor
	private static func follow(_ maxi: Maxi) -> Task<Void, Never> {
		return Task { @MainActor in
			var last = ""
			while !Task.isCancelled {
				if maxi.status != last {
					last = maxi.status
					print((isatty(1) == 1 ? "\r\u{1b}[K" : "") + last)
				}
				if maxi.phase == .downloading && maxi.total > 0 && isatty(1) == 1 {
					let percent = Double(maxi.done) * 100 / Double(maxi.total)
					print(String(format: "\r\u{1b}[K%.1f / %.1f GB (%.1f %%)", Double(maxi.done) / 1e9, Double(maxi.total) / 1e9, percent), terminator: "")
					if !maxi.remaining.isEmpty {
						print(", time remaining: \(maxi.remaining)", terminator: "")
					}
				}
				try? await Task.sleep(nanoseconds: 500_000_000)
			}
		}
	}

	@MainActor
	private static func start(_ maxi: Maxi) async {
		if let problem = maxi.check() {
			fail(problem)
		}
		let follower = follow(maxi)
		await maxi.start()
		follower.cancel()
		if maxi.phase == .failed {
			fail(maxi.status)
		}
		if maxi.phase == .running {
			print(maxi.status)
			addresses(maxi, lan: maxi.lan)
		}
	}

	// Downloads here, then the VM in another process, with its messages in maxi.log
	@MainActor
	private static func startBackground(_ maxi: Maxi) async {
		if let problem = maxi.check() {
			fail(problem)
		}
		if maxi.runningPid() != nil {
			print("maxi.cloud is already running")
			await status(maxi)
		}
		onSignals([SIGINT]) { stopAndExit() }
		let follower = follow(maxi)
		do {
			try await maxi.install()
		} catch {
			print("")
			fail(error.localizedDescription)
		}
		follower.cancel()
		maxi.release()

		let log = maxi.dir.appendingPathComponent("maxi.log")
		FileManager.default.createFile(atPath: log.path, contents: nil)
		let process = Process()
		process.executableURL = Bundle.main.executableURL
		process.arguments = ["--headless", "--dir", maxi.dir.path] + ["--no-lan", "--test"].filter(has)
		process.standardInput = FileHandle.nullDevice
		do {
			let handle = try FileHandle(forWritingTo: log)
			process.standardOutput = handle
			process.standardError = handle
			try process.run()
		} catch {
			fail(error.localizedDescription)
		}
		print("\nStarting the virtual machine (pid \(process.processIdentifier))")
		for _ in 0..<300 {
			if !process.isRunning {
				print((try? String(contentsOf: log, encoding: .utf8)) ?? "")
				fail("the virtual machine stopped, see \(maxi.console.path)")
			}
			if maxi.ready() {
				await maxi.waitCloud()
				addresses(maxi, lan: maxi.lan)
				exit(0)
			}
			try? await Task.sleep(nanoseconds: 1_000_000_000)
		}
		fail("maxi.cloud is not ready after 5 min, see \(maxi.console.path)")
	}

	@MainActor
	private static func stop(_ maxi: Maxi) async {
		guard let pid = maxi.runningPid() else {
			print("maxi.cloud is not running")
			exit(0)
		}
		print("Powering off")
		kill(pid, SIGTERM)
		for _ in 0..<100 {
			if maxi.runningPid() == nil {
				print("Stopped")
				exit(0)
			}
			try? await Task.sleep(nanoseconds: 1_000_000_000)
		}
		fail("still running (pid \(pid))")
	}

	@MainActor
	private static func status(_ maxi: Maxi) async {
		if let pid = maxi.runningPid() {
			await maxi.readCloud()
			print(maxi.ready() ? "Running (pid \(pid)), \(maxi.address)" : "Starting (pid \(pid))")
		} else {
			print("Not running")
		}
		print("Files in \(maxi.dir.path):")
		for file in maxi.files {
			print(String(format: "%9.1f MB  ", Double(file.size) / 1e6) + file.name + ": " + file.use)
		}
		exit(0)
	}

	@MainActor
	private static func direct(_ maxi: Maxi, _ mode: String) async {
		guard mode == "on" || mode == "off" else { fail("--direct on or --direct off") }
		let on = mode == "on"
		await maxi.readCloud()
		let list = on ? maxi.domains : directDomains()
		if list.isEmpty {
			fail(on ? "the name of your cloud is not known: start maxi.cloud and finish its setup first" : "the direct access is not on")
		}
		if on, let problem = maxi.directProblem(list) {
			fail(problem)
		}
		let script = resolverScript(list, on: on)
		print(Direct.explain(list, on: on) + "\n\nCommands run as root:\n\n" + script + "\n\nProceed? [y/N] ", terminator: "")
		guard let answer = readLine(), ["y", "yes"].contains(answer.lowercased()) else {
			print("Nothing done")
			exit(0)
		}
		// Replaces this program: sudo asks for the password in the terminal
		let command: [String] = ["/usr/bin/sudo", "/bin/sh", "-c", script]
		let arguments: [UnsafeMutablePointer<CChar>?] = command.map { strdup($0) } + [nil]
		execv("/usr/bin/sudo", arguments)
		fail("cannot run sudo")
	}

	@MainActor
	private static func addresses(_ maxi: Maxi, lan: Bool) {
		if lan, let ip = lanIP() {
			print("\nScan this QR code to go to your maxi.cloud from the local network:")
			qrShow("https://\(ip)")
			print("From the local network: https://\(ip)")
			print("The browser warns about the certificate with this address: none is valid for an IP")
		}
		print("From this Mac: \(maxi.address)")
	}

	private static func fail(_ text: String) -> Never {
		print(text.hasPrefix("Error") ? text : "Error: " + text)
		exit(1)
	}

	// QR code with the colors of /etc/issue: two spaces per module, border of 4 modules
	private static func qrShow(_ text: String) {
		guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return }
		filter.setValue(Data(text.utf8), forKey: "inputMessage")
		filter.setValue("L", forKey: "inputCorrectionLevel")
		guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else { return }
		let width = image.width
		let height = image.height
		var pixels = [UInt8](repeating: 255, count: width * height)
		pixels.withUnsafeMutableBytes { buffer in
			let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
			context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
		}
		for y in -4..<(height + 4) {
			var line = ""
			for x in -4..<(width + 4) {
				let dark = x >= 0 && x < width && y >= 0 && y < height && pixels[y * width + x] < 128
				line += dark ? "\u{1b}[40m  " : "\u{1b}[47m  "
			}
			print(line + "\u{1b}[0m")
		}
	}
}

enum Direct {
	static func explain(_ list: [String], on: Bool) -> String {
		let names = list.joined(separator: ", ")
		if !on {
			return "This Mac will reach \(names) through the internet again. The files of maxi.cloud are removed from \(resolverDir), nothing else changes."
		}
		return """
			On this Mac only, \(names) and all the names below will go straight to the virtual machine instead of going out to the internet and coming back.

			macOS needs one small text file per name in \(resolverDir). It tells macOS to ask maxi.cloud (127.0.0.1, port \(dnsPort)) for the address of these names, and nothing else. This folder belongs to the system, so macOS asks for the password of an administrator, only this time.

			These names do not work on this Mac while maxi.cloud is stopped.
			"""
	}
}
