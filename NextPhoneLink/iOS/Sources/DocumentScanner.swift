import SwiftUI
import VisionKit
import UIKit
struct DocumentScanner: UIViewControllerRepresentable {
    var completion:(Result<URL,Error>?) -> Void
    func makeCoordinator()->Coordinator {Coordinator(completion:completion)}
    func makeUIViewController(context:Context)->VNDocumentCameraViewController {let c=VNDocumentCameraViewController();c.delegate=context.coordinator;return c}
    func updateUIViewController(_ uiViewController:VNDocumentCameraViewController,context:Context){}
    final class Coordinator:NSObject,VNDocumentCameraViewControllerDelegate {
        let completion:(Result<URL,Error>?) -> Void
        init(completion:@escaping(Result<URL,Error>?) -> Void){self.completion=completion}
        func documentCameraViewControllerDidCancel(_ controller:VNDocumentCameraViewController){completion(nil)}
        func documentCameraViewController(_ controller:VNDocumentCameraViewController,didFailWithError error:Error){completion(.failure(error))}
        // Retain the detail in VisionKit's corrected image. PDF geometry is in points;
        // source resolution is measured in pixels, not UIImage logical points.
        private static let maxScanPixels: CGFloat = 4000
        private static let transferLimit: Int64 = 25 * 1024 * 1024
        private static func exportImage(_ image: UIImage) -> UIImage {
            let width = image.size.width * image.scale
            let height = image.size.height * image.scale
            let longest = max(width, height)
            // No resampling or extra JPEG round trip for images within the limit.
            guard longest > maxScanPixels else { return image }
            let factor = maxScanPixels / longest
            let target = CGSize(width: max(1, (width * factor).rounded()),
                                height: max(1, (height * factor).rounded()))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            format.preferredRange = .standard
            return UIGraphicsImageRenderer(size: target, format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: target))
                context.cgContext.interpolationQuality = .high
                image.draw(in: CGRect(origin: .zero, size: target))
            }
        }
        func documentCameraViewController(_ controller:VNDocumentCameraViewController,didFinishWith scan:VNDocumentCameraScan){
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Scan-"+UUID().uuidString.prefix(8)+".pdf")
            do {
                let page = CGRect(x:0,y:0,width:595,height:842)
                let renderer = UIGraphicsPDFRenderer(bounds:page)
                try renderer.writePDF(to:url){ ctx in
                    for i in 0..<scan.pageCount {
                        autoreleasepool {
                            let image = Self.exportImage(scan.imageOfPage(at:i))
                            ctx.beginPage()
                            UIColor.white.setFill()
                            ctx.cgContext.fill(page)
                            let fit = min((page.width-24)/image.size.width,(page.height-24)/image.size.height)
                            let w = image.size.width*fit, h = image.size.height*fit
                            ctx.cgContext.interpolationQuality = .high
                            image.draw(in:CGRect(x:(page.width-w)/2,y:(page.height-h)/2,width:w,height:h))
                        }
                    }
                }
                let bytes = Int64(try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
                guard bytes > 0, bytes <= Self.transferLimit else {
                    throw NSError(domain:"NextPhoneLink.Scanner", code:1,
                        userInfo:[NSLocalizedDescriptionKey:"High-quality scan exceeds the 25 MB transfer limit. Scan fewer pages at a time to preserve document quality."])
                }
                completion(.success(url))
            } catch {
                try? FileManager.default.removeItem(at:url)
                completion(.failure(error))
            }
        }
    }
}
