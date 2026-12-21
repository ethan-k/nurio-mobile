import UIKit

final class PartnerContainer: UIViewController {
  let scan = UIButton(configuration: .filled())

  init(navigation: UINavigationController, onScan: @escaping () -> Void) {
    super.init(nibName: nil, bundle: nil)
    view.backgroundColor = .systemBackground
    addChild(navigation)
    navigation.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(navigation.view)
    navigation.didMove(toParent: self)
    scan.configuration?.title = String(localized: "Scan QR")
    scan.configuration?.image = UIImage(systemName: "qrcode.viewfinder")
    scan.configuration?.imagePadding = 8
    scan.configuration?.cornerStyle = .capsule
    scan.translatesAutoresizingMaskIntoConstraints = false
    scan.addAction(UIAction { _ in onScan() }, for: .touchUpInside)
    view.addSubview(scan)
    let safe = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      navigation.view.topAnchor.constraint(equalTo: safe.topAnchor),
      navigation.view.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
      navigation.view.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
      navigation.view.bottomAnchor.constraint(equalTo: scan.topAnchor, constant: -8),
      scan.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
      scan.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -6),
      scan.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),
      scan.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { nil }
}
