import UIKit

// App Review 2.5.18: an app with ads must let the user see all information used to target an ad without
// leaving the app, and must let the user report inappropriate ads. Every ad shows an info button; it opens

/// What the SSP says about one ad: who advertises and what was sent to the buyers.
public struct DecenterAdsAdInfo: Decodable, Sendable {
    public struct Item: Decodable, Sendable {
        public let id: String
        public let value: String
    }

    public let requestId: String
    public let advertiser: String
    public let creativeId: String
    public let test: Bool?
    public let targeting: [Item]
}

/// Reasons the SSP accepts in POST /v1/report.
public enum DecenterAdsReportReason: String, CaseIterable, Sendable {
    case offensive, sexual, ageInappropriate = "age_inappropriate", misleading, malware, tooLoud = "too_loud", other
}

/// The SDK's own texts in Russian and English, following the device language.
enum SDKText {
    private static let ru: [String: String] = [
        "ad": "Реклама", "close": "Закрыть", "skip_in": "Пропуск через %d", "learn_more": "Подробнее", "done": "Готово",
        "why_title": "Почему эта реклама?",
        "why_intro": "Эту рекламу подобрали по данным ниже. Больше ничего о вас не передавалось.",
        "advertiser": "Рекламодатель", "test_ad": "Тестовая реклама", "data": "Данные, использованные для подбора",
        "personal_on": "Вы разрешили отслеживание: реклама может быть персонализированной. Изменить: Настройки → Конфиденциальность → Отслеживание.",
        "personal_off": "Отслеживание не разрешено: реклама подбирается без вашего рекламного идентификатора.",
        "report": "Пожаловаться на рекламу", "report_title": "Что не так с рекламой?", "report_thanks": "Спасибо! Мы проверим эту рекламу.",
        "report_failed": "Не удалось отправить жалобу. Попробуйте позже.", "cancel": "Отмена",
        "reward_close_title": "Закрыть видео?", "reward_close_text": "Награда будет начислена только после полного просмотра.",
        "keep_watching": "Смотреть дальше", "close_anyway": "Закрыть", "pod_counter": "Реклама %d из %d",
        "r.offensive": "Оскорбительная", "r.sexual": "Сексуальный контент", "r.age_inappropriate": "Не подходит по возрасту",
        "r.misleading": "Вводит в заблуждение", "r.malware": "Вредоносная или перенаправляет", "r.too_loud": "Слишком громкая", "r.other": "Другое",
        "t.app": "Приложение", "t.format": "Формат", "t.device": "Устройство", "t.os": "Система", "t.language": "Язык",
        "t.connection": "Подключение", "t.ip": "IP-адрес (примерный регион)", "t.timezone": "Часовой пояс", "t.precise_location": "Точная геопозиция",
        "t.advertising_id": "Рекламный идентификатор (IDFA)", "t.keywords": "Ключевые слова", "t.privacy": "Правила конфиденциальности",
        "yes": "да", "no": "нет",
    ]
    private static let en: [String: String] = [
        "ad": "Ad", "close": "Close", "skip_in": "Skip in %d", "learn_more": "Learn more", "done": "Done",
        "why_title": "Why this ad?",
        "why_intro": "This ad was chosen using the data below. Nothing else about you was shared.",
        "advertiser": "Advertiser", "test_ad": "Test ad", "data": "Data used to choose this ad",
        "personal_on": "You allowed tracking, so ads may be personalised. Change it in Settings → Privacy & Security → Tracking.",
        "personal_off": "Tracking is not allowed: ads are chosen without your advertising identifier.",
        "report": "Report this ad", "report_title": "What is wrong with this ad?", "report_thanks": "Thank you. We will review this ad.",
        "report_failed": "The report could not be sent. Please try again later.", "cancel": "Cancel",
        "reward_close_title": "Close the video?", "reward_close_text": "The reward is given only after the whole video.",
        "keep_watching": "Keep watching", "close_anyway": "Close", "pod_counter": "Ad %d of %d",
        "r.offensive": "Offensive", "r.sexual": "Sexual content", "r.age_inappropriate": "Not appropriate for my age",
        "r.misleading": "Misleading", "r.malware": "Malware or redirect", "r.too_loud": "Too loud", "r.other": "Other",
        "t.app": "App", "t.format": "Format", "t.device": "Device", "t.os": "System", "t.language": "Language",
        "t.connection": "Connection", "t.ip": "IP address (approximate region)", "t.timezone": "Time zone", "t.precise_location": "Precise location",
        "t.advertising_id": "Advertising identifier (IDFA)", "t.keywords": "Keywords", "t.privacy": "Privacy rules",
        "yes": "yes", "no": "no",
    ]

    static var isRussian: Bool {
        (Locale.preferredLanguages.first ?? "en").hasPrefix("ru")
    }

    static func t(_ key: String) -> String {
        (isRussian ? ru[key] : en[key]) ?? en[key] ?? key
    }

    static func value(_ v: String) -> String {
        v == "yes" || v == "no" ? t(v) : v
    }
}

/// The small "i" every ad carries. The touch area is 44×44 pt (Human Interface Guidelines) while the
/// visible mark stays small, so it covers as little of the creative as possible.
final class AdInfoButton: UIButton {
    private static let touchSize: CGFloat = 44

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 20, height: 20))
        setTitle("i", for: .normal)
        titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        setTitleColor(.white, for: .normal)
        backgroundColor = UIColor.black.withAlphaComponent(0.45)
        layer.cornerRadius = 10
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.7).cgColor
        accessibilityLabel = SDKText.t("why_title")
        translatesAutoresizingMaskIntoConstraints = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let dx = max(0, (Self.touchSize - bounds.width) / 2)
        let dy = max(0, (Self.touchSize - bounds.height) / 2)
        return bounds.insetBy(dx: -dx, dy: -dy).contains(point)
    }

    /// Pins a 20 pt button to the top-right corner of `container`.
    func pin(in container: UIView, inset: CGFloat = 2) {
        container.addSubview(self)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 20),
            heightAnchor.constraint(equalToConstant: 20),
            topAnchor.constraint(equalTo: container.topAnchor, constant: inset),
            trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
        ])
    }
}

/// "Why this ad?" sheet with the targeting data and the report action.
@MainActor
final class AdInfoViewController: UITableViewController {
    private let info: DecenterAdsAdInfo
    private let placementId: String
    private let onReported: (() -> Void)?

    init(info: DecenterAdsAdInfo, placementId: String, onReported: (() -> Void)?) {
        self.info = info
        self.placementId = placementId
        self.onReported = onReported
        super.init(style: .insetGrouped)
        title = SDKText.t("why_title")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Presents the sheet over whatever is on screen.
    static func present(info: DecenterAdsAdInfo?, placementId: String, from presenter: UIViewController?, onReported: (() -> Void)? = nil) {
        guard let info = info, let presenter = presenter else { return }
        let controller = AdInfoViewController(info: info, placementId: placementId, onReported: onReported)
        let nav = UINavigationController(rootViewController: controller)
        nav.modalPresentationStyle = .pageSheet
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: SDKText.t("done"), style: .done, target: self, action: #selector(doneTapped))
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
    }

    @objc private func doneTapped() {
        dismiss(animated: true)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1 + (info.test == true ? 1 : 0)
        case 1: return info.targeting.count
        default: return 1
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 1 ? SDKText.t("data") : nil
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0: return SDKText.t("why_intro")
        case 1:
            let personal = info.targeting.first { $0.id == "advertising_id" }?.value == "yes"
            return SDKText.t(personal ? "personal_on" : "personal_off")
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.selectionStyle = .none
        switch indexPath.section {
        case 0 where indexPath.row == 0:
            cell.textLabel?.text = SDKText.t("advertiser")
            cell.detailTextLabel?.text = info.advertiser.isEmpty ? "—" : info.advertiser
        case 0:
            cell.textLabel?.text = SDKText.t("test_ad")
            cell.detailTextLabel?.text = SDKText.t("yes")
        case 1:
            let item = info.targeting[indexPath.row]
            cell.textLabel?.text = SDKText.t("t.\(item.id)")
            cell.detailTextLabel?.text = SDKText.value(item.value)
            cell.detailTextLabel?.numberOfLines = 2
        default:
            cell.textLabel?.text = SDKText.t("report")
            cell.textLabel?.textColor = .systemRed
            cell.selectionStyle = .default
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard indexPath.section == 2 else { return }
        tableView.deselectRow(at: indexPath, animated: true)
        let sheet = UIAlertController(title: SDKText.t("report_title"), message: nil, preferredStyle: .actionSheet)
        DecenterAdsReportReason.allCases.forEach { reason in
            sheet.addAction(UIAlertAction(title: SDKText.t("r.\(reason.rawValue)"), style: .default) { [weak self] _ in self?.send(reason) })
        }
        sheet.addAction(UIAlertAction(title: SDKText.t("cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
        present(sheet, animated: true)
    }

    private func send(_ reason: DecenterAdsReportReason) {
        AdClient.report(info: info, placementId: placementId, reason: reason) { [weak self] ok in
            guard let self = self else { return }
            let alert = UIAlertController(title: nil, message: SDKText.t(ok ? "report_thanks" : "report_failed"), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                guard ok else { return }
                self.dismiss(animated: true) { self.onReported?() }
            })
            self.present(alert, animated: true)
        }
    }
}

/// Small "Ad" label for full-screen ads (App Review 2.5.18: they must clearly indicate they are ads).
func makeAdLabel() -> UILabel {
    let label = PaddedLabel()
    label.text = SDKText.t("ad")
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = .white
    label.backgroundColor = UIColor.black.withAlphaComponent(0.55)
    label.layer.cornerRadius = 6
    label.layer.masksToBounds = true
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

private final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 12, height: size.height + 4)
    }
}

extension UIView {
    /// The view controller that shows this view, to present sheets from.
    var hostViewController: UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller }
            responder = next
        }
        return nil
    }
}
