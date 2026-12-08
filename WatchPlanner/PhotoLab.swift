#if DEBUG
import PhotosUI
import SwiftUI

// Only in test builds: try the goal photos without changing your goal. Under ... > Fotolab you pick
// another kind of goal, or a photo of your own that then shows in the goal's two tones. Nothing is
// stored: closing the app brings your own goal back. Its words are not translated, as nobody
// else sees them.

@Observable
final class PhotoLab {
    static let shared = PhotoLab()

    /// Shown instead of the kind your goal has.
    var style: GoalStyle?
    /// Shown instead of the kind's own photo.
    var photo: UIImage?
    /// Where the runner stands in your own photo, from left (0) to right (1).
    var focus: CGFloat = 0.5
}

extension GoalStyle {
    var labName: String {
        switch self {
        case .trail: "Trail"
        case .short: "5 of 10 km"
        case .half: "Halve marathon"
        case .marathon: "Marathon"
        case .start: "Beginnen met lopen"
        case .fit: "Fit worden"
        case .race: "Andere race"
        }
    }
}

/// The Fotolab menu, inside the goal's ... menu.
struct PhotoLabMenu: View {
    @Binding var picking: Bool
    @Bindable private var lab = PhotoLab.shared

    var body: some View {
        Menu {
            Picker(selection: $lab.style) {
                Text(verbatim: "Mijn eigen doel").tag(GoalStyle?.none)
                ForEach(GoalStyle.allCases, id: \.self) { Text(verbatim: $0.labName).tag(GoalStyle?.some($0)) }
            } label: {
                Text(verbatim: "Soort doel")
            }
            Button { picking = true } label: {
                Label { Text(verbatim: "Kies een foto…") } icon: { Image(systemName: "photo") }
            }
            if lab.photo != nil {
                Picker(selection: $lab.focus) {
                    Text(verbatim: "Loper links").tag(CGFloat(0.3))
                    Text(verbatim: "Loper midden").tag(CGFloat(0.5))
                    Text(verbatim: "Loper rechts").tag(CGFloat(0.7))
                } label: {
                    Text(verbatim: "Waar staat de loper")
                }
                Button(role: .destructive) { lab.photo = nil } label: {
                    Label { Text(verbatim: "Eigen foto weg") } icon: { Image(systemName: "xmark") }
                }
            }
        } label: {
            Label { Text(verbatim: "Fotolab") } icon: { Image(systemName: "flask") }
        }
    }
}

/// Picks a photo from the library for the lab.
struct PhotoLabPicker: ViewModifier {
    @Binding var picking: Bool
    @State private var item: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $picking, selection: $item, matching: .images)
            .onChange(of: item) {
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        PhotoLab.shared.focus = 0.5
                        PhotoLab.shared.photo = Self.upright(image)
                    }
                    self.item = nil
                }
            }
    }

    /// Turned the right way up and at most 1600 points wide, like the app's own photos.
    private static func upright(_ image: UIImage) -> UIImage {
        let scale = min(1, 1600 / max(1, image.size.width))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
#endif
