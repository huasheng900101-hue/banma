import UIKit
import SwiftUI
import VLCKit

/// 内置播放器（VLC）：不走系统播放器，也不走百度网页，.ts/.mp4/.mov 都能播。
struct VLCPlayerView: UIViewControllerRepresentable {
    let url: URL
    let playbackSpeed: Double
    let startPosition: Double
    let volume: Double
    let pauseOnBackground: Bool
    let autoHideControls: Bool
    let onEnded: () -> Void
    let onFailed: () -> Void
    let onPosition: (Double) -> Void
    let onFullscreen: () -> Void
    /// 服务器事先探到的总时长（秒）：有些视频（.ts）VLC 自己拿不到时长，
    /// media.length 一直是 0，进度条不动、总时长显示 0:00；有这个数就用它。
    /// 0 表示不知道，显示 --:--，绝不显示假的 0:00。
    let knownDuration: Double
    /// 控制栏显隐变化时告诉外面一声，iPad 顶栏跟着一起藏/一起回来。
    /// 注意：这里不能写 `= nil` 默认值——显式 init 里会再赋一次值，`let` 被初始化两次就编不过（#11 的教训）。
    let onControlsVisibilityChanged: ((Bool) -> Void)?

    /// 显式 init：不依赖编译器自动生成的成员初始化器（#10 曾报 extra argument 'onControlsVisibilityChanged'，显式写出来最稳妥）。
    init(url: URL,
         playbackSpeed: Double,
         startPosition: Double,
         volume: Double,
         pauseOnBackground: Bool,
         autoHideControls: Bool,
         onEnded: @escaping () -> Void,
         onFailed: @escaping () -> Void,
         onPosition: @escaping (Double) -> Void,
         onFullscreen: @escaping () -> Void,
         knownDuration: Double = 0,
         onControlsVisibilityChanged: ((Bool) -> Void)? = nil) {
        self.url = url
        self.playbackSpeed = playbackSpeed
        self.startPosition = startPosition
        self.volume = volume
        self.pauseOnBackground = pauseOnBackground
        self.autoHideControls = autoHideControls
        self.onEnded = onEnded
        self.onFailed = onFailed
        self.onPosition = onPosition
        self.onFullscreen = onFullscreen
        self.knownDuration = knownDuration
        self.onControlsVisibilityChanged = onControlsVisibilityChanged
    }

    func makeUIViewController(context: Context) -> VLCPlayerViewController {
        let vc = VLCPlayerViewController()
        vc.url = url
        vc.playbackSpeed = playbackSpeed
        vc.startPosition = startPosition
        vc.volume = volume
        vc.pauseOnBackground = pauseOnBackground
        vc.autoHideControls = autoHideControls
        vc.onEnded = onEnded
        vc.onFailed = onFailed
        vc.onPosition = onPosition
        vc.onFullscreen = onFullscreen
        vc.knownDuration = knownDuration
        vc.onControlsVisibilityChanged = onControlsVisibilityChanged
        return vc
    }

    func updateUIViewController(_ uiViewController: VLCPlayerViewController, context: Context) {
        uiViewController.volume = volume
        uiViewController.pauseOnBackground = pauseOnBackground
        uiViewController.autoHideControls = autoHideControls
        uiViewController.knownDuration = knownDuration
        uiViewController.onFullscreen = onFullscreen
        uiViewController.onControlsVisibilityChanged = onControlsVisibilityChanged
        uiViewController.applyVolume()
    }

    func dismantleUIViewController(_ uiViewController: VLCPlayerViewController, coordinator: Coordinator) {
        uiViewController.cleanup()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {}
}

final class VLCPlayerViewController: UIViewController, VLCMediaPlayerDelegate, UIGestureRecognizerDelegate {
    var url: URL!
    var playbackSpeed: Double = 1
    var startPosition: Double = 0
    var volume: Double = 1.5
    var pauseOnBackground: Bool = true
    var autoHideControls: Bool = true
    var onEnded: (() -> Void)?
    var onFailed: (() -> Void)?
    var onPosition: ((Double) -> Void)?
    var onFullscreen: (() -> Void)?
    var knownDuration: Double = 0
    var onControlsVisibilityChanged: ((Bool) -> Void)?

    private var player: VLCMediaPlayer?
    private var videoView: UIView!
    private var controlsView: UIView!
    private var playButton: UIButton!
    private var seekSlider: UISlider!
    private var currentLabel: UILabel!
    private var durationLabel: UILabel!
    private var fullscreenButton: UIButton!
    private var positionTimer: Timer?
    /// 控制栏上次亮出来的时间，tick 每半秒看一眼：播着、超过 3 秒没动就收起来。
    private var controlsShownAt = Date()
    private var didEnd = false
    private var didSeekToStart = false
    private var isScrubbing = false
    private var isCleaningUp = false
    private var isControlsVisible = true
    private var displayedSecond = -1
    private var displayedTotal = -1
    private var wasPlayingBeforeBackground = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupViews()
        setupGestures()
        let mediaPlayer = VLCMediaPlayer()
        mediaPlayer.delegate = self
        mediaPlayer.drawable = videoView
        mediaPlayer.media = VLCMedia(url: url)
        player = mediaPlayer
        applyVolume()
        mediaPlayer.play()
        mediaPlayer.rate = Float(playbackSpeed)
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(appDidEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appWillEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
        controlsShownAt = Date()
        onControlsVisibilityChanged?(true)
    }

    /// 把音量设置写进播放器（音量在 player.audio 上，0–200，100 是正常，默认 150）。
    func applyVolume() {
        player?.audio?.volume = Int32(volume * 100)
    }

    private func setupViews() {
        videoView = UIView()
        videoView.translatesAutoresizingMaskIntoConstraints = false
        videoView.backgroundColor = .black
        // 画布不接手势：VLC 官方例子就是这么做的（画布关掉触摸、手势挂在整个界面上），
        // 不然点按会被视频画面吃掉，单击就呼不出控制栏。
        videoView.isUserInteractionEnabled = false
        view.addSubview(videoView)
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        controlsView = UIView()
        controlsView.translatesAutoresizingMaskIntoConstraints = false
        controlsView.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        view.addSubview(controlsView)
        NSLayoutConstraint.activate([
            controlsView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controlsView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controlsView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            controlsView.heightAnchor.constraint(equalToConstant: 56),
        ])

        playButton = UIButton(type: .system)
        playButton.translatesAutoresizingMaskIntoConstraints = false
        playButton.setImage(UIImage(systemName: "pause.fill"), for: .normal)
        playButton.tintColor = .white
        playButton.addTarget(self, action: #selector(togglePlay), for: .touchUpInside)
        controlsView.addSubview(playButton)

        currentLabel = UILabel()
        currentLabel.translatesAutoresizingMaskIntoConstraints = false
        currentLabel.text = "0:00"
        currentLabel.textColor = .white
        currentLabel.font = .systemFont(ofSize: 13)
        controlsView.addSubview(currentLabel)

        seekSlider = UISlider()
        seekSlider.translatesAutoresizingMaskIntoConstraints = false
        seekSlider.minimumValue = 0
        seekSlider.maximumValue = 1
        seekSlider.value = 0
        seekSlider.tintColor = .white
        seekSlider.addTarget(self, action: #selector(sliderTouchDown), for: .touchDown)
        seekSlider.addTarget(self, action: #selector(sliderChanged), for: .valueChanged)
        seekSlider.addTarget(self, action: #selector(sliderTouchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        controlsView.addSubview(seekSlider)

        durationLabel = UILabel()
        durationLabel.translatesAutoresizingMaskIntoConstraints = false
        durationLabel.text = "--:--"
        durationLabel.textColor = .white
        durationLabel.font = .systemFont(ofSize: 13)
        controlsView.addSubview(durationLabel)

        fullscreenButton = UIButton(type: .system)
        fullscreenButton.translatesAutoresizingMaskIntoConstraints = false
        fullscreenButton.setImage(UIImage(systemName: "arrow.up.left.and.arrow.down.right"), for: .normal)
        fullscreenButton.tintColor = .white
        fullscreenButton.addTarget(self, action: #selector(fullscreenTapped), for: .touchUpInside)
        controlsView.addSubview(fullscreenButton)

        NSLayoutConstraint.activate([
            playButton.leadingAnchor.constraint(equalTo: controlsView.leadingAnchor, constant: 12),
            playButton.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            playButton.widthAnchor.constraint(equalToConstant: 32),
            playButton.heightAnchor.constraint(equalToConstant: 32),
            currentLabel.leadingAnchor.constraint(equalTo: playButton.trailingAnchor, constant: 8),
            currentLabel.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            currentLabel.widthAnchor.constraint(equalToConstant: 44),
            seekSlider.leadingAnchor.constraint(equalTo: currentLabel.trailingAnchor, constant: 8),
            seekSlider.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            durationLabel.leadingAnchor.constraint(equalTo: seekSlider.trailingAnchor, constant: 8),
            durationLabel.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            durationLabel.widthAnchor.constraint(equalToConstant: 44),
            fullscreenButton.leadingAnchor.constraint(equalTo: durationLabel.trailingAnchor, constant: 8),
            fullscreenButton.trailingAnchor.constraint(equalTo: controlsView.trailingAnchor, constant: -12),
            fullscreenButton.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            fullscreenButton.widthAnchor.constraint(equalToConstant: 32),
            fullscreenButton.heightAnchor.constraint(equalToConstant: 32),
        ])
    }

    /// 点按手势：单击马上出控制栏，双击暂停/继续。
    /// 手势挂在整个界面上（VLC 官方例子就是这么挂的），画布本身不接手势；
    /// 单击不等双击失败，不然点一下要等半天、用户会再点一下变成双击暂停。
    private func setupGestures() {
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.cancelsTouchesInView = false
        singleTap.delegate = self
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = self
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(doubleTap)
    }

    /// 点在控制栏上（按钮、进度条）时，手势不接，让按钮自己处理。
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let touchedView = touch.view else { return true }
        return !(touchedView == controlsView || touchedView.isDescendant(of: controlsView))
    }

    @objc private func handleSingleTap() {
        toggleControls()
    }

    @objc private func handleDoubleTap() {
        togglePlay()
        showControls()
    }

    @objc private func fullscreenTapped() {
        onFullscreen?()
    }

    // MARK: - 控制栏显隐

    private func showControls() {
        guard !isCleaningUp else { return }
        isControlsVisible = true
        controlsView.isHidden = false
        UIView.animate(withDuration: 0.25) {
            self.controlsView.alpha = 1
        }
        controlsShownAt = Date()
        onControlsVisibilityChanged?(true)
    }

    private func hideControls() {
        guard !isCleaningUp else { return }
        isControlsVisible = false
        UIView.animate(withDuration: 0.25, animations: {
            self.controlsView.alpha = 0
        }) { _ in
            self.controlsView.isHidden = true
        }
        onControlsVisibilityChanged?(false)
    }

    private func toggleControls() {
        if isControlsVisible { hideControls() } else { showControls() }
    }

    // MARK: - 切后台 / 切回来

    @objc private func appDidEnterBackground() {
        guard !isCleaningUp, let player = player else { return }
        wasPlayingBeforeBackground = player.isPlaying
        if pauseOnBackground, player.isPlaying {
            player.pause()
            playButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
        }
    }

    @objc private func appWillEnterForeground() {
        guard !isCleaningUp, let player = player else { return }
        // 重新挂上画面，切回来不再黑屏
        player.drawable = videoView
        if wasPlayingBeforeBackground, !pauseOnBackground, !player.isPlaying {
            player.play()
        }
        // 切回来先把控制栏亮出来，省得对着黑屏找按钮
        showControls()
    }

    @objc private func togglePlay() {
        guard let player = player else { return }
        if player.isPlaying {
            player.pause()
        } else {
            player.play()
        }
        playButton.setImage(UIImage(systemName: player.isPlaying ? "pause.fill" : "play.fill"), for: .normal)
        if player.isPlaying { controlsShownAt = Date() }
    }

    @objc private func sliderTouchDown() {
        isScrubbing = true
    }

    @objc private func sliderChanged() {
        guard let player = player else { return }
        player.position = Double(seekSlider.value)
        let total = totalDuration()
        if total > 0 {
            let seconds = Double(seekSlider.value) * total
            currentLabel.text = formatTime(seconds)
            displayedSecond = Int(seconds)
        }
    }

    @objc private func sliderTouchUp() {
        isScrubbing = false
    }

    /// 总时长（秒）：VLC 自己的 media.length 优先；有些视频（.ts）它一直是 0，
    /// 那就用服务器事先探到的时长；两个都没有就是 0（显示 --:--，不显示假的 0:00）。
    private func totalDuration() -> Double {
        let mediaTotal = Double(player?.media?.length.intValue ?? 0) / 1000.0
        if mediaTotal > 0 { return mediaTotal }
        return knownDuration
    }

    private func tick() {
        guard let player = player, !isCleaningUp else { return }
        let total = totalDuration()
        let current = Double(player.time.intValue) / 1000.0

        if !didSeekToStart, total > 0, startPosition > 0 {
            player.time = VLCTime(int: Int32(startPosition * 1000))
            didSeekToStart = true
        }

        // 时间只往前走：VLC 报的时间会在秒边界附近来回跳，直接取整显示会抖动。
        // 只有比上次显示的大、或者差得远（换了视频/拖了很远），才刷新。
        let currentSecond = Int(current)
        if currentSecond > displayedSecond || abs(currentSecond - displayedSecond) > 5 {
            displayedSecond = currentSecond
            currentLabel.text = formatTime(current)
            if !isScrubbing, total > 0 {
                seekSlider.value = Float(current / total)
            }
        }
        let totalSecond = Int(total)
        if totalSecond != displayedTotal {
            displayedTotal = totalSecond
            // 总时长不知道时显示 --:--，不要显示假的 0:00；
            // 服务器探到时长、或者 VLC 后来自己认出来了，这里会跟着变过来。
            durationLabel.text = total > 0 ? formatTime(total) : "--:--"
        }
        playButton.setImage(UIImage(systemName: player.isPlaying ? "pause.fill" : "play.fill"), for: .normal)

        // 控制栏自动收起：播着、亮出来超过 3 秒没动就收起来；暂停时一直留着。
        // 用 tick（每 0.5 秒）来算，不用一次性的 Timer——那个会被播状态变化反复重置，iPad 上一直收不起来。
        if isControlsVisible, autoHideControls, player.isPlaying,
           Date().timeIntervalSince(controlsShownAt) >= 3 {
            hideControls()
        }

        if current.isFinite, current > 0, !didEnd {
            if total.isFinite, total > 0, current > total - 10 {
                // 快播完了就不记了，播完直接从头
            } else {
                onPosition?(current)
            }
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        guard !isCleaningUp else { return }
        switch newState {
        case .playing:
            controlsShownAt = Date()
        case .stopping:
            if !didEnd {
                didEnd = true
                onEnded?()
            }
        case .error:
            onFailed?()
        default:
            break
        }
    }

    func cleanup() {
        isCleaningUp = true
        positionTimer?.invalidate()
        positionTimer = nil
        NotificationCenter.default.removeObserver(self)
        player?.stop()
        player?.delegate = nil
        player = nil
    }
}
