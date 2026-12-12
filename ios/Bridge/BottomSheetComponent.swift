import HotwireNative
import UIKit

@MainActor
final class BottomSheetComponent: BridgeComponent {
    override class var name: String { "bottom-sheet" }

    private final class Dismissal: NSObject, UIAdaptivePresentationControllerDelegate {
        weak var owner: BottomSheetComponent?

        func presentationControllerDidDismiss(_ controller: UIPresentationController) {
            if controller.presentedViewController === owner?.sheet { owner?.finish(-1) }
        }
    }

    private let dismissal = Dismissal()
    private weak var sheet: UIAlertController?
    private var pending: Message?

    override func onReceive(message: Message) {
        guard message.event == "open" else { return }
        guard let menu: Menu = message.data(), !menu.items.isEmpty,
              let presenter = delegate?.destination as? UIViewController,
              let view = presenter.viewIfLoaded, view.window != nil,
              presenter.presentedViewController == nil, pending == nil else {
            reply(with: message.replacing(data: Selection(index: -2)))
            return
        }

        let alert = UIAlertController(title: menu.title, message: nil, preferredStyle: .actionSheet)
        for (index, label) in menu.items.enumerated() {
            alert.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                self?.finish(index)
            })
        }
        alert.addAction(UIAlertAction(title: menu.cancel, style: .cancel) { [weak self] _ in
            self?.finish(-1)
        })
        if let popover = alert.popoverPresentationController {
            let frame = view.safeAreaLayoutGuide.layoutFrame
            popover.sourceView = view
            popover.sourceRect = CGRect(x: frame.midX, y: frame.maxY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        pending = message
        sheet = alert
        presenter.present(alert, animated: true)
        dismissal.owner = self
        alert.presentationController?.delegate = dismissal
    }

    override func onViewDidDisappear() {
        sheet?.dismiss(animated: false)
        finish(-1)
    }

    private func finish(_ index: Int) {
        guard let message = pending else { return }
        pending = nil
        sheet = nil
        reply(with: message.replacing(data: Selection(index: index)))
    }

    private struct Menu: Decodable {
        let title: String
        let cancel: String
        let items: [String]
    }

    private struct Selection: Encodable {
        let index: Int
    }
}
