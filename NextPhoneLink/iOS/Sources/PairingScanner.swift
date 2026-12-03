import SwiftUI
import VisionKit
import Vision
import AVFoundation

struct PairingScanner: View {
    let onCode:(String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage=""
    @State private var cameraAllowed=false
    var body: some View {
        NavigationStack {
            VStack(spacing:14) {
                if !errorMessage.isEmpty {Text(errorMessage).foregroundStyle(.secondary).padding()}
                if cameraAllowed && DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRScannerView(onCode:{code in
                        if onCode(code){dismiss();return true}
                        errorMessage="Not a valid Next Phone Link pairing code. Scan the QR shown by your Windows app."
                        return false
                    },onError:{message in errorMessage=message})
                    .clipShape(RoundedRectangle(cornerRadius:18)).padding(.horizontal)
                } else {
                    Image(systemName:"qrcode.viewfinder").font(.system(size:60)).foregroundStyle(.secondary)
                    Text("Camera scanning requires permission. Manual pairing is still available.").multilineTextAlignment(.center).padding()
                    Spacer()
                }
                Text("Scan the private pairing QR code shown on your own PC.").font(.footnote).foregroundStyle(.secondary).padding(.bottom)
            }
            .navigationTitle("Scan pairing QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.cancellationAction){Button("Cancel"){dismiss()}}}
            .task {
                guard DataScannerViewController.isSupported else{errorMessage="QR scanning is not supported on this device.";return}
                switch AVCaptureDevice.authorizationStatus(for:.video) {
                case .authorized: cameraAllowed=true
                case .notDetermined: cameraAllowed=await AVCaptureDevice.requestAccess(for:.video)
                default: errorMessage="Allow camera access in iPhone Settings."
                }
            }
        }
    }
}
struct QRScannerView:UIViewControllerRepresentable {
    let onCode:(String)->Bool
    let onError:(String)->Void
    func makeCoordinator()->Coordinator{Coordinator(parent:self)}
    func makeUIViewController(context:Context)->DataScannerViewController{
        let controller=DataScannerViewController(recognizedDataTypes:[.barcode(symbologies:[.qr])],qualityLevel:.balanced,recognizesMultipleItems:false,isHighFrameRateTrackingEnabled:false,isPinchToZoomEnabled:true,isGuidanceEnabled:true,isHighlightingEnabled:true)
        controller.delegate=context.coordinator
        // Start after the controller has been mounted in its sheet.
        DispatchQueue.main.async {
            do {try controller.startScanning()}catch{context.coordinator.parent.onError(error.localizedDescription)}
        }
        return controller
    }
    func updateUIViewController(_ uiViewController:DataScannerViewController,context:Context){context.coordinator.parent=self}
    static func dismantleUIViewController(_ controller:DataScannerViewController,coordinator:Coordinator){controller.stopScanning()}
    final class Coordinator:NSObject,DataScannerViewControllerDelegate {
        var parent:QRScannerView
        var accepted=false
        init(parent:QRScannerView){self.parent=parent}
        func dataScanner(_ dataScanner:DataScannerViewController,didAdd addedItems:[RecognizedItem],allItems:[RecognizedItem]){
            guard !accepted else{return}
            for item in addedItems {
                if case .barcode(let barcode)=item,let payload=barcode.payloadStringValue {
                    if parent.onCode(payload){accepted=true;dataScanner.stopScanning();return}
                }
            }
        }
        func dataScanner(_ dataScanner:DataScannerViewController,becameUnavailableWithError error:DataScannerViewController.ScanningUnavailable){parent.onError(error.localizedDescription)}
    }
}
