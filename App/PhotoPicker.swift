import ImageIO
import PhotosUI
import UniformTypeIdentifiers

/// 写真を1枚選んでもらい、どの形式でもJPEGにして返す。渡すのは選ばれた1枚だけで、保存も送信もしない
@MainActor final class PhotoPicker: NSObject, PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private var done: CheckedContinuation<Data?, Error>?
    private weak var host: UIViewController?
    struct Broken: LocalizedError { let errorDescription: String? }

    /// 選ばずに閉じたら nil
    func pick(on vc: UIViewController) async throws -> Data? {
        guard done == nil, vc.presentedViewController == nil else { return nil }
        host = vc
        return try await withCheckedThrowingContinuation { c in
            done = c
            let a = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            a.addAction(UIAlertAction(title: "写真ライブラリ", style: .default) { _ in
                var o = PHPickerConfiguration(); o.filter = .images; o.preferredAssetRepresentationMode = .current
                let p = PHPickerViewController(configuration: o); p.delegate = self; self.show(p)
            })
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                a.addAction(UIAlertAction(title: "写真を撮る", style: .default) { _ in
                    let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = self; p.modalPresentationStyle = .fullScreen; self.show(p)
                })
            }
            a.addAction(UIAlertAction(title: "ファイルを選択", style: .default) { _ in
                let p = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true); p.delegate = self; self.show(p)
            })
            a.addAction(UIAlertAction(title: "キャンセル", style: .cancel) { _ in self.finish(.success(nil)) })
            Pad.center(a, on: vc.view); vc.present(a, animated: true)
        }
    }
    private func show(_ p: UIViewController) { p.presentationController?.delegate = self; host?.present(p, animated: true) }
    private func finish(_ r: Result<Data?, Error>) { done?.resume(with: r); done = nil }
    func presentationControllerDidDismiss(_ p: UIPresentationController) { finish(.success(nil)) }

    func picker(_ p: PHPickerViewController, didFinishPicking r: [PHPickerResult]) {
        p.dismiss(animated: true)
        guard let item = r.first?.itemProvider else { return finish(.success(nil)) }
        // 元の写真を優先し、だめならiPhoneに画像として開いてもらう。iCloudだけにある写真は、ここで取り寄せられる
        item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, e in
            if let j = d.flatMap(Self.jpeg) { Task { @MainActor in self.finish(.success(j)) }; return }
            item.loadObject(ofClass: UIImage.self) { o, e2 in
                let j = (o as? UIImage).flatMap { $0.jpegData(compressionQuality: 0.92) }.flatMap(Self.jpeg)
                let why = "形式 \(item.registeredTypeIdentifiers.joined(separator: ","))、大きさ \(d?.count ?? 0)、\((e ?? e2)?.localizedDescription ?? "理由なし")"
                Task { @MainActor in self.finish(j.map { .success($0) } ?? .failure(Broken(errorDescription: why))) }
            }
        }
    }
    func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) {
        p.dismiss(animated: true)
        let j = (i[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95).flatMap(Self.jpeg)
        finish(j.map { .success($0) } ?? .failure(Broken(errorDescription: "撮った写真を開けません")))
    }
    func imagePickerControllerDidCancel(_ p: UIImagePickerController) { p.dismiss(animated: true); finish(.success(nil)) }
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt u: [URL]) {
        let j = u.first.flatMap { try? Data(contentsOf: $0) }.flatMap(Self.jpeg)
        finish(j.map { .success($0) } ?? .failure(Broken(errorDescription: "このファイルは画像として開けません")))
    }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { finish(.success(nil)) }

    /// 向きを直し、長い辺を最大4096にしてJPEGへ。撮影場所などの情報は付けない
    nonisolated static func jpeg(_ d: Data) -> Data? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil),
              let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let w = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(w, i, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(w) ? out as Data : nil
    }
}
