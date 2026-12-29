import Foundation

enum Links {
    private static let site = URL(string: "https://macdeck.net/")!
    static let macApp = site.appending(path: "download")
    static let privacy = site.appending(path: "privacy")
    static let help = site.appending(path: "support")
    static let askYourMac = site.appending(path: "ask")
}
