import AppKit
import LyricsXSettings

class PreferenceFilterViewController: PreferenceViewController {
    @objc dynamic var directFilter = [FilterKey]()

    @Dependency(\.settings) private var settings

    override func viewDidLoad() {
        super.viewDidLoad()

        loadFilter()
    }

    override func viewWillDisappear() {
        saveFilter()
    }

    func loadFilter() {
        directFilter = settings.filter.lyricsFilterKeys.map {
            FilterKey(keyword: $0)
        }
    }

    func saveFilter() {
        settings.filter.lyricsFilterKeys = directFilter.map { $0.keyword }
    }

    @IBAction func resetFilterKey(_ sender: Any) {
        settings.filter.lyricsFilterKeys = Settings.Filter.default.lyricsFilterKeys
        loadFilter()
    }
}

@objc(FilterKey)
class FilterKey: NSObject, NSCoding {
    @objc var keyword = "keyword"

    override init() {
        super.init()
    }

    init(keyword: String) {
        self.keyword = keyword
        super.init()
    }

    required init?(coder aDecoder: NSCoder) {
        guard let decodeKey = aDecoder.decodeObject(forKey: "keyword") as? String else {
            return nil
        }
        self.keyword = decodeKey
        super.init()
    }

    func encode(with aCoder: NSCoder) {
        aCoder.encode(keyword, forKey: "keyword")
    }
}
