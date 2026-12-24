// Names of the cloud, from the certificate that the VM presents: Let's Encrypt after the setup, IP addresses before.
// The connection stops at the certificate, nothing is sent: it does not have to be trusted

import Foundation
import Security

final class CertificateReader: NSObject, URLSessionDelegate {
	private var names: [String] = []

	func domains(_ ip: String) async -> [String] {
		let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
		var request = URLRequest(url: URL(string: "https://\(ip)/")!)
		request.timeoutInterval = 5
		_ = try? await session.data(for: request)
		session.invalidateAndCancel()
		return domainsFrom(names)
	}

	func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
		if let trust = challenge.protectionSpace.serverTrust, let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let certificate = chain.first,
			let values = SecCertificateCopyValues(certificate, [kSecOIDSubjectAltName] as CFArray, nil) as? [String: Any],
			let san = values[kSecOIDSubjectAltName as String] as? [String: Any], let entries = san[kSecPropertyKeyValue as String] as? [[String: Any]] {
			names = entries.compactMap { $0[kSecPropertyKeyValue as String] as? String }
		}
		completionHandler(.cancelAuthenticationChallenge, nil)
	}
}
