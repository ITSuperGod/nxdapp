import Compression
import Flutter
import Foundation
import PDFKit
import UIKit

/// 公告附件 PDF 预览、文本查找与 Office Open XML 解析通道。
final class BulletinPreviewPlugin: NSObject {
  private let channel: FlutterMethodChannel
  private let worker = DispatchQueue(
    label: "com.itsupergod.xingli.attachment-preview",
    qos: .userInitiated
  )
  private let searchQueue = DispatchQueue(
    label: "com.itsupergod.xingli.attachment-search",
    qos: .userInitiated
  )
  private let generationLock = NSLock()
  private var searchGeneration = 0
  private var documents: [Int: PDFDocument] = [:]
  private var nextId = 0

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/attachment_pdf",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "searchPdf" || call.method == "searchXls" {
      searchAttachment(call: call, result: result)
      return
    }
    if call.method == "cancelSearch" {
      let release = (call.arguments as? [String: Any])?["release"] as? Bool
      let generation = bumpGeneration()
      if release == true {
        searchQueue.async { [weak self] in
          guard let self, self.currentGeneration() == generation else { return }
          self.clearSearchCache()
        }
      }
      result(nil)
      return
    }
    if call.method == "convertWord" {
      do {
        _ = try cachedFile(call.arguments)
      } catch {
        // 不在错误或日志中暴露本地路径。
      }
      result(FlutterError(
        code: "preview_failed",
        message: "无法预览此附件",
        details: nil
      ))
      return
    }
    guard ["open", "render", "close", "office", "officeMimeType"].contains(
      call.method
    ) else {
      result(FlutterMethodNotImplemented)
      return
    }
    worker.async { [weak self] in
      guard let self else { return }
      let value: Any?
      do {
        switch call.method {
        case "open":
          value = try self.openDocument(arguments: call.arguments)
        case "render":
          value = try self.renderPage(arguments: call.arguments)
        case "office":
          value = try self.readOffice(arguments: call.arguments)
        case "officeMimeType":
          value = try self.officeMimeType(arguments: call.arguments)
        default:
          self.closeDocument(arguments: call.arguments)
          value = nil
        }
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(
            code: "preview_failed",
            message: "无法预览此附件",
            details: nil
          ))
        }
      }
    }
  }

  private func bumpGeneration() -> Int {
    generationLock.lock()
    defer { generationLock.unlock() }
    searchGeneration += 1
    return searchGeneration
  }

  private func currentGeneration() -> Int {
    generationLock.lock()
    defer { generationLock.unlock() }
    return searchGeneration
  }

  private func clearSearchCache() {
    // PDF 文本索引按需重建；这里只推进代数，释放可能存在的临时状态。
  }

  private func searchAttachment(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let generation = bumpGeneration()
    let args = call.arguments as? [String: Any] ?? [:]
    let query = args["query"] as? String ?? ""
    let matchCase = args["matchCase"] as? Bool ?? false
    let method = call.method
    searchQueue.async { [weak self] in
      guard let self else { return }
      let cancelled: () -> Bool = { [weak self] in
        self?.currentGeneration() != generation
      }
      do {
        let rows: Any
        if cancelled() || query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          rows = [Any]()
        } else {
          let url = try self.cachedFile(args)
          if method == "searchPdf" {
            rows = try self.searchPdf(
              url: url,
              query: query,
              matchCase: matchCase,
              cancelled: cancelled
            )
          } else {
            rows = try self.searchXls(
              url: url,
              query: query,
              matchCase: matchCase,
              cancelled: cancelled
            )
          }
        }
        DispatchQueue.main.async { result(rows) }
      } catch OfficeError.cancelled {
        DispatchQueue.main.async { result([Any]()) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(
            code: "search_failed",
            message: "无法查找附件中的文字",
            details: nil
          ))
        }
      }
    }
  }

  private func cachedFile(_ rawArguments: Any?) throws -> URL {
    guard let args = rawArguments as? [String: Any],
          let path = args["path"] as? String,
          let url = XingliFileSandbox.allowedFile(atPath: path) else {
      throw OfficeError.invalidArchive
    }
    let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
    let size = ((attributes?[.size] as? NSNumber)?.intValue) ?? 0
    guard size >= 1 else { throw OfficeError.invalidArchive }
    return url
  }

  // MARK: - PDF

  private func openDocument(arguments: Any?) throws -> [String: Any] {
    let url = try cachedFile(arguments)
    guard let document = PDFDocument(url: url), document.pageCount > 0 else {
      throw OfficeError.previewFailed
    }
    let count = document.pageCount
    let probedCount = min(count, 8)
    var probed: [Double] = []
    for index in 0..<probedCount {
      guard let page = document.page(at: index) else {
        throw OfficeError.previewFailed
      }
      let size = displayedPageSize(page)
      guard size.width > 0, size.height > 0 else {
        throw OfficeError.previewFailed
      }
      probed.append(Double(size.width / size.height))
    }
    guard let first = probed.first else { throw OfficeError.previewFailed }
    var ratios = probed
    if count > probedCount {
      ratios.append(contentsOf: [Double](repeating: first, count: count - probedCount))
    }
    nextId += 1
    let id = nextId
    documents[id] = document
    return [
      "id": id,
      "pageAspectRatios": ratios,
      "probedPageCount": probedCount,
    ]
  }

  private func renderPage(arguments: Any?) throws -> FlutterStandardTypedData {
    guard let args = arguments as? [String: Any],
          let id = (args["id"] as? NSNumber)?.intValue,
          let document = documents[id],
          let pageNumber = (args["page"] as? NSNumber)?.intValue,
          pageNumber >= 0,
          pageNumber < document.pageCount,
          let page = document.page(at: pageNumber) else {
      throw OfficeError.previewFailed
    }
    let requestedWidth = (args["width"] as? NSNumber)?.intValue ?? 1600
    let maxWidth = min(1600, max(320, requestedWidth))
    let size = displayedPageSize(page)
    guard size.width > 0, size.height > 0 else {
      throw OfficeError.previewFailed
    }
    // 限制单页位图大小，避免滚动经过大尺寸页面时占用过多内存。
    let scale = min(CGFloat(maxWidth) / size.width, 2400 / size.height)
    let width = max(1, Int(size.width * scale))
    let height = max(1, Int(size.height * scale))
    let target = CGSize(width: width, height: height)
    let thumbnail = page.thumbnail(of: target, for: .cropBox)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: target, format: format)
    let image = renderer.image { context in
      UIColor.white.setFill()
      context.fill(CGRect(origin: .zero, size: target))
      thumbnail.draw(in: CGRect(origin: .zero, size: target))
    }
    guard let data = image.jpegData(compressionQuality: 0.9) else {
      throw OfficeError.previewFailed
    }
    return FlutterStandardTypedData(bytes: data)
  }

  private func closeDocument(arguments: Any?) {
    guard let args = arguments as? [String: Any],
          let id = (args["id"] as? NSNumber)?.intValue else {
      return
    }
    documents.removeValue(forKey: id)
  }

  private func displayedPageSize(_ page: PDFPage) -> CGSize {
    let bounds = page.bounds(for: .cropBox)
    let rotation = ((page.rotation % 360) + 360) % 360
    if rotation == 90 || rotation == 270 {
      return CGSize(width: bounds.height, height: bounds.width)
    }
    return CGSize(width: bounds.width, height: bounds.height)
  }

  private func searchPdf(
    url: URL,
    query: String,
    matchCase: Bool,
    cancelled: () -> Bool
  ) throws -> [[String: Any]] {
    guard let document = PDFDocument(url: url) else {
      throw OfficeError.previewFailed
    }
    let options: NSString.CompareOptions = matchCase
      ? [.literal]
      : [.literal, .caseInsensitive]
    var matches: [[String: Any]] = []
    for pageIndex in 0..<document.pageCount {
      if cancelled() { return [] }
      guard let page = document.page(at: pageIndex),
            let text = page.string,
            !text.isEmpty else {
        continue
      }
      let size = displayedPageSize(page)
      guard size.width > 0, size.height > 0 else { continue }
      let nsText = text as NSString
      var cursor = 0
      while cursor < nsText.length {
        if cancelled() { return [] }
        let remaining = NSRange(location: cursor, length: nsText.length - cursor)
        let found = nsText.range(of: query, options: options, range: remaining)
        if found.location == NSNotFound { break }
        cursor = found.location + max(found.length, 1)
        guard found.length > 0,
              let selection = page.selection(for: found) else {
          continue
        }
        var rects: [Double] = []
        for line in selection.selectionsByLine() {
          let bounds = line.bounds(for: page)
          guard !bounds.isNull, !bounds.isEmpty,
                bounds.width > 0, bounds.height > 0 else {
            continue
          }
          rects.append(Double(bounds.minX / size.width))
          rects.append(Double(1 - bounds.maxY / size.height))
          rects.append(Double(bounds.maxX / size.width))
          rects.append(Double(1 - bounds.minY / size.height))
        }
        if !rects.isEmpty {
          matches.append(["page": pageIndex, "rects": rects])
        }
      }
    }
    return matches
  }

  // MARK: - Office

  private func readOffice(arguments: Any?) throws -> [String: Any]? {
    let url = try cachedFile(arguments)
    return try BulletinOfficeReader.read(url: url)
  }

  private func officeMimeType(arguments: Any?) throws -> String? {
    let url = try cachedFile(arguments)
    return try BulletinOfficeReader.mimeType(url: url)
  }

  private func searchXls(
    url: URL,
    query: String,
    matchCase: Bool,
    cancelled: @escaping () -> Bool
  ) throws -> [[String: Any]] {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let head = try handle.read(upToCount: 2) ?? Data()
    guard head.count == 2, head[0] == 0x50, head[1] == 0x4B else {
      // 旧版二进制工作簿暂不在 iOS 内解析，由 Dart 回退为用其他应用打开。
      return []
    }
    return try BulletinOfficeReader.searchWorkbook(
      url: url,
      query: query,
      matchCase: matchCase,
      cancelled: cancelled
    )
  }
}

// MARK: - 压缩包与 XML 基础设施

private enum OfficeError: Error {
  case invalidArchive
  case invalidXml
  case tooLarge
  case cancelled
  case previewFailed
}

private struct ZipEntry {
  let name: String
  let flags: UInt16
  let method: UInt16
  let compressedSize: Int
  let uncompressedSize: Int
  let localHeaderOffset: Int
}

private func readUInt16(_ data: Data, _ offset: Int) -> UInt16? {
  guard offset >= 0, offset <= data.count - 2 else { return nil }
  return data.withUnsafeBytes { raw -> UInt16 in
    let bytes = raw.bindMemory(to: UInt8.self)
    return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
  }
}

private func readUInt32(_ data: Data, _ offset: Int) -> UInt32? {
  guard offset >= 0, offset <= data.count - 4 else { return nil }
  return data.withUnsafeBytes { raw -> UInt32 in
    let bytes = raw.bindMemory(to: UInt8.self)
    return UInt32(bytes[offset])
      | (UInt32(bytes[offset + 1]) << 8)
      | (UInt32(bytes[offset + 2]) << 16)
      | (UInt32(bytes[offset + 3]) << 24)
  }
}

private final class ZipArchive {
  private let data: Data
  private var entries: [String: ZipEntry] = [:]

  init(url: URL) throws {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
    guard size >= 22, size <= BulletinOfficeReader.maxFileBytes else {
      throw OfficeError.invalidArchive
    }
    let mapped = try Data(contentsOf: url, options: [.mappedIfSafe])
    guard mapped.count == size else { throw OfficeError.invalidArchive }
    data = mapped
    try readDirectory()
  }

  func entry(named name: String) -> ZipEntry? {
    entries[name]
  }

  /// 只接受中央目录声明的压缩方式，并按声明长度与上限解压。
  func extract(_ entry: ZipEntry, limit: Int) throws -> Data {
    guard entry.uncompressedSize >= 0,
          entry.uncompressedSize <= limit,
          entry.compressedSize >= 0 else {
      throw OfficeError.tooLarge
    }
    let local = entry.localHeaderOffset
    guard let signature = readUInt32(data, local), signature == 0x04034B50,
          let nameLength = readUInt16(data, local + 26),
          let extraLength = readUInt16(data, local + 28) else {
      throw OfficeError.invalidArchive
    }
    let start = local + 30 + Int(nameLength) + Int(extraLength)
    guard start >= 0, start <= data.count - entry.compressedSize else {
      throw OfficeError.invalidArchive
    }
    let range = start..<(start + entry.compressedSize)
    if entry.method == 0 {
      guard entry.compressedSize == entry.uncompressedSize else {
        throw OfficeError.invalidArchive
      }
      return data.subdata(in: range)
    }
    guard entry.method == 8 else { throw OfficeError.invalidArchive }
    let compressed = data.subdata(in: range)
    return try Self.inflateRaw(
      compressed,
      expected: entry.uncompressedSize,
      limit: limit
    )
  }

  private func readDirectory() throws {
    guard data.count >= 22 else { throw OfficeError.invalidArchive }
    let lowerBound = max(0, data.count - 65557)
    var eocd = -1
    var cursor = data.count - 22
    while cursor >= lowerBound {
      if readUInt32(data, cursor) == 0x06054B50 {
        eocd = cursor
        break
      }
      cursor -= 1
    }
    guard eocd >= 0,
          let diskNumber = readUInt16(data, eocd + 4),
          let directoryDisk = readUInt16(data, eocd + 6),
          let entriesOnDisk = readUInt16(data, eocd + 8),
          let totalEntries = readUInt16(data, eocd + 10),
          let directorySize = readUInt32(data, eocd + 12),
          let directoryOffset = readUInt32(data, eocd + 16),
          let commentLength = readUInt16(data, eocd + 20) else {
      throw OfficeError.invalidArchive
    }
    guard diskNumber == 0,
          directoryDisk == 0,
          entriesOnDisk == totalEntries,
          totalEntries != 0xFFFF,
          directorySize != 0xFFFFFFFF,
          directoryOffset != 0xFFFFFFFF,
          eocd + 22 + Int(commentLength) <= data.count else {
      throw OfficeError.invalidArchive
    }
    let directoryStart = Int(directoryOffset)
    let directoryEnd = directoryStart + Int(directorySize)
    guard directoryStart >= 0, directoryEnd <= eocd else {
      throw OfficeError.invalidArchive
    }
    var offset = directoryStart
    for _ in 0..<Int(totalEntries) {
      guard offset + 46 <= directoryEnd,
            readUInt32(data, offset) == 0x02014B50,
            let flags = readUInt16(data, offset + 8),
            let method = readUInt16(data, offset + 10),
            let compressed = readUInt32(data, offset + 20),
            let uncompressed = readUInt32(data, offset + 24),
            let nameLength = readUInt16(data, offset + 28),
            let extraLength = readUInt16(data, offset + 30),
            let commentLength = readUInt16(data, offset + 32),
            let localOffset = readUInt32(data, offset + 42) else {
        throw OfficeError.invalidArchive
      }
      let recordLength = 46 + Int(nameLength) + Int(extraLength) + Int(commentLength)
      guard offset + recordLength <= directoryEnd else {
        throw OfficeError.invalidArchive
      }
      guard flags & 0x1 == 0 else { throw OfficeError.invalidArchive }
      let nameRange = (offset + 46)..<(offset + 46 + Int(nameLength))
      let nameData = data.subdata(in: nameRange)
      let name = String(data: nameData, encoding: .utf8)
        ?? String(data: nameData, encoding: .isoLatin1)
        ?? ""
      guard !name.isEmpty else { throw OfficeError.invalidArchive }
      entries[name] = ZipEntry(
        name: name,
        flags: flags,
        method: method,
        compressedSize: Int(compressed),
        uncompressedSize: Int(uncompressed),
        localHeaderOffset: Int(localOffset)
      )
      offset += recordLength
    }
  }

  /// 使用系统 Compression 的 ZLIB 原始 deflate 流解码 ZIP 成员。
  private static func inflateRaw(_ input: Data, expected: Int, limit: Int) throws -> Data {
    guard expected >= 0, expected <= limit else { throw OfficeError.tooLarge }
    if expected == 0 && input.isEmpty { return Data() }
    let streamPointer = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
    defer { streamPointer.deallocate() }
    guard compression_stream_init(
      streamPointer,
      COMPRESSION_STREAM_DECODE,
      COMPRESSION_ZLIB
    ) == COMPRESSION_STATUS_OK else {
      throw OfficeError.invalidArchive
    }
    defer { compression_stream_destroy(streamPointer) }
    return try input.withUnsafeBytes { rawBuffer -> Data in
      guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
        throw OfficeError.invalidArchive
      }
      let chunk = 64 * 1024
      let outputBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
      defer { outputBuffer.deallocate() }
      var output = Data()
      output.reserveCapacity(min(expected, 16 * 1024 * 1024))
      var inputOffset = 0
      var finalized = false
      while true {
        let remaining = input.count - inputOffset
        streamPointer.pointee.src_ptr = base + inputOffset
        streamPointer.pointee.src_size = remaining
        streamPointer.pointee.dst_ptr = outputBuffer
        streamPointer.pointee.dst_size = chunk
        let flags: Int32
        if remaining == 0 && !finalized {
          flags = Int32(COMPRESSION_STREAM_FINALIZE.rawValue)
          finalized = true
        } else {
          flags = 0
        }
        let status = compression_stream_process(streamPointer, flags)
        let consumed = remaining - streamPointer.pointee.src_size
        let produced = chunk - streamPointer.pointee.dst_size
        inputOffset += consumed
        if produced > 0 {
          guard output.count + produced <= limit else {
            throw OfficeError.tooLarge
          }
          output.append(outputBuffer, count: produced)
        }
        if status == COMPRESSION_STATUS_END { break }
        if status == COMPRESSION_STATUS_ERROR {
          throw OfficeError.invalidArchive
        }
        guard status == COMPRESSION_STATUS_OK else {
          throw OfficeError.invalidArchive
        }
        if consumed == 0 && produced == 0 {
          throw OfficeError.invalidArchive
        }
      }
      guard output.count == expected else { throw OfficeError.invalidArchive }
      return output
    }
  }
}

private final class OfficeElement {
  let name: String
  let attrs: [String: String]
  private var textStorage = ""
  var children: [OfficeElement] = []

  init(name: String, attrs: [String: String]) {
    self.name = name
    self.attrs = attrs
  }

  var text: String { textStorage }

  func appendText(_ value: String) {
    textStorage += value
  }

  func child(_ name: String) -> OfficeElement? {
    children.first { $0.name == name }
  }

  func childrenNamed(_ name: String) -> [OfficeElement] {
    children.filter { $0.name == name }
  }

  /// 深度优先查找后代；命中后不再进入该分支，并只读取兼容块的首个分支。
  func descendants(_ name: String, stopAtMatch: Bool = false) -> [OfficeElement] {
    var result: [OfficeElement] = []
    for child in children {
      if child.name == "AlternateContent" {
        if let branch = child.children.first {
          result.append(
            contentsOf: branch.descendants(name, stopAtMatch: stopAtMatch)
          )
        }
      } else {
        if child.name == name { result.append(child) }
        if child.name != name || !stopAtMatch {
          result.append(
            contentsOf: child.descendants(name, stopAtMatch: stopAtMatch)
          )
        }
      }
    }
    return result
  }
}

private func officeLocalName(_ qualified: String) -> String {
  guard let colon = qualified.lastIndex(of: ":") else { return qualified }
  return String(qualified[qualified.index(after: colon)...])
}

private func normalizedOfficeAttributes(_ raw: [String: String]) -> [String: String] {
  var attrs: [String: String] = [:]
  for (key, value) in raw {
    if key == "xmlns" || key.hasPrefix("xmlns:") { continue }
    if let colon = key.lastIndex(of: ":") {
      let prefix = String(key[..<colon])
      let local = String(key[key.index(after: colon)...])
      attrs[prefix == "r" ? "r:\(local)" : local] = value
    } else {
      attrs[key] = value
    }
  }
  return attrs
}

private func containsDocumentDeclaration(_ data: Data) -> Bool {
  data.range(of: Data("<!DOCTYPE".utf8)) != nil
    || data.range(of: Data("<!ENTITY".utf8)) != nil
}

private final class OfficeXMLTreeBuilder: NSObject, XMLParserDelegate {
  private let maxElements: Int
  private var stack: [OfficeElement] = []
  private var elementCount = 0
  private var root: OfficeElement?
  private var failure: Error?

  init(maxElements: Int) {
    self.maxElements = maxElements
  }

  func parse(_ data: Data) throws -> OfficeElement {
    guard !containsDocumentDeclaration(data) else {
      throw OfficeError.invalidXml
    }
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = false
    parser.shouldResolveExternalEntities = false
    parser.delegate = self
    guard parser.parse() else {
      throw failure ?? parser.parserError ?? OfficeError.invalidXml
    }
    guard let root, failure == nil else {
      throw failure ?? OfficeError.invalidXml
    }
    return root
  }

  func parser(
    _ parser: XMLParser,
    didStartElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?,
    attributes attributeDict: [String: String]
  ) {
    elementCount += 1
    guard elementCount <= maxElements, stack.count < 64 else {
      failure = OfficeError.invalidXml
      parser.abortParsing()
      return
    }
    let node = OfficeElement(
      name: officeLocalName(elementName),
      attrs: normalizedOfficeAttributes(attributeDict)
    )
    if let parent = stack.last {
      parent.children.append(node)
    }
    stack.append(node)
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    appendText(string)
  }

  func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
    guard let text = String(data: CDATABlock, encoding: .utf8) else { return }
    appendText(text)
  }

  private func appendText(_ value: String) {
    guard let node = stack.last,
          node.name == "t" || node.name == "v" || node.name == "f" else {
      return
    }
    node.appendText(value)
  }

  func parser(
    _ parser: XMLParser,
    didEndElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?
  ) {
    guard let node = stack.popLast() else {
      failure = OfficeError.invalidXml
      parser.abortParsing()
      return
    }
    if stack.isEmpty { root = node }
  }
}

private func parseOfficeXml(
  _ data: Data,
  maxElements: Int = 50_000
) throws -> OfficeElement {
  try OfficeXMLTreeBuilder(maxElements: maxElements).parse(data)
}

// MARK: - 工作簿流式解析

private final class WorkbookXmlBudget {
  private(set) var remaining = 256 * 1024 * 1024

  func consume(_ size: Int) throws {
    guard size >= 1, size <= remaining else {
      throw OfficeError.tooLarge
    }
    remaining -= size
  }
}

private final class WorkbookStreamParser: NSObject, XMLParserDelegate {
  private let rootName: String
  private let parentName: String
  private let itemName: String
  private let parentDepth: Int
  private let budget: WorkbookXmlBudget
  private let cancelled: () -> Bool
  private let onStartTag: ((String, [String: String], Int) -> Void)?
  private let onItem: (OfficeElement) throws -> Bool

  private var depth = 0
  private var inItems = false
  private var captureStack: [OfficeElement] = []
  private var captureCount = 0
  private var tokenCount = 0
  private var failure: Error?
  private var stoppedByHandler = false

  init(
    rootName: String,
    parentName: String,
    itemName: String,
    budget: WorkbookXmlBudget,
    cancelled: @escaping () -> Bool,
    onStartTag: @escaping ((String, [String: String], Int) -> Void)?,
    onItem: @escaping (OfficeElement) throws -> Bool
  ) {
    self.rootName = rootName
    self.parentName = parentName
    self.itemName = itemName
    parentDepth = parentName == rootName ? 1 : 2
    self.budget = budget
    self.cancelled = cancelled
    self.onStartTag = onStartTag
    self.onItem = onItem
  }

  func run(entry: ZipEntry, archive: ZipArchive) throws {
    try budget.consume(entry.uncompressedSize)
    let data = try archive.extract(entry, limit: entry.uncompressedSize)
    guard !containsDocumentDeclaration(data) else {
      throw OfficeError.invalidXml
    }
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = false
    parser.shouldResolveExternalEntities = false
    parser.delegate = self
    let succeeded = parser.parse()
    if stoppedByHandler { return }
    if let failure { throw failure }
    guard succeeded else {
      throw parser.parserError ?? OfficeError.invalidXml
    }
  }

  private func fail(_ parser: XMLParser, _ error: Error) {
    if failure == nil { failure = error }
    parser.abortParsing()
  }

  func parser(
    _ parser: XMLParser,
    didStartElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?,
    attributes attributeDict: [String: String]
  ) {
    let name = officeLocalName(elementName)
    let attrs = normalizedOfficeAttributes(attributeDict)
    depth += 1
    do {
      guard depth <= 64 else { throw OfficeError.invalidXml }
      tokenCount += 1
      if tokenCount % 128 == 0 && cancelled() {
        throw OfficeError.cancelled
      }
      if depth == 1 && name != rootName {
        throw OfficeError.invalidXml
      }
      onStartTag?(name, attrs, depth)
      if depth == parentDepth {
        inItems = name == parentName
      }
      if inItems && depth == parentDepth + 1 && name == itemName {
        if cancelled() { throw OfficeError.cancelled }
        captureStack = [OfficeElement(name: name, attrs: attrs)]
        captureCount = 1
        return
      }
      if !captureStack.isEmpty {
        captureCount += 1
        guard captureCount <= 250_000 else {
          throw OfficeError.invalidXml
        }
        let node = OfficeElement(name: name, attrs: attrs)
        captureStack[captureStack.count - 1].children.append(node)
        captureStack.append(node)
      }
    } catch {
      fail(parser, error)
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    appendCapturedText(string)
  }

  func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
    guard let text = String(data: CDATABlock, encoding: .utf8) else { return }
    appendCapturedText(text)
  }

  private func appendCapturedText(_ value: String) {
    guard let node = captureStack.last,
          node.name == "t" || node.name == "v" || node.name == "f" else {
      return
    }
    node.appendText(value)
  }

  func parser(
    _ parser: XMLParser,
    didEndElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?
  ) {
    if !captureStack.isEmpty {
      let node = captureStack.removeLast()
      if captureStack.isEmpty {
        do {
          if try !onItem(node) {
            stoppedByHandler = true
            parser.abortParsing()
            return
          }
        } catch {
          fail(parser, error)
          return
        }
      }
    }
    if depth == parentDepth {
      inItems = false
    }
    depth -= 1
  }
}

// MARK: - 工作簿命中汇总

private final class WorkbookMatches {
  private let query: String
  private let matchCase: Bool
  private(set) var rows: [[String: Any]] = []
  private(set) var columns = 0
  private(set) var count = 0
  private var retainedUnits = 0

  init(query: String, matchCase: Bool) {
    self.query = query
    self.matchCase = matchCase
  }

  func addRow(number: Int, cells: [Int: String]) {
    var highlights: [Int: [Int]] = [:]
    for (column, text) in cells {
      let ranges = Self.ranges(in: text, query: query, matchCase: matchCase)
      if ranges.isEmpty { continue }
      highlights[column] = ranges
      count += ranges.count / 2
    }
    guard !highlights.isEmpty else { return }
    if let maxColumn = cells.keys.max() {
      columns = max(columns, maxColumn + 1)
    }
    for text in cells.values {
      retainedUnits += (text as NSString).length + 16
    }
    for ranges in highlights.values {
      retainedUnits += ranges.count * 4
    }
    retainedUnits += 32
    rows.append([
      "number": number,
      "cells": cells,
      "highlights": highlights,
    ])
  }

  func sheet(_ name: String) -> [String: Any]? {
    guard !rows.isEmpty else { return nil }
    return [
      "title": name,
      "columns": columns,
      "rows": rows,
      "count": count,
    ]
  }

  func resultSize() -> Int {
    retainedUnits
  }

  /// 按 UTF-16 范围返回同一单元格内不重叠的全部命中。
  private static func ranges(in text: String, query: String, matchCase: Bool) -> [Int] {
    let nsText = text as NSString
    guard nsText.length > 0 else { return [] }
    let options: NSString.CompareOptions = matchCase
      ? [.literal]
      : [.literal, .caseInsensitive]
    var result: [Int] = []
    var cursor = 0
    while cursor < nsText.length {
      let searchRange = NSRange(location: cursor, length: nsText.length - cursor)
      let found = nsText.range(of: query, options: options, range: searchRange)
      if found.location == NSNotFound { break }
      result.append(found.location)
      result.append(found.location + found.length)
      cursor = found.location + max(found.length, 1)
    }
    return result
  }
}

// MARK: - Office Open XML 读取器

private enum BulletinOfficeReader {
  static let maxFileBytes = 64 * 1024 * 1024
  private static let maxXmlBytes = 3 * 1024 * 1024
  private static let maxTotalXmlBytes = 8 * 1024 * 1024
  private static let maxText = 80_000
  private static let mimePrefix = "application/vnd.openxmlformats-officedocument."
  private static let xlsxMime =
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  private static let maxSheets = 8
  private static let maxRows = 160
  private static let maxColumns = 24
  private static let xlsxColumns = 16_384
  private static let maxWorkbookSearchResult = 24 * 1024 * 1024
  private static let maxWorkbookSharedText = 32 * 1024 * 1024
  private static let maxSlides = 80
  private static let maxImageBytes = 2 * 1024 * 1024
  private static let maxTotalImageBytes = 6 * 1024 * 1024

  private struct Relationship {
    let type: String
    let path: String
  }

  private struct OfficePart {
    let path: String
    let mime: String
  }

  static func read(url: URL) throws -> [String: Any]? {
    let archive = try ZipArchive(url: url)
    let package = OfficePackage(zip: archive)
    guard let officePart = try package.officePart() else { return nil }
    guard let root = try package.xml(officePart.path) else { return nil }
    let sections: [[String: Any]]
    if root.name == "document"
      && (officePart.mime.hasPrefix(mimePrefix + "wordprocessingml.")
        || officePart.mime.hasPrefix("application/vnd.ms-word.")) {
      sections = try package.word(root: root, part: officePart.path)
    } else if root.name == "workbook"
      && (officePart.mime.hasPrefix(mimePrefix + "spreadsheetml.")
        || officePart.mime.hasPrefix("application/vnd.ms-excel.")) {
      sections = try package.workbook(root: root, part: officePart.path)
    } else if root.name == "presentation"
      && (officePart.mime.hasPrefix(mimePrefix + "presentationml.")
        || officePart.mime.hasPrefix("application/vnd.ms-powerpoint.")) {
      sections = try package.slides(root: root, part: officePart.path)
    } else {
      return nil
    }
    return [
      "mimeType": officePart.mime,
      "sections": sections,
      "limited": package.limited,
    ]
  }

  static func mimeType(url: URL) throws -> String? {
    let archive = try ZipArchive(url: url)
    return try OfficePackage(zip: archive).officePart()?.mime
  }

  static func searchWorkbook(
    url: URL,
    query: String,
    matchCase: Bool,
    cancelled: @escaping () -> Bool
  ) throws -> [[String: Any]] {
    let archive = try ZipArchive(url: url)
    let package = OfficePackage(zip: archive)
    guard let officePart = try package.officePart(),
          officePart.mime == xlsxMime else {
      throw OfficeError.invalidArchive
    }
    guard let root = try package.xml(officePart.path),
          root.name == "workbook" else {
      throw OfficeError.invalidArchive
    }
    return try package.searchWorkbook(
      root: root,
      part: officePart.path,
      query: query,
      matchCase: matchCase,
      cancelled: cancelled
    )
  }

  fileprivate static func parseRelationships(
    part: String,
    xml: OfficeElement
  ) -> [String: Relationship] {
    var result: [String: Relationship] = [:]
    for node in xml.childrenNamed("Relationship") {
      guard node.attrs["TargetMode"] != "External",
            let id = node.attrs["Id"],
            let type = node.attrs["Type"],
            let target = node.attrs["Target"],
            let resolved = resolveTarget(target, part: part) else {
        continue
      }
      let shortType = type.split(separator: "/").last.map(String.init) ?? type
      result[id] = Relationship(type: shortType, path: resolved)
    }
    return result
  }

  private static func resolveTarget(_ target: String, part: String) -> String? {
    guard !target.isEmpty, !target.contains("\\"),
          !target.contains("?"), !target.contains("#") else {
      return nil
    }
    if let colon = target.firstIndex(of: ":") {
      let prefix = target[..<colon]
      if !prefix.contains("/") { return nil }
    }
    let decoded = target.removingPercentEncoding ?? target
    guard !decoded.contains("\\"), !decoded.contains("?"),
          !decoded.contains("#") else {
      return nil
    }
    let baseDirectory: String
    if let slash = part.lastIndex(of: "/") {
      baseDirectory = String(part[..<slash])
    } else {
      baseDirectory = ""
    }
    let combined: String
    if decoded.hasPrefix("/") {
      combined = String(decoded.dropFirst())
    } else if baseDirectory.isEmpty {
      combined = decoded
    } else {
      combined = baseDirectory + "/" + decoded
    }
    var components: [String] = []
    for component in combined.split(separator: "/", omittingEmptySubsequences: true) {
      if component == "." { continue }
      if component == ".." {
        guard !components.isEmpty else { return nil }
        components.removeLast()
        continue
      }
      components.append(String(component))
    }
    guard !components.isEmpty else { return nil }
    return components.joined(separator: "/")
  }

  fileprivate final class OfficePackage {
    private let zip: ZipArchive
    private var remainingBytes = BulletinOfficeReader.maxTotalXmlBytes
    private var remainingText = BulletinOfficeReader.maxText
    private var remainingImages = BulletinOfficeReader.maxTotalImageBytes
    private(set) var limited = false

    init(zip: ZipArchive) {
      self.zip = zip
    }

    func xml(_ path: String) throws -> OfficeElement? {
      guard let entry = zip.entry(named: path) else { return nil }
      let limit = min(remainingBytes, BulletinOfficeReader.maxXmlBytes)
      guard entry.uncompressedSize >= 1,
            entry.uncompressedSize <= limit else {
        throw OfficeError.tooLarge
      }
      let bytes = try zip.extract(entry, limit: limit)
      guard bytes.count == entry.uncompressedSize else {
        throw OfficeError.invalidArchive
      }
      remainingBytes -= bytes.count
      return try parseOfficeXml(bytes)
    }

    private func optionalXml(_ path: String) -> OfficeElement? {
      do {
        return try xml(path)
      } catch {
        limited = true
        return nil
      }
    }

    func officePart() throws -> OfficePart? {
      let rootRelations = try relationships(part: "")
      guard let path = rootRelations.values
        .first(where: { $0.type == "officeDocument" })?.path else {
        return nil
      }
      guard let types = try xml("[Content_Types].xml") else { return nil }
      let override = types.childrenNamed("Override").first { node in
        guard let partName = node.attrs["PartName"] else { return false }
        let normalized = partName.hasPrefix("/")
          ? String(partName.dropFirst())
          : partName
        return normalized == path
      }
      guard let contentType = override?.attrs["ContentType"] else { return nil }
      var mime = contentType
      if mime.hasSuffix(".main+xml") {
        mime = String(mime.dropLast(".main+xml".count))
      } else if mime.hasSuffix(".main") {
        mime = String(mime.dropLast(".main".count))
      }
      if mime.lowercased().hasSuffix(".macroenabled"),
         let dot = mime.lastIndex(of: ".") {
        mime = String(mime[..<dot]) + ".macroEnabled.12"
      }
      return OfficePart(path: path, mime: mime)
    }

    func relationships(part: String) throws -> [String: Relationship] {
      let relPath: String
      if let slash = part.lastIndex(of: "/") {
        let base = String(part[..<slash])
        let file = String(part[part.index(after: slash)...])
        relPath = "\(base)/_rels/\(file).rels"
      } else {
        relPath = "_rels/\(part).rels"
      }
      guard let root = try xml(relPath) else { return [:] }
      return parseRelationships(part: part, xml: root)
    }

    private func optionalRelationships(part: String) -> [String: Relationship] {
      do {
        return try relationships(part: part)
      } catch {
        limited = true
        return [:]
      }
    }

    private func previewText(_ value: String, max: Int = 4000) -> String {
      let nsValue = value as NSString
      let total = nsValue.length
      let allowed = min(total, max, remainingText)
      if allowed < total { limited = true }
      remainingText -= allowed
      if allowed == total || allowed == 0 {
        return nsValue.substring(to: allowed)
      }
      var end = allowed
      if end > 0 {
        let unit = nsValue.character(at: end - 1)
        if unit >= 0xD800 && unit <= 0xDBFF {
          end -= 1
        }
      }
      return nsValue.substring(to: end) + "…"
    }

    // MARK: Word

    func word(root: OfficeElement, part: String) throws -> [[String: Any]] {
      guard let body = root.child("body") else { return [] }
      let links = try relationships(part: part)
      var styles: [String: OfficeElement] = [:]
      if let stylePart = links.values.first(where: { $0.type == "styles" }),
         let styleRoot = optionalXml(stylePart.path) {
        for style in styleRoot.childrenNamed("style") {
          if let styleId = style.attrs["styleId"] {
            styles[styleId] = style
          }
        }
      }
      var blocks: [[String: Any]] = []
      wordBlocks(
        container: body,
        links: links,
        styles: styles,
        output: &blocks
      )
      var seenPaths = Set<String>()
      for story in links.values where story.type == "header" || story.type == "footer" {
        guard seenPaths.insert(story.path).inserted else { continue }
        guard let element = optionalXml(story.path) else { continue }
        var contents: [[String: Any]] = []
        wordBlocks(
          container: element,
          links: optionalRelationships(part: story.path),
          styles: styles,
          output: &contents
        )
        if !contents.isEmpty {
          blocks.append([
            "text": story.type == "header" ? "页眉" : "页脚",
            "heading": 2,
          ])
          blocks.append(contentsOf: contents)
        }
      }
      return blocks.isEmpty ? [] : [["blocks": blocks]]
    }

    private func wordBlocks(
      container: OfficeElement,
      links: [String: Relationship],
      styles: [String: OfficeElement],
      output: inout [[String: Any]]
    ) {
      for node in container.children {
        if remainingText == 0 || output.count >= 2_000 {
          limited = true
          return
        }
        switch node.name {
        case "p":
          let props = node.child("pPr")
          let style = props?.child("pStyle")?.attrs["val"].flatMap { styles[$0] }
          let styleProps = style?.child("pPr")
          let align = props?.child("jc")?.attrs["val"]
            ?? styleProps?.child("jc")?.attrs["val"]
          let outline = Int(props?.child("outlineLvl")?.attrs["val"] ?? "")
            ?? Int(styleProps?.child("outlineLvl")?.attrs["val"] ?? "")
          let title = style?.child("name")?.attrs["val"]?.lowercased() == "title"
          var text = trimEnd(appendWord(node))
          if !isBlank(text) {
            if let numberId = props?.child("numPr")?.child("numId")?.attrs["val"],
               numberId != "0" {
              text = "•  " + text
            }
            var block: [String: Any] = ["text": previewText(text)]
            if let align { block["align"] = align }
            if title || (outline != nil && (0...8).contains(outline!)) {
              block["heading"] = (title || outline == 0) ? 1 : 2
            }
            output.append(block)
          }
          addImages(node: node, links: links, output: &output)
          for box in node.descendants("txbxContent", stopAtMatch: true) {
            wordBlocks(
              container: box,
              links: links,
              styles: styles,
              output: &output
            )
          }
        case "tbl":
          var rows = Array(
            node.childrenNamed("tr").prefix(BulletinOfficeReader.maxRows + 1)
          )
          if rows.count > BulletinOfficeReader.maxRows {
            limited = true
            rows = Array(rows.prefix(BulletinOfficeReader.maxRows))
          }
          var table: [[String]] = []
          for row in rows {
            var cells = Array(
              row.childrenNamed("tc").prefix(BulletinOfficeReader.maxColumns + 1)
            )
            if cells.count > BulletinOfficeReader.maxColumns {
              limited = true
              cells = Array(cells.prefix(BulletinOfficeReader.maxColumns))
            }
            let values = cells.map { cell -> String in
              let joined = cell.descendants("p")
                .map { appendWord($0) }
                .joined(separator: "\n")
              return previewText(trimEnd(joined))
            }
            if !values.isEmpty { table.append(values) }
          }
          if !table.isEmpty { output.append(["table": table]) }
          addImages(node: node, links: links, output: &output)
        case "sdt":
          if let content = node.child("sdtContent") {
            wordBlocks(
              container: content,
              links: links,
              styles: styles,
              output: &output
            )
          }
        case "customXml", "ins":
          wordBlocks(
            container: node,
            links: links,
            styles: styles,
            output: &output
          )
        case "AlternateContent":
          if let branch = node.children.first {
            wordBlocks(
              container: branch,
              links: links,
              styles: styles,
              output: &output
            )
          }
        default:
          break
        }
      }
    }

    private func addImages(
      node: OfficeElement,
      links: [String: Relationship],
      output: inout [[String: Any]]
    ) {
      let drawings = node.descendants("blip") + node.descendants("imagedata")
      for drawing in drawings {
        guard let id = drawing.attrs["r:embed"] ?? drawing.attrs["r:id"],
              let link = links[id],
              link.type == "image" else {
          continue
        }
        let bytes: Data?
        do {
          bytes = try image(path: link.path)
        } catch {
          limited = true
          bytes = nil
        }
        if let bytes {
          output.append(["image": FlutterStandardTypedData(bytes: bytes)])
        }
      }
    }

    private func image(path: String) throws -> Data? {
      let ext = path.split(separator: ".").last.map { String($0).lowercased() } ?? ""
      guard ["png", "jpg", "jpeg", "gif", "webp", "bmp"].contains(ext) else {
        limited = true
        return nil
      }
      guard let entry = zip.entry(named: path) else { return nil }
      let limit = min(
        BulletinOfficeReader.maxImageBytes,
        remainingImages
      )
      guard entry.uncompressedSize >= 1,
            entry.uncompressedSize <= limit else {
        limited = true
        return nil
      }
      let bytes = try zip.extract(entry, limit: limit)
      remainingImages -= bytes.count
      return bytes
    }

    private func appendWord(_ node: OfficeElement) -> String {
      switch node.name {
      case "t":
        return node.text
      case "tab":
        return "\t"
      case "br", "cr":
        return "\n"
      case "drawing", "pict", "object", "del":
        return ""
      case "AlternateContent":
        return node.children.first.map { appendWord($0) } ?? ""
      default:
        return node.children.map { appendWord($0) }.joined()
      }
    }

    private func trimEnd(_ value: String) -> String {
      var end = value.endIndex
      while end > value.startIndex {
        let previous = value.index(before: end)
        if value[previous].isWhitespace {
          end = previous
        } else {
          break
        }
      }
      return String(value[..<end])
    }

    private func isBlank(_ value: String) -> Bool {
      value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Workbook

    func workbook(root: OfficeElement, part: String) throws -> [[String: Any]] {
      let relations = try relationships(part: part)
      let budget = WorkbookXmlBudget()
      let strings = try workbookSharedStrings(
        relations: relations,
        budget: budget,
        cancelled: { false }
      )
      let links = root.child("sheets")?.childrenNamed("sheet") ?? []
      let visible = links.filter { sheet in
        let state = sheet.attrs["state"]
        guard state != "hidden", state != "veryHidden" else { return false }
        guard let id = sheet.attrs["r:id"],
              let relation = relations[id] else {
          return false
        }
        return relation.type == "worksheet"
      }
      if visible.count > BulletinOfficeReader.maxSheets { limited = true }
      var sections: [[String: Any]] = []
      for sheet in visible.prefix(BulletinOfficeReader.maxSheets) {
        guard let id = sheet.attrs["r:id"],
              let relation = relations[id] else {
          continue
        }
        do {
          if let section = try previewWorksheet(
            path: relation.path,
            name: sheet.attrs["name"] ?? "",
            strings: strings,
            budget: budget
          ) {
            sections.append(section)
          }
        } catch {
          limited = true
        }
      }
      return sections
    }

    private func previewWorksheet(
      path: String,
      name: String,
      strings: [String],
      budget: WorkbookXmlBudget
    ) throws -> [String: Any]? {
      var hiddenColumns = [Bool](
        repeating: false,
        count: BulletinOfficeReader.maxColumns
      )
      var inColumns = false
      let onStartTag: (String, [String: String], Int) -> Void = { element, attrs, depth in
        if depth == 2 {
          inColumns = element == "cols"
        }
        if inColumns && depth == 3 && element == "col" {
          let hidden = attrs["hidden"]
          guard hidden == "1" || hidden == "true",
                let from = Int(attrs["min"] ?? ""),
                let to = Int(attrs["max"] ?? "") else {
            return
          }
          let lower = max(1, from)
          let upper = min(to, BulletinOfficeReader.maxColumns)
          if lower <= upper {
            for column in lower...upper {
              hiddenColumns[column - 1] = true
            }
          }
        }
      }
      var number = 0
      var columns = 0
      var rows: [[String: Any]] = []
      try workbookItems(
        path: path,
        rootName: "worksheet",
        parentName: "sheetData",
        itemName: "row",
        budget: budget,
        cancelled: { false },
        onStartTag: onStartTag
      ) { row in
        number = Int(row.attrs["r"] ?? "") ?? (number + 1)
        if self.isHidden(row) { return true }
        if rows.count == BulletinOfficeReader.maxRows || self.remainingText == 0 {
          self.limited = true
          return false
        }
        var nextColumn = 0
        var cells = [String](
          repeating: "",
          count: BulletinOfficeReader.maxColumns
        )
        for cell in row.childrenNamed("c") {
          let index: Int
          if let reference = cell.attrs["r"] {
            index = try self.columnIndex(
              reference,
              limit: BulletinOfficeReader.maxColumns
            )
          } else {
            index = nextColumn
          }
          nextColumn = index + 1
          let value = self.cellValue(cell, strings: strings)
          if value.isEmpty { continue }
          if index >= BulletinOfficeReader.maxColumns {
            self.limited = true
            continue
          }
          if hiddenColumns[index] { continue }
          cells[index] = self.previewText(value, max: 320)
          columns = max(columns, index + 1)
        }
        let last = cells.lastIndex { !$0.isEmpty }
        if let last {
          rows.append([
            "number": number,
            "cells": Array(cells.prefix(last + 1)),
          ])
        }
        return true
      }
      guard !rows.isEmpty else { return nil }
      return [
        "title": name,
        "rows": rows,
        "columns": columns,
      ]
    }

    private func columnIndex(_ reference: String, limit: Int) throws -> Int {
      var number = 0
      for scalar in reference.unicodeScalars {
        guard scalar.value >= 65 && scalar.value <= 90 else { break }
        number = number * 26 + Int(scalar.value - 64)
        if number > limit { return limit }
      }
      guard number > 0 else { throw OfficeError.invalidXml }
      return number - 1
    }

    private func cellValue(_ cell: OfficeElement, strings: [String]) -> String {
      let value = cell.child("v")?.text
      let type = cell.attrs["t"]
      if type == "inlineStr" {
        return cell.child("is").map { stringRuns($0) } ?? ""
      }
      if type == "s" {
        if let value, let index = Int(value), index >= 0, index < strings.count {
          return strings[index]
        }
        return ""
      }
      if type == "b" {
        if let value { return value == "1" ? "TRUE" : "FALSE" }
        return ""
      }
      if let value, !value.isEmpty { return value }
      if let formula = cell.child("f")?.text {
        return "=" + formula
      }
      return ""
    }

    private func stringRuns(_ node: OfficeElement) -> String {
      var text = node.child("t")?.text ?? ""
      for run in node.childrenNamed("r") {
        if let value = run.child("t")?.text {
          text += value
        }
      }
      return text
    }

    private func isHidden(_ node: OfficeElement) -> Bool {
      let hidden = node.attrs["hidden"]
      return hidden == "1" || hidden == "true"
    }

    private func workbookSharedStrings(
      relations: [String: Relationship],
      budget: WorkbookXmlBudget,
      cancelled: @escaping () -> Bool
    ) throws -> [String] {
      guard let path = relations.values
        .first(where: { $0.type == "sharedStrings" })?.path else {
        return []
      }
      var retainedSize = 0
      var strings: [String] = []
      try workbookItems(
        path: path,
        rootName: "sst",
        parentName: "sst",
        itemName: "si",
        budget: budget,
        cancelled: cancelled,
        onStartTag: nil
      ) { item in
        let text = self.stringRuns(item)
        retainedSize += (text as NSString).length * 2 + 32
        guard retainedSize <= BulletinOfficeReader.maxWorkbookSharedText else {
          throw OfficeError.tooLarge
        }
        strings.append(text)
        return true
      }
      return strings
    }

    private func workbookItems(
      path: String,
      rootName: String,
      parentName: String,
      itemName: String,
      budget: WorkbookXmlBudget,
      cancelled: @escaping () -> Bool,
      onStartTag: @escaping ((String, [String: String], Int) -> Void)?,
      readItem: @escaping (OfficeElement) throws -> Bool
    ) throws {
      guard let entry = zip.entry(named: path) else {
        throw OfficeError.invalidArchive
      }
      let parser = WorkbookStreamParser(
        rootName: rootName,
        parentName: parentName,
        itemName: itemName,
        budget: budget,
        cancelled: cancelled,
        onStartTag: onStartTag,
        onItem: readItem
      )
      try parser.run(entry: entry, archive: zip)
    }

    func searchWorkbook(
      root: OfficeElement,
      part: String,
      query: String,
      matchCase: Bool,
      cancelled: @escaping () -> Bool
    ) throws -> [[String: Any]] {
      let budget = WorkbookXmlBudget()
      let relations = try relationships(part: part)
      let strings = try workbookSharedStrings(
        relations: relations,
        budget: budget,
        cancelled: cancelled
      )
      var result: [[String: Any]] = []
      var retainedSize = 0
      let sheetNodes = root.child("sheets")?.childrenNamed("sheet") ?? []
      for sheet in sheetNodes {
        if cancelled() { return [] }
        guard let id = sheet.attrs["r:id"],
              let relation = relations[id],
              relation.type == "worksheet" else {
          continue
        }
        let matches = WorkbookMatches(query: query, matchCase: matchCase)
        var number = 0
        try workbookItems(
          path: relation.path,
          rootName: "worksheet",
          parentName: "sheetData",
          itemName: "row",
          budget: budget,
          cancelled: cancelled,
          onStartTag: nil
        ) { row in
          number = Int(row.attrs["r"] ?? "") ?? (number + 1)
          guard number >= 1 && number <= 1_048_576 else {
            throw OfficeError.invalidXml
          }
          var nextColumn = 0
          var cells: [Int: String] = [:]
          for cell in row.childrenNamed("c") {
            let column: Int
            if let reference = cell.attrs["r"] {
              column = try self.columnIndex(
                reference,
                limit: BulletinOfficeReader.xlsxColumns
              )
            } else {
              column = nextColumn
            }
            guard column >= 0 && column < BulletinOfficeReader.xlsxColumns else {
              throw OfficeError.invalidXml
            }
            nextColumn = column + 1
            let value = self.cellValue(cell, strings: strings)
            if !value.isEmpty { cells[column] = value }
          }
          matches.addRow(number: number, cells: cells)
          guard retainedSize + matches.resultSize()
            <= BulletinOfficeReader.maxWorkbookSearchResult else {
            throw OfficeError.tooLarge
          }
          return true
        }
        retainedSize += matches.resultSize()
        if let section = matches.sheet(sheet.attrs["name"] ?? "") {
          result.append(section)
        }
      }
      return result
    }

    // MARK: Slides

    func slides(root: OfficeElement, part: String) throws -> [[String: Any]] {
      let relations = try relationships(part: part)
      let ids = root.child("sldIdLst")?.childrenNamed("sldId") ?? []
      if ids.count > BulletinOfficeReader.maxSlides { limited = true }
      var sections: [[String: Any]] = []
      for (index, id) in ids.prefix(BulletinOfficeReader.maxSlides).enumerated() {
        guard let relationshipId = id.attrs["r:id"],
              let relation = relations[relationshipId],
              relation.type == "slide" else {
          continue
        }
        guard let slide = optionalXml(relation.path) else { continue }
        let lines = slide.descendants("p")
          .map { paragraph -> String in
            let joined = paragraph.descendants("t")
              .map { $0.text }
              .joined()
            return previewText(trimEnd(joined))
          }
          .filter { !isBlank($0) }
        var blocks: [[String: Any]] = []
        addImages(
          node: slide,
          links: optionalRelationships(part: relation.path),
          output: &blocks
        )
        sections.append([
          "slide": index + 1,
          "lines": lines,
          "blocks": blocks,
        ])
      }
      let hasContent = sections.contains { section in
        let lines = section["lines"] as? [String] ?? []
        let blocks = section["blocks"] as? [[String: Any]] ?? []
        return !lines.isEmpty || !blocks.isEmpty
      }
      return hasContent ? sections : []
    }
  }
}
