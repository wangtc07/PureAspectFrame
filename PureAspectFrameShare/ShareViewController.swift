import UIKit
import Social
import UniformTypeIdentifiers

@objc(ShareViewController)
class ShareViewController: UIViewController {
    private let appGroupIdentifier = "group.wangtc07.PureAspectFrame"
    private let pasteboardKey = "wangtc07.PureAspectFrame.shareImageData"
    private let deepLinkURL = URL(string: "pureaspectframe://quick-import")!

    private let containerView = UIView()
    private let thumbnailImageView = UIImageView()
    private let titleLabel = UILabel()
    private let statusLabel = UILabel()
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let actionButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        processAttachments()
    }

    private func setupUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.45)

        // 液態玻璃質感卡片外框
        containerView.translatesAutoresizingMaskIntoConstraints = false
        containerView.backgroundColor = UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 0.94)
        containerView.layer.cornerRadius = 24
        containerView.layer.cornerCurve = .continuous
        containerView.layer.borderWidth = 1.0
        containerView.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor
        containerView.clipsToBounds = true
        view.addSubview(containerView)

        // 頂部標題
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "PureAspectFrame"
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        containerView.addSubview(titleLabel)

        // 縮圖預覽區
        thumbnailImageView.translatesAutoresizingMaskIntoConstraints = false
        thumbnailImageView.contentMode = .scaleAspectFit
        thumbnailImageView.layer.cornerRadius = 14
        thumbnailImageView.layer.cornerCurve = .continuous
        thumbnailImageView.clipsToBounds = true
        thumbnailImageView.backgroundColor = UIColor(white: 0.06, alpha: 1.0)
        containerView.addSubview(thumbnailImageView)

        // 狀態文字與旋轉進度環
        let statusStack = UIStackView(arrangedSubviews: [activityIndicator, statusLabel])
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        statusStack.axis = .horizontal
        statusStack.spacing = 8
        statusStack.alignment = .center
        containerView.addSubview(statusStack)

        activityIndicator.color = .white
        activityIndicator.hidesWhenStopped = true
        activityIndicator.startAnimating()

        statusLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        statusLabel.text = "正在載入相片..."

        // 進入快速導出按鈕
        actionButton.translatesAutoresizingMaskIntoConstraints = false
        actionButton.setTitle("進入快速導出", for: .normal)
        actionButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        actionButton.setTitleColor(.white, for: .normal)
        actionButton.backgroundColor = UIColor.systemBlue
        actionButton.layer.cornerRadius = 14
        actionButton.layer.cornerCurve = .continuous
        actionButton.alpha = 0.0
        actionButton.addTarget(self, action: #selector(handleActionButtonTapped), for: .touchUpInside)
        containerView.addSubview(actionButton)

        // 取消按鈕
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .regular)
        cancelButton.setTitleColor(UIColor.white.withAlphaComponent(0.6), for: .normal)
        cancelButton.addTarget(self, action: #selector(handleCancelTapped), for: .touchUpInside)
        containerView.addSubview(cancelButton)

        NSLayoutConstraint.activate([
            containerView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            containerView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            containerView.widthAnchor.constraint(equalToConstant: 290),

            titleLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 18),
            titleLabel.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 16),
            titleLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -16),

            thumbnailImageView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),
            thumbnailImageView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            thumbnailImageView.widthAnchor.constraint(equalToConstant: 160),
            thumbnailImageView.heightAnchor.constraint(equalToConstant: 160),

            statusStack.topAnchor.constraint(equalTo: thumbnailImageView.bottomAnchor, constant: 14),
            statusStack.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),

            actionButton.topAnchor.constraint(equalTo: statusStack.bottomAnchor, constant: 16),
            actionButton.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 18),
            actionButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -18),
            actionButton.heightAnchor.constraint(equalToConstant: 44),

            cancelButton.topAnchor.constraint(equalTo: actionButton.bottomAnchor, constant: 8),
            cancelButton.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            cancelButton.heightAnchor.constraint(equalToConstant: 32),
            cancelButton.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -14)
        ])
    }

    private func processAttachments() {
        guard let extensionItem = extensionContext?.inputItems.first as? NSExtensionItem,
              let attachments = extensionItem.attachments,
              !attachments.isEmpty else {
            dismissExtension()
            return
        }

        let imageType = UTType.image.identifier
        guard let provider = attachments.first(where: { $0.hasItemConformingToTypeIdentifier(imageType) }) else {
            dismissExtension()
            return
        }

        provider.loadItem(forTypeIdentifier: imageType, options: nil) { [weak self] item, error in
            guard let self = self else { return }

            var loadedData: Data? = nil
            if let url = item as? URL {
                loadedData = try? Data(contentsOf: url)
            } else if let data = item as? Data {
                loadedData = data
            } else if let image = item as? UIImage {
                loadedData = image.jpegData(compressionQuality: 0.95)
            }

            guard let data = loadedData, !data.isEmpty else {
                DispatchQueue.main.async {
                    self.activityIndicator.stopAnimating()
                    self.statusLabel.text = "無法讀取相片資料"
                }
                return
            }

            // 儲存資料供主 App 讀取（雙通道：App Group 檔案 + Pasteboard 備援）
            self.saveHandoffData(data)

            DispatchQueue.main.async {
                if let thumb = UIImage(data: data) {
                    self.thumbnailImageView.image = thumb
                }
                self.activityIndicator.stopAnimating()
                self.statusLabel.text = "相片已就緒"
                UIView.animate(withDuration: 0.25) {
                    self.actionButton.alpha = 1.0
                }

                // 自動嘗試喚起主 App 進入快速導出
                self.openMainAppQuickImport()
            }
        }
    }

    private func saveHandoffData(_ data: Data) {
        // 1. App Group 檔案儲存
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) {
            let dir = groupURL.appendingPathComponent("ShareHandoff", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fileURL = dir.appendingPathComponent("handoff_image.bin")
            try? data.write(to: fileURL, options: .atomic)
        }

        // 2. UIPasteboard 跨沙盒備援儲存
        UIPasteboard.general.setData(data, forPasteboardType: pasteboardKey)
    }

    @objc private func handleActionButtonTapped() {
        openMainAppQuickImport()
    }

    @objc private func handleCancelTapped() {
        dismissExtension()
    }

    private func openMainAppQuickImport() {
        var responder: UIResponder? = self
        while responder != nil {
            if let application = responder as? UIApplication {
                application.open(deepLinkURL, options: [:]) { [weak self] success in
                    if success {
                        self?.dismissExtension()
                    }
                }
                return
            }
            responder = responder?.next
        }

        // 若 responder chain 未到達 UIApplication，透過 selector 呼叫 openURL
        let selector = sel_registerName("openURL:completionHandler:")
        var r: UIResponder? = self
        while let current = r {
            if current.responds(to: selector) {
                current.perform(selector, with: deepLinkURL, with: nil)
                break
            }
            r = current.next
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.dismissExtension()
        }
    }

    private func dismissExtension() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
