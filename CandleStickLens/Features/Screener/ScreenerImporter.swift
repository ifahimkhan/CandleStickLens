import SwiftUI
import UniformTypeIdentifiers

/// A parsed screener file waiting in the import sheet.
struct ImportedScreener: Identifiable {
    let id = UUID()
    let file: ScreenerFile
}

/// Reads a picked CSV off the main actor. The URL comes from the file importer, so it is security-scoped.
nonisolated enum ScreenerFileLoader {
    @concurrent
    static func load(_ url: URL) async throws -> ScreenerFile {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try ScreenerCSV.parse(Data(contentsOf: url), fileName: url.lastPathComponent)
    }
}

/// File importer → `ScreenerImportView`, with a readable alert when the file can't be used. Attach it to a screen's
/// content (not to a toolbar item) and flip `isPresented` from a toolbar button.
struct ScreenerImporterModifier: ViewModifier {
    @Binding var isPresented: Bool
    @State private var imported: ImportedScreener?
    @State private var errorMessage: String?

    private var isShowingError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $isPresented,
                allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]
            ) { result in
                switch result {
                case let .success(url):
                    Task { await load(url) }
                case let .failure(error):
                    errorMessage = error.localizedDescription
                }
            }
            .sheet(item: $imported) { imported in
                ScreenerImportView(file: imported.file)
            }
            .alert("Couldn't import the CSV", isPresented: isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private func load(_ url: URL) async {
        do {
            imported = ImportedScreener(file: try await ScreenerFileLoader.load(url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension View {
    /// Presents the screener CSV import flow (D19) while `isPresented` is true.
    func screenerImporter(isPresented: Binding<Bool>) -> some View {
        modifier(ScreenerImporterModifier(isPresented: isPresented))
    }
}
