import Foundation
import Synchronization

/// Problems found while reading `cycle.config`: each value that was there but couldn't be
/// read, so its default was used instead. Collected rather than thrown, so one bad entry in
/// a hand-edited file doesn't throw the rest away, but reported, so it isn't silent.
package final class ConfigIssues: Sendable {
	/// Where the decoder finds the collector.
	// P7 exception: this unwrap MAY be forced, because the initializer is failable in signature
	// only. The raw value MUST stay a literal.
	// swift-format-ignore: NeverForceUnwrap
	package static let key = CodingUserInfoKey(rawValue: "cycle.configIssues")!

	/// A file with more problems than this is reported as this many.
	package static let countMax = 64

	private let list = Mutex<[String]>([])

	package init() {}

	package var all: [String] { list.withLock { $0 } }

	func record(_ path: String, _ error: any Error) {
		precondition(!path.isEmpty, "every value read has a key")
		list.withLock { issues in
			guard issues.count < Self.countMax else { return }
			issues.append("\(path): \(Self.describe(error))")
		}
	}

	private static func describe(_ error: any Error) -> String {
		switch error {
		case DecodingError.typeMismatch(let type, _): "expected \(type)"
		case DecodingError.valueNotFound(let type, _): "expected \(type), found null"
		case DecodingError.dataCorrupted(let context): context.debugDescription
		case DecodingError.keyNotFound(let key, _): "missing \(key.stringValue)"
		default: String(describing: error)
		}
	}
}

/// A keyed container that falls back to a default for any value it can't read, and records
/// why in the decoder's `ConfigIssues`.
package struct LenientContainer<Key: CodingKey> {
	private let container: KeyedDecodingContainer<Key>
	private let issues: ConfigIssues?

	package init(_ decoder: any Decoder, keyedBy type: Key.Type) throws {
		container = try decoder.container(keyedBy: type)
		issues = decoder.userInfo[ConfigIssues.key] as? ConfigIssues
	}

	package func contains(_ key: Key) -> Bool { container.contains(key) }

	/// The entries of the list at `key`, each as `read` returns it; one it refuses is left out
	/// and recorded, so one bad entry doesn't lose the others.
	package func entries<T: Decodable>(
		_ key: Key, default fallback: [T], read: (T) throws -> T
	) -> [T] {
		let all = value(key, default: fallback)
		let sound = all.enumerated().compactMap { index, entry -> T? in
			do {
				return try read(entry)
			} catch {
				let path = (container.codingPath + [key]).map(\.stringValue) + ["\(index)"]
				issues?.record(path.joined(separator: "."), error)
				return nil
			}
		}
		precondition(sound.count <= all.count, "checking adds nothing")
		return sound
	}

	/// The number for `key`, brought into `range`: a hand-edited one can be any size.
	package func number(_ key: Key, default fallback: Double, in range: ClosedRange<Double>)
		-> Double
	{
		precondition(range.contains(fallback), "the default is in range")
		let number = value(key, default: fallback)
		return min(max(number, range.lowerBound), range.upperBound)
	}

	/// The value for `key`, or `fallback` when it's missing or the wrong type.
	package func value<T: Decodable>(_ key: Key, default fallback: T) -> T {
		do {
			return try container.decodeIfPresent(T.self, forKey: key) ?? fallback
		} catch {
			let path = (container.codingPath + [key]).map(\.stringValue)
			issues?.record(path.joined(separator: "."), error)
			return fallback
		}
	}
}
