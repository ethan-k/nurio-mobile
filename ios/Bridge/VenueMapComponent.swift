import HotwireNative
import MapKit
import UIKit

struct VenueMapRequest: Decodable {
    let language: String
    let region: String?
    let replacing: Bool?
    let name: String
    let latitude: Double?
    let longitude: Double?

    var pin: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    var center: CLLocationCoordinate2D {
        pin
            ?? (region == "seoul"
                ? CLLocationCoordinate2D(latitude: 37.5665, longitude: 126.9780)
                : CLLocationCoordinate2D(latitude: 36.3504, longitude: 127.3845))
    }
}

private struct VenueSelection: Encodable {
    let latitude: Double?
    let longitude: Double?
    let name: String?
    let address: String?

    init(_ point: MKPointAnnotation? = nil) {
        latitude = point?.coordinate.latitude
        longitude = point?.coordinate.longitude
        name = point?.title
        address = point?.subtitle
    }
}

@MainActor
final class VenueMapComponent: BridgeComponent {
    override class var name: String { "venue-map" }

    override func onReceive(message: Message) {
        let picking = message.event == "pick"
        guard let request: VenueMapRequest = message.data(),
            picking || (message.event == "view" && request.pin != nil),
            let presenter = delegate?.destination as? UIViewController,
            presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil
        else {
            reply(with: message.replacing(data: VenueSelection()))
            return
        }

        let map = VenueMapController(request: request, picking: picking) { [weak self] point in
            self?.reply(with: message.replacing(data: VenueSelection(point)))
        }
        let navigation = UINavigationController(rootViewController: map)
        navigation.modalPresentationStyle = .pageSheet
        navigation.presentationController?.delegate = map
        presenter.present(navigation, animated: true)
    }
}

final class VenueMapController: UIViewController, UIAdaptivePresentationControllerDelegate,
    UISearchBarDelegate, MKMapViewDelegate, UIGestureRecognizerDelegate
{
    private let request: VenueMapRequest
    private let picking: Bool
    private var completion: ((MKPointAnnotation?) -> Void)?
    private let map = MKMapView()
    private let status = UILabel()
    private let loadingError = UILabel()
    private weak var originalPin: MKPointAnnotation?
    private var selection: MKPointAnnotation?
    private var search: MKLocalSearch?
    private var korean: Bool { request.language == "ko" }

    init(
        request: VenueMapRequest, picking: Bool, completion: @escaping (MKPointAnnotation?) -> Void
    ) {
        self.request = request
        self.picking = picking
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = picking ? (korean ? "장소 선택" : "Choose location") : request.name
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: picking ? .cancel : .close, target: self, action: #selector(close))
        let stack = UIStackView()
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
        if picking {
            navigationItem.rightBarButtonItem = UIBarButtonItem(
                title: korean ? "선택" : "Use pin", style: .done, target: self,
                action: #selector(confirm))
            navigationItem.rightBarButtonItem?.isEnabled = false
            let bar = UISearchBar()
            bar.placeholder = korean ? "장소 또는 주소 검색" : "Search for a place or address"
            bar.delegate = self
            stack.addArrangedSubview(bar)
            let tap = UITapGestureRecognizer(target: self, action: #selector(dropPin))
            tap.delegate = self
            map.addGestureRecognizer(tap)
        }
        map.delegate = self
        loadingError.font = .preferredFont(forTextStyle: .footnote)
        loadingError.adjustsFontForContentSizeCategory = true
        loadingError.textAlignment = .center
        loadingError.numberOfLines = 0
        loadingError.text =
            korean
            ? "지도를 불러올 수 없어요. 연결 상태를 확인해 주세요."
            : "Map unavailable. Check your connection and try again."
        loadingError.isHidden = true
        stack.addArrangedSubview(loadingError)
        stack.addArrangedSubview(map)
        status.font = .preferredFont(forTextStyle: .subheadline)
        status.adjustsFontForContentSizeCategory = true
        status.textAlignment = .center
        status.numberOfLines = 2
        status.text = korean ? "지도를 탭하여 핀을 놓으세요" : "Tap the map to drop a pin"
        status.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        stack.addArrangedSubview(status)
        let distance: Double = request.pin == nil ? 10000 : 700
        map.setRegion(
            MKCoordinateRegion(
                center: request.center, latitudinalMeters: distance,
                longitudinalMeters: distance), animated: false)
        if let pin = request.pin { placePin(pin, initial: true) }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(nil)
    }

    @objc private func close() { finish(nil) }
    @objc private func confirm() {
        guard let selection else { return }
        if selection === originalPin {
            finish(nil)
            return
        }
        guard request.replacing == true else {
            finish(selection)
            return
        }
        let alert = UIAlertController(
            title: korean ? "기존 장소를 변경할까요?" : "Replace venue details?",
            message: korean
                ? "이전 주소와 지도 링크가 삭제되고 새 핀이 적용됩니다."
                : "The new pin will replace the previous address and map links.",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: korean ? "취소" : "Cancel", style: .cancel))
        alert.addAction(
            UIAlertAction(title: korean ? "변경" : "Replace", style: .default) { [weak self] _ in
                self?.finish(selection)
            })
        present(alert, animated: true)
    }

    private func finish(_ point: MKPointAnnotation?) {
        search?.cancel()
        completion?(point)
        completion = nil
        dismiss(animated: true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch)
        -> Bool
    {
        var ancestor = touch.view
        while let view = ancestor {
            if view is MKAnnotationView || view is UIControl { return false }
            ancestor = view.superview
        }
        return true
    }

    @objc private func dropPin(_ tap: UITapGestureRecognizer) {
        let coordinate = map.convert(tap.location(in: map), toCoordinateFrom: map)
        view.endEditing(true)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return }
        search?.cancel()
        search = nil
        placePin(coordinate)
    }

    private func placePin(_ coordinate: CLLocationCoordinate2D, initial: Bool = false) {
        let point = MKPointAnnotation()
        point.coordinate = coordinate
        if initial { originalPin = point }
        point.title =
            request.name.isEmpty || (!initial && request.replacing == true)
            ? (korean ? "선택한 장소" : "Dropped pin") : request.name
        map.removeAnnotations(map.annotations)
        map.addAnnotation(point)
        choose(point)
    }

    private func choose(_ point: MKPointAnnotation?) {
        selection = point
        navigationItem.rightBarButtonItem?.isEnabled = point != nil
        if let point {
            status.text = [
                point.title,
                point.subtitle
                    ?? String(
                        format: "%.5f, %.5f",
                        point.coordinate.latitude, point.coordinate.longitude),
            ].compactMap { $0 }.joined(separator: "\n")
        }
    }

    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) {
        loadingError.isHidden = false
    }

    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
        if fullyRendered { loadingError.isHidden = true }
    }

    func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
        guard let point = view.annotation as? MKPointAnnotation else { return }
        choose(point)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        guard let text = searchBar.text, !text.isEmpty else { return }
        searchBar.resignFirstResponder()
        search?.cancel()
        choose(nil)
        map.removeAnnotations(map.annotations)
        status.text = korean ? "검색 중…" : "Searching…"
        let query = MKLocalSearch.Request()
        query.naturalLanguageQuery = text
        let center = map.centerCoordinate
        let radius = 30_000.0
        query.region = MKCoordinateRegion(
            center: center, latitudinalMeters: 2 * radius, longitudinalMeters: 2 * radius)
        if #available(iOS 18, *) { query.regionPriority = .required }
        let active = MKLocalSearch(request: query)
        search = active
        active.start { [weak self] response, error in
            guard let self, self.search === active else { return }
            self.search = nil
            if let error, (error as? MKError)?.code != .placemarkNotFound {
                self.status.text =
                    self.korean ? "검색할 수 없어요. 다시 시도해 주세요." : "Search unavailable. Try again."
                return
            }
            let points: [MKPointAnnotation] =
                response?.mapItems.map { item in
                    let point = MKPointAnnotation()
                    point.title = item.name
                    if #available(iOS 26, *) {
                        point.coordinate = item.location.coordinate
                        point.subtitle = item.address?.fullAddress
                    } else {
                        point.coordinate = item.placemark.coordinate
                        point.subtitle = item.placemark.title
                    }
                    return point
                }.filter { MKMapPoint(center).distance(to: MKMapPoint($0.coordinate)) <= radius }
                ?? []
            guard !points.isEmpty else {
                self.status.text =
                    self.korean
                    ? "근처에 검색 결과가 없어요. 지도를 이동해 보세요."
                    : "No nearby results. Move the map and try again."
                return
            }
            self.map.showAnnotations(points, animated: true)
            self.status.text = self.korean ? "핀을 탭하여 선택하세요" : "Tap a pin to select it"
            if points.count == 1 { self.choose(points.first) }
        }
    }
}
