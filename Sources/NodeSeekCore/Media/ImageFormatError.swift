import Foundation

/// Formats ImageIO cannot decode, but WebKit can draw.
public enum ImageFormatError: Error, Sendable {
    case vector
}
