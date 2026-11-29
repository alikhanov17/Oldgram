import AVKit
import QuickLook
import UIKit

/// Полноэкранный просмотр фото и видео чата: листание, зум, плеер, закрытие свайпом вниз.
final class MediaViewerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    struct Entry {
        let item: MessageModel.MediaItem
        let title: String
        let date: String
    }

    private let entries: [Entry]
    private var index: Int
    private let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 20])
    private let topBar = UIView()
    private let closeButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let shareButton = UIButton(type: .system)
    private var chromeHidden = false

    init(entries: [Entry], index: Int) {
        self.entries = entries
        self.index = index
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { chromeHidden }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        pages.dataSource = self
        pages.delegate = self
        addChild(pages)
        pages.view.frame = view.bounds
        pages.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pages.view)
        pages.didMove(toParent: self)
        pages.setViewControllers([page(index)], direction: .forward, animated: false)

        topBar.backgroundColor = UIColor(white: 0, alpha: 0.5)
        view.addSubview(topBar)
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        closeButton.tintColor = .white
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        shareButton.setImage(UIImage(systemName: "square.and.arrow.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        shareButton.tintColor = .white
        shareButton.addTarget(self, action: #selector(share), for: .touchUpInside)
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = UIColor(white: 1, alpha: 0.7)
        subtitleLabel.textAlignment = .center
        [closeButton, shareButton, titleLabel, subtitleLabel].forEach(topBar.addSubview)
        updateTitle()

        view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleChrome))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let top = view.safeAreaInsets.top
        topBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: top + 44)
        closeButton.frame = CGRect(x: 4, y: top, width: 44, height: 44)
        shareButton.frame = CGRect(x: view.bounds.width - 48, y: top, width: 44, height: 44)
        titleLabel.frame = CGRect(x: 56, y: top + 3, width: view.bounds.width - 112, height: 20)
        subtitleLabel.frame = CGRect(x: 56, y: top + 23, width: view.bounds.width - 112, height: 17)
    }

    private func page(_ i: Int) -> UIViewController {
        let e = entries[i]
        let vc: UIViewController & ViewerPage = e.item.isVideo ? VideoPage(item: e.item) : PhotoPage(item: e.item)
        vc.view.tag = i
        return vc
    }

    private func updateTitle() {
        let e = entries[index]
        titleLabel.text = e.title
        subtitleLabel.text = entries.count > 1 ? "\(index + 1) из \(entries.count) · \(e.date)" : e.date
    }

    func pageViewController(_ p: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
        let i = vc.view.tag
        return i > 0 ? page(i - 1) : nil
    }

    func pageViewController(_ p: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
        let i = vc.view.tag
        return i + 1 < entries.count ? page(i + 1) : nil
    }

    func pageViewController(_ p: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let current = p.viewControllers?.first else { return }
        (previousViewControllers.first as? ViewerPage)?.pause()
        index = current.view.tag
        updateTitle()
    }

    @objc private func toggleChrome() {
        chromeHidden.toggle()
        UIView.animate(withDuration: 0.2) {
            self.topBar.alpha = self.chromeHidden ? 0 : 1
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    @objc private func close() {
        (pages.viewControllers?.first as? ViewerPage)?.pause()
        dismiss(animated: true)
    }

    @objc private func share() {
        guard let path = FileCenter.shared.path(entries[index].item.full) else { return }
        let vc = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
        present(vc, animated: true)
    }

    /// Смахивание вниз (или вверх) закрывает просмотр, фон тускнеет по ходу жеста.
    @objc private func pan(_ g: UIPanGestureRecognizer) {
        guard let pageView = pages.viewControllers?.first?.view else { return }
        if let photo = pages.viewControllers?.first as? PhotoPage, photo.isZoomed { return }
        let t = g.translation(in: view)
        switch g.state {
        case .changed:
            pageView.transform = CGAffineTransform(translationX: 0, y: t.y)
            let k = min(1, abs(t.y) / 300)
            view.backgroundColor = UIColor(white: 0, alpha: 1 - k * 0.8)
            topBar.alpha = chromeHidden ? 0 : 1 - k
        case .ended, .cancelled:
            let v = g.velocity(in: view).y
            if abs(t.y) > 120 || abs(v) > 900 {
                UIView.animate(withDuration: 0.2, animations: {
                    pageView.transform = CGAffineTransform(translationX: 0, y: t.y > 0 ? self.view.bounds.height : -self.view.bounds.height)
                    self.view.backgroundColor = .clear
                }, completion: { _ in self.close() })
            } else {
                UIView.animate(withDuration: 0.25, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) {
                    pageView.transform = .identity
                    self.view.backgroundColor = .black
                    self.topBar.alpha = self.chromeHidden ? 0 : 1
                }
            }
        default: break
        }
    }
}

protocol ViewerPage: AnyObject { func pause() }

/// Фото: зум щипком и двойным тапом, сначала превью, потом полный размер.
final class PhotoPage: UIViewController, UIScrollViewDelegate, ViewerPage {
    private let item: MessageModel.MediaItem
    private let scroll = UIScrollView()
    private let imageView = UIImageView()
    private let ring = ProgressRing()
    private var observer: NSObjectProtocol?

    var isZoomed: Bool { scroll.zoomScale > 1.01 }

    init(item: MessageModel.MediaItem) {
        self.item = item
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.frame = view.bounds
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.delegate = self
        scroll.maximumZoomScale = 4
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)
        imageView.contentMode = .scaleAspectFit
        scroll.addSubview(imageView)
        view.addSubview(ring)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)

        observer = NotificationCenter.default.addObserver(forName: .fileUpdated, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let id = note.userInfo?["id"] as? Int, id == self.item.full.id || id == self.item.thumb?.id else { return }
                self.load()
            }
        }
        FileCenter.shared.request(item.full, priority: 32)
        load()
    }

    private func load() {
        if let path = FileCenter.shared.path(item.full) {
            imageView.image = UIImage(contentsOfFile: path)
            ring.isHidden = true
        } else {
            if imageView.image == nil, let path = FileCenter.shared.path(item.thumb) { imageView.image = UIImage(contentsOfFile: path) }
            ring.isHidden = false
            ring.progress = FileCenter.shared.progress(item.full) ?? 0
        }
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !isZoomed { imageView.frame = scroll.bounds }
        ring.frame = CGRect(x: view.bounds.midX - 25, y: view.bounds.midY - 25, width: 50, height: 50)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @objc private func doubleTap(_ g: UITapGestureRecognizer) {
        if isZoomed {
            scroll.setZoomScale(1, animated: true)
        } else {
            let p = g.location(in: imageView)
            scroll.zoom(to: CGRect(x: p.x - 60, y: p.y - 60, width: 120, height: 120), animated: true)
        }
    }

    func pause() {}
}

/// Видео: качаем целиком с прогрессом и играем AVPlayerViewController без лишних кнопок.
final class VideoPage: UIViewController, ViewerPage {
    private let item: MessageModel.MediaItem
    private let poster = UIImageView()
    private let ring = ProgressRing()
    private var player: AVPlayerViewController?
    private var observer: NSObjectProtocol?

    init(item: MessageModel.MediaItem) {
        self.item = item
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        poster.contentMode = .scaleAspectFit
        poster.frame = view.bounds
        poster.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if let path = FileCenter.shared.path(item.thumb) { poster.image = UIImage(contentsOfFile: path) }
        else if let mini = item.mini { poster.image = UIImage(data: mini)?.blurred() }
        view.addSubview(poster)
        view.addSubview(ring)
        observer = NotificationCenter.default.addObserver(forName: .fileUpdated, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let id = note.userInfo?["id"] as? Int, id == self.item.full.id else { return }
                self.load()
            }
        }
        FileCenter.shared.request(item.full, priority: 32)
        load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ring.frame = CGRect(x: view.bounds.midX - 25, y: view.bounds.midY - 25, width: 50, height: 50)
    }

    private func load() {
        guard player == nil else { return }
        if let path = FileCenter.shared.path(item.full) {
            ring.isHidden = true
            let vc = AVPlayerViewController()
            vc.player = AVPlayer(url: URL(fileURLWithPath: path))
            vc.view.backgroundColor = .clear
            addChild(vc)
            vc.view.frame = view.bounds
            vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(vc.view)
            vc.didMove(toParent: self)
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            vc.player?.play()
            player = vc
        } else {
            ring.isHidden = false
            ring.progress = FileCenter.shared.progress(item.full) ?? 0
        }
    }

    func pause() { player?.player?.pause() }
}

/// Документы — через системный QuickLook (PDF, офис, картинки, архивы показывает «Поделиться»).
final class FilePreview: NSObject, QLPreviewControllerDataSource {
    private let url: URL

    init(path: String, name: String) {
        // QuickLook определяет тип по расширению — даём файлу настоящее имя.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("preview", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent(name.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : name)
        try? FileManager.default.removeItem(at: target)
        if (try? FileManager.default.linkItem(atPath: path, toPath: target.path)) == nil {
            try? FileManager.default.copyItem(atPath: path, toPath: target.path)
        }
        url = target
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
}
