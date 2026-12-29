import Foundation

/// Resolves localized strings from `CurfewWidget`'s own String Catalog.
///
/// Using an anchor class inside the widget source ensures `CurfewWidgetStrings`
/// reads `CurfewWidget.appex` inside the extension and `CurfewTests.xctest`
/// when `CurfewWidgetFace.swift` is compiled into unit tests.
enum CurfewWidgetStrings {
    static let bundle = Bundle(for: CurfewWidgetResourceAnchor.self)

    static func string(
        _ key: String.LocalizationValue,
        locale: Locale = .autoupdatingCurrent,
        comment: StaticString
    ) -> String {
        var resource = LocalizedStringResource(
            key,
            table: "Localizable",
            locale: locale,
            bundle: .atURL(bundle.bundleURL),
            comment: comment
        )
        resource.locale = locale
        return String(localized: resource)
    }

    static func resource(
        _ key: String.LocalizationValue,
        comment: StaticString
    ) -> LocalizedStringResource {
        LocalizedStringResource(
            key,
            table: "Localizable",
            bundle: .atURL(bundle.bundleURL),
            comment: comment
        )
    }
}

private final class CurfewWidgetResourceAnchor {}
