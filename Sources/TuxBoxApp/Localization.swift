import Foundation

private let appLocalizationBundle: Bundle = {
    if let resourceURL = Bundle.main.resourceURL?
        .appendingPathComponent("TuxBoxMac_TuxBoxApp.bundle", isDirectory: true),
        let bundle = Bundle(url: resourceURL)
    {
        return bundle
    }
    return .module
}()

/// Localizes application chrome from the SwiftPM resource bundle.
///
/// Configuration values, profile/application names, and physical key labels
/// deliberately bypass this helper so they are never translated.
func appLocalized(_ key: String) -> String {
    appLocalizationBundle.localizedString(forKey: key, value: key, table: nil)
}
