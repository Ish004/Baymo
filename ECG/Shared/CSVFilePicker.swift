import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// The system Files picker for CSV and plain text. Cancel or a failed import does nothing.
    func csvFilePicker(isPresented: Binding<Bool>, onPick: @escaping (URL) -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.commaSeparatedText, .plainText, .xml]) { result in
            if case .success(let url) = result { onPick(url) }
        }
    }
}
