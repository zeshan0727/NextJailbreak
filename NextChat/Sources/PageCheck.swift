import SwiftUI
import WebKit

// Keep only fixed diagnostic categories. The page gets no native message handler.
// No messages, titles, raw errors, stacks, URLs, storage or network requests are exported.
enum PageProbe {
    static let install = #"""
    (function () {
      'use strict';
      function allowed() {
        return location.origin === 'https://chatgpt.com' &&
          !/^\/(?:auth|api|oauth|login|signup|account|verify|payments|checkout)/i.test(location.pathname);
      }
      if (!allowed()) return;
      var events = [], started = Date.now();
      var features = {
        'toSorted': typeof Array.prototype.toSorted,
        'toReversed': typeof Array.prototype.toReversed,
        'toSpliced': typeof Array.prototype.toSpliced,
        'findLast': typeof Array.prototype.findLast,
        'Object.groupBy': typeof Object.groupBy,
        'Map.groupBy': typeof Map.groupBy,
        'withResolvers': typeof Promise.withResolvers,
        'Promise.try': typeof Promise.try,
        'structuredClone': typeof window.structuredClone,
        'AbortSignal.any': typeof window.AbortSignal === 'function' ? typeof AbortSignal.any : 'undefined',
        'URL.canParse': typeof URL.canParse,
        'URL.parse': typeof URL.parse,
        'URLPattern': typeof window.URLPattern,
        'Intl.Segmenter': typeof Intl.Segmenter,
        'requestIdleCallback': typeof window.requestIdleCallback,
        'showPopover': typeof HTMLElement.prototype.showPopover,
        'startViewTransition': typeof document.startViewTransition,
        'ResizeObserver': typeof window.ResizeObserver,
        'TextDecoderStream': typeof window.TextDecoderStream,
        'replaceChildren': typeof Element.prototype.replaceChildren
      };
      var names = Object.keys(features);
      function record(code) {
        if (events.length < 16 && allowed() && events.indexOf(code) === -1) events.push(code);
      }
      function classify(kind, error, fallback) {
        try {
          var m = (typeof fallback === 'string' && fallback) ||
            (typeof error === 'string' ? error : (error && error.message)) || '';
          m = typeof m === 'string' ? m.slice(0, 512) : '';
          var feature = names.find(function (n) { return m.indexOf(n) !== -1; });
          var reason = feature || (/regular expression|regexp/i.test(m) ? 'regexp' :
            /module script|dynamically imported|importing a module|chunkload|loading chunk/i.test(m) ? 'module' :
            /unexpected token|syntaxerror|unexpected identifier/i.test(m) ? 'syntax' :
            /is not a function/i.test(m) ? 'missing function' :
            /can't find variable|is not defined/i.test(m) ? 'missing global' :
            /load failed|failed to fetch|networkerror/i.test(m) ? 'network' :
            /hydrat|react error #4(18|23|25)/i.test(m) ? 'hydration' :
            /securityerror|access is denied|operation is insecure/i.test(m) ? 'security' :
            /script error/i.test(m) ? 'opaque script' : 'other');
          var name = error && error.name;
          var type = ['TypeError','SyntaxError','ReferenceError','RangeError','SecurityError','AbortError'].indexOf(name) >= 0 ? name : 'error';
          record(kind + ' ' + type + ' ' + reason);
        } catch (_) { record('unclassified'); }
      }
      window.addEventListener('error', function (event) {
        if (!allowed()) return;
        var tag = event.target && event.target.tagName;
        if (tag === 'SCRIPT') return record('script failed');
        if (tag === 'LINK') return record('link failed');
        if (event.target === window) classify('JS', event.error, event.message);
      }, true);
      window.addEventListener('unhandledrejection', function (e) {
        if (allowed()) classify('Promise', e.reason);
      });
      document.addEventListener('securitypolicyviolation', function (e) {
        if (e.disposition === 'enforce') record('CSP blocked resource');
      });
      function state(selector) {
        var node = document.querySelector(selector);
        if (!node) return 'missing';
        if (node.getClientRects().length === 0) return 'hidden';
        if (node.disabled || node.readOnly || node.getAttribute('aria-disabled') === 'true' ||
            node.closest('[inert]') || getComputedStyle(node).pointerEvents === 'none') return 'disabled';
        return 'present';
      }
      Object.defineProperty(window, '__nc20PageCheck', {value:function () {
        if (!allowed()) return null;
        return {
          age:Math.max(0,Math.floor((Date.now()-started)/1000)),
          ready:document.readyState,
          scripts:document.scripts.length,
          composer:state('#prompt-textarea,textarea[name="prompt-textarea"],form [contenteditable="true"],main textarea'),
          send:state('#composer-submit-button,[data-testid="send-button"],[data-testid*="composer-send"],button[aria-label="Send prompt" i]'),
          model:state('[data-testid*="model-switcher"],[data-testid*="model-selector"],button[aria-label*="model" i]'),
          missing:names.filter(function(n){return features[n] === 'undefined';}),
          events:events.slice()
        };
      }});
    })();
    """#
    static let read = "typeof window.__nc20PageCheck === 'function' ? window.__nc20PageCheck() : null"
    static let features = Set(["toSorted","toReversed","toSpliced","findLast","Object.groupBy","Map.groupBy","withResolvers","Promise.try","structuredClone","AbortSignal.any","URL.canParse","URL.parse","URLPattern","Intl.Segmenter","requestIdleCallback","showPopover","startViewTransition","ResizeObserver","TextDecoderStream","replaceChildren"])
    static let allowed: Set<String> = {
        var values: Set<String> = ["script failed","link failed","CSP blocked resource","unclassified"]
        let reasons = features.union(["regexp","module","syntax","missing function","missing global","network","hydration","security","opaque script","other"])
        for source in ["JS","Promise"] {
            for type in ["TypeError","SyntaxError","ReferenceError","RangeError","SecurityError","AbortError","error"] {
                for reason in reasons { values.insert("\(source) \(type) \(reason)") }
            }
        }
        return values
    }()

    static func format(_ result: Any?) -> String {
        guard let data = result as? [String:Any] else {
            return "No page sample. Open ChatGPT in Direct mode and wait for the page to load."
        }
        func pick(_ key: String, _ options: [String] = ["missing","present","disabled","hidden"]) -> String {
            guard let value = data[key] as? String, options.contains(value) else { return "unknown" }
            return value
        }
        func count(_ key: String) -> String {
            guard let n = data[key] as? Int, (0...999999).contains(n) else { return "?" }
            return String(n)
        }
        let events = (data["events"] as? [String] ?? []).prefix(16).filter { allowed.contains($0) }
        let missing = (data["missing"] as? [String] ?? []).prefix(features.count).filter { features.contains($0) }
        let ready = pick("ready", ["loading","interactive","complete"])
        return [
            "Document \(ready) · \(count("age"))s · \(count("scripts")) script tags",
            "Composer \(pick("composer")) · Send \(pick("send")) · Model \(pick("model"))",
            "Page errors\n" + (events.isEmpty ? "None captured" : events.joined(separator: "\n")),
            "Unavailable APIs\n" + (missing.isEmpty ? "None detected" : missing.joined(separator: ", "))
        ].joined(separator: "\n\n")
    }
}

struct PageCheckView: View {
    @ObservedObject var browser: Browser
    @State private var sample = "Checking page…"
    @State private var request = UUID()
    @State private var copied = false
    private var report: String {
        "Next Chat 1.0.0 (20) · iOS \(UIDevice.current.systemVersion)\nNetwork \(browser.online ? "available" : "offline") · \(browser.pageStage)\n\n" + sample
    }

    private func refresh() {
        copied = false
        let id = UUID()
        request = id
        let view = browser.web
        guard view.url?.scheme == "https", view.url?.host == "chatgpt.com" else {
            sample = "No ChatGPT page available in Direct mode."
            return
        }
        sample = "Checking page…"
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            if request == id { sample = "WebKit did not respond within 5 seconds." }
        }
        view.evaluateJavaScript(PageProbe.read) { [weak view] value, error in
            guard request == id else { return }
            request = UUID()
            guard let view = view, view === browser.web else { sample = "Tab changed. Refresh the report."; return }
            if let error = error {
                sample = "Page check failed · code \((error as NSError).code)"
            } else {
                sample = PageProbe.format(value)
            }
        }
    }

    var body: some View {
        List {
            Section {
                Button { refresh() } label: { Label("Refresh report", systemImage: "arrow.clockwise") }
                Button {
                    UIPasteboard.general.setItems([["public.utf8-plain-text": report]], options: [.localOnly: true])
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy report", systemImage: copied ? "checkmark" : "doc.on.doc") }
                ShareLink(item: report) { Label("Share report", systemImage: "square.and.arrow.up") }
            } footer: {
                Text("Use Direct mode. Wait 15 seconds after opening ChatGPT, then refresh. The report excludes chats, URLs and account details.")
            }
            Section("Current tab") {
                Text(report).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            }
            Section {
                Text("A missing control can mean the page layout changed. Missing APIs only matter if the page tries to use them. Some script failures are hidden by WebKit.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Page diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refresh() }
        .onDisappear { request = UUID() }
    }
}
