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
        func documentCameraViewController(_ controller:VNDocumentCameraViewController,didFinishWith scan:VNDocumentCameraScan){
            do {
                let page=CGRect(x:0,y:0,width:595,height:842)
                let renderer=UIGraphicsPDFRenderer(bounds:page)
                let url=FileManager.default.temporaryDirectory.appendingPathComponent("Scan-"+UUID().uuidString.prefix(8)+".pdf")
                try renderer.writePDF(to:url){ ctx in
                    for i in 0..<scan.pageCount {
                        let image=scan.imageOfPage(at:i)
                        let factor=min(1,1400/max(image.size.width,image.size.height))
                        let target=CGSize(width:image.size.width*factor,height:image.size.height*factor)
                        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
                        let scaled=UIGraphicsImageRenderer(size:target,format:format).image{_ in image.draw(in:CGRect(origin:.zero,size:target))}
                        let jpeg=scaled.jpegData(compressionQuality:0.65).flatMap{UIImage(data:$0)} ?? scaled
                        ctx.beginPage()
                        let fit=min((page.width-24)/jpeg.size.width,(page.height-24)/jpeg.size.height)
                        let w=jpeg.size.width*fit,h=jpeg.size.height*fit
                        jpeg.draw(in:CGRect(x:(page.width-w)/2,y:(page.height-h)/2,width:w,height:h))
                    }
                }
                completion(.success(url))
            } catch {completion(.failure(error))}
        }
    }
}
