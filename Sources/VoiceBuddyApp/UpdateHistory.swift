import Foundation

struct UpdateRelease: Decodable, Equatable, Identifiable, Sendable {
    let version: String
    let date: String
    let en: [String]
    let zh: [String]
    var id: String { version }

    static let repository = URL(string: "https://github.com/zfdang/voice-buddy")!

    static func valid(_ version: String) -> Bool {
        version.wholeMatch(of: #/[0-9]+\.[0-9]+\.[0-9]+/#) != nil
    }

    static func releases(in data: Data, installed: String, target: String) throws -> [Self] {
        guard valid(installed), valid(target) else { return [] }
        var seen = Set<String>()
        return try JSONDecoder().decode([Self].self, from: data).filter {
            valid($0.version) &&
            $0.version.compare(installed, options: .numeric) == .orderedDescending &&
            $0.version.compare(target, options: .numeric) != .orderedDescending &&
            seen.insert($0.version).inserted
        }.sorted { $0.version.compare($1.version, options: .numeric) == .orderedDescending }
    }

    static func load(installed: String, target: String) async throws -> [Self] {
        let request = URLRequest(url: URL(string: "https://myvoicebuddy.com/updates.json")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return try releases(in: data, installed: installed, target: target)
    }
}
