import AppKit
import CurfewAtmosphere
import CurfewKit
import Foundation
import SwiftUI

extension HorizonCustomizationStudioView {
    /// Copies a user-selected lock background image into Curfew's local store,
    /// activates it on the Lock preview, and retires the previous copy.
    func importImage(_ result: Result<URL, Error>) async {
        imageError = nil
        guard case .success(let source) = result else { return }
        let directory = model.restBackgroundDirectory
        let oldFilename = model.restAppearance.ownedImageFilename
        do {
            let imported = try await Task.detached(priority: .userInitiated) {
                let granted = source.startAccessingSecurityScopedResource()
                defer {
                    if granted {
                        source.stopAccessingSecurityScopedResource()
                    }
                }
                return try RestBackgroundImageStore(directory: directory).importImage(from: source)
            }.value
            guard !Task.isCancelled else { return }
            let filename = imported.lastPathComponent
            applyThemeChange {
                $0.background = .image
                $0.ownedImageFilename = filename
            }
            if let oldFilename, oldFilename != filename {
                try? RestBackgroundImageStore(directory: directory)
                    .removeImage(at: directory.appendingPathComponent(oldFilename))
            }
            switchScene(.lock)
        } catch {
            imageError = error.localizedDescription
        }
    }

    /// Removes the custom background image and falls back to the Horizon sky.
    func removeImage() {
        let oldFilename = model.restAppearance.ownedImageFilename
        let directory = model.restBackgroundDirectory
        applyThemeChange {
            $0.background = .atmosphere
            $0.ownedImageFilename = nil
        }
        if let oldFilename {
            try? RestBackgroundImageStore(directory: directory)
                .removeImage(at: directory.appendingPathComponent(oldFilename))
        }
    }
}

/// Applies `matchedGeometryEffect` only when motion is enabled.
struct OptionalMatchedGeometryEffect: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}
