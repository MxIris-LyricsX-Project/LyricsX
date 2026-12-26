import AppKit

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

    public func postNotification(
        center: NotificationCenter = .default,
        name: NSNotification.Name,
        userInfo: [String: Any] = [:]
    ) {
        center.post(name: name, object: self, userInfo: userInfo)
    }

    public func observeNotification(
        center: NotificationCenter = .default,
        name: NSNotification.Name,
        object: Any? = nil,
        queue: OperationQueue? = nil,
        using: @escaping (Notification) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: queue, using: using)
        autoDestruction.add(NotificationObservationToken(center: center, token: token))
    }

    public func observeObject<Target: NSObject, Value>(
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

public protocol KeyPathBinding {}

public extension KeyPathBinding where Self: NSObject {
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
}

extension NSObject: KeyPathBinding {}
