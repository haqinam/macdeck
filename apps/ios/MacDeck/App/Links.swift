import Foundation

enum Links {
    private static let site = URL(string: "https://haqinam.github.io/macdeck/")!
    static let macApp = site
    static let privacy = site.appending(path: "privacy.html")
    static let help = site.appending(path: "help.html")
    static let askYourMac = site.appending(path: "ask.html")
}
