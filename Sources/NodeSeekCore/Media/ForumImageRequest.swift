import Foundation

public enum ForumImageRequest {
    public static func make(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue(NodeSeekRoute.origin.absoluteString + "/", forHTTPHeaderField: "Referer")
        // Some hosts refuse anything that does not look like a browser.
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 25
        // Respect the server's caching: forcing a reload every time made long threads re-download
        // every picture they scrolled past.
        request.cachePolicy = .useProtocolCachePolicy
        return request
    }
}
