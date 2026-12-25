import SwiftUI
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

/// Date, time and battery for the Cinematic and Big Picture top bar.
struct StrataStatusClock: View {
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 5)) { context in
            HStack(spacing: 10) {
                Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .foregroundStyle(.white.opacity(0.7))
                Text(context.date, format: .dateTime.hour().minute()).fontWeight(.semibold).monospacedDigit()
                if UIDevice.current.batteryLevel >= 0 {
                    Label("\(Int((UIDevice.current.batteryLevel * 100).rounded()))%", systemImage: UIDevice.current.batteryState == .charging ? "battery.100.bolt" : "battery.100")
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.system(size: 13)).lineLimit(1).fixedSize()
        }
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true }
        .accessibilityIdentifier("console.clock")
    }
}

/// Muted, looping GIF or video artwork.
struct StrataMotionView: View {
    let url: URL
    let playing: Bool
    let maxPixels: Int
    var body: some View {
        // Color.clear fixes the size; the media fills it without pushing the layout.
        Color.clear
            .overlay {
                if url.pathExtension.lowercased() == "gif" { StrataGIFView(url: url, maxPixels: maxPixels) }
                else { StrataLiveWallpaper(url: url, playing: playing) }
            }
            .clipped()
            .allowsHitTesting(false)
    }
}

struct StrataGIFView: UIViewRepresentable {
    let url: URL
    let maxPixels: Int
    final class Coordinator { var url: URL? }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            view.setContentHuggingPriority(.defaultLow, for: axis)
            view.setContentCompressionResistancePriority(.defaultLow, for: axis)
        }
        return view
    }
    func updateUIView(_ view: UIImageView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        let source = url, pixels = maxPixels
        let modified = (try? source.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let cacheKey = "\(source.path)|\(pixels)|\(modified?.timeIntervalSince1970 ?? 0)" as NSString
        if let cached = Self.cache.object(forKey: cacheKey) { view.image = cached; return }
        view.image = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak view] in
            guard let animation = Self.decode(source, maxPixels: pixels) else { return }
            let frames = animation.images ?? [animation]
            let cost = frames.reduce(0) { $0 + ($1.cgImage.map { $0.bytesPerRow * $0.height } ?? 0) }
            Self.cache.setObject(animation, forKey: cacheKey, cost: cost)
            DispatchQueue.main.async { view?.image = animation }
        }
    }
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>(); cache.totalCostLimit = 48 * 1024 * 1024; return cache
    }()
    /// Downsampled frames, capped so a long GIF cannot exhaust memory.
    static func decode(_ url: URL, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var frames: [UIImage] = []
        var duration = 0.0
        for index in 0..<min(CGImageSourceGetCount(source), 90) {
            let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { continue }
            frames.append(UIImage(cgImage: frame))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
            duration += delay > 0.011 ? delay : 0.1
        }
        return frames.count > 1 ? UIImage.animatedImage(with: frames, duration: duration) : frames.first
    }
}

/// Photo, GIF or video picker. GIFs and videos are returned as temporary file copies.
struct StrataArtworkPicker: UIViewControllerRepresentable {
    let completion: (UIImage?, URL?, String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(); config.filter = .any(of: [.images, .videos]); config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config); picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let completion: (UIImage?, URL?, String?) -> Void
        init(_ completion: @escaping (UIImage?, URL?, String?) -> Void) { self.completion = completion }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else { completion(nil, nil, nil); return }
            let type = [UTType.gif, UTType.movie].first { provider.hasItemConformingToTypeIdentifier($0.identifier) }
            guard let type else {
                provider.loadObject(ofClass: UIImage.self) { image, error in
                    DispatchQueue.main.async { self.completion(image as? UIImage, nil, error?.localizedDescription) }
                }
                return
            }
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { source, error in
                do {
                    guard let source else { throw error ?? CocoaError(.fileReadUnknown) }
                    let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(source.pathExtension)
                    try FileManager.default.copyItem(at: source, to: target)
                    DispatchQueue.main.async { self.completion(nil, target, nil) }
                } catch { DispatchQueue.main.async { self.completion(nil, nil, error.localizedDescription) } }
            }
        }
    }
}

/// Read from disk once; reading it on every redraw made navigation stutter.
private var cachedExpiry = StrataRefreshExpiry.installedExpiry()

/// Days left before the signing profile expires and Strata has to be refreshed.
struct StrataRefreshBadge: View {
    @State private var expiry = cachedExpiry
    var body: some View {
        if let expiry {
            TimelineView(.periodic(from: Date(), by: 60)) { context in
                let seconds = expiry.timeIntervalSince(context.date)
                let days = Int(seconds / 86400)
                let text = seconds <= 0 ? "Expired" : days >= 1 ? "\(days)d left" : "\(max(1, Int(seconds / 3600)))h left"
                Label(text, systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(seconds <= 2 * 86400 ? Color.orange : .white.opacity(0.7))
                    .lineLimit(1).fixedSize()
                    .accessibilityLabel("Refresh: " + text)
                    .accessibilityIdentifier("strata.refreshDays")
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                cachedExpiry = StrataRefreshExpiry.installedExpiry(); self.expiry = cachedExpiry
            }
        }
    }
}
