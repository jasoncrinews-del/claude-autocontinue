import Foundation
import CoreGraphics
import Vision
import ImageIO

struct WindowMatch {
    let id: CGWindowID
    let owner: String
    let name: String
}

func findWindow(ownerContains: String) -> WindowMatch? {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
        return nil
    }

    let loweredTarget = ownerContains.lowercased()

    for info in infoList {
        let owner = (info[kCGWindowOwnerName as String] as? String) ?? ""
        let name = (info[kCGWindowName as String] as? String) ?? ""
        guard owner.lowercased().contains(loweredTarget) else { continue }

        let layer = (info[kCGWindowLayer as String] as? Int) ?? 0
        let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1
        if layer != 0 || alpha == 0 { continue }

        guard
            let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: boundsDict),
            bounds.width > 200,
            bounds.height > 150,
            let idNumber = info[kCGWindowNumber as String] as? NSNumber
        else {
            continue
        }

        return WindowMatch(id: CGWindowID(idNumber.uint32Value), owner: owner, name: name)
    }

    return nil
}

func recognizeText(from imageURL: URL) throws -> String {
    guard
        let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw NSError(domain: "window-ocr", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not open image"])
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = ["en-US", "zh-Hans"]

    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try handler.perform([request])

    let observations = request.results ?? []
    return observations
        .compactMap { $0.topCandidates(1).first?.string }
        .joined(separator: "\n")
}

func printUsageAndExit() -> Never {
    fputs("Usage: window-ocr --find-window <app-name> | --ocr-file <image-path>\n", stderr)
    exit(64)
}

let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 2 else {
    printUsageAndExit()
}

switch args[0] {
case "--find-window":
    let appName = args[1]
    guard let match = findWindow(ownerContains: appName) else {
        fputs("ERROR=no_window_found\n", stderr)
        exit(2)
    }
    print("WINDOW_ID=\(match.id)")
    print("WINDOW_OWNER=\(match.owner)")
    print("WINDOW_NAME=\(match.name)")

case "--ocr-file":
    let fileURL = URL(fileURLWithPath: args[1])
    do {
        print(try recognizeText(from: fileURL))
    } catch {
        fputs("ERROR=ocr_failed: \(error.localizedDescription)\n", stderr)
        exit(3)
    }

default:
    printUsageAndExit()
}
