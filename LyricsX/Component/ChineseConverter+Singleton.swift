import Combine
import LyricsXSettings
import OpenCC

extension ChineseConverter {
    static var shared: ChineseConverter? {
        _ = ChineseConverter.observer
        return _shared
    }

    private static var _shared: ChineseConverter?

    private static let observer: AnyCancellable = {
        @Dependency(\.settingsSnapshot) var settingsSnapshot
        return settingsSnapshot.publisher(for: \.general.chineseConversionIndex).sink { chineseConversionIndex in
            updateShared(chineseConversionIndex: chineseConversionIndex)
        }
    }()

    private static func updateShared(chineseConversionIndex: Int) {
        switch chineseConversionIndex {
        case 1: ChineseConverter._shared = try? ChineseConverter(options: [.simplify])
        case 2: ChineseConverter._shared = try? ChineseConverter(options: [.traditionalize])
        case 3: ChineseConverter._shared = try? ChineseConverter(options: [.traditionalize, .twStandard])
        case 4: ChineseConverter._shared = try? ChineseConverter(options: [.traditionalize, .hkStandard])
        case 0,
             _: ChineseConverter._shared = nil
        }
    }
}
