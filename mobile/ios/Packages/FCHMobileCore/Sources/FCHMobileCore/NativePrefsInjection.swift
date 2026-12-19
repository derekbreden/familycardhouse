import Foundation

/// Builds safe JavaScript snippets that inject `window.__FCH_NATIVE_PREFS__` and `window.fchNative`
/// into an origin-confined `WKWebView` without reloading the card table or interrupting video.
public enum NativePrefsInjection {
    public static let messageHandlerName = "fchNative"

    public static func bootstrapScript(prefs: PersonalPrefs, allowedOrigin: HouseOrigin) -> String {
        let prefsJSON = safeJSONLiteral(prefs)
        let originJSON = safeStringLiteral(allowedOrigin.displayString)
        return """
        (function() {
          if (window.location.origin !== \(originJSON)) { return; }
          var prefs = \(prefsJSON);
          window.__FCH_NATIVE_PREFS__ = Object.freeze(Object.assign({}, prefs));
          if (!window.fchNative) {
            window.fchNative = Object.freeze({
              platform: "ios",
              getPersonalPrefs: function() { return Object.assign({}, window.__FCH_NATIVE_PREFS__); },
              savePersonalPrefs: function(nextPrefs) {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                  window.webkit.messageHandlers.\(messageHandlerName).postMessage({
                    action: "save_prefs",
                    prefs: nextPrefs
                  });
                }
              },
              openPersonalPrefs: function() {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageHandlerName)) {
                  window.webkit.messageHandlers.\(messageHandlerName).postMessage({
                    action: "open_prefs"
                  });
                }
              }
            });
          }
          document.documentElement.setAttribute("data-native-shell", "ios");
          document.documentElement.setAttribute("data-handedness", prefs.handedness || "right");
          document.documentElement.setAttribute("data-index-size", prefs.index_size || "large");
          document.documentElement.setAttribute("data-high-contrast", prefs.high_contrast ? "true" : "false");
          window.dispatchEvent(new CustomEvent("fch:native-prefs", { detail: window.__FCH_NATIVE_PREFS__ }));
        })();
        """
    }

    public static func updateScript(prefs: PersonalPrefs) -> String {
        let prefsJSON = safeJSONLiteral(prefs)
        return """
        (function() {
          var prefs = \(prefsJSON);
          window.__FCH_NATIVE_PREFS__ = Object.freeze(Object.assign({}, prefs));
          document.documentElement.setAttribute("data-handedness", prefs.handedness || "right");
          document.documentElement.setAttribute("data-index-size", prefs.index_size || "large");
          document.documentElement.setAttribute("data-high-contrast", prefs.high_contrast ? "true" : "false");
          window.dispatchEvent(new CustomEvent("fch:native-prefs", { detail: window.__FCH_NATIVE_PREFS__ }));
        })();
        """
    }

    private static func safeJSONLiteral(_ prefs: PersonalPrefs) -> String {
        let raw = (try? prefs.jsonString()) ?? "{}"
        return escapeForInlineJS(raw)
    }

    private static func safeStringLiteral(_ value: String) -> String {
        let data = (try? JSONEncoder().encode(value)) ?? Data("\"\"".utf8)
        let raw = String(data: data, encoding: .utf8) ?? "\"\""
        return escapeForInlineJS(raw)
    }

    private static func escapeForInlineJS(_ json: String) -> String {
        json
            .replacingOccurrences(of: "</", with: "<\\/")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
