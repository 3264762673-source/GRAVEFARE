import AppKit
import CoreImage
import Foundation

// Create and read back a local QR image. Do not send the LAN address to a service.
enum QRError: Error {
    case invalidArguments, generationFailed, encodingFailed, verificationFailed
}

guard CommandLine.arguments.count == 3 else { throw QRError.invalidArguments }
let address = CommandLine.arguments[1]
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
guard let generator = CIFilter(name: "CIQRCodeGenerator") else { throw QRError.generationFailed }
generator.setValue(Data(address.utf8), forKey: "inputMessage")
generator.setValue("M", forKey: "inputCorrectionLevel")
guard let symbol = generator.outputImage else { throw QRError.generationFailed }

let quietZone = symbol.extent.insetBy(dx: -4, dy: -4)
let paper = CIImage(color: .white).cropped(to: quietZone)
let qr = symbol.composited(over: paper).transformed(by: CGAffineTransform(scaleX: 12, y: 12))
let context = CIContext(options: [.useSoftwareRenderer: true])
guard let image = context.createCGImage(qr, from: qr.extent),
      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
      let check = CIImage(data: png) else { throw QRError.encodingFailed }
guard let reader = CIDetector(ofType: CIDetectorTypeQRCode, context: context,
                              options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]),
      let result = reader.features(in: check).first as? CIQRCodeFeature,
      result.messageString == address else { throw QRError.verificationFailed }

try png.write(to: destination, options: .atomic)
print("Verified QR", destination.path)
