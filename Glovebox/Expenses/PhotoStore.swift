import SwiftUI
import SwiftData
import PhotosUI
import UIKit

/// Receipt and odometer photos, kept as JPEG files in Application Support/Receipts (not in the
/// database). The database only stores the file name.
enum PhotoStore {
    static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Receipts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Saves a photo, scaled down to at most 2000 px on its long side. Returns the file name.
    static func save(_ image: UIImage) -> String? {
        let maxSide: CGFloat = 2000
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let data = resized.jpegData(compressionQuality: 0.7) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do { try data.write(to: folder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        return name
    }

    static func url(_ name: String) -> URL? { name.isEmpty ? nil : folder.appendingPathComponent(name) }

    static func image(_ name: String) -> UIImage? {
        guard let u = url(name) else { return nil }
        return UIImage(contentsOfFile: u.path)
    }

    static func delete(_ name: String) {
        guard let u = url(name) else { return }
        try? FileManager.default.removeItem(at: u)
    }

    /// Deletes photo files no expense or odometer reading points to any more (drives purged
    /// from the Trash take their expenses with them). Runs at launch.
    static func removeOrphans(_ ctx: ModelContext) {
        let receipts = ((try? ctx.fetch(FetchDescriptor<Expense>())) ?? []).map(\.receiptFile)
        let odometers = ((try? ctx.fetch(FetchDescriptor<OdometerReading>())) ?? []).map(\.photoFile)
        let keep = Set(receipts + odometers)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for f in files where !keep.contains(f) { delete(f) }
    }
}

/// The phone camera (UIImagePickerController), for a receipt or the odometer.
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// Photo row used by expenses and odometer readings: thumbnail, Take photo, Choose photo, Remove.
/// `file` is the stored file name ("" for none).
struct PhotoField: View {
    let title: String
    @Binding var file: String
    @State private var showCamera = false
    @State private var item: PhotosPickerItem?
    @State private var showFull = false

    var body: some View {
        if let img = PhotoStore.image(file) {
            Button { showFull = true } label: {
                Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .accessibilityLabel("\(title) photo, tap to enlarge")
            .sheet(isPresented: $showFull) {
                NavigationStack {
                    Image(uiImage: img).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFull = false } } }
                }
            }
        }
        if CameraPicker.isAvailable {
            Button { showCamera = true } label: { Label(file.isEmpty ? "Take photo" : "Retake photo", systemImage: "camera") }
                .fullScreenCover(isPresented: $showCamera) {
                    CameraPicker { img in use(img) }.ignoresSafeArea()
                }
        }
        PhotosPicker(selection: $item, matching: .images) {
            Label("Choose from Photos", systemImage: "photo.on.rectangle")
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self), let img = UIImage(data: data) { use(img) }
                item = nil
            }
        }
        if !file.isEmpty {
            Button("Remove photo", role: .destructive) { file = "" }
        }
    }

    private func use(_ img: UIImage) {
        // Old files are not deleted here (the edit may still be cancelled); unused photos are
        // cleared at the next launch by PhotoStore.removeOrphans.
        guard let name = PhotoStore.save(img) else { return }
        file = name
    }
}
