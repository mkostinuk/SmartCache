import Foundation

/// Default storage for `Codable` values, using JSON.
///
/// Conforming a model to ``SmartCacheValue`` takes one line when the model is
/// already `Codable`:
///
/// ```swift
/// struct Profile: Codable, SmartCacheValue{}
/// ```
public extension SmartCacheValue where Self: Codable{
    /// Size of the JSON representation, in bytes.
    var cacheByteSize: Int{
        (try? encodedForStorage().count) ?? 1
    }

    /// Encodes the value as JSON.
    func encodedForStorage() throws -> Data{
        try JSONEncoder().encode(self)
    }

    /// Decodes the value from JSON.
    static func decoded(from data: Data) throws -> Self{
        try JSONDecoder().decode(Self.self, from: data)
    }
}
