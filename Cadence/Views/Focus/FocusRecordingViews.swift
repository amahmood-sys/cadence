import AVFoundation
import AVKit
import Photos
import SwiftUI

/// Live self-view while a focus block records.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// The one control that works while a session records. A long press, so a stray brush
/// against the screen can't end it.
struct HoldToEndButton: View {
    static let holdSeconds: Double = 2
    var onComplete: () -> Void
    @State private var progress: CGFloat = 0

    var body: some View {
        Text("Hold to end")
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(alignment: .leading) {
                GeometryReader { geo in
                    Rectangle().fill(.white.opacity(0.22)).frame(width: geo.size.width * progress)
                }
            }
            .background(.white.opacity(0.14))
            .clipShape(Capsule())
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: Self.holdSeconds, perform: onComplete) { pressing in
                withAnimation(pressing ? .linear(duration: Self.holdSeconds) : .easeOut(duration: 0.2)) {
                    progress = pressing ? 1 : 0
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Touch and hold for two seconds to end the session.")
    }
}

/// Finished timelapses, one page per work block.
struct FocusClipsView: View {
    let clips: [URL]
    var onDelete: (URL) -> Void

    var body: some View {
        TabView {
            ForEach(Array(clips.enumerated()), id: \.element) { index, url in
                FocusClipCard(url: url, title: clips.count > 1 ? "Block \(index + 1)" : nil, onDelete: onDelete)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: clips.count > 1 ? .always : .never))
        .frame(height: 400)
    }
}

private struct FocusClipCard: View {
    let url: URL
    let title: String?
    var onDelete: (URL) -> Void

    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var saved = false
    @State private var saveMessage: String?
    @State private var confirmingDelete = false

    var body: some View {
        VStack(spacing: 12) {
            if let title {
                Text(title).font(.footnote).foregroundStyle(.secondary)
            }
            VideoPlayer(player: player)
                .aspectRatio(9 / 16, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            HStack(spacing: 8) {
                Button {
                    Task { await save() }
                } label: {
                    Label(saved ? "Saved" : "Save to Photos", systemImage: saved ? "checkmark" : "square.and.arrow.down")
                }
                .disabled(saved)
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .font(.footnote)

            if let saveMessage {
                Text(saveMessage).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 24)
        .confirmationDialog("Delete this timelapse?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { onDelete(url) }
        } message: {
            Text(saved ? "The copy in Photos stays." : "It hasn't been saved anywhere else.")
        }
        .onAppear {
            if looper == nil { looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url)) }
            player.isMuted = true
            player.play()
        }
        .onDisappear { player.pause() }
    }

    private func save() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            saveMessage = "Photos access is off. You can allow it in Settings."
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            saved = true
            saveMessage = nil
        } catch {
            saveMessage = "Couldn't save to Photos: \(error.localizedDescription)"
        }
    }
}
