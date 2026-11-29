import Foundation

extension Data: SmartCacheValue{
    /// The number of bytes in the data.
    public var cacheByteSize: Int{
        count
    }

    /// Returns the data itself; nothing has to be encoded.
    public func encodedForStorage() throws -> Data{
        self
    }

    /// Returns the data itself; nothing has to be decoded.
    public static func decoded(from data: Data) throws -> Data{
        data
    }
}
