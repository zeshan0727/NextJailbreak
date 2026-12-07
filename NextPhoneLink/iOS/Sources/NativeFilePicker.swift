import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NativeFilePicker: UIViewControllerRepresentable {
    let onPick: ([URL])->Void
    let onCancel: ()->Void
    func makeCoordinator()->Coordinator {Coordinator(parent:self)}
    func makeUIViewController(context:Context)->UIDocumentPickerViewController {
        let picker=UIDocumentPickerViewController(forOpeningContentTypes:[.item],asCopy:true)
        picker.allowsMultipleSelection=true
        picker.delegate=context.coordinator
        return picker
    }
    func updateUIViewController(_ controller:UIDocumentPickerViewController,context:Context){}
    final class Coordinator:NSObject,UIDocumentPickerDelegate {
        var parent:NativeFilePicker
        init(parent:NativeFilePicker){self.parent=parent}
        func documentPicker(_ controller:UIDocumentPickerViewController,didPickDocumentsAt urls:[URL]){parent.onPick(urls)}
        func documentPickerWasCancelled(_ controller:UIDocumentPickerViewController){parent.onCancel()}
    }
}
