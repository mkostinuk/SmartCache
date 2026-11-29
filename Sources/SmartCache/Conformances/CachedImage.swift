#if canImport(UIKit)
import Foundation
import UIKit

/// A `UIImage` wrapped so that ``SmartCache`` can measure and store it.
///
/// This is where the tier ladder pays off: ``StorageTier/memory`` holds the
/// decoded bitmap, while ``StorageTier/compressed`` and ``StorageTier/disk``
/// hold JPEG data, which is usually five to ten times smaller.
///
/// ```swift
/// let images = SmartCache<URL, CachedImage>()
///
/// let cached = try await images.value(for: url){
///     let (data, _) = try await URLSession.shared.data(from: url)
///     guard let image = UIImage(data: data) else{
///         throw SmartCacheError.decodingFailed
///     }
///     return CachedImage(image)
/// }
/// ```
///
/// The unchecked `Sendable` conformance stands on `UIImage` being immutable
/// once it is created.
public struct CachedImage: SmartCacheValue, @unchecked Sendable{
    /// The wrapped image.
    public let image: UIImage

    /// JPEG quality used by the lower tiers, from `0` to `1`.
    public let compressionQuality: Double

    /// Wraps an image.
    /// - Parameters:
    ///   - image: Image to cache.
    ///   - compressionQuality: JPEG quality for the compressed and disk tiers.
    public init(_ image: UIImage, compressionQuality: Double = 0.85){
        self.image = image
        self.compressionQuality = min(1, max(0, compressionQuality))
    }

    /// Size of the decoded bitmap, in bytes.
    public var cacheByteSize: Int{
        guard let cgImage = image.cgImage else{
            let pixels = image.size.width * image.scale * image.size.height * image.scale
            return max(1, Int(pixels * 4))
        }
        return max(1, cgImage.bytesPerRow * cgImage.height)
    }

    /// Encodes the image as JPEG, falling back to PNG.
    public func encodedForStorage() throws -> Data{
        if let data = image.jpegData(compressionQuality: compressionQuality){
            return data
        }
        if let data = image.pngData(){
            return data
        }
        throw SmartCacheError.encodingFailed
    }

    /// Decodes an image from JPEG or PNG data.
    public static func decoded(from data: Data) throws -> CachedImage{
        guard let image = UIImage(data: data) else{
            throw SmartCacheError.decodingFailed
        }
        return CachedImage(image)
    }
}
#endif
