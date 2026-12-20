import AppKit

protocol TouchBarWidget: AnyObject {
    var kind: WidgetKind { get }
    var identifier: NSTouchBarItem.Identifier { get }
    func makeTouchBarItem() -> NSTouchBarItem
    func start()
    func stop()
}

protocol TouchBarDetailSession: AnyObject {
    var itemIdentifiers: [NSTouchBarItem.Identifier] { get }
    func makeItem(for identifier: NSTouchBarItem.Identifier) -> NSTouchBarItem?
    func start()
    func stop()
}

protocol TouchBarDetailPresenter: AnyObject {
    func presentDetail(_ session: TouchBarDetailSession)
    func dismissDetail()
    func openPreferencesPermissions()
}
