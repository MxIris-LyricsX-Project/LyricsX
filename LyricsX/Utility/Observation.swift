import AppKit
import LyricsXFoundation
import LyricsXSettings

private class NotificationObservationToken {
    var center: NotificationCenter?
    var token: NSObjectProtocol?

    init(center: NotificationCenter, token: NSObjectProtocol) {
        self.center = center
        self.token = token
    }

    func invalidate() {
        if let center = center, let token = token {
            center.removeObserver(token)
        }
        center = nil
        token = nil
    }

    deinit {
        invalidate()
    }
}

extension NSObject {
    private static var autoDestructionTokens: Void?

    // using [Any] causes unexpected destruction, use NSMutableArray instead.
    private var autoDestruction: NSMutableArray {
        if let arr = objc_getAssociatedObject(self, &NSObject.autoDestructionTokens) as? NSMutableArray {
            return arr
        }
        let arr = NSMutableArray()
        objc_setAssociatedObject(self, &NSObject.autoDestructionTokens, arr, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return arr
    }

    func postNotification(
        center: NotificationCenter = .default,
        name: NSNotification.Name,
        userInfo: [String: Any] = [:]
    ) {
        center.post(name: name, object: self, userInfo: userInfo)
    }

    func observeNotification(
        center: NotificationCenter = .default,
        name: NSNotification.Name,
        object: Any? = nil,
        queue: OperationQueue? = nil,
        using: @escaping (Notification) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: queue, using: using)
        autoDestruction.add(NotificationObservationToken(center: center, token: token))
    }

    func observeObject<Target: NSObject, Value>(
        _ object: Target,
        keyPath: KeyPath<Target, Value>,
        options: NSKeyValueObservingOptions,
        changeHandler: @escaping (NSObject, NSKeyValueObservedChange<Value>) -> Void
    ) {
        let token = object.observe(keyPath, options: options, changeHandler: changeHandler)
        autoDestruction.add(token)
    }
}

/// MARK: Binding

protocol KeyPathBinding {}

extension NSObject {
    /// Binds `binding` to the preference `key`, through the live
    /// `SettingsBindingValues`: the binding shows the setting, follows every
    /// change to it, and writes back what the control changes.
    ///
    /// A colour preference is bound through `SecureColorUnarchiveTransformer`,
    /// so the bound property gets an `NSColor` rather than the archive. Main
    /// thread only, as every binding to the settings is.
    func bind(
        _ binding: NSBindingName,
        toSetting key: SettingsBindingKey,
        options: [NSBindingOption: Any] = [:]
    ) {
        var options = options
        if key.holdsArchivedColor {
            SecureColorUnarchiveTransformer.register()
            options[.valueTransformerName] = SecureColorUnarchiveTransformer.name
        }
        // `awakeFromNib`, where most bindings are made, is not isolated to the
        // main actor, though it runs on the main thread.
        let bindingValues = MainActor.assumeIsolated {
            @Dependency(\.settings) var settings
            return settings.bindingValues
        }
        bind(binding, to: bindingValues, withKeyPath: key.rawValue, options: options)
    }
}

extension KeyPathBinding where Self: NSObject {
    func bind<Target, Value>(
        _ binding: KeyPath<Self, Value>,
        to observable: Target,
        withKeyPath keyPath: KeyPath<Target, Value>,
        options: [NSBindingOption: Any] = [:]
    ) {
        bind(NSBindingName(binding._kvcKeyPathString!), to: observable, withKeyPath: keyPath._kvcKeyPathString!, options: options)
    }

    func bind<Target, Value>(
        _ binding: KeyPath<Self, Value?>,
        to observable: Target,
        withKeyPath keyPath: KeyPath<Target, Value>,
        options: [NSBindingOption: Any] = [:]
    ) {
        bind(NSBindingName(binding._kvcKeyPathString!), to: observable, withKeyPath: keyPath._kvcKeyPathString!, options: options)
    }

    /// Binds the property at `binding` to the preference `key`; see
    /// `bind(_:toSetting:options:)`.
    func bind<Value>(
        _ binding: KeyPath<Self, Value>,
        toSetting key: SettingsBindingKey,
        options: [NSBindingOption: Any] = [:]
    ) {
        bind(NSBindingName(binding._kvcKeyPathString!), toSetting: key, options: options)
    }
}

extension NSObject: KeyPathBinding {}
