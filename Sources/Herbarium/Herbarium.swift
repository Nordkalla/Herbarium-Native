import SwiftUI
import AppKit
import UniformTypeIdentifiers
import ImageIO

// MARK: - Botanical design system

extension Color {
    static let parchment = Color(red: 0.96, green: 0.94, blue: 0.89)
    static let herbInk = Color(red: 0.20, green: 0.29, blue: 0.23)
    static let herbSage = Color(red: 0.49, green: 0.60, blue: 0.44)
    static let herbGold = Color(red: 0.72, green: 0.62, blue: 0.40)
    static let herbCard = Color(red: 0.99, green: 0.98, blue: 0.95)
}

// MARK: - Models

enum Review: String, Codable, CaseIterable {
    case unreviewed = "Unreviewed"
    case approved = "Approved"
    case needsEdits = "Needs edits"
    case rejected = "Rejected"

    var symbol: String {
        switch self {
        case .unreviewed: return "circle"
        case .approved: return "checkmark.circle.fill"
        case .needsEdits: return "pencil.circle.fill"
        case .rejected: return "xmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .unreviewed: return .secondary
        case .approved: return .herbSage
        case .needsEdits: return .herbGold
        case .rejected: return .red
        }
    }
}

struct Annotation: Codable {
    var review: Review = .unreviewed
    var notes: String = ""
}

struct Texture: Identifiable, Hashable, Codable {
    let url: URL
    let relativePath: String

    var id: String { url.standardizedFileURL.path }

    var name: String {
        url.deletingPathExtension().lastPathComponent
    }

    var category: String {
        let path = url.path.lowercased()
        for (key, value) in [
            ("/block/", "Blocks"),
            ("/blocks/", "Blocks"),
            ("/item/", "Items"),
            ("/items/", "Items"),
            ("/entity/", "Entities"),
            ("/gui/", "Interface")
        ] {
            if path.contains(key) { return value }
        }
        return "Other"
    }
}

// MARK: - Texture repository

@MainActor
final class Library: ObservableObject {
    @Published var textures: [Texture] = []
    @Published var annotations: [String: Annotation] = [:]
    @Published var collection = "No collection"
    @Published var rootURL: URL?
    @Published var loading = false
    @Published var error: String?

    @Published var groups: [String: [String]] = [:]
    private let storage: URL
    private var collectionStorage: URL { storage.deletingLastPathComponent().appendingPathComponent("collection.json") }

    struct CollectionFile: Codable {
        var name: String
        var textures: [Texture]
        var groups: [String: [String]]
    }

    func persist() {
        do {
            let data = try JSONEncoder().encode(CollectionFile(name: collection, textures: textures, groups: groups))
            try data.write(to: collectionStorage, options: .atomic)
        } catch { self.error = error.localizedDescription }
    }

    func saveCollection() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Herbarium Collection.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try JSONEncoder().encode(CollectionFile(name: collection, textures: textures, groups: groups)).write(to: url, options: .atomic)
        } catch { self.error = error.localizedDescription }
    }

    func openCollection() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try JSONDecoder().decode(CollectionFile.self, from: Data(contentsOf: url))
            collection = file.name
            textures = file.textures
            groups = file.groups
            rootURL = nil
            persist()
        } catch { self.error = error.localizedDescription }
    }

    init() {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0].appendingPathComponent("Herbarium")

        try? FileManager.default.createDirectory(
            at: support,
            withIntermediateDirectories: true
        )

        storage = support.appendingPathComponent("annotations.json")

        if let data = try? Data(contentsOf: storage),
           let saved = try? JSONDecoder().decode(
                [String: Annotation].self, from: data
           ) {
            annotations = saved
        }
        if let data = try? Data(contentsOf: collectionStorage),
           let saved = try? JSONDecoder().decode(CollectionFile.self, from: data) {
            collection = saved.name
            textures = saved.textures
            groups = saved.groups
        }
    }

    func annotation(_ texture: Texture) -> Annotation {
        annotations[texture.id] ?? Annotation()
    }

    func update(_ texture: Texture, _ value: Annotation) {
        annotations[texture.id] = value

        do {
            let data = try JSONEncoder().encode(annotations)
            try data.write(to: storage, options: .atomic)
        } catch {
            self.error = "Could not save review: \(error.localizedDescription)"
        }
    }

    func chooseFolder(append: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = append
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = append
        panel.allowedContentTypes = [.image]
        panel.prompt = append ? "Add images" : "Open folder"
        guard panel.runModal() == .OK else { return }
        load(panel.urls, append: append)
    }

    func load(_ roots: [URL], append: Bool) {
        guard !loading, !roots.isEmpty else { return }
        loading = true
        if !append {
            collection = roots[0].lastPathComponent
            rootURL = roots[0]
            groups = [:]
        }
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                var found: [Texture] = []
                let extensions = Set(["png", "jpg", "jpeg", "webp", "gif", "bmp", "tif", "tiff", "heic", "ico"])
                for root in roots {
                    let directory = (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                    if !directory {
                        if extensions.contains(root.pathExtension.lowercased()) {
                            found.append(Texture(url: root, relativePath: root.lastPathComponent))
                        }
                        continue
                    }
                    let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
                    while let url = enumerator?.nextObject() as? URL {
                        guard extensions.contains(url.pathExtension.lowercased()),
                              let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                              values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                        let relative = String(url.path.dropFirst(root.path.count + 1))
                        found.append(Texture(url: url, relativePath: root.lastPathComponent + "/" + relative))
                    }
                }
                return found.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
            }.value
            var seen = Set<String>()
            textures = ((append ? textures : []) + result).filter { seen.insert($0.id).inserted }
            if collection == "No collection" { collection = "My collection" }
            loading = false
            persist()
        }
    }

}

// MARK: - Cached image loading

final class TextureCache {
    static let shared = TextureCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 800
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(_ url: URL) -> NSImage? {
        let key = url.path as NSString

        if let cached = cache.object(forKey: key) {
            return cached
        }

        guard let image = NSImage(contentsOf: url) else {
            return nil
        }

        cache.setObject(
            image, forKey: key,
            cost: max(1, Int(image.size.width * image.size.height * 4))
        )

        return image
    }
}

// MARK: - Pixel-art previews

struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 8
            for y in 0..<Int(ceil(size.height / step)) {
                for x in 0..<Int(ceil(size.width / step)) {
                    let rect = CGRect(
                        x: CGFloat(x) * step,
                        y: CGFloat(y) * step,
                        width: step,
                        height: step
                    )
                    context.fill(
                        Path(rect),
                        with: .color(
                            (x + y).isMultiple(of: 2)
                            ? .white.opacity(0.85)
                            : .herbSage.opacity(0.18)
                        )
                    )
                }
            }
        }
    }
}

struct TexturePreview: View {
    let url: URL
    var tiled = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Checkerboard()

                if let image = TextureCache.shared.image(url) {
                    if tiled {
                        VStack(spacing: 0) {
                            ForEach(0..<3) { _ in
                                HStack(spacing: 0) {
                                    ForEach(0..<3) { _ in
                                        Image(nsImage: image)
                                            .resizable()
                                            .interpolation(.none)
                                            .frame(
                                                width: geo.size.width / 3,
                                                height: geo.size.height / 3
                                            )
                                    }
                                }
                            }
                        }
                    } else {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                    }
                } else {
                    Image(systemName: "photo.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                }
            }
            .clipped()
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

// MARK: - Gallery card

struct TextureCard: View {
    let texture: Texture
    let annotation: Annotation
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TexturePreview(url: texture.url)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: annotation.review.symbol)
                        .foregroundStyle(annotation.review.color)
                        .padding(5)
                        .background(.regularMaterial, in: Circle())
                        .padding(5)
                }

            Text(texture.name.replacingOccurrences(of: "_", with: " "))
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
                .frame(height: 30, alignment: .topLeading)
        }
        .padding(9)
        .background(selected ? Color.herbSage.opacity(0.22) : .herbCard)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(
                    selected ? Color.herbSage : Color.herbInk.opacity(0.10),
                    lineWidth: selected ? 2 : 1
                )
        }
        .help(texture.relativePath)
    }
}

// MARK: - Inspector

struct Inspector: View {
    @ObservedObject var library: Library
    let texture: Texture

    @State private var tiled = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(texture.name.replacingOccurrences(of: "_", with: " "))
                    .font(.system(size: 23, design: .serif))
                    .fontWeight(.semibold)

                Text(texture.relativePath)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                TexturePreview(url: texture.url, tiled: tiled)

                Toggle("Tiled preview", isOn: $tiled)

                if let source = CGImageSourceCreateWithURL(
                    texture.url as CFURL, nil
                ),
                   let properties = CGImageSourceCopyPropertiesAtIndex(
                    source, 0, nil
                   ) as? [CFString: Any],
                   let width = properties[kCGImagePropertyPixelWidth],
                   let height = properties[kCGImagePropertyPixelHeight] {
                    Text("\(width) × \(height) pixels")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }

                Divider()

                Text("REVIEW")
                    .font(.caption.weight(.semibold))
                    .tracking(2)

                Picker(
                    "Status",
                    selection: Binding(
                        get: { library.annotation(texture).review },
                        set: { value in
                            var note = library.annotation(texture)
                            note.review = value
                            library.update(texture, note)
                        }
                    )
                ) {
                    ForEach(Review.allCases, id: \.self) {
                        Label($0.rawValue, systemImage: $0.symbol)
                            .tag($0)
                    }
                }

                Text("FIELD NOTES")
                    .font(.caption.weight(.semibold))
                    .tracking(2)

                TextEditor(
                    text: Binding(
                        get: { library.annotation(texture).notes },
                        set: { value in
                            var note = library.annotation(texture)
                            note.notes = value
                            library.update(texture, note)
                        }
                    )
                )
                .font(.system(size: 13))
                .frame(minHeight: 140)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color.herbCard)
                .clipShape(RoundedRectangle(cornerRadius: 7))

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting(
                        [texture.url]
                    )
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }

                Spacer()
            }
            .padding(20)
        }
        .frame(minWidth: 260, idealWidth: 310)
        .background(Color.parchment)
    }
}

// MARK: - Contact sheet renderer

enum SheetExporter {
    static func export(
        textures: [Texture],
        columns: Int,
        size: Int,
        labels: Bool,
        destination: URL
    ) throws {
        let cols = max(1, columns)
        let cellWidth = size + 24
        let cellHeight = size + (labels ? 46 : 24)
        let rows = Int(ceil(Double(textures.count) / Double(cols)))
        let width = cols * cellWidth + 32
        let height = rows * cellHeight + 80

        guard width * height <= 100_000_000 else {
            throw NSError(
                domain: "Herbarium", code: 1,
                userInfo: [
                    NSLocalizedDescriptionKey:
                    "Sheet is too large. Reduce the preview size or selection."
                ]
            )
        }

        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ),
        let graphics = NSGraphicsContext(bitmapImageRep: bitmap)
        else {
            throw NSError(domain: "Herbarium", code: 2)
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics

        let context = graphics.cgContext
        context.interpolationQuality = CGInterpolationQuality.none

        NSColor(
            red: 0.96, green: 0.94, blue: 0.89, alpha: 1
        ).setFill()

        NSBezierPath(rect: CGRect(
            x: 0, y: 0, width: width, height: height
        )).fill()

        let titleAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 24, weight: .semibold),
            .foregroundColor: NSColor(
                red: 0.20, green: 0.29, blue: 0.23, alpha: 1
            )
        ]

        ("Herbarium · \(textures.count) specimens" as NSString)
            .draw(
                at: CGPoint(x: 16, y: height - 46),
                withAttributes: titleAttributes
            )

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        let labelAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.darkGray,
            .paragraphStyle: paragraph
        ]

        for (index, texture) in textures.enumerated() {
            let x = 16 + (index % cols) * cellWidth
            let y = height - 65 - (index / cols) * cellHeight - size

            NSColor.white.setFill()
            NSBezierPath(rect: CGRect(
                x: x, y: y, width: size, height: size
            )).fill()

            if let image = NSImage(contentsOf: texture.url) {
                let scale = min(
                    CGFloat(size) / max(1, image.size.width),
                    CGFloat(size) / max(1, image.size.height)
                )

                let w = image.size.width * scale
                let h = image.size.height * scale

                image.draw(
                    in: CGRect(
                        x: CGFloat(x) + (CGFloat(size) - w) / 2,
                        y: CGFloat(y) + (CGFloat(size) - h) / 2,
                        width: w, height: h
                    ),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1,
                    respectFlipped: false,
                    hints: [.interpolation: NSImageInterpolation.none]
                )
            }

            if labels {
                (texture.name as NSString).draw(
                    in: CGRect(
                        x: x - 8, y: y - 35,
                        width: cellWidth - 4, height: 30
                    ),
                    withAttributes: labelAttributes
                )
            }
        }

        graphics.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let data = bitmap.representation(
            using: NSBitmapImageRep.FileType.png, properties: [:]
        ) else {
            throw NSError(domain: "Herbarium", code: 3)
        }

        try data.write(to: destination, options: Data.WritingOptions.atomic)
    }
}

struct SheetRequest: Identifiable {
    let id = UUID()
    let textures: [Texture]
}

struct ExportView: View {
    @State var textures: [Texture]
    @Environment(\.dismiss) private var dismiss

    @State private var columns = 10
    @State private var size = 96
    @State private var labels = true
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Export specimen sheet")
                .font(.system(size: 25, design: .serif))

            Text("\(textures.count) textures")
                .foregroundStyle(.secondary)

            Stepper("Columns: \(columns)", value: $columns, in: 2...30)
            Stepper(
                "Preview size: \(size) px",
                value: $size, in: 32...256, step: 16
            )

            Toggle("Include filenames", isOn: $labels)

            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 8) {
                    ForEach(textures) { texture in
                        VStack {
                            TexturePreview(url: texture.url)
                            if labels { Text(texture.name).font(.caption2).lineLimit(1) }
                        }
                        .onDrag { NSItemProvider(object: texture.id as NSString) }
                        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                            guard let provider = providers.first else { return false }
                            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                                guard let id = object as? String else { return }
                                DispatchQueue.main.async {
                                    guard let from = textures.firstIndex(where: { $0.id == id }), let to = textures.firstIndex(where: { $0.id == texture.id }), from != to else { return }
                                    let item = textures.remove(at: from)
                                    textures.insert(item, at: min(to, textures.count))
                                }
                            }
                            return true
                        }
                        .contextMenu { Button("Remove from sheet") { textures.removeAll { $0.id == texture.id } } }
                    }
                }.padding(12)
            }.frame(minHeight: 280)
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Export PNG") { save() }.disabled(textures.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(minWidth: 760, idealWidth: 900, minHeight: 600)
        .alert(
            "Export failed",
            isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } }
            )
        ) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }

    func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "contact_sheet.png"

        guard panel.runModal() == .OK,
              let url = panel.url else { return }

        do {
            try SheetExporter.export(
                textures: textures,
                columns: columns,
                size: size,
                labels: labels,
                destination: url
            )
            NSWorkspace.shared.open(url)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Collection navigation

enum GallerySort: String, CaseIterable {
    case filename = "Filename"
    case folder = "Folder"
    case review = "Review status"
    case custom = "Custom order"
}

struct FolderNode: Identifiable {
    let id: String
    let name: String
    let count: Int
    var children: [FolderNode]?

    static func build(
        textures: [Texture],
        prefix: String = ""
    ) -> [FolderNode] {
        var groups: [String: [Texture]] = [:]

        for texture in textures {
            let path = texture.relativePath
            guard path.hasPrefix(prefix) else { continue }

            let rest = String(path.dropFirst(prefix.count))
            let parts = rest.split(separator: "/")

            guard parts.count > 1 else { continue }
            groups[String(parts[0]), default: []].append(texture)
        }

        return groups.keys.sorted().map { name in
            let path = prefix + name + "/"
            let items = groups[name] ?? []
            let nested = build(textures: items, prefix: path)

            return FolderNode(
                id: path,
                name: name,
                count: items.count,
                children: nested.isEmpty ? nil : nested
            )
        }
    }
}

struct HerbariumMark: View {
    var body: some View {
        if let url = Bundle.main.url(
            forResource: "Herbarium", withExtension: "icns"
        ), let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "leaf.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.herbSage)
        }
    }
}

// MARK: - Main window

struct ContentView: View {
    @StateObject private var library = Library()

    @State private var category: String? = "All textures"
    @State private var search = ""
    @State private var thumbnailSize: Double = 108
    @State private var selected: Texture?
    @State private var selectedIDs: Set<String> = []
    @State private var anchorID: String?
    @State private var folderFilter: String?
    @State private var sorting: GallerySort = .filename
    @State private var customOrder: [String] = []
    @State private var draggingIDs: [String] = []
    @State private var keyboardMonitor: Any?
    @State private var sheetRequest: SheetRequest?
    @State private var groupFilter: String?
    @State private var groupName = ""
    @State private var groupItems: [Texture] = []
    @State private var namingGroup = false
    @State private var reviewFilter: Review?

    var filtered: [Texture] {
        let items = library.textures.filter { texture in
            let categoryMatches =
                category == nil ||
                category == "All textures" ||
                category == texture.category

            let folderMatches =
                folderFilter == nil ||
                texture.relativePath.hasPrefix(folderFilter ?? "")

            let searchMatches =
                search.isEmpty ||
                texture.relativePath.localizedCaseInsensitiveContains(search)

            let reviewMatches =
                reviewFilter == nil ||
                library.annotation(texture).review == reviewFilter

            return categoryMatches && folderMatches && (groupFilter == nil || library.groups[groupFilter ?? "", default: []].contains(texture.id)) &&
                searchMatches && reviewMatches
        }

        switch sorting {
        case .filename:
            return items.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        case .folder:
            return items.sorted {
                $0.relativePath.localizedStandardCompare(
                    $1.relativePath
                ) == .orderedAscending
            }
        case .review:
            return items.sorted {
                let a = library.annotation($0).review.rawValue
                let b = library.annotation($1).review.rawValue
                return a == b ? $0.name < $1.name : a < b
            }
        case .custom:
            let ranks = Dictionary(
                uniqueKeysWithValues:
                    customOrder.enumerated().map { ($0.element, $0.offset) }
            )
            return items.sorted {
                let a = ranks[$0.id] ?? Int.max
                let b = ranks[$1.id] ?? Int.max
                return a == b ? $0.name < $1.name : a < b
            }
        }
    }

    func composeSheet(_ textures: [Texture]) {
        guard !textures.isEmpty else {
            NSSound.beep()
            return
        }

        sheetRequest = SheetRequest(textures: textures)
    }

    var exportTextures: [Texture] {
        let chosen = filtered.filter { selectedIDs.contains($0.id) }
        return chosen.isEmpty ? filtered : chosen
    }

    func select(_ texture: Texture) {
        let flags = NSEvent.modifierFlags

        if !flags.contains(.command),
           !flags.contains(.shift),
           selectedIDs.count == 1,
           selectedIDs.contains(texture.id) {
            clearSelection()
            return
        }

        if flags.contains(.shift),
           let anchorID,
           let a = filtered.firstIndex(where: { $0.id == anchorID }),
           let b = filtered.firstIndex(where: { $0.id == texture.id }) {
            let range = min(a,b)...max(a,b)
            let ids = Set(filtered[range].map(\.id))

            if flags.contains(.command) {
                selectedIDs.formUnion(ids)
            } else {
                selectedIDs = ids
            }
        } else if flags.contains(.command) {
            if selectedIDs.contains(texture.id) {
                selectedIDs.remove(texture.id)
            } else {
                selectedIDs.insert(texture.id)
            }
            anchorID = texture.id
        } else {
            selectedIDs = [texture.id]
            anchorID = texture.id
        }

        selected = selectedIDs.contains(texture.id)
            ? texture
            : filtered.first { selectedIDs.contains($0.id) }
    }

    func selectAll() {
        selectedIDs = Set(filtered.map(\.id))
        selected = selected ?? filtered.first
        anchorID = selected?.id
    }

    func clearSelection() {
        selectedIDs.removeAll()
        selected = nil
        anchorID = nil
    }

    func beginDrag(_ texture: Texture) -> NSItemProvider {
        if !selectedIDs.contains(texture.id) {
            selectedIDs = [texture.id]
            selected = texture
        }

        draggingIDs = filtered
            .filter { selectedIDs.contains($0.id) }
            .map(\.id)

        return NSItemProvider(object: texture.id as NSString)
    }

    func moveSelection(before target: Texture) -> Bool {
        guard !draggingIDs.isEmpty,
              !draggingIDs.contains(target.id) else {
            draggingIDs = []
            return false
        }

        let visible = filtered.map(\.id)
        let moving = Set(draggingIDs)

        // Preserve non-visible textures in the full collection order.
        var order = sorting == .custom && !customOrder.isEmpty
            ? customOrder
            : visible + library.textures.map(\.id).filter {
                !Set(visible).contains($0)
            }

        order.removeAll { moving.contains($0) }

        guard let position = order.firstIndex(of: target.id) else {
            draggingIDs = []
            return false
        }

        order.insert(contentsOf: draggingIDs, at: position)
        customOrder = order
        sorting = .custom
        draggingIDs = []
        return true
    }

    func installKeyboardMonitor() {
        guard keyboardMonitor == nil else { return }

        keyboardMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown
        ) { event in
            // Do not steal editing shortcuts from search or notes.
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }

            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "a" {
                selectAll()
                return nil
            }

            if event.keyCode == 53 {
                clearSelection()
                return nil
            }

            return event
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(
                    min: 180, ideal: 215, max: 270
                )
        } content: {
            gallery
                .navigationSplitViewColumnWidth(
                    min: 400, ideal: 850
                )
        } detail: {
            if let selected {
                Inspector(library: library, texture: selected)
                    .id(selected.id)
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "leaf")
                        .font(.system(size: 38))
                        .foregroundStyle(Color.herbSage)

                    Text("Select a specimen")
                        .font(.system(size: 20, design: .serif))

                    Text("Its details will appear here.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.parchment)
            }
        }
        .onAppear { installKeyboardMonitor() }
        .onDisappear {
            if let keyboardMonitor {
                NSEvent.removeMonitor(keyboardMonitor)
                self.keyboardMonitor = nil
            }
        }
        .onChange(of: library.rootURL) { _ in
            clearSelection()
            folderFilter = nil
            groupFilter = nil
            category = "All textures"
            customOrder = []
            sorting = .filename
        }
        .navigationTitle("Herbarium")
        .tint(.herbSage)
        .foregroundStyle(Color.herbInk)
        .preferredColorScheme(.light)
        .toolbar {
            ToolbarItemGroup {
                Button {
                    selected = nil
                    library.chooseFolder()
                } label: {
                    Label("Open folder", systemImage: "folder")
                }
                .keyboardShortcut("o")

                Button { library.chooseFolder(append: true) } label: {
                    Label("Add images", systemImage: "plus.rectangle.on.rectangle")
                }.help("Add images or folders to this collection")
                Menu {
                    Button("Save collection…") { library.saveCollection() }
                    Button("Open saved collection…") { clearSelection(); folderFilter = nil; groupFilter = nil; library.openCollection() }
                } label: { Label("Collections", systemImage: "books.vertical") }
                Button {
                    composeSheet(exportTextures)
                } label: {
                    Label("Compose sheet", systemImage: "rectangle.grid.2x2")
                }
                .disabled(filtered.isEmpty)
            }
        }
        .sheet(item: $sheetRequest) { request in
            ExportView(textures: request.textures)
                .id(request.id)
        }
        .alert("New group", isPresented: $namingGroup) {
            TextField("Group name", text: $groupName)
            Button("Create") {
                let name = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    library.groups[name] = Array(Set(library.groups[name, default: []] + groupItems.map(\.id)))
                    library.persist()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Herbarium",
            isPresented: Binding(
                get: { library.error != nil },
                set: { if !$0 { library.error = nil } }
            )
        ) {
            Button("OK") { library.error = nil }
        } message: {
            Text(library.error ?? "")
        }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    HerbariumMark()
                        .frame(width: 36, height: 36)
                    Text("Herbarium")
                        .font(.system(size: 25, design: .serif))
                        .foregroundStyle(Color.herbInk)
                }

                Text("A field guide to your texture collections.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)

            List {
                Section("Collection") {
                    Button {
                        folderFilter = nil
                        groupFilter = nil
                        category = "All textures"
                        clearSelection()
                    } label: {
                        HStack {
                            Label("All textures", systemImage: "square.grid.2x2")
                            Spacer()
                            Text(String(library.textures.count))
                                .foregroundStyle(.secondary)
                                .font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(
                        folderFilter == nil
                            ? Color.herbSage.opacity(0.18)
                            : Color.clear
                    )
                }

                Section("Groups") {
                    ForEach(library.groups.keys.sorted(), id: \.self) { name in
                        Button {
                            groupFilter = name; folderFilter = nil; clearSelection()
                        } label: { Label(name, systemImage: "square.stack") }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete group", role: .destructive) {
                                library.groups.removeValue(forKey: name)
                                if groupFilter == name { groupFilter = nil }
                                library.persist()
                            }
                        }
                    }
                }
                Section("Folders") {
                    OutlineGroup(
                        FolderNode.build(textures: library.textures),
                        children: \.children
                    ) { folder in
                        Button {
                            folderFilter = folder.id
                            groupFilter = nil
                            category = "All textures"
                            clearSelection()
                        } label: {
                            HStack {
                                Label(folder.name, systemImage: "folder")
                                Spacer()
                                Text(String(folder.count))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(
                            folderFilter == folder.id
                                ? Color.herbSage.opacity(0.18)
                                : Color.clear
                        )
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("REVIEW")
                    .font(.caption.weight(.semibold))
                    .tracking(2)

                Button {
                    reviewFilter = nil
                } label: {
                    Label("All statuses", systemImage: "tray")
                }
                .buttonStyle(.plain)
                .fontWeight(reviewFilter == nil ? .bold : .regular)

                ForEach(Review.allCases, id: \.self) { review in
                    Button {
                        reviewFilter = reviewFilter == review ? nil : review
                    } label: {
                        HStack {
                            Image(systemName: review.symbol)
                                .foregroundStyle(review.color)

                            Text(review.rawValue)
                                .fontWeight(
                                    reviewFilter == review ? .bold : .regular
                                )

                            Spacer()

                            Text(String(reviewCount(review)))
                            .foregroundStyle(.secondary)
                            .font(.caption.monospacedDigit())
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(Color.parchment)
    }

    func reviewCount(_ review: Review) -> Int {
        library.textures.filter {
            library.annotation($0).review == review
        }.count
    }

    func count(_ category: String) -> Int {
        if category == "All textures" {
            return library.textures.count
        }
        return library.textures.filter {
            $0.category == category
        }.count
    }

    var gallery: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(library.collection)
                        .font(.system(size: 25, design: .serif))

                    Text("\(filtered.count) of \(library.textures.count) specimens · \(selectedIDs.count) selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Picker("Sort", selection: $sorting) {
                    ForEach(GallerySort.allCases, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .frame(width: 155)

                Image(systemName: "square.grid.3x3")
                Slider(value: $thumbnailSize, in: 60...220)
                    .frame(width: 120)
                Image(systemName: "square.grid.2x2")
            }
            .padding(20)

            TextField("Search your specimens...", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 20)
                .padding(.bottom, 16)

            Divider()

            if library.loading {
                ProgressView("Cataloguing specimens...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "books.vertical")
                        .font(.system(size: 48))
                        .foregroundStyle(Color.herbSage)

                    Text("The collection awaits")
                        .font(.system(size: 26, design: .serif))

                    Button("Open texture folder") {
                        library.chooseFolder()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [
                            GridItem(
                                .adaptive(minimum: CGFloat(thumbnailSize + 18)),
                                spacing: 12
                            )
                        ],
                        spacing: 12
                    ) {
                        ForEach(filtered) { texture in
                            TextureCard(
                                texture: texture,
                                annotation: library.annotation(texture),
                                selected: selectedIDs.contains(texture.id)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                select(texture)
                            }
                            .onDrag {
                                beginDrag(texture)
                            }
                            .onDrop(
                                of: [UTType.text],
                                isTargeted: nil
                            ) { _ in
                                moveSelection(before: texture)
                            }
                            .contextMenu {
                                Button("Compose contact sheet") {
                                    composeSheet(
                                        selectedIDs.contains(texture.id)
                                            ? exportTextures
                                            : [texture]
                                    )
                                }
                                Button("Create group from selection") {
                                    groupItems = selectedIDs.contains(texture.id) ? exportTextures : [texture]
                                    groupName = ""
                                    namingGroup = true
                                }
                                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([texture.url]) }
                                Divider()
                                ForEach(Review.allCases, id: \.self) { review in
                                    Button {
                                        let targets = selectedIDs.contains(texture.id)
                                            ? filtered.filter {
                                                selectedIDs.contains($0.id)
                                            }
                                            : [texture]

                                        for target in targets {
                                            var note = library.annotation(target)
                                            note.review = review
                                            library.update(target, note)
                                        }
                                    } label: {
                                        Label(
                                            review.rawValue,
                                            systemImage: review.symbol
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Color.parchment.opacity(0.65))
    }
}

// MARK: - Application

@main
struct HerbariumApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1000, minHeight: 650)
                .onAppear {
                    if let url = Bundle.main.url(forResource: "Herbarium", withExtension: "icns"), let image = NSImage(contentsOf: url) {
                        NSApplication.shared.applicationIconImage = image
                    }
                }
        }
        .defaultSize(width: 1440, height: 900)
    }
}
