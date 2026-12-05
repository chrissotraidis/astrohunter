import SwiftUI
import WebKit

/// The sky as telescope images: CDS's Aladin Lite drawing DSS2 colour HiPS tiles, which zoom from the whole sky down
/// to a single star. Your projects' targets and the stars with known planets are drawn over it, the found target is
/// flown to, and a click passes its position back, as a click on the whole-sky map does.
struct ZoomableSky: NSViewRepresentable {
    let targets: [SkyMap.Dot]
    let hosts: [SkyMap.Dot]
    let chosen: SkyMap.Dot?
    let onClick: (Double, Double) -> Void

    func makeCoordinator() -> Bridge { Bridge() }

    func makeNSView(context: Context) -> WKWebView {
        let contents = WKUserContentController()
        contents.add(context.coordinator, name: "sky")
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = contents
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.setValue(false, forKey: "drawsBackground")
        view.setAccessibilityLabel("Zoomable sky of DSS2 colour images. Click a star to look it up; arrow keys pan, plus and minus zoom.")
        context.coordinator.view = view
        view.loadHTMLString(Self.page, baseURL: URL(string: "https://aladin.cds.unistra.fr/"))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onClick = onClick
        context.coordinator.show(targets: targets, hosts: hosts, chosen: chosen)
    }

    /// Carries clicks from the page to the app, and the overlays from the app to the page once it is ready.
    final class Bridge: NSObject, WKScriptMessageHandler {
        weak var view: WKWebView?
        var onClick: (Double, Double) -> Void = { _, _ in }
        private var ready = false
        private var waiting: String?
        private var sent = ""

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else { return }
            if body["ready"] as? Bool == true {
                ready = true
                if let waiting { send(waiting) }
            } else if let ra = body["ra"] as? Double, let dec = body["dec"] as? Double {
                onClick(ra, dec)
            }
        }

        func show(targets: [SkyMap.Dot], hosts: [SkyMap.Dot], chosen: SkyMap.Dot?) {
            func dots(_ list: [SkyMap.Dot]) -> [[String: Any]] { list.map { ["name": $0.name, "ra": $0.ra, "dec": $0.dec] } }
            var payload: [String: Any] = ["targets": dots(targets), "hosts": dots(hosts)]
            if let chosen { payload["chosen"] = dots([chosen])[0] }
            guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
                  let json = String(data: data, encoding: .utf8), json != sent else { return }
            sent = json
            ready ? send(json) : (waiting = json)
        }

        private func send(_ json: String) {
            waiting = nil
            view?.evaluateJavaScript("show(\(json))")
        }
    }

    private static let page = """
    <!doctype html><html><head><meta charset="utf-8">
    <style>html,body,#sky{margin:0;width:100%;height:100%;background:#070b18;overflow:hidden}</style>
    <script src="https://aladin.cds.unistra.fr/AladinLite/api/v3/latest/aladin.js" charset="utf-8"></script>
    </head><body><div id="sky"></div><script>
    let aladin, hosts, targets, chosen, flownTo = "";
    A.init.then(() => {
      aladin = A.aladin('#sky', {survey: 'CDS/P/DSS2/color', fov: 360, projection: 'AIT', cooFrame: 'ICRSd',
        showReticle: false, showLayersControl: false, showGotoControl: false, showFrame: false, showFullscreenControl: false,
        showZoomControl: true, showCooGridControl: false, showProjectionControl: false, showSettingsControl: false,
        showSimbadPointerControl: false, showShareControl: false, showStatusBar: false, showContextMenu: false,
        showCooLocation: false, showFov: false});
      hosts = A.catalog({name: 'Stars with known planets', sourceSize: 7, color: 'rgba(127,212,255,0.85)', shape: 'circle'});
      targets = A.catalog({name: 'Your projects', sourceSize: 14, color: '#F2C879', shape: 'square'});
      chosen = A.catalog({name: 'Found', sourceSize: 26, color: '#F2A33A', shape: 'cross', displayLabel: true, labelColumn: 'name', labelColor: '#F2A33A', labelFont: '14px -apple-system'});
      aladin.addCatalog(hosts); aladin.addCatalog(targets); aladin.addCatalog(chosen);
      // Thousands of planet hosts crowd the whole sky, so they appear once the view is narrower than 60°.
      const crowd = fov => { (Array.isArray(fov) ? fov[0] : fov) < 60 ? hosts.show() : hosts.hide(); };
      aladin.on('zoomChanged', crowd); crowd(360);
      aladin.on('click', e => { if (e && !e.isDragging && typeof e.ra === 'number') webkit.messageHandlers.sky.postMessage({ra: e.ra, dec: e.dec}); });
      // The keyboard moves the map too: the arrows pan by a tenth of the view, + and − zoom.
      document.addEventListener('keydown', e => {
        const fov = aladin.getFov()[0], [ra, dec] = aladin.getRaDec(), step = fov / 10;
        const across = step / Math.max(Math.cos(dec * Math.PI / 180), 0.1);
        const moves = {ArrowLeft: [across, 0], ArrowRight: [-across, 0], ArrowUp: [0, step], ArrowDown: [0, -step]};
        if (moves[e.key]) { aladin.gotoRaDec((ra + moves[e.key][0] + 360) % 360, Math.max(-90, Math.min(90, dec + moves[e.key][1]))); e.preventDefault(); }
        else if (e.key === '+' || e.key === '=') { aladin.setFoV(fov / 1.5); e.preventDefault(); }
        else if (e.key === '-') { aladin.setFoV(Math.min(360, fov * 1.5)); e.preventDefault(); }
      });
      webkit.messageHandlers.sky.postMessage({ready: true});
      // Aladin's zoom buttons are drawn as icons with no names, so VoiceOver would read them as "button".
      // They stand one above the other: zoom in on top, zoom out below.
      setTimeout(() => {
        const unnamed = [...document.querySelectorAll('#sky button, #sky [role=button]')].filter(b => !b.getAttribute('aria-label'));
        unnamed.sort((a, b) => a.getBoundingClientRect().top - b.getBoundingClientRect().top);
        unnamed.forEach((b, i) => b.setAttribute('aria-label', unnamed.length === 2 ? ['Zoom in', 'Zoom out'][i] : (b.title || 'Map control')));
      }, 1500);
    });
    function show(d) {
      const source = s => A.source(s.ra, s.dec, {name: s.name});
      hosts.removeAll(); hosts.addSources(d.hosts.map(source));
      targets.removeAll(); targets.addSources(d.targets.map(source));
      chosen.removeAll();
      if (d.chosen) {
        chosen.addSources([source(d.chosen)]);
        const key = d.chosen.ra.toFixed(5) + d.chosen.dec.toFixed(5);
        if (key !== flownTo) { flownTo = key; aladin.gotoRaDec(d.chosen.ra, d.chosen.dec); aladin.setFoV(0.35); }
      }
    }
    </script></body></html>
    """
}
