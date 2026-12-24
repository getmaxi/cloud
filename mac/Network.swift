// Networking on the Mac side, without root: the names of the cloud (certificate of the VM), a DNS server on 127.0.0.1
// for the direct access, a TCP relay for the LAN. Only the files of /etc/resolver need root, once

import Foundation
#if canImport(Darwin)
import Darwin
#endif

let dnsPort: UInt16 = 53535
let resolverDir = "/etc/resolver"
let resolverMark = "# maxi.cloud"

func socketAddress(_ ip: String, _ port: UInt16) -> sockaddr_in {
	var address = sockaddr_in()
	address.sin_family = sa_family_t(AF_INET)
	address.sin_port = port.bigEndian
	address.sin_addr.s_addr = inet_addr(ip)
	return address
}

func withSockaddr<T>(_ address: inout sockaddr_in, _ body: (UnsafeMutablePointer<sockaddr>, socklen_t) -> T) -> T {
	return withUnsafeMutablePointer(to: &address) { p in
		p.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
	}
}

// Answer to a DNS query: ip for any A question, no record for the other types (AAAA, HTTPS...). nil: not a query
func dnsAnswer(_ query: [UInt8], _ ip: String) -> [UInt8]? {
	guard query.count >= 17 && query[2] & 0xf8 == 0 && query[4] == 0 && query[5] == 1 else { return nil }
	var i = 12
	while i < query.count && query[i] != 0 {
		guard query[i] < 64 else { return nil }
		i += Int(query[i]) + 1
	}
	guard i + 5 <= query.count else { return nil }
	let isA = query[i + 1] == 0 && query[i + 2] == 1
	// Response, authoritative, recursion available, one question
	var answer: [UInt8] = [query[0], query[1], 0x84 | (query[2] & 1), 0x80, 0, 1, 0, isA ? 1 : 0, 0, 0, 0, 0]
	answer += query[12..<(i + 5)]
	if isA {
		// Pointer to the name of the question, A, IN, 60 s, 4 bytes
		answer += [0xc0, 0x0c, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4]
		answer += ip.split(separator: ".").compactMap { UInt8($0) }
	}
	return answer
}

// UDP server on 127.0.0.1 only: macOS asks it for the names of /etc/resolver
final class DnsServer {
	private var source: DispatchSourceRead?

	func start(_ ip: String) -> Bool {
		stop()
		let fd = socket(AF_INET, SOCK_DGRAM, 0)
		var address = socketAddress("127.0.0.1", dnsPort)
		guard fd >= 0 && withSockaddr(&address, { bind(fd, $0, $1) }) == 0 else {
			close(fd)
			return false
		}
		_ = fcntl(fd, F_SETFD, FD_CLOEXEC)
		let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "dns"))
		source.setEventHandler {
			var buffer = [UInt8](repeating: 0, count: 1500)
			var from = sockaddr_in()
			var length = socklen_t(MemoryLayout<sockaddr_in>.size)
			let n = withSockaddr(&from) { p, _ in recvfrom(fd, &buffer, buffer.count, 0, p, &length) }
			guard n > 0, let answer = dnsAnswer(Array(buffer[0..<n]), ip) else { return }
			_ = withSockaddr(&from) { p, size in sendto(fd, answer, answer.count, 0, p, size) }
		}
		source.setCancelHandler { close(fd) }
		source.resume()
		self.source = source
		return true
	}

	func stop() {
		source?.cancel()
		source = nil
	}
}

// TCP relay from all the interfaces of the Mac to the same ports of the VM. macOS lets any user listen on the ports
// below 1024 when it is on all the interfaces. The VM sees the connections as coming from the Mac
final class Relay {
	private var sources: [DispatchSourceRead] = []

	// Returns the ports that could not be opened
	func start(_ ports: [UInt16], _ ip: String) -> [UInt16] {
		stop()
		signal(SIGPIPE, SIG_IGN)
		// One file per port and two per connection: 256 by default
		var limit = rlimit()
		getrlimit(RLIMIT_NOFILE, &limit)
		limit.rlim_cur = min(limit.rlim_max, 8192)
		setrlimit(RLIMIT_NOFILE, &limit)
		return ports.filter { !openPort($0, ip) }
	}

	func stop() {
		sources.forEach { $0.cancel() }
		sources = []
	}

	private func openPort(_ port: UInt16, _ ip: String) -> Bool {
		let fd = socket(AF_INET, SOCK_STREAM, 0)
		guard fd >= 0 else { return false }
		var one: Int32 = 1
		setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
		var address = socketAddress("0.0.0.0", port)
		guard withSockaddr(&address, { bind(fd, $0, $1) }) == 0 && listen(fd, 64) == 0 else {
			close(fd)
			return false
		}
		_ = fcntl(fd, F_SETFD, FD_CLOEXEC)
		_ = fcntl(fd, F_SETFL, O_NONBLOCK)
		let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "relay"))
		source.setEventHandler {
			let client = accept(fd, nil, nil)
			guard client >= 0 else { return }
			// macOS: O_NONBLOCK is inherited from fd
			_ = fcntl(client, F_SETFL, 0)
			_ = fcntl(client, F_SETFD, FD_CLOEXEC)
			Thread.detachNewThread { Relay.serve(client, ip, port) }
		}
		source.setCancelHandler { close(fd) }
		source.resume()
		sources.append(source)
		return true
	}

	// One connection: a thread per direction
	private static func serve(_ client: Int32, _ ip: String, _ port: UInt16) {
		defer { close(client) }
		let server = socket(AF_INET, SOCK_STREAM, 0)
		guard server >= 0 else { return }
		defer { close(server) }
		_ = fcntl(server, F_SETFD, FD_CLOEXEC)
		var address = socketAddress(ip, port)
		guard withSockaddr(&address, { connect(server, $0, $1) }) == 0 else { return }
		for fd in [client, server] {
			var one: Int32 = 1
			setsockopt(fd, SOL_SOCKET, SO_KEEPALIVE, &one, socklen_t(MemoryLayout<Int32>.size))
		}
		let done = DispatchSemaphore(value: 0)
		Thread.detachNewThread {
			copy(server, client)
			done.signal()
		}
		copy(client, server)
		done.wait()
	}

	// Until the end of from, then passes it on. A write error also stops the other direction
	private static func copy(_ from: Int32, _ to: Int32) {
		var buffer = [UInt8](repeating: 0, count: 65536)
		while true {
			let n = read(from, &buffer, buffer.count)
			if n < 0 && errno == EINTR {
				continue
			}
			if n <= 0 {
				break
			}
			var sent = 0
			while sent < n {
				let w = buffer.withUnsafeBytes { write(to, $0.baseAddress! + sent, n - sent) }
				if w < 0 && errno == EINTR {
					continue
				}
				if w <= 0 {
					shutdown(from, Int32(SHUT_RDWR))
					shutdown(to, Int32(SHUT_RDWR))
					return
				}
				sent += w
			}
		}
		shutdown(to, Int32(SHUT_WR))
	}
}

// IPv4 of this Mac on the LAN (Ethernet or Wi-Fi)
func lanIP() -> String? {
	var list: UnsafeMutablePointer<ifaddrs>?
	guard getifaddrs(&list) == 0 else { return nil }
	defer { freeifaddrs(list) }
	var next = list
	while let entry = next?.pointee {
		next = entry.ifa_next
		guard String(cString: entry.ifa_name).hasPrefix("en"), let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
		var name = [CChar](repeating: 0, count: 64)
		getnameinfo(address, socklen_t(MemoryLayout<sockaddr_in>.size), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST)
		let ip = String(cString: name)
		if !ip.hasPrefix("169.254.") {
			return ip
		}
	}
	return nil
}

// Domains from the names of a certificate: "*." removed, no IP, no name below another one. They end up in a root
// command: only letters, digits, dots and dashes
func domainsFrom(_ names: [String]) -> [String] {
	var domains: [String] = []
	for name in names {
		let domain = (name.hasPrefix("*.") ? String(name.dropFirst(2)) : name).lowercased()
		if domain.range(of: "^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z][a-z0-9-]*[a-z0-9]\\z", options: .regularExpression) != nil && !domains.contains(domain) {
			domains.append(domain)
		}
	}
	return domains.filter { d in !domains.contains { d.hasSuffix("." + $0) } }
}

// Domains with a file of maxi.cloud in /etc/resolver: the direct access is on for them
func directDomains() -> [String] {
	let names = (try? FileManager.default.contentsOfDirectory(atPath: resolverDir)) ?? []
	return names.sorted().filter { resolverText($0)?.hasPrefix(resolverMark) == true }
}

func resolverText(_ domain: String) -> String? {
	return try? String(contentsOfFile: resolverDir + "/" + domain, encoding: .utf8)
}

// The commands run as root, shown to the user before the password
func resolverScript(_ domains: [String], on: Bool) -> String {
	var lines = ["set -e"]
	if on {
		lines.append("mkdir -p \(resolverDir)")
	}
	for domain in domains {
		if on {
			lines.append("printf '\(resolverMark)\\nnameserver 127.0.0.1\\nport \(dnsPort)\\n' > \(resolverDir)/\(domain)")
		} else {
			lines.append("rm -f \(resolverDir)/\(domain)")
		}
	}
	lines.append("dscacheutil -flushcache")
	lines.append("killall -HUP mDNSResponder")
	return lines.joined(separator: "\n")
}
