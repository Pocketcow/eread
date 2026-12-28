import Foundation
import Observation

/// User preferences, persisted in UserDefaults. Kept separate from LibraryStore
/// because it also drives the reader chrome, not just data.
@MainActor
@Observable
public final class ReaderPreferences {
    public var readerTheme: ReaderTheme {
        didSet { defaults.set(readerTheme.rawValue, forKey: "readerTheme") }
    }
    public var fontSize: Double { // 15...24 pt
        didSet { defaults.set(fontSize, forKey: "fontSize") }
    }
    public var mirror: String {
        didSet { defaults.set(mirror, forKey: "mirror") }
    }
    public var showNSFW: Bool {
        didSet { defaults.set(showNSFW, forKey: "showNSFW") }
    }
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        readerTheme = ReaderTheme(rawValue: defaults.string(forKey: "readerTheme") ?? "") ?? .paper
        fontSize = defaults.double(forKey: "fontSize") == 0 ? 18 : defaults.double(forKey: "fontSize")
        mirror = defaults.string(forKey: "mirror") ?? LibGenService.defaultMirrors[0]
        showNSFW = defaults.bool(forKey: "showNSFW")
    }
}
