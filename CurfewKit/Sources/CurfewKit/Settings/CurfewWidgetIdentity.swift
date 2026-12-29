import Foundation

public enum CurfewWidgetIdentity {
    /// WidgetKit `kind`. Flavor-suffixed so a development build's timelines stay
    /// distinct from production. The app and the widget extension resolve the
    /// same flavor (the widget's `…curfew.dev.widget` bundle id still carries
    /// the `dev` segment), so the two sides always agree on the value.
    public static let kind = "studio.hypertext.curfew\(CurfewFlavor.current.storageIdentifierSuffix).widget"

    /// Control Center control `kind`, flavor-suffixed the same way, so the app
    /// can reload the control alongside the widget.
    public static let controlKind =
        "studio.hypertext.curfew\(CurfewFlavor.current.storageIdentifierSuffix).control"

    /// Control Center control `kind` for requesting more time during a warning.
    public static let moreTimeControlKind =
        "studio.hypertext.curfew\(CurfewFlavor.current.storageIdentifierSuffix).control.more-time"
}
