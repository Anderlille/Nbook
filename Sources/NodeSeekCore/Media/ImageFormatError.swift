import Foundation

/// Formats ImageIO cannot decode, but WebKit can draw.
public enum ImageFormatError: Error, Sendable {
    case vector
}

public extension URLError {
    /// Failures that are worth one immediate retry rather than being shown to the reader.
    var isTransientNetwork: Bool {
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
             .cannotFindHost, .dataNotAllowed, .resourceUnavailable:
            true
        default:
            false
        }
    }
}
