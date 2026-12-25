import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Vision

// The iPhone's own code for a page as a picture and the words in one, for the engine's Python (python/phone_host/eyes.py), which
// finds these by their names. It asks for one page or picture at a time; only eyes_stop is called beside another. What they give
// out is for eyes_free; below nothing, it's an error: -ENOMEM, or -EINVAL for whatever can't be read.

private let most = 60_000_000  // pixels, as in eyes.py. A picture of more isn't decoded
private let enough = 15_000_000  // to read words in: a quarter of the most
private let longest = 4096  // the longest side of a page's picture, as in eyes.py
private let mostHeld: Int64 = 200_000_000  // bytes of a picture that's held whole, as in eyes.py
private let side = 65_535  // of a picture that's opened, as in eyes.py

// The kinds of file, by their number in eyes.py's KINDS, as ImageIO calls them. It knows many more, a camera's raw files among
// them, and none of those is opened, whatever a file says of itself. A JPEG with more pictures after its first, as many phones
// save a photo, may have a name of its own: only the first is opened, which is the one eyes.py looked at
private let kinds = [
  ["com.adobe.pdf"], ["public.jpeg", "public.mpo-image"], ["public.png"], ["com.compuserve.gif"], ["public.tiff"],
  ["org.webmproject.webp"], ["com.microsoft.bmp"],
]
private let pdf: Int32 = 0  // and for eyes_words: pixels, with nothing around them
private let photos = ["public.heic", "public.heif"]  // Apple's own format, which only applesPhoto opens
private let inPages = ["public.jpeg-2000"]  // a scan in a PDF can be of this kind, and PDFKit may have ImageIO decode it

/// From iOS 17.2 ImageIO can be told, once and for the whole app, to decode no other kinds, whoever asks and whatever a file says of
/// itself. Before anything opens a picture.
func openOnlyThese() {
  guard #available(iOS 17.2, *) else { return }
  let status = CGImageSourceSetAllowableTypes((kinds.flatMap { $0 } + photos + inPages) as CFArray)
  if status != noErr { NSLog("sanguity: the kinds of pictures couldn't be set: %d", status) }
}

/// The photo in Apple's own format in a file; nil for a file that's anything else inside, whatever its name, or that has too many
/// pixels. Nothing of it is decoded yet.
func applesPhoto(in file: URL) -> CGImageSource? {
  // By its bytes alone, as a file's ending could count for ImageIO too
  guard let data = try? Data(contentsOf: file, options: .mappedIfSafe),
    let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
    looked(at: source, 0, photos) != nil
  else { return nil }
  return source
}

/// Page `number`, from 0, of the PDF or picture in `data` as a PNG `width` pixels wide: less where the picture itself has less,
/// or its page is very long. kind: which of `kinds` it has to be. wide, high: what eyes.py found a picture to be, which it has to
/// be here too, or 0 if it didn't look. room: how many bytes of one may be held.
@_cdecl("eyes_page")
public func eyesPage(
  _ data: UnsafeRawPointer?, _ size: Int64, _ kind: Int32, _ number: Int32, _ width: Int32, _ wide: Int32, _ high: Int32,
  _ room: Int64, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> Int64 {
  give(out) {
    let file = try held(data, size)
    if kind == pdf { return try png(page(of: file, Int(number), Int(width))) }
    let source = try opened(file, Int(number), kind, Int(wide), Int(high), room)
    return try png(photo(in: source, Int(number), Int(width)))
  }
}

/// The words in a JPEG or a PNG, or, with kind 0, in `width` x `height` bytes, one for each pixel; as UTF-8. turn: how far it has
/// to be turned clockwise to stand upright. What a camera noted of that in the picture doesn't count. number: for eyes_stop.
@_cdecl("eyes_words")
public func eyesWords(
  _ data: UnsafeRawPointer?, _ size: Int64, _ kind: Int32, _ width: Int32, _ height: Int32, _ turn: Int32,
  _ number: Int32, _ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
) -> Int64 {
  // One that was stopped before this one began has ended, or never will begin (_one_by_one): so there are never many
  reading.withLock { stopped.formIntersection([number]) }
  return give(out) {
    let file = try held(data, size)
    let ways: [Int32: CGImagePropertyOrientation] = [0: .up, 90: .right, 180: .down, 270: .left]
    guard let way = ways[turn] else { throw PhoneError() }
    let sheet = try kind == 0 ? pixels(file, Int(width), Int(height)) : stored(opened(file, 0, kind, Int(width), Int(height), .max))
    return try Data(words(in: sheet, way, number).utf8)
  }
}

/// Nobody waits for the words of eyes_words' `number` any more. It returns sooner for it, if they're being looked for.
@_cdecl("eyes_stop")
public func eyesStop(_ number: Int32) {
  let mine = reading.withLock { () -> VNRequest? in
    stopped.insert(number)
    return asked?.number == number ? asked?.request : nil
  }
  mine?.cancel()
}

private let reading = NSLock()  // for these two
private var asked: (number: Int32, request: VNRequest)?
private var stopped: Set<Int32> = []

@_cdecl("eyes_free")
public func eyesFree(_ made: UnsafeMutableRawPointer?) {
  free(made)
}

private func give(_ out: UnsafeMutablePointer<UnsafeMutableRawPointer?>?, _ make: () throws -> Data) -> Int64 {
  autoreleasepool { () -> Int64 in
    guard let out else { return -Int64(EINVAL) }
    let made: Data
    do { made = try make() } catch { return -Int64(error is NoRoom ? ENOMEM : EINVAL) }
    guard let copy = malloc(made.count + 1) else { return -Int64(ENOMEM) }
    made.copyBytes(to: copy.assumingMemoryBound(to: UInt8.self), count: made.count)
    out.pointee = copy
    return Int64(made.count)
  }
}

private struct NoRoom: Error {}

/// A copy of the bytes: Python takes back its own after the call, and PDFKit or ImageIO may keep these for longer.
private func held(_ data: UnsafeRawPointer?, _ size: Int64) throws -> Data {
  guard let data, size > 0 else { throw PhoneError() }
  return Data(bytes: data, count: Int(size))
}

/// White paper with something drawn on it.
private func sheet(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) throws -> CGImage {
  guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
    let paper = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
  else { throw PhoneError() }
  paper.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
  paper.fill(CGRect(x: 0, y: 0, width: width, height: height))
  paper.interpolationQuality = .high
  draw(paper)
  guard let made = paper.makeImage() else { throw PhoneError() }
  return made
}

private func png(_ picture: CGImage) throws -> Data {
  let made = NSMutableData()
  guard let to = CGImageDestinationCreateWithData(made, "public.png" as CFString, 1, nil) else { throw PhoneError() }
  CGImageDestinationAddImage(to, picture, nil)
  guard CGImageDestinationFinalize(to) else { throw PhoneError() }
  return made as Data
}

// ---- pages

private func page(of file: Data, _ number: Int, _ width: Int) throws -> CGImage {
  guard let pdf = PDFDocument(data: file), !pdf.isLocked, number < pdf.pageCount, let page = pdf.page(at: number) else {
    throw PhoneError()
  }
  let seen = page.bounds(for: .cropBox), lies = page.rotation % 180 != 0
  let wide = lies ? seen.height : seen.width, high = lies ? seen.width : seen.height
  guard wide.isFinite, high.isFinite, wide > 0, high > 0 else { throw PhoneError() }
  let scale = min(CGFloat(width) / wide, CGFloat(longest) / high)
  return try sheet(max(1, Int((wide * scale).rounded())), max(1, Int((high * scale).rounded()))) { paper in
    paper.scaleBy(x: scale, y: scale)
    page.draw(with: .cropBox, to: paper)  // turned as the page says, from the corner of what's seen of it
  }
}

/// A picture in a file: its width and height as it's stored, and whether it lies on its side.
private typealias Opened = (source: CGImageSource, width: Int, height: Int, lies: Bool)

/// What's said of the picture at `number`, with its sides, if the file is of one of these kinds and it isn't too large to decode. The
/// one place that decides that, before any decoder has its pixels.
private func looked(at source: CGImageSource, _ number: Int, _ kinds: [String]) -> (width: Int, height: Int, about: [CFString: Any])? {
  guard let type = CGImageSourceGetType(source), kinds.contains(type as String), number >= 0, number < CGImageSourceGetCount(source),
    let about = CGImageSourceCopyPropertiesAtIndex(source, number, nil) as? [CFString: Any],
    let width = about[kCGImagePropertyPixelWidth] as? Int, let height = about[kCGImagePropertyPixelHeight] as? Int,
    width > 0, height > 0, width <= side, height <= side, width * height <= most
  else { return nil }
  return (width, height, about)
}

/// The picture at `number` of a file, if it's of that kind and has those sides (0: they aren't known), and may be held whole.
private func opened(_ file: Data, _ number: Int, _ kind: Int32, _ wide: Int, _ high: Int, _ room: Int64) throws -> Opened {
  guard kind > 0, kind < kinds.count,
    let source = CGImageSourceCreateWithData(file as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
    let (width, height, about) = looked(at: source, number, kinds[Int(kind)]), wide == 0 || (wide == width && high == height)
  else { throw PhoneError() }
  if wide == 0 {  // else eyes.py knows what it takes
    let depth = min(max(about[kCGImagePropertyDepth] as? Int ?? 8, 8), 64)
    let held = Int64(width * height) * Int64(4 * ((depth + 7) / 8))
    guard held <= mostHeld else { throw PhoneError() }
    guard held <= room else { throw NoRoom() }  // now, but there may be later
  }
  return (source, width, height, (about[kCGImagePropertyOrientation] as? Int ?? 1) >= 5)
}

/// Decoded no larger than `side` at its longest, upright as it was taken or as it's stored.
private func decoded(_ source: CGImageSource, _ number: Int, _ side: Int, upright: Bool) throws -> CGImage {
  let how: [CFString: Any] = [
    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: upright,
    kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
  ]
  guard let picture = CGImageSourceCreateThumbnailAtIndex(source, number, how as CFDictionary) else { throw PhoneError() }
  return picture
}

private func photo(in picture: Opened, _ number: Int, _ width: Int) throws -> CGImage {
  let (source, w, h, lies) = picture
  let wide = Double(lies ? h : w), high = Double(lies ? w : h)
  let scale = min(1, Double(width) / wide, Double(longest) / high)
  let across = max(1, Int((wide * scale).rounded())), down = max(1, Int((high * scale).rounded()))
  let picture = try decoded(source, number, max(across, down), upright: true)
  return try sheet(across, down) { $0.draw(picture, in: CGRect(x: 0, y: 0, width: across, height: down)) }
}

// ---- words

/// How many times smaller a picture is read.
private func times(_ width: Int, _ height: Int) -> Int {
  var by = 1
  while (width / by) * (height / by) > enough { by *= 2 }
  return by
}

private func stored(_ picture: Opened) throws -> CGImage {
  let (source, w, h, _) = picture
  let by = times(w, h), across = max(1, w / by), down = max(1, h / by)
  let picture = try decoded(source, 0, max(across, down), upright: false)
  return try sheet(across, down) { $0.draw(picture, in: CGRect(x: 0, y: 0, width: across, height: down)) }
}

private func pixels(_ file: Data, _ width: Int, _ height: Int) throws -> CGImage {
  guard width > 0, height > 0, width * height <= most, file.count == width * height,
    let from = CGDataProvider(data: file as CFData),
    let picture = CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: from, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  else { throw PhoneError() }
  let by = times(width, height), across = max(1, width / by), down = max(1, height / by)
  return try sheet(across, down) { $0.draw(picture, in: CGRect(x: 0, y: 0, width: across, height: down)) }
}

private func words(in picture: CGImage, _ way: CGImagePropertyOrientation, _ number: Int32) throws -> String {
  let ask = VNRecognizeTextRequest()
  ask.recognitionLevel = .accurate
  ask.recognitionLanguages = languages((try? ask.supportedRecognitionLanguages()) ?? [])
  #if targetEnvironment(simulator)
    ask.usesCPUOnly = true  // a simulated iPhone hasn't the rest
  #endif
  let wanted = reading.withLock { () -> Bool in
    if stopped.contains(number) { return false }
    asked = (number, ask)
    return true
  }
  guard wanted else { throw PhoneError() }
  defer { reading.withLock { asked = nil } }
  do {
    try VNImageRequestHandler(cgImage: picture, orientation: way).perform([ask])
  } catch {
    let what = error as NSError  // where it comes from and its number, never its words
    NSLog("sanguity: words couldn't be looked for: %@ %ld", what.domain, what.code)
    throw error
  }
  return (ask.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
}

/// The phone's languages, as far as words are read in them, in their order; and English.
private func languages(_ known: [String]) -> [String] {
  var some: [String] = []
  for mine in Locale.preferredLanguages + ["en-US"] {
    let short = mine.split(separator: "-").first
    let one = known.first { mine.hasPrefix($0) } ?? known.first { $0.split(separator: "-").first == short }
    if let one, !some.contains(one) { some.append(one) }
  }
  return some.isEmpty ? ["en-US"] : some
}
