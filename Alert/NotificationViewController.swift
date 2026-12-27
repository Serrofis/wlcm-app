// The new transfer alert when it is held open. "BC & Group" asks "Sure?" here, in the same alert;
// only "Yes" goes on to the app, which sends it.
import UIKit
import UserNotifications
import UserNotificationsUI

final class NotificationViewController: UIViewController, UNNotificationContentExtension {
    private let head = UILabel(), sub = UILabel()
    private let cells = UIStackView(), all = UIStackView()
    private var info: [AnyHashable: Any] = [:]
    private var first = ("", "")
    private var kept: [UNNotificationAction] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        head.font = .systemFont(ofSize: 18, weight: .bold)
        sub.font = .systemFont(ofSize: 15)
        sub.textColor = .secondaryLabel
        [head, sub].forEach { $0.numberOfLines = 0 }
        cells.axis = .horizontal
        cells.distribution = .fillEqually
        cells.spacing = 8
        [head, sub, cells].forEach(all.addArrangedSubview)
        all.axis = .vertical
        all.spacing = 4
        all.setCustomSpacing(12, after: sub)
        all.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(all)
        NSLayoutConstraint.activate([
            all.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            all.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            all.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            all.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let height = all.systemLayoutSizeFitting(CGSize(width: view.bounds.width - 32, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height + 24
        if abs(preferredContentSize.height - height) > 1 { preferredContentSize = CGSize(width: view.bounds.width, height: height) }
    }

    func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        info = content.userInfo
        first = (content.title, content.body)
        head.text = first.0
        sub.text = first.1
        kept = extensionContext?.notificationActions ?? []
        cells.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let left: (String) -> String? = { key in
            guard let at = self.info[key] as? Double, at > 0 else { return nil }
            let minutes = max(0, Int((at - Date().timeIntervalSince1970) / 60))
            return minutes < 60 ? "\(minutes) min" : String(format: "%d:%02d", minutes / 60, minutes % 60)
        }
        if let text = left("pickup") { cells.addArrangedSubview(cell("Pickup in", text, .label)) }
        if let text = left("ac") { cells.addArrangedSubview(cell("A/C in", text, .systemOrange)) }
        if let text = info["price"] as? String, !text.isEmpty { cells.addArrangedSubview(cell("Price", text, .label)) }
    }

    func didReceive(_ response: UNNotificationResponse, completionHandler completion: @escaping (UNNotificationContentExtensionResponseOption) -> Void) {
        switch response.actionIdentifier {
        case "bcg":
            head.text = "Sure? BC & Group for \(info["city"] as? String ?? "this one")"
            sub.text = "Broadcast and the city WhatsApp group message."
            extensionContext?.notificationActions = [
                UNNotificationAction(identifier: "yes", title: "Yes, send BC & Group", options: [.authenticationRequired]),
                UNNotificationAction(identifier: "back", title: "Back", options: [])
            ]
            completion(.doNotDismiss)
        case "back":
            head.text = first.0
            sub.text = first.1
            extensionContext?.notificationActions = kept
            completion(.doNotDismiss)
        default:
            completion(.dismissAndForwardAction)
        }
    }

    private func cell(_ name: String, _ value: String, _ color: UIColor) -> UIView {
        let a = UILabel(), b = UILabel()
        a.text = name
        a.font = .systemFont(ofSize: 12)
        a.textColor = .secondaryLabel
        b.text = value
        b.font = .systemFont(ofSize: 18, weight: .bold)
        b.textColor = color
        b.adjustsFontSizeToFitWidth = true
        let box = UIStackView(arrangedSubviews: [a, b])
        box.axis = .vertical
        box.isLayoutMarginsRelativeArrangement = true
        box.layoutMargins = UIEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)
        box.backgroundColor = .secondarySystemFill
        box.layer.cornerRadius = 11
        return box
    }
}
