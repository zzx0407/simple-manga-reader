import Foundation
import Combine

enum TapPageAction: String, CaseIterable, Identifiable {
    case previous = "previous"
    case next = "next"
    case none = "none"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .previous: return "上一页"
        case .next: return "下一页"
        case .none: return "无操作"
        }
    }
}

@MainActor
final class ReaderSettings: ObservableObject {
    // 阅读
    @Published var autoCropEnabled: Bool {
        didSet { defaults.set(autoCropEnabled, forKey: Keys.autoCrop) }
    }
    @Published var smoothingEnabled: Bool {
        didSet { defaults.set(smoothingEnabled, forKey: Keys.smoothing) }
    }
    @Published var keepScreenOn: Bool {
        didSet { defaults.set(keepScreenOn, forKey: Keys.keepScreenOn) }
    }
    // 旧版开关保留仅用于兼容旧安装的数据；封面始终作为正文第一页显示，不再提供关闭入口
    @Published var showCoverPage: Bool {
        didSet { defaults.set(showCoverPage, forKey: Keys.showCoverPage) }
    }
    @Published var bookmarksEnabled: Bool {
        didSet { defaults.set(bookmarksEnabled, forKey: Keys.bookmarksEnabled) }
    }
    @Published var doubleTapZoomEnabled: Bool {
        didSet { defaults.set(doubleTapZoomEnabled, forKey: Keys.doubleTapZoomEnabled) }
    }
    @Published var pinchZoomEnabled: Bool {
        didSet { defaults.set(pinchZoomEnabled, forKey: Keys.pinchZoomEnabled) }
    }
    // 旧版合并开关，保留属性避免旧代码编译失败
    @Published var zoomEnabled: Bool {
        didSet { defaults.set(zoomEnabled, forKey: Keys.zoomEnabled) }
    }

    // 翻页与操作
    @Published var tapZonesEnabled: Bool {
        didSet { defaults.set(tapZonesEnabled, forKey: Keys.tapZonesEnabled) }
    }
    @Published var tapLeftAction: TapPageAction {
        didSet { defaults.set(tapLeftAction.rawValue, forKey: Keys.tapLeftAction) }
    }
    @Published var tapRightAction: TapPageAction {
        didSet { defaults.set(tapRightAction.rawValue, forKey: Keys.tapRightAction) }
    }
    @Published var volumeKeysEnabled: Bool {
        didSet { defaults.set(volumeKeysEnabled, forKey: Keys.volumeKeysEnabled) }
    }
    @Published var liveSliderScrub: Bool {
        didSet { defaults.set(liveSliderScrub, forKey: Keys.liveSliderScrub) }
    }
    @Published var preloadPages: Int {
        didSet { defaults.set(preloadPages, forKey: Keys.preloadPages) }
    }
    @Published var verticalScrollEnabled: Bool {
        didSet { defaults.set(verticalScrollEnabled, forKey: Keys.verticalScrollEnabled) }
    }
    @Published var doublePageEnabled: Bool {
        didSet { defaults.set(doublePageEnabled, forKey: Keys.doublePageEnabled) }
    }

    // 卷间衔接
    @Published var seamlessNextVolume: Bool {
        didSet { defaults.set(seamlessNextVolume, forKey: Keys.seamlessNextVolume) }
    }
    @Published var seamlessPreviousVolume: Bool {
        didSet { defaults.set(seamlessPreviousVolume, forKey: Keys.seamlessPreviousVolume) }
    }
    @Published var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.hapticsEnabled) }
    }

    // 书库与列表
    @Published var showListCovers: Bool {
        didSet { defaults.set(showListCovers, forKey: Keys.showListCovers) }
    }
    @Published var showProgressInList: Bool {
        didSet { defaults.set(showProgressInList, forKey: Keys.showProgressInList) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        static let autoCrop = "SimpleMangaReader.autoCropEnabled"
        static let smoothing = "SimpleMangaReader.smoothingEnabled"
        static let keepScreenOn = "SimpleMangaReader.keepScreenOn"
        static let showCoverPage = "SimpleMangaReader.showCoverPage"
        static let bookmarksEnabled = "SimpleMangaReader.bookmarksEnabled"
        static let doubleTapZoomEnabled = "SimpleMangaReader.doubleTapZoomEnabled"
        static let pinchZoomEnabled = "SimpleMangaReader.pinchZoomEnabled"
        static let zoomEnabled = "SimpleMangaReader.zoomEnabled"
        static let tapZonesEnabled = "SimpleMangaReader.tapZonesEnabled"
        static let tapLeftAction = "SimpleMangaReader.tapLeftAction"
        static let tapRightAction = "SimpleMangaReader.tapRightAction"
        static let volumeKeysEnabled = "SimpleMangaReader.volumeKeysEnabled"
        static let liveSliderScrub = "SimpleMangaReader.liveSliderScrub"
        static let preloadPages = "SimpleMangaReader.preloadPages"
        static let verticalScrollEnabled = "SimpleMangaReader.verticalScrollEnabled"
        static let doublePageEnabled = "SimpleMangaReader.doublePageEnabled"
        static let seamlessNextVolume = "SimpleMangaReader.seamlessNextVolume"
        static let seamlessPreviousVolume = "SimpleMangaReader.seamlessPreviousVolume"
        static let hapticsEnabled = "SimpleMangaReader.hapticsEnabled"
        static let showListCovers = "SimpleMangaReader.showListCovers"
        static let showProgressInList = "SimpleMangaReader.showProgressInList"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        autoCropEnabled = defaults.object(forKey: Keys.autoCrop) as? Bool ?? true
        smoothingEnabled = defaults.object(forKey: Keys.smoothing) as? Bool ?? true
        keepScreenOn = defaults.object(forKey: Keys.keepScreenOn) as? Bool ?? true
        showCoverPage = defaults.object(forKey: Keys.showCoverPage) as? Bool ?? true
        bookmarksEnabled = defaults.object(forKey: Keys.bookmarksEnabled) as? Bool ?? true
        doubleTapZoomEnabled = defaults.object(forKey: Keys.doubleTapZoomEnabled) as? Bool ?? true
        pinchZoomEnabled = defaults.object(forKey: Keys.pinchZoomEnabled) as? Bool ?? true
        zoomEnabled = defaults.object(forKey: Keys.zoomEnabled) as? Bool ?? true
        tapZonesEnabled = defaults.object(forKey: Keys.tapZonesEnabled) as? Bool ?? true
        let leftRaw = defaults.string(forKey: Keys.tapLeftAction) ?? TapPageAction.next.rawValue
        tapLeftAction = TapPageAction(rawValue: leftRaw) ?? .next
        let rightRaw = defaults.string(forKey: Keys.tapRightAction) ?? TapPageAction.previous.rawValue
        tapRightAction = TapPageAction(rawValue: rightRaw) ?? .previous
        volumeKeysEnabled = defaults.object(forKey: Keys.volumeKeysEnabled) as? Bool ?? false
        liveSliderScrub = defaults.object(forKey: Keys.liveSliderScrub) as? Bool ?? true
        let storedPreload = defaults.object(forKey: Keys.preloadPages) as? Int ?? 3
        preloadPages = min(max(storedPreload, 2), 5)
        verticalScrollEnabled = defaults.object(forKey: Keys.verticalScrollEnabled) as? Bool ?? true
        doublePageEnabled = defaults.object(forKey: Keys.doublePageEnabled) as? Bool ?? true
        seamlessNextVolume = defaults.object(forKey: Keys.seamlessNextVolume) as? Bool ?? true
        seamlessPreviousVolume = defaults.object(forKey: Keys.seamlessPreviousVolume) as? Bool ?? true
        hapticsEnabled = defaults.object(forKey: Keys.hapticsEnabled) as? Bool ?? true
        showListCovers = defaults.object(forKey: Keys.showListCovers) as? Bool ?? true
        showProgressInList = defaults.object(forKey: Keys.showProgressInList) as? Bool ?? true
    }
}
