import SwiftUI
import UIKit
import UniformTypeIdentifiers

// UIKit is used intentionally: SwiftUI's type-filtered fileImporter can leave
// valid JSON documents unavailable on older iOS and certain file providers.
struct NativeFilePicker:UIViewControllerRepresentable {
    let multiple:Bool
    let onPick:([URL])->Void
    let onCancel:()->Void
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        // Accept files regardless of the provider's declared UTI. The caller
        // validates the actual file contents. A provider copy avoids depending
        // on an ephemeral security-scoped URL after dismissal.
        let vc=UIDocumentPickerViewController(forOpeningContentTypes:[.item],asCopy:true)
        vc.allowsMultipleSelection=multiple
        vc.delegate=context.coordinator
        return vc
    }
    func updateUIViewController(_ uiViewController:UIDocumentPickerViewController,context:Context) {}
    func makeCoordinator()->Coordinator {Coordinator(onPick:onPick,onCancel:onCancel)}
    final class Coordinator:NSObject,UIDocumentPickerDelegate {
        let onPick:([URL])->Void
        let onCancel:()->Void
        private var finished=false
        init(onPick:@escaping([URL])->Void,onCancel:@escaping()->Void){self.onPick=onPick;self.onCancel=onCancel}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){
            guard !finished else{return};finished=true
            if urls.isEmpty{onCancel()}else{onPick(urls)}
        }
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){
            guard !finished else{return};finished=true;onCancel()
        }
    }
}
