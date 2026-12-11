import ExpoModulesCore
import UIKit
import CoreImage

public final class NexusLyricsModule: Module {
  public func definition() -> ModuleDefinition {
    Name("NexusLyrics")
    Function("canDrawFloatingLyrics") { false }
    AsyncFunction("requestFloatingLyricsPermission") { false }
    AsyncFunction("updateFloatingLyric") { (_: String?, _: Bool, _: Bool) in }
    View(NexusLyricLineView.self) {
      Prop("configuration") { (view: NexusLyricLineView, json: String) in view.configure(json) }
    }
  }
}

private final class LyricClockTarget: NSObject {
  weak var view: NexusLyricLineView?
  @objc func tick() { view?.tick() }
}

// Original TextKit renderer: only this visible line redraws, never a React list.
final class NexusLyricLineView: ExpoView {
  private enum RubyPosition { case before, after }
  private let storage = NSTextStorage()
  private let manager = NSLayoutManager()
  private let container = NSTextContainer(size: .zero)
  private let clockTarget = LyricClockTarget()
  private var clock: CADisplayLink?
  private var words: [(range: NSRange, start: Double, end: Double)] = []
  private var rubyAnnotations: [(range: NSRange, text: String, position: RubyPosition, alignment: LyricRubyAlignment)] = []
  private var styledRanges: [(range: NSRange, style: LyricInlineStyle)] = []
  private var untimedRanges: [NSRange] = []
  private var sparseCues: [LyricCueRange]?
  private var position = 0.0, anchor = 0.0, rate = 1.0, playing = false
  private var maxWordEnd = 0.0
  private var appResigning = false
  private var signature = "", color = UIColor.white
  private var observers: [NSObjectProtocol] = []
  private var blur = 0.0, emphasis = true, embolden = 0.0
  private var stageStyle = "classic"
  private var blurred: UIImage?
  private var blurredSize = CGSize.zero
  private var rubyInset = CGFloat.zero
  private var rubyAfterInset = CGFloat.zero
  private var rubyLineSpacing = CGFloat.zero
  private var textFont = UIFont.systemFont(ofSize: 24, weight: .semibold)
  private var usesCustomFont = false
  private static let imageContext = CIContext(options: [.cacheIntermediates: false])
  private static func color(_ raw: String) -> UIColor {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if text.hasPrefix("rgb(") || text.hasPrefix("rgba("),
       let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"), open < close {
      let parts = text[text.index(after: open)..<close].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
      if parts.count >= 3, let r = Double(parts[0]), let g = Double(parts[1]), let b = Double(parts[2]) {
        let a = parts.count > 3 ? Double(parts[3]) ?? 1 : 1
        return UIColor(red: CGFloat(min(255, max(0, r)) / 255), green: CGFloat(min(255, max(0, g)) / 255), blue: CGFloat(min(255, max(0, b)) / 255), alpha: CGFloat(min(1, max(0, a))))
      }
    }
    let hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
    guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return .white }
    return UIColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
  }

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    isOpaque = false; backgroundColor = .clear; isUserInteractionEnabled = false
    storage.addLayoutManager(manager); manager.addTextContainer(container)
    container.lineFragmentPadding = 0
    clockTarget.view = self
    for name in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, UIAccessibility.reduceTransparencyStatusDidChangeNotification] {
      observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
        guard let self else { return }
        if note.name == UIApplication.willResignActiveNotification || note.name == UIApplication.didEnterBackgroundNotification {
          self.appResigning = true
        } else if note.name == UIApplication.didBecomeActiveNotification {
          self.appResigning = false
        }
        if note.name == UIAccessibility.reduceTransparencyStatusDidChangeNotification { self.blurred = nil }
        self.updateClock()
        if !self.appResigning { self.setNeedsDisplay() }
      })
    }
  }
  deinit { clock?.invalidate(); for observer in observers { NotificationCenter.default.removeObserver(observer) } }
  override func didMoveToWindow() { super.didMoveToWindow(); updateClock() }
  override func layoutSubviews() {
    super.layoutSubviews()
    if container.size != bounds.size {
      blurred = nil; container.size = bounds.size
      if sparseCues != nil { updateSparseRanges(); updateClock() }
    }
    setNeedsDisplay()
  }
  private func updateSparseRanges() {
    guard let cues = sparseCues else { return }
    words.removeAll(keepingCapacity: true); untimedRanges.removeAll(keepingCapacity: true)
    if container.size.width > 0 && container.size.height > 0 { manager.ensureLayout(for: container) }
    // Recheck after reflow: a font can join cue and untimed characters into
    // one glyph. Never animate an unsupplied neighbour through that glyph.
    let exactGlyphs = cues.allSatisfy { cue in
      var actual = NSRange()
      _ = manager.glyphRange(forCharacterRange: cue.range, actualCharacterRange: &actual)
      return NSEqualRanges(actual, cue.range)
    }
    if exactGlyphs {
      words = cues.map { (range: $0.range, start: $0.start, end: $0.end) }
      untimedRanges = LyricCueRanges.untimed(text: storage.string, cues: cues)
    }
    maxWordEnd = words.map { $0.end }.max() ?? 0
  }
  func configure(_ json: String) {
    guard json.utf8.count < LyricCueRanges.configurationByteLimit, let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
          let text = object["text"] as? String, text.utf16.count <= 20000 else { return }
    position = (object["position"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0
    let requestedRate = (object["rate"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 1.0
    rate = min(3.0, max(0.5, requestedRate))
    anchor = CACurrentMediaTime(); playing = object["playing"] as? Bool == true
    let size = min(100, max(10, object["size"] as? Double ?? 24))
    let center = object["center"] as? Bool == true
    let height = min(2, max(1.1, (object["lineHeight"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 1.35))
    // Compact previews reserve one row; full lyric pages keep wrapping.
    let maxLines = (object["maxLines"] as? Int).map { min(10, max(0, $0)) } ?? 0
    let radius = min(4, max(0, (object["blur"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0))
    rubyInset = min(36, max(0, (object["rubyInset"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0))
    rubyAfterInset = min(36, max(0, (object["rubyAfterInset"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0))
    rubyLineSpacing = min(72, max(0, (object["rubyLineSpacing"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0))
    emphasis = object["emphasis"] as? Bool != false
    let hex = object["color"] as? String ?? "#FFFFFF"
    let fontURI = object["fontURI"] as? String ?? ""
    let requestedWeight = object["weight"] as? String ?? "600"
    let weight = ["500", "600", "700", "800", "900"].contains(requestedWeight) ? requestedWeight : "600"
    embolden = min(0.4, max(0, (object["embolden"] as? Double).flatMap { $0.isFinite ? $0 : nil } ?? 0))
    let requestedStyle = object["stageStyle"] as? String ?? "classic"
    let nextStyle = ["classic", "neon", "cyberpunk", "aurora"].contains(requestedStyle) ? requestedStyle : "classic"
    let rawWords = object["words"] as? [[String: Any]] ?? []
    let rawCues = object["timedCues"] as? [[String: Any]] ?? []
    // Dictionary order must not rebuild glyph layout on a clock-only update.
    let timingData = (try? JSONSerialization.data(withJSONObject: [rawWords, rawCues], options: [.sortedKeys])) ?? Data()
    let layoutKey = "\(nextStyle)|\(text)|\(size)|\(center)|\(hex)|\(fontURI)|\(weight)|\(height)|\(maxLines)|\(radius)|\(embolden)|\(rubyInset)|\(rubyAfterInset)|\(rubyLineSpacing)|\(timingData.base64EncodedString())"
    if signature != layoutKey {
      signature = layoutKey; stageStyle = nextStyle; blur = radius; blurred = nil
      container.maximumNumberOfLines = maxLines
      container.lineBreakMode = maxLines > 0 ? .byTruncatingTail : .byWordWrapping
      color = Self.color(hex)
      var font = UIFont.systemFont(ofSize: size, weight: weight == "900" ? .black : weight == "800" ? .heavy : weight == "700" ? .bold : weight == "600" ? .semibold : .medium)
      usesCustomFont = false
      if let url = URL(string: fontURI), url.isFileURL,
         url.standardizedFileURL.path.hasPrefix(NSHomeDirectory() + "/Documents/lyric-fonts/"),
         let provider = CGDataProvider(url: url as CFURL), let cgFont = CGFont(provider), let name = cgFont.postScriptName,
         let custom = UIFont(name: name as String, size: size) { font = custom; usesCustomFont = true }
      textFont = font
      let paragraph = NSMutableParagraphStyle(); paragraph.alignment = center ? .center : .left
      paragraph.minimumLineHeight = ceil(size * height); paragraph.maximumLineHeight = ceil(size * height)
      paragraph.lineSpacing = rubyLineSpacing
      var nextWords: [(range: NSRange, start: Double, end: Double)] = []
      var nextRuby: [(range: NSRange, text: String, position: RubyPosition, alignment: LyricRubyAlignment)] = []
      var nextStyles: [(range: NSRange, style: LyricInlineStyle)] = []
      var nextSparseCues: [LyricCueRange]?
      var wordsValid = rawWords.count <= 2000
      var offset = 0
      if wordsValid {
        for word in rawWords {
          guard let part = word["text"] as? String, let start = word["startMs"] as? Double, let end = word["endMs"] as? Double,
                start.isFinite, end.isFinite, start >= 0, end >= start, end <= 86400000 else {
            wordsValid = false
            break
          }
          let range = NSRange(location: offset, length: part.utf16.count)
          nextWords.append((range, start, end))
          let alignment = LyricRubyAlignment(raw: word["rubyAlign"] as? String)
          if let ruby = Self.validRuby(word["ruby"]) { nextRuby.append((range, ruby, .before, alignment)) }
          if let ruby = Self.validRuby(word["rubyAfter"]) { nextRuby.append((range, ruby, .after, alignment)) }
          if let style = LyricInlineStyle.decode(word["style"]) { nextStyles.append((range, style)) }
          offset += part.utf16.count
        }
      }
      if offset != text.utf16.count || rawWords.compactMap({ $0["text"] as? String }).joined() != text {
        wordsValid = false
      }
      if !wordsValid {
        nextWords.removeAll()
        nextRuby.removeAll()
        nextStyles.removeAll()
      }
      if nextWords.isEmpty {
        nextSparseCues = LyricCueRanges.decode(text: text, cues: rawCues)
      }
      let protectedRanges = nextRuby
        .filter { item in
          guard item.alignment == .withBase else { return true }
          let base = (text as NSString).substring(with: item.range)
          return LyricRubyLayout.graphemes(base).count != LyricRubyLayout.graphemes(item.text).count
        }
        .map(\.range)
      let protected = LyricRubyLayout.protect(
        text: text,
        ranges: protectedRanges
      )
      storage.setAttributedString(NSAttributedString(
        string: protected.text,
        attributes: [.font: font, .paragraphStyle: paragraph, .foregroundColor: color]
      ))
      if stageStyle == "aurora" {
        // Original stable spectrum across composed characters. Layout and real
        // word ranges remain unchanged; no inferred per-character timestamps.
        let palette: [UIColor] = [.init(red: 0.55, green: 0.9, blue: 1, alpha: 1), .init(red: 0.8, green: 0.65, blue: 1, alpha: 1), .init(red: 1, green: 0.65, blue: 0.84, alpha: 1), .init(red: 1, green: 0.85, blue: 0.55, alpha: 1), .init(red: 0.6, green: 1, blue: 0.75, alpha: 1)]
        var index = 0
        protected.text.enumerateSubstrings(in: protected.text.startIndex..<protected.text.endIndex, options: .byComposedCharacterSequences) { value, range, _, _ in
          let colorIndex = value == LyricRubyLayout.wordJoiner ? max(0, index - 1) : index
          self.storage.addAttribute(.foregroundColor, value: palette[colorIndex % palette.count], range: NSRange(range, in: protected.text))
          if value != LyricRubyLayout.wordJoiner { index += 1 }
        }
      }
      let mappedStyles = nextStyles.compactMap { item in
        protected.range(item.range).map { (range: $0, style: item.style) }
      }
      styledRanges = mappedStyles.count == nextStyles.count ? mappedStyles : []
      for item in styledRanges {
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = styledFont(item.style) { attributes[.font] = font }
        if let value = item.style.color { attributes[.foregroundColor] = Self.color(value) }
        if !attributes.isEmpty { storage.addAttributes(attributes, range: item.range) }
      }
      words = nextWords.compactMap { item in
        protected.range(item.range).map {
          (range: $0, start: item.start, end: item.end)
        }
      }
      if words.count != nextWords.count {
        words.removeAll()
        rubyAnnotations.removeAll()
        styledRanges.removeAll()
      } else {
        rubyAnnotations = nextRuby.compactMap { item in
          protected.range(item.range).map {
            (range: $0, text: item.text, position: item.position, alignment: item.alignment)
          }
        }
        if rubyAnnotations.count != nextRuby.count {
          words.removeAll()
          rubyAnnotations.removeAll()
          styledRanges.removeAll()
        }
      }
      untimedRanges.removeAll(keepingCapacity: true)
      sparseCues = nextSparseCues
      if sparseCues != nil { updateSparseRanges() }
      maxWordEnd = words.map { $0.end }.max() ?? 0
      updateClock(); setNeedsDisplay()
      return
    }
    updateClock()
    if !words.isEmpty { setNeedsDisplay() }
  }
  private func styledFont(_ style: LyricInlineStyle) -> UIFont? {
    guard style.fontStyle != nil || style.fontWeight != nil else { return nil }
    let base: UIFont
    if !usesCustomFont, let weight = style.fontWeight {
      base = UIFont.systemFont(ofSize: textFont.pointSize, weight: weight == .bold ? .bold : .regular)
    } else {
      base = textFont
    }
    var traits = base.fontDescriptor.symbolicTraits
    if style.fontWeight != nil {
      if style.fontWeight == .bold { traits.insert(.traitBold) } else { traits.remove(.traitBold) }
    }
    var descriptor = base.fontDescriptor.withSymbolicTraits(traits) ?? base.fontDescriptor
    // CJK and uploaded lyric fonts commonly ship no italic face. A descriptor
    // matrix gives a deterministic oblique while the reported glyph advance
    // stays close to the selected family.
    if style.fontStyle == .italic || style.fontStyle == .oblique {
      let slant: CGFloat = style.fontStyle == .oblique ? 0.2 : 0.24
      descriptor = descriptor.addingAttributes([
        .matrix: NSValue(cgAffineTransform: CGAffineTransform(a: 1, b: 0, c: slant, d: 1, tx: 0, ty: 0)),
      ])
    }
    return UIFont(descriptor: descriptor, size: base.pointSize)
  }
  private static func color(_ value: LyricInlineStyle.Color) -> UIColor {
    UIColor(
      red: CGFloat(value.red),
      green: CGFloat(value.green),
      blue: CGFloat(value.blue),
      alpha: CGFloat(value.alpha)
    )
  }
  fileprivate func tick() {
    if position + (CACurrentMediaTime() - anchor) * 1000 * rate >= maxWordEnd { position = maxWordEnd; anchor = CACurrentMediaTime(); clock?.invalidate(); clock = nil }
    setNeedsDisplay()
  }
  private func updateClock() {
    let active = playing && position < maxWordEnd && !words.isEmpty && window != nil && !appResigning && UIApplication.shared.applicationState == .active && !UIAccessibility.isReduceMotionEnabled
    if active && clock == nil {
      let link = CADisplayLink(target: clockTarget, selector: #selector(LyricClockTarget.tick))
      link.preferredFramesPerSecond = 30; link.add(to: .main, forMode: .common); clock = link
    } else if !active { clock?.invalidate(); clock = nil }
  }
  private func drawInk(_ glyphs: NSRange, in context: CGContext) {
    context.saveGState()
    if !UIAccessibility.isReduceTransparencyEnabled {
      if stageStyle == "neon" {
        context.setShadow(offset: .zero, blur: 8, color: UIColor.cyan.withAlphaComponent(0.7).cgColor)
      } else if stageStyle == "aurora" {
        context.setShadow(offset: .zero, blur: 5, color: UIColor.systemPurple.withAlphaComponent(0.45).cgColor)
      } else if stageStyle == "cyberpunk" {
        context.setShadow(offset: CGSize(width: -2, height: 0), blur: 0, color: UIColor.cyan.withAlphaComponent(0.8).cgColor)
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        context.setShadow(offset: CGSize(width: 2, height: 0), blur: 0, color: UIColor.magenta.withAlphaComponent(0.8).cgColor)
      }
    }
    if embolden > 0 {
      // Flutter synthesises the missing Black face; UIKit clamps PingFang to
      // Semibold, so dilate by the measured sub-pixel amount instead.
      for offset in [-embolden, 0, embolden] {
        context.saveGState(); context.translateBy(x: CGFloat(offset), y: 0)
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero); context.restoreGState()
      }
    } else {
      manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
    }
    drawSyntheticBold(for: glyphs, in: context)
    drawDecorations(for: glyphs, in: context)
    context.restoreGState()
  }
  private func drawSyntheticBold(for glyphs: NSRange, in context: CGContext) {
    for item in styledRanges where item.style.fontWeight == .bold {
      let styledGlyphs = manager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
      let intersection = NSIntersectionRange(glyphs, styledGlyphs)
      guard intersection.length > 0 else { continue }
      for offset in [-0.45, 0.45] as [CGFloat] {
        context.saveGState()
        context.translateBy(x: offset, y: 0)
        manager.drawGlyphs(forGlyphRange: intersection, at: .zero)
        context.restoreGState()
      }
    }
  }
  private func drawBackgrounds(in context: CGContext) {
    for item in styledRanges {
      guard let background = item.style.backgroundColor, background.alpha > 0 else { continue }
      let glyphs = manager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
      guard glyphs.length > 0 else { continue }
      context.setFillColor(Self.color(background).cgColor)
      manager.enumerateEnclosingRects(
        forGlyphRange: glyphs,
        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
        in: container
      ) { region, _ in
        context.fill(region)
      }
    }
  }
  private func drawDecorations(for glyphs: NSRange, in context: CGContext) {
    for item in styledRanges {
      guard let decorations = item.style.decorations, !decorations.isEmpty else { continue }
      let styledGlyphs = manager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
      let intersection = NSIntersectionRange(glyphs, styledGlyphs)
      guard intersection.length > 0 else { continue }
      let ink = item.style.color.map(Self.color) ?? color
      let width = max(1, ceil(textFont.pointSize / 16))
      context.saveGState()
      context.setStrokeColor(ink.cgColor)
      context.setLineWidth(width)
      let path = CGMutablePath()
      manager.enumerateEnclosingRects(
        forGlyphRange: intersection,
        withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
        in: container
      ) { region, _ in
        func line(_ y: CGFloat) {
          path.move(to: CGPoint(x: region.minX, y: y))
          path.addLine(to: CGPoint(x: region.maxX, y: y))
        }
        if decorations.contains(.overline) { line(region.minY + width) }
        if decorations.contains(.lineThrough) { line(region.midY) }
        if decorations.contains(.underline) { line(region.maxY - width) }
      }
      context.addPath(path)
      context.strokePath()
      context.restoreGState()
    }
  }
  private static func validRuby(_ value: Any?) -> String? {
    guard let text = value as? String, !text.isEmpty, text.utf16.count <= 512,
          text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
    return text
  }
  private func drawRuby(in context: CGContext) {
    guard rubyInset > 0 || rubyAfterInset > 0, !rubyAnnotations.isEmpty else { return }
    let naturalSize = min(24, max(9, textFont.pointSize * 0.46))
    for item in rubyAnnotations {
      let glyphs = manager.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
      guard glyphs.length > 0 else { continue }
      let graphemes = LyricRubyLayout.graphemes(item.text)
      guard !graphemes.isEmpty else { continue }

      var lineFragments: [(range: NSRange, region: CGRect)] = []
      var glyphCursor = glyphs.location
      while glyphCursor < NSMaxRange(glyphs) {
        var lineGlyphs = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: glyphCursor, effectiveRange: &lineGlyphs)
        let intersection = NSIntersectionRange(glyphs, lineGlyphs)
        if intersection.length > 0 {
          let characterRange = manager.characterRange(
            forGlyphRange: intersection,
            actualGlyphRange: nil
          )
          let region = manager.boundingRect(forGlyphRange: intersection, in: container)
          if region.width > 0 {
            lineFragments.append((characterRange, region))
          }
        }
        let nextCursor = NSMaxRange(lineGlyphs)
        guard nextCursor > glyphCursor else { break }
        glyphCursor = nextCursor
      }

      let source = storage.string as NSString
      let baseText = source.substring(with: item.range)
      let baseRanges = LyricRubyLayout.graphemeRanges(in: baseText).map { localRange in
        NSRange(
          location: item.range.location + localRange.location,
          length: localRange.length
        )
      }
      let baseRects: [CGRect] = baseRanges.map { range in
        manager.boundingRect(
          forGlyphRange: manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil),
          in: container
        )
      }
      let baseWidths = baseRects.map(\.width)

      var segments: [(region: CGRect, baseWidths: [CGFloat], rubyIndices: [Int])] = []
      if item.alignment == .withBase,
         graphemes.count == baseRanges.count,
         let grouped = LyricRubyLayout.withBaseSegments(
           baseRanges: baseRanges,
           lineRanges: lineFragments.map(\.range)
         ) {
        segments = grouped.map { group in
          var region = CGRect.null
          for index in group.baseIndices {
            region = region.isNull ? baseRects[index] : region.union(baseRects[index])
          }
          return (
            region: region.isNull ? lineFragments[group.lineIndex].region : region,
            baseWidths: group.baseIndices.map { baseWidths[$0] },
            rubyIndices: group.baseIndices
          )
        }
      } else {
        guard let firstLine = lineFragments.first else { continue }
        segments = [(
          region: firstLine.region,
          baseWidths: baseWidths,
          rubyIndices: Array(graphemes.indices)
        )]
      }

      var font = textFont.withSize(naturalSize)
      var widths = graphemes.map { ($0 as NSString).size(withAttributes: [.font: font]).width }
      var scale = CGFloat(1)
      for segment in segments {
        let naturalWidth = segment.rubyIndices.reduce(CGFloat(0)) { $0 + widths[$1] }
        if naturalWidth > segment.region.width {
          scale = min(scale, segment.region.width / naturalWidth)
        }
      }
      if scale < 1 {
        font = font.withSize(max(7, naturalSize * scale))
        widths = graphemes.map { ($0 as NSString).size(withAttributes: [.font: font]).width }
      }

      let height = ceil(font.lineHeight)
      for segment in segments {
        let segmentGraphemes = segment.rubyIndices.map { graphemes[$0] }
        let segmentWidths = segment.rubyIndices.map { widths[$0] }
        let origins = LyricRubyLayout.horizontalOrigins(
          regionWidth: segment.region.width,
          glyphWidths: segmentWidths,
          alignment: item.alignment,
          baseWidths: segment.baseWidths
        )
        guard origins.count == segmentGraphemes.count else { continue }
        let y: CGFloat
        switch item.position {
        case .before:
          guard rubyInset > 0 else { continue }
          let baseTop = rubyInset + segment.region.minY
          y = max(0, baseTop - height - 1)
        case .after:
          guard rubyAfterInset > 0 else { continue }
          let baseBottom = rubyInset + segment.region.maxY
          y = max(0, min(bounds.height - rubyAfterInset, baseBottom + 1))
        }
        for (index, grapheme) in segmentGraphemes.enumerated() {
          (grapheme as NSString).draw(
            at: CGPoint(x: segment.region.minX + origins[index], y: y),
            withAttributes: [.font: font, .foregroundColor: color.withAlphaComponent(0.9)]
          )
        }
      }
    }
  }
  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext() else { return }
    context.saveGState()
    context.translateBy(x: 0, y: rubyInset)
    drawBackgrounds(in: context)
    let all = manager.glyphRange(for: container)
    if blur > 0 && words.isEmpty && !UIAccessibility.isReduceTransparencyEnabled && bounds.width > 0 && bounds.height > 0 && bounds.width * bounds.height <= 500000 {
      if blurred == nil || blurredSize != bounds.size {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in manager.drawGlyphs(forGlyphRange: all, at: .zero) }
        if let input = CIImage(image: image), let output = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: input, kCIInputRadiusKey: blur])?.outputImage,
           let cg = Self.imageContext.createCGImage(output, from: input.extent) { blurred = UIImage(cgImage: cg); blurredSize = bounds.size }
      }
      if let image = blurred {
        image.draw(in: bounds)
        context.restoreGState()
        drawRuby(in: context)
        return
      }
    }
    if untimedRanges.isEmpty {
      context.saveGState(); context.setAlpha(words.isEmpty ? 1 : 0.32); drawInk(all, in: context); context.restoreGState()
    } else {
      // Draw holes once at the configured active colour; a dim full-line
      // underlay would otherwise brighten translucent ink through overdraw.
      context.saveGState(); context.setAlpha(0.32)
      for word in words { drawInk(manager.glyphRange(forCharacterRange: word.range, actualCharacterRange: nil), in: context) }
      context.restoreGState()
      for range in untimedRanges { drawInk(manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: context) }
    }
    let maxAdvance = max(1000.0 * rate, max(0.0, maxWordEnd - position) + 500.0)
    let time = position + (playing && clock != nil ? min(maxAdvance, (CACurrentMediaTime() - anchor) * 1000 * rate) : 0)
    for word in words {
      let fraction = word.end > word.start ? min(1, max(0, (time - word.start) / (word.end - word.start))) : (time >= word.start ? 1.0 : 0.0)
      guard fraction > 0 else { continue }
      let glyphs = manager.glyphRange(forCharacterRange: word.range, actualCharacterRange: nil)
      var rectangles: [CGRect] = []
      manager.enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { region, _ in rectangles.append(region) }
      var remaining = rectangles.reduce(CGFloat(0)) { $0 + $1.width } * fraction
      for region in rectangles {
        let width = min(region.width, remaining); remaining -= width; if width <= 0 { continue }
        context.saveGState(); context.clip(to: CGRect(x: region.minX, y: region.minY, width: width, height: region.height))
        if emphasis && fraction < 1 && !UIAccessibility.isReduceMotionEnabled { context.setShadow(offset: .zero, blur: 3, color: color.withAlphaComponent(0.45).cgColor) }
        drawInk(glyphs, in: context); context.restoreGState()
      }
    }
    context.restoreGState()
    drawRuby(in: context)
  }
}
