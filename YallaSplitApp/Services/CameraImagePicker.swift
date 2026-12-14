#if canImport(UIKit)
import SwiftUI
import UIKit

/// SwiftUI wrapper around `UIImagePickerController` for live camera receipt capture,
/// 100% compliant with Swift 6 strict concurrency (`@MainActor` / `Sendable`) and optimized JPEG scaling for Gemini Vision.
struct CameraImagePicker: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onImagePicked: @MainActor @Sendable (UIImage, Data) -> Void

    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(sourceType) ? sourceType : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImagePicked: onImagePicked)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let onImagePicked: @MainActor @Sendable (UIImage, Data) -> Void

        init(onImagePicked: @MainActor @Sendable @escaping (UIImage, Data) -> Void) {
            self.onImagePicked = onImagePicked
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let pickedImage = info[.originalImage] as? UIImage
            let callback = self.onImagePicked
            Task { @MainActor in
                if let image = pickedImage,
                   let compressed = ImageCompressor.prepareReceiptJPEG(from: image) {
                    callback(image, compressed)
                }
                picker.dismiss(animated: true)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            Task { @MainActor in
                picker.dismiss(animated: true)
            }
        }
    }
}

enum ImageCompressor {
    /// Resizes giant 12MP–48MP iPhone photos to max 2048px longest edge with normalized orientation
    /// and 0.82 JPEG quality so Gemini reads tiny receipt digits fast (<1.2 MB upload).
    @MainActor
    static func prepareReceiptJPEG(from image: UIImage, maxDimension: CGFloat = 2048) -> Data? {
        let size = image.size
        guard size.width > 0 && size.height > 0 else {
            return image.jpegData(compressionQuality: 0.82)
        }

        let longest = max(size.width, size.height)
        let targetSize: CGSize
        if longest > maxDimension {
            let ratio = maxDimension / longest
            targetSize = CGSize(width: floor(size.width * ratio), height: floor(size.height * ratio))
        } else {
            targetSize = size
        }

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return normalized.jpegData(compressionQuality: 0.82)
    }
}
#endif
