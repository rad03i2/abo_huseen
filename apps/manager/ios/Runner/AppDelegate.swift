import Flutter
import UIKit
import PDFKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    let root = window!.rootViewController as! FlutterViewController
    let channel = FlutterMethodChannel(name: "iq.sijil/share", binaryMessenger: root.binaryMessenger)
    channel.setMethodCallHandler { [weak root] call, result in
      if call.method == "page" {
        guard let args = call.arguments as? [String: Any],
              let bytes = args["data"] as? FlutterStandardTypedData,
              let index = args["index"] as? Int,
              let doc = PDFDocument(data: bytes.data),
              let page = doc.page(at: index),
              let image = page.thumbnail(of: CGSize(width: 1000, height: 1415), for: .mediaBox).pngData()
        else { result(FlutterError(code: "preview", message: nil, details: nil)); return }
        result(["image": FlutterStandardTypedData(bytes: image), "count": doc.pageCount])
      } else if call.method == "clear" { result(nil) }
      else {
        let item: Any
        if let bytes = call.arguments as? FlutterStandardTypedData { item = bytes.data }
        else { item = call.arguments as? String ?? "" }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = root?.view
        root?.present(sheet, animated: true)
        result(nil)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: options)
  }
}
