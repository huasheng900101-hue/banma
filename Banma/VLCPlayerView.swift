import UIKit
import SwiftUI
import VLCKit

/// 内置播放器（VLC）：不走系统播放器，也不走百度网页，.ts/.mp4/.mov 都能播。
struct VLCPlayerView: UIViewControllerRepresentable {
    let url: URL
    let playbackSpeed: Double
    let startPosition: Double
    let onEnded: () -> Void
    let onFailed: () -> Void
    let onPosition: (Double) -> Void

    func makeUIViewController(context: Context) -> VLCPlayerViewController {
        let vc = VLCPlayerViewController()
        vc.url = url
        vc.playbackSpeed = playbackSpeed
        vc.startPosition = startPosition
        vc.onEnded = onEnded
        vc.onFailed = onFailed
        vc.onPosition = onPosition
        return vc
    }

    func updateUIViewController(_ uiViewController: VLCPlayerViewController, context: Context) {}

    func dismantleUIViewController(_ uiViewController: VLCPlayerViewController, coordinator: Coordinator) {
        uiViewController.cleanup()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {}
}

final class VLCPlayerViewController: UIViewController, VLCMediaPlayerDelegate {
    var url: URL!
    var playbackSpeed: Double = 1
    var startPosition: Double = 0
    var onEnded: (() -> Void)?
    var onFailed: (() -> Void)?
    var onPosition: ((Double) -> Void)?

    private var player: VLCMediaPlayer?
    private var videoView: UIView!
    private var playButton: UIButton!
    private var seekSlider: UISlider!
    private var currentLabel: UILabel!
    private var durationLabel: UILabel!
    private var positionTimer: Timer?
    private var didEnd = false
    private var didSeekToStart = false
    private var isScrubbing = false
    private var isCleaningUp = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupViews()
        let mediaPlayer = VLCMediaPlayer()
        mediaPlayer.delegate = self
        mediaPlayer.drawable = videoView
        mediaPlayer.media = VLCMedia(url: url)
        player = mediaPlayer
        mediaPlayer.play()
        mediaPlayer.rate = Float(playbackSpeed)
        positionTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func setupViews() {
        videoView = UIView()
        videoView.translatesAutoresizingMaskIntoConstraints = false
        videoView.backgroundColor = .black
        view.addSubview(videoView)
        NSLayoutConstraint.activate([
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        let controlsView = UIView()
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
        durationLabel.text = "0:00"
        durationLabel.textColor = .white
        durationLabel.font = .systemFont(ofSize: 13)
        controlsView.addSubview(durationLabel)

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
            durationLabel.trailingAnchor.constraint(equalTo: controlsView.trailingAnchor, constant: -12),
            durationLabel.centerYAnchor.constraint(equalTo: controlsView.centerYAnchor),
            durationLabel.widthAnchor.constraint(equalToConstant: 44),
        ])
    }

    @objc private func togglePlay() {
        guard let player = player else { return }
        if player.isPlaying {
            player.pause()
        } else {
            player.play()
        }
        playButton.setImage(UIImage(systemName: player.isPlaying ? "pause.fill" : "play.fill"), for: .normal)
    }

    @objc private func sliderTouchDown() {
        isScrubbing = true
    }

    @objc private func sliderChanged() {
        guard let player = player else { return }
        player.position = Double(seekSlider.value)
        let total = Double(player.media?.length.intValue ?? 0) / 1000.0
        if total > 0 {
            currentLabel.text = formatTime(Double(seekSlider.value) * total)
        }
    }

    @objc private func sliderTouchUp() {
        isScrubbing = false
    }

    private func tick() {
        guard let player = player, !isCleaningUp else { return }
        let total = Double(player.media?.length.intValue ?? 0) / 1000.0
        let current = Double(player.time.intValue) / 1000.0

        if !didSeekToStart, total > 0, startPosition > 0 {
            player.time = VLCTime(int: Int32(startPosition * 1000))
            didSeekToStart = true
        }

        currentLabel.text = formatTime(current)
        durationLabel.text = formatTime(total)
        if !isScrubbing, total > 0 {
            seekSlider.value = Float(current / total)
        }
        playButton.setImage(UIImage(systemName: player.isPlaying ? "pause.fill" : "play.fill"), for: .normal)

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

    @objc func mediaPlayerStateChanged(_ aNotification: Notification) {
        guard let player = player, !isCleaningUp else { return }
        switch player.state {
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
        player?.stop()
        player?.delegate = nil
        player = nil
    }
}
