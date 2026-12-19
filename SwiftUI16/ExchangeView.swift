import SwiftUI
import Compression
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

enum ExchangeCodec {
    // The extra byte distinguishes oversized input from a full but valid layout.
    static func convert(_ data: Data, encode: Bool) throws -> Data {
        let limit = encode ? 1500 : 262145
        guard !data.isEmpty, data.count <= (encode ? 262144 : 1500) else { throw StorageFailure.invalid }
        var output = [UInt8](repeating: 0, count: limit)
        let n = data.withUnsafeBytes { source -> Int in
            guard let ptr = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return encode
                ? compression_encode_buffer(&output, limit, ptr, data.count, nil, COMPRESSION_ZLIB)
                : compression_decode_buffer(&output, limit, ptr, data.count, nil, COMPRESSION_ZLIB)
        }
        guard n > 0, n < limit else { throw StorageFailure.invalid }
        return Data(output.prefix(n))
    }

    static func scan(_ url: URL, prefix: String) throws -> Data {
        let scope = url.startAccessingSecurityScopedResource()
        defer { if scope { url.stopAccessingSecurityScopedResource() } }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 1800,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let scanner = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil),
              let feature = scanner.features(in: CIImage(cgImage: cg)).first as? CIQRCodeFeature,
              let string = feature.messageString, string.hasPrefix(prefix), string.utf8.count < 2100,
              let compressed = Data(base64Encoded: String(string.dropFirst(prefix.count))) else { throw StorageFailure.invalid }
        return try convert(compressed, encode: false)
    }
}

struct ExchangeView: View {
    let kind: String
    let content: Data
    let receive: (Data) throws -> Void
    @Environment(\.dismiss) var dismiss
    @State private var image: UIImage?
    @State private var message = ""
    @State private var picking = false
    @State private var pending: Data?
    private var prefix: String { "OX1:" + kind + ":" }

    var body: some View {
        HStack {
            if let image {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().padding(15).background(Color.white)
            }
            ScrollView {
                VStack(spacing: 14) {
                    Text("ObsidianX · " + kind).bold()
                    if let image {
                        ShareLink(item: Image(uiImage: image), preview: SharePreview("ObsidianX", image: Image(uiImage: image))) {
                            Label(oxText("Share"), systemImage: "square.and.arrow.up")
                        }
                    }
                    Button(oxText("Read QR from file")) { picking = true }
                    if let pending {
                        Text(String(decoding: pending.prefix(400), as: UTF8.self)).font(.caption2).lineLimit(6)
                        Button(oxText("Accept data")) {
                            do { try receive(pending); dismiss() }
                            catch { message = oxText("Data failed validation") }
                        }
                    }
                    Text(message).font(.caption)
                    Button(oxText("Close")) { dismiss() }
                }
            }.frame(maxWidth: .infinity)
        }.padding().buttonStyle(.bordered)
        .onAppear {
            let filter = CIFilter.qrCodeGenerator()
            guard let bytes = try? ExchangeCodec.convert(content, encode: true) else {
                message = oxText("Too much data for QR. Use JSON."); return
            }
            filter.message = Data((prefix + bytes.base64EncodedString()).utf8)
            filter.correctionLevel = "M"
            guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
                  let cg = CIContext().createCGImage(output, from: output.extent.insetBy(dx: -24, dy: -24))
            else { message = oxText("Could not generate QR"); return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            image = UIGraphicsImageRenderer(size: CGSize(width: CGFloat(cg.width), height: CGFloat(cg.height)), format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: CGSize(width: CGFloat(cg.width), height: CGFloat(cg.height))))
                UIImage(cgImage: cg).draw(at: .zero)
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            pending = nil
            guard case .success(let url) = result else { return }
            let marker = prefix
            Task { @MainActor in
                do {
                    pending = try await Task.detached { try ExchangeCodec.scan(url, prefix: marker) }.value
                    message = ""
                } catch { message = oxText("Choose an ObsidianX QR of this type") }
            }
        }
    }
}
