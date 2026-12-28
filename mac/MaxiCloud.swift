// maxi.cloud for macOS: downloads maxi-full-arm64-<version>.img, then runs it in a VM of Virtualization.framework (no root).
// The same program is the app (App.swift) and the command line (Cli.swift). Same boot as container.sh for _os_: the
// kernel and initramfs of the Firecracker VMs, vda storage.ext4 (data of the user), vdb the image (read-only). It is the one
// of the Pi5: the initramfs uses _os_ and the apps from inside it, nothing is extracted.
// Everything but the image is inside this executable, which does not depend on the version of the image

import SwiftUI
import Virtualization
import MachO

// maxi-full-arm64-latest.txt has the images of the last release. The version is the one of _os_-<version>.img, to download
// <version>/maxi-full-arm64-<version>.img
let releasesURL = URL(string: "https://downloads.maxi.cloud/releases/")!
let imagePrefix = "maxi-full-arm64-"
let vmMAC = "02:fc:00:00:01:01"
// http, https, and the local ports of the apps (localPort)
let lanPorts: [UInt16] = [80, 443] + Array(9400...9608)
let banner = #"""
              _          ___            _                 _ 
 _ __ ___    / \   __  _|_ _|       ___| | ___  _   _  __| |
| '_ ` _ \  / _ \  \ \/ /| |       / __| |/ _ \| | | |/ _` |
| | | | | |/ ___ \  >  < | |   _  | (__| | (_) | |_| | (_| |
|_| |_| |_/_/   \_\/_/\_\___| (_)  \___|_|\___/ \__,_|\__,_|
"""#

struct Failure: LocalizedError {
	let errorDescription: String?
	init(_ text: String) {
		errorDescription = text
	}
}

func fileSize(_ url: URL) -> Int64? {
	return ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
}

// One download, resumed at offset in the .part file. A new instance per try
final class Downloader: NSObject, URLSessionDataDelegate {
	private var handle: FileHandle?
	private var offset: Int64 = 0
	private var written: Int64 = 0
	private var reported: Int64 = 0
	private var failure: Error?
	private var progress: (@Sendable (Int64) -> Void)?
	private var continuation: CheckedContinuation<Void, Error>?

	func run(url: URL, part: URL, offset: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
		if !FileManager.default.fileExists(atPath: part.path) {
			FileManager.default.createFile(atPath: part.path, contents: nil)
		}
		let handle = try FileHandle(forWritingTo: part)
		try handle.truncate(atOffset: UInt64(offset))
		self.handle = handle
		self.offset = offset
		written = offset
		self.progress = progress
		var request = URLRequest(url: url)
		if offset > 0 {
			request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range")
		}
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		let session = URLSession(configuration: .default, delegate: self, delegateQueue: queue)
		defer { session.finishTasksAndInvalidate() }
		try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
			continuation = c
			session.dataTask(with: request).resume()
		}
	}

	func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
		let code = (response as? HTTPURLResponse)?.statusCode ?? 0
		if code == 200 && offset > 0 {
			// Range ignored by the server: from the start
			try? handle?.truncate(atOffset: 0)
			written = 0
		} else if code != 200 && code != 206 {
			failure = Failure("HTTP \(code)")
			completionHandler(.cancel)
			return
		}
		completionHandler(.allow)
	}

	func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
		do {
			try handle?.write(contentsOf: data)
		} catch {
			failure = error
			dataTask.cancel()
			return
		}
		written += Int64(data.count)
		if written - reported >= 8_388_608 {
			reported = written
			progress?(written)
		}
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		try? handle?.close()
		progress?(written)
		if let e = failure ?? error {
			continuation?.resume(throwing: e)
		} else {
			continuation?.resume()
		}
		continuation = nil
	}
}

// Colors and cursor moves of the messages of the VM
let escapes = "\u{1b}\\[[0-9;?!]*[a-zA-Z]|\r"

struct FileUse {
	let name: String
	let use: String
	let size: Int64
}

enum Phase {
	case idle, downloading, starting, running, stopping, failed
}

@MainActor
final class Maxi: NSObject, ObservableObject, VZVirtualMachineDelegate {
	static let shared = Maxi()
	@Published var phase = Phase.idle
	@Published var status = "Ready"
	@Published var done: Int64 = 0
	@Published var total: Int64 = 0
	// Estimated time to the end of the download, "" when it is not known
	@Published var remaining = ""
	private var samples: [(time: Date, done: Int64)] = []
	// Names of the cloud once its setup is done, the one to open once it answers, and those with the direct access
	@Published var domains: [String] = []
	@Published var cloud = ""
	@Published var direct = directDomains()
	@Published var warning = ""
	@Published var files: [FileUse] = []
	let dir: URL
	let console: URL
	let gateway: String
	let ip: String
	var vm: VZVirtualMachine?
	private let dns = DnsServer()
	private let relay = Relay()
	private var lockFile: Int32 = -1
	private var activity: NSObjectProtocol?

	override init() {
		if let path = Cli.value("--dir") {
			dir = URL(fileURLWithPath: path)
		} else {
			dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("maxi.cloud")
		}
		console = dir.appendingPathComponent("console.log")
		// Virtualization.framework does not give the IP of a VM: fixed one, .254 of the /24 of its NAT (the bridge of
		// this Mac is the .1, 192.168.64.1 unless changed in the vmnet plist), set by the initramfs from ip=
		let vmnet = NSDictionary(contentsOfFile: "/Library/Preferences/SystemConfiguration/com.apple.vmnet.plist")
		gateway = vmnet?["Shared_Net_Address"] as? String ?? "192.168.64.1"
		ip = gateway.split(separator: ".").dropLast().joined(separator: ".") + ".254"
		super.init()
		if let problem = check() {
			phase = .failed
			status = problem
		}
		refresh()
	}

	// --test: no hardware check (Intel Mac or VM: the arm64 kernel cannot boot, the downloads can be tested)
	func check() -> String? {
		if Cli.has("--test") {
			return nil
		}
		#if arch(arm64)
		return VZVirtualMachine.isSupported ? nil : "Virtualization is not available on this Mac."
		#else
		return "An Apple silicon Mac (M1 or later) is needed."
		#endif
	}

	func start() async {
		guard vm == nil && (phase == .idle || phase == .failed) && check() == nil else { return }
		warning = ""
		do {
			try await install()
			guard VZVirtualMachine.isSupported else {
				throw Failure("everything is downloaded, but virtualization is not available on this Mac")
			}
			phase = .starting
			status = "Starting the system"
			try await boot()
			if !dns.start(ip) {
				warning = "UDP port \(dnsPort) of 127.0.0.1 is in use: no direct access"
			}
			if lan {
				relayStart()
			}
			status = "Starting maxi.cloud"
			let started = vm
			let ready = await waitWeb()
			await waitCloud()
			guard vm != nil && vm === started && phase == .starting else { return }	// Stopped meanwhile
			phase = .running
			status = ready ? "Running at \(address)" : "maxi.cloud is not ready after 5 min, see the console"
			Task { await watch(started) }
		} catch {
			release()
			phase = .failed
			status = "Error: \(error.localizedDescription)"
		}
		refresh()
	}

	// Kernel and initramfs are those of this program. storage.ext4 and the image are never replaced: the first is the
	// data of the user, and it is only valid with the image it was started with (overlay)
	func install() async throws {
		let fm = FileManager.default
		phase = .downloading
		try fm.createDirectory(at: dir, withIntermediateDirectories: true)
		try lock()
		try? fm.removeItem(at: console)
		domains = []
		cloud = ""
		// No App Nap and no idle sleep during the download and the life of the VM
		activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "maxi.cloud")
		try await extract()
		refresh()
		if image == nil {
			let version = try await latest()
			let name = "\(imagePrefix)\(version).img"
			let imgURL = releasesURL.appendingPathComponent("\(version)/\(name)")
			// Of a version which is not the latest anymore
			for part in images(".img.part") where part != name + ".part" {
				try? fm.removeItem(at: dir.appendingPathComponent(part))
			}
			let imgSize = try await remoteSize(imgURL)
			// Virtualization.framework: raw disks of whole 512-byte sectors only
			guard imgSize >= 1_048_576 && imgSize % 512 == 0 else {
				throw Failure("\(imgURL.absoluteString) is not a disk image (\(imgSize) bytes)")
			}
			try checkSpace(imgSize, name)
			try await download(imgURL, name, imgSize)
		}
		refresh()
	}

	// Files maxi-full-arm64-<version> with this end
	private func images(_ end: String) -> [String] {
		let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
		return names.filter { $0.hasPrefix(imagePrefix) && $0.hasSuffix(end) }.sorted()
	}

	// The image on this Mac, whatever its version
	var image: String? {
		return images(".img").last
	}

	private func exists(_ name: String) -> Bool {
		return FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path)
	}

	// One process at a time (app or command line): two VMs on storage.ext4 would destroy it. The file has the pid
	private func lock() throws {
		let fd = open(dir.appendingPathComponent("vm.lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
		guard fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0 else {
			close(fd)
			throw Failure("maxi.cloud is already running in another window or in the background")
		}
		let pid = Array("\(getpid())\n".utf8)
		ftruncate(fd, 0)
		write(fd, pid, pid.count)
		lockFile = fd
	}

	// pid of the process holding the lock
	func runningPid() -> pid_t? {
		let path = dir.appendingPathComponent("vm.lock").path
		let fd = open(path, O_RDWR | O_CLOEXEC)
		guard fd >= 0 else { return nil }
		defer { close(fd) }
		if flock(fd, LOCK_EX | LOCK_NB) == 0 {
			return nil
		}
		let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
		return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
	}

	// Nothing runs anymore: ports, sleep, lock
	func release() {
		dns.stop()
		relay.stop()
		endActivity()
		if lockFile >= 0 {
			close(lockFile)
		}
		lockFile = -1
	}

	// LAN access: on, unless --no-lan or the choice in the app (file lan.off)
	var lan: Bool {
		return !Cli.has("--no-lan") && !exists("lan.off")
	}

	func setLan(_ on: Bool) {
		let file = dir.appendingPathComponent("lan.off")
		if on {
			try? FileManager.default.removeItem(at: file)
		} else {
			FileManager.default.createFile(atPath: file.path, contents: nil)
		}
		warning = ""
		if on && vm != nil {
			relayStart()
		} else {
			relay.stop()
		}
		refresh()
	}

	private func relayStart() {
		let failed = relay.start(lanPorts, ip)
		if !failed.isEmpty {
			warning = "Not reachable from the local network on the ports already used on this Mac: " + failed.map(String.init).joined(separator: ", ")
		}
	}

	// Real use of the disk while it runs, and the name of the cloud when the setup ends
	private func watch(_ started: VZVirtualMachine?) async {
		while vm != nil && vm === started {
			refresh()
			if cloud.isEmpty {
				await readCloud()
				if !cloud.isEmpty && phase == .running {
					status = "Running at \(address)"
				}
			}
			try? await Task.sleep(nanoseconds: 10_000_000_000)
		}
	}

	// The VM shows the names on its console (cloud-name.service of the initramfs), the main one first. Without the direct
	// access they go through the internet: the name is used once it answers
	func readCloud() async {
		domains = domainsFrom((consoleLine("My cloud is ") ?? "").components(separatedBy: " "))
		guard let name = domains.first else { return }
		if direct.contains(name) {
			cloud = name
		} else if await answers(name) {
			cloud = name
		}
	}

	// The VM needs some seconds to connect to the server of maxi.cloud. 30 s, then the IP is used
	func waitCloud() async {
		let end = Date() + 30
		await readCloud()
		while cloud.isEmpty && !domains.isEmpty && Date() < end {
			try? await Task.sleep(nanoseconds: 1_000_000_000)
			await readCloud()
		}
	}

	private func answers(_ name: String) async -> Bool {
		var request = URLRequest(url: URL(string: "https://\(name)/")!)
		request.httpMethod = "HEAD"
		request.timeoutInterval = 5
		let session = URLSession(configuration: .ephemeral)
		defer { session.finishTasksAndInvalidate() }
		guard let (_, response) = try? await session.data(for: request) else { return false }
		return ((response as? HTTPURLResponse)?.statusCode ?? 500) < 500
	}

	// All that maxi.cloud has on this Mac, with the real use of the disk
	func refresh() {
		var list: [FileUse] = []
		var other: Int64 = 0
		for name in ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() {
			let values = try? dir.appendingPathComponent(name).resourceValues(forKeys: [.totalFileAllocatedSizeKey])
			let size = Int64(values?.totalFileAllocatedSize ?? 0)
			if name.hasPrefix(imagePrefix) {
				list.append(FileUse(name: name, use: name.hasSuffix(".part") ? "download in progress" : "the system and all the apps", size: size))
			} else if name == "storage.ext4" {
				list.append(FileUse(name: name, use: "your data and settings, 4 GB at most", size: size))
			} else {
				other += size
			}
		}
		if other > 0 {
			list.append(FileUse(name: "Other required files", use: "", size: other))
		}
		direct = directDomains()
		for domain in direct {
			list.append(FileUse(name: resolverDir + "/" + domain, use: "direct access to \(domain)", size: 0))
		}
		files = list
	}

	// Files in /etc/resolver that are not from maxi.cloud are left alone
	func directProblem(_ list: [String]) -> String? {
		for domain in list {
			if let text = resolverText(domain), !text.hasPrefix(resolverMark) {
				return "\(resolverDir)/\(domain) already exists and is not from maxi.cloud"
			}
		}
		return nil
	}

	// The standard password window of macOS. The password goes to macOS, never to this program
	func setDirect(_ list: [String], on: Bool) async {
		warning = ""
		if on, let problem = directProblem(list) {
			warning = problem
			return
		}
		let script = resolverScript(list, on: on)
		let prompt = on ? "maxi.cloud wants to create \(list.count) small file(s) in \(resolverDir)." : "maxi.cloud wants to remove its file(s) from \(resolverDir)."
		let code = await Task.detached { () -> Int32 in
			let osascript = Process()
			osascript.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
			osascript.arguments = ["-e", "on run argv", "-e", "do shell script (item 1 of argv) with prompt (item 2 of argv) with administrator privileges", "-e", "end run", script, prompt]
			osascript.standardError = FileHandle.nullDevice
			osascript.standardOutput = FileHandle.nullDevice
			do {
				try osascript.run()
			} catch {
				return -1
			}
			osascript.waitUntilExit()
			return osascript.terminationStatus
		}.value
		refresh()
		if code != 0 {
			warning = "Direct access not changed (cancelled, or refused by macOS)"
		}
	}

	private func endActivity() {
		if let activity = activity {
			ProcessInfo.processInfo.endActivity(activity)
		}
		activity = nil
	}

	// By name after the setup: valid certificate. By IP before, http: no certificate is valid for an IP, and this does
	// not leave the Mac
	var address: String {
		return cloud.isEmpty ? "http://\(ip)" : "https://\(cloud)"
	}

	func openBrowser() {
		NSWorkspace.shared.open(URL(string: address + "/")!)
	}

	// Messages of the VM without the colors and the empty lines
	func consoleText() -> String {
		guard let data = try? Data(contentsOf: console) else { return "" }
		let text = String(decoding: data.suffix(200_000), as: UTF8.self).replacingOccurrences(of: escapes, with: "", options: .regularExpression)
		return text.split(separator: "\n").filter { !$0.allSatisfy { $0 == " " } }.joined(separator: "\n")
	}

	// What follows start in its last line of the console
	private func consoleLine(_ start: String) -> String? {
		guard let data = try? Data(contentsOf: console) else { return nil }
		let text = String(decoding: data, as: UTF8.self)
		guard let range = text.range(of: start, options: .backwards) else { return nil }
		return text[range.upperBound...].components(separatedBy: .newlines)[0]
	}

	// The VM shows this with its login, once its services are started
	func ready() -> Bool {
		return consoleLine("My IP address is") != nil
	}

	// Version of the image to download
	private func latest() async throws -> String {
		let url = releasesURL.appendingPathComponent("\(imagePrefix)latest.txt")
		var request = URLRequest(url: url)
		request.cachePolicy = .reloadIgnoringLocalCacheData
		let (data, response) = try await URLSession.shared.data(for: request)
		let code = (response as? HTTPURLResponse)?.statusCode ?? 0
		guard code == 200 else {
			throw Failure("cannot reach \(url.absoluteString) (HTTP \(code))")
		}
		// Lines "name start:length...": only the name is used here
		let names = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).map { $0.components(separatedBy: " ")[0] }
		// Part of a file name
		guard let name = names.first(where: { $0.range(of: "^_os_-[0-9A-Za-z][0-9A-Za-z.]{0,31}\\.img$", options: .regularExpression) != nil }) else {
			throw Failure("\(url.absoluteString) has no version")
		}
		return String(name.dropFirst("_os_-".count).dropLast(".img".count))
	}

	// Size of the file on the server, after the redirections
	private func remoteSize(_ url: URL) async throws -> Int64 {
		var request = URLRequest(url: url)
		request.httpMethod = "HEAD"
		request.cachePolicy = .reloadIgnoringLocalCacheData
		let (_, response) = try await URLSession.shared.data(for: request)
		let code = (response as? HTTPURLResponse)?.statusCode ?? 0
		guard code == 200 else {
			throw Failure("cannot reach \(url.absoluteString) (HTTP \(code))")
		}
		return response.expectedContentLength
	}

	// The image and 5 GB, mostly for storage.ext4 when it is full
	private func checkSpace(_ imgSize: Int64, _ name: String) throws {
		let need = imgSize - (fileSize(dir.appendingPathComponent(name + ".part")) ?? 0) + 5 * 1_073_741_824
		// The first one counts what macOS can purge, but is 0 in some cases (seen over ssh)
		let values = try dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
		let free = max(values.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values.volumeAvailableCapacity ?? 0))
		if free < need {
			throw Failure("not enough free disk space: \(need / 1_073_741_824) GB needed, \(free / 1_073_741_824) GB free")
		}
	}

	// Download with progress and resume (.part), retried
	private func download(_ url: URL, _ name: String, _ size: Int64) async throws {
		let fm = FileManager.default
		let file = dir.appendingPathComponent(name)
		let part = dir.appendingPathComponent(name + ".part")
		let label = "Downloading \(url.absoluteString)"
		guard size > 0 else {
			throw Failure("\(url.absoluteString) has no size")
		}
		// Larger than the file: not the same image
		if let p = fileSize(part), p > size {
			try? fm.removeItem(at: part)
		}
		total = size
		defer { remaining = "" }
		var tries = 0
		while true {
			let offset = fileSize(part) ?? 0
			done = offset
			if offset == size {
				break
			}
			status = label
			samples = []
			remaining = ""
			do {
				try await Downloader().run(url: url, part: part, offset: offset) { n in
					Task { @MainActor in Maxi.shared.progressed(n) }
				}
				if fileSize(part) == size {
					break
				}
				status = "\(label): incomplete"
			} catch {
				status = "\(label): \(error.localizedDescription)"
			}
			tries += 1
			if tries >= 30 {
				throw Failure("download of \(name) failed, start again to resume")
			}
			status += ", resuming in 10 s"
			try await Task.sleep(nanoseconds: 10_000_000_000)
		}
		try fm.moveItem(at: part, to: file)
	}

	// Time to the end, from the speed of the last 30 s
	private func progressed(_ n: Int64) {
		done = n
		let now = Date()
		if let last = samples.last, now.timeIntervalSince(last.time) < 1 {
			return
		}
		samples.append((now, n))
		samples.removeAll { now.timeIntervalSince($0.time) > 30 }
		refresh()
		let time = now.timeIntervalSince(samples[0].time)
		let bytes = n - samples[0].done
		guard time >= 3 && bytes > 0 else { return }
		let left = Int(Double(total - n) * time / Double(bytes))
		remaining = left >= 3600 ? "\(left / 3600)h \(left % 3600 / 60)m" : "\(left / 60)m \(left % 60)s"
	}

	// payload.tar.xz, put in the executable by build.sh: Image, initramfs.cpio.gz and storage.ext4 (only the first time)
	private func extract() async throws {
		let fm = FileManager.default
		var size: UInt = 0
		let header = UnsafeRawPointer(_dyld_get_image_header(0)!).assumingMemoryBound(to: mach_header_64.self)
		guard let bytes = getsectiondata(header, "__DATA", "__payload", &size) else {
			throw Failure("no payload in this program")
		}
		status = "Preparing the system"
		let names = ["Image", "initramfs.cpio.gz"] + (exists("storage.ext4") ? [] : ["storage.ext4"])
		let tmp = dir.appendingPathComponent("tmp")
		let archive = tmp.appendingPathComponent("payload.tar.xz")
		try? fm.removeItem(at: tmp)
		defer { try? fm.removeItem(at: tmp) }
		try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
		try Data(bytes: bytes, count: Int(size)).write(to: archive)
		let code = try await Task.detached { () -> Int32 in
			let tar = Process()
			tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
			tar.arguments = ["-x", "-f", archive.path, "-C", tmp.path] + names
			try tar.run()
			tar.waitUntilExit()
			return tar.terminationStatus
		}.value
		guard code == 0 else {
			throw Failure("cannot write the files of the system in \(dir.path)")
		}
		for name in names {
			let to = dir.appendingPathComponent(name)
			try? fm.removeItem(at: to)
			try fm.moveItem(at: tmp.appendingPathComponent(name), to: to)
		}
	}

	private func boot() async throws {
		let loader = VZLinuxBootLoader(kernelURL: dir.appendingPathComponent("Image"))
		loader.initialRamdiskURL = dir.appendingPathComponent("initramfs.cpio.gz")
		loader.commandLine = "console=hvc0 reboot=k panic=1 ip=\(ip)::\(gateway):255.255.255.255::eth0:off:\(gateway) -- systemd"

		// Half of the CPUs (1 to 4) and of the RAM (2 to 8 GiB)
		let config = VZVirtualMachineConfiguration()
		config.bootLoader = loader
		config.platform = VZGenericPlatformConfiguration()
		let cpus = min(max(ProcessInfo.processInfo.processorCount / 2, 1), 4)
		config.cpuCount = min(cpus, VZVirtualMachineConfiguration.maximumAllowedCPUCount)
		let gib: UInt64 = 1_073_741_824
		let ram = min(max(ProcessInfo.processInfo.physicalMemory / 2, 2 * gib), 8 * gib)
		config.memorySize = min(ram, VZVirtualMachineConfiguration.maximumAllowedMemorySize) / 1_048_576 * 1_048_576

		// Order of the initramfs: vda the storage (upper), vdb the image (lower)
		guard let image = image else {
			throw Failure("no \(imagePrefix)<version>.img in \(dir.path)")
		}
		let storage = try VZDiskImageStorageDeviceAttachment(url: dir.appendingPathComponent("storage.ext4"), readOnly: false)
		let full = try VZDiskImageStorageDeviceAttachment(url: dir.appendingPathComponent(image), readOnly: true)
		config.storageDevices = [VZVirtioBlockDeviceConfiguration(attachment: storage), VZVirtioBlockDeviceConfiguration(attachment: full)]

		let net = VZVirtioNetworkDeviceConfiguration()
		net.attachment = VZNATNetworkDeviceAttachment()
		net.macAddress = VZMACAddress(string: vmMAC)!
		config.networkDevices = [net]

		FileManager.default.createFile(atPath: console.path, contents: nil)
		let serial = VZVirtioConsoleDeviceSerialPortConfiguration()
		serial.attachment = VZFileHandleSerialPortAttachment(fileHandleForReading: nil, fileHandleForWriting: try FileHandle(forWritingTo: console))
		config.serialPorts = [serial]
		config.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
		config.socketDevices = [VZVirtioSocketDeviceConfiguration()]
		try config.validate()

		let vm = VZVirtualMachine(configuration: config)
		vm.delegate = self
		self.vm = vm
		do {
			try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
				vm.start { result in c.resume(with: result) }
			}
		} catch {
			self.vm = nil
			throw error
		}
	}

	// 5 min. On the console and not with a connection, for which macOS would ask the user to allow the local network
	private func waitWeb() async -> Bool {
		for _ in 0..<300 {
			guard vm != nil else { return false }
			if ready() {
				return true
			}
			try? await Task.sleep(nanoseconds: 1_000_000_000)
		}
		return false
	}

	// Clean poweroff: a connection to vsock port 1 starts systemctl poweroff in the VM (vsock-poweroff.socket), as run.sh -p
	func stop() async {
		guard let vm = vm, phase != .stopping else { return }
		phase = .stopping
		status = "Powering off the system"
		if let socket = vm.socketDevices.first as? VZVirtioSocketDevice {
			socket.connect(toPort: 1) { result in
				if case .success(let connection) = result {
					connection.close()
				}
			}
		}
		for _ in 0..<90 {
			if self.vm == nil || vm.state == .stopped || vm.state == .error {
				break
			}
			try? await Task.sleep(nanoseconds: 1_000_000_000)
		}
		if self.vm != nil && vm.state != .stopped {
			// No clean poweroff after 90 s
			try? await vm.stop()
		}
		stopped("Stopped")
	}

	private func stopped(_ text: String) {
		guard vm != nil else { return }
		let asked = phase == .stopping
		vm = nil
		release()
		status = asked ? "Stopped" : text
		phase = .idle
		refresh()
		if Cli.headless {
			print(status)
			exit(asked ? 0 : 1)
		}
	}

	nonisolated func guestDidStop(_ virtualMachine: VZVirtualMachine) {
		Task { @MainActor in self.stopped("The system stopped, see the console if this is not expected") }
	}

	nonisolated func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
		let text = error.localizedDescription
		Task { @MainActor in self.stopped("The system stopped: \(text)") }
	}
}
