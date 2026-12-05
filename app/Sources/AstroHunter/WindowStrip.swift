import SwiftUI

/// Every predicted window of a revealed prediction in one row, grouped by sector and coloured by what it showed, with a
/// count of each result under it. Pressing a window picks it for the light curve, the pixels and the chart below.
struct WindowStrip: View {
    let windows: [JSON]
    let selected: Double?
    let pick: (Double) -> Void

    private var sectors: [(sector: String, windows: [JSON])] {
        var order: [String] = []
        var grouped: [String: [JSON]] = [:]
        for w in windows {
            let sector = w["sector"] as? String ?? "?"
            if grouped[sector] == nil { order.append(sector) }
            grouped[sector, default: []].append(w)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }

    /// Each result with how many windows showed it, most telling first.
    private var tally: [(id: String, words: String, count: Int)] {
        let order = ["both_dim", "dims", "lands", "disagree", "misses", "within_noise", "no_dip", "nothing_there", "too_little_data"]
        var counts: [String: (words: String, count: Int)] = [:]
        for w in windows {
            let id = w["state"] as? String ?? ""
            counts[id] = (w["words"] as? String ?? id, (counts[id]?.count ?? 0) + 1)
        }
        return counts.map { (id: $0.key, words: $0.value.words, count: $0.value.count) }
            .sorted { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 14) {
                    ForEach(sectors, id: \.sector) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 4) {
                                ForEach(Array(group.windows.enumerated()), id: \.offset) { _, w in cell(w) }
                            }
                            Text("S\(group.sector)").font(.system(size: 11 * Theme.scale, weight: .medium).monospacedDigit()).foregroundStyle(Theme.faint)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Flow(spacing: 12) {
                ForEach(tally, id: \.id) { item in
                    let style = StarView.style(item.id)
                    HStack(spacing: 6) {
                        Image(systemName: style.icon).foregroundStyle(style.color)
                        Text(item.words).foregroundStyle(Theme.dim)
                        Text("\(item.count)").fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.text)
                    }
                    .font(.system(size: 12 * Theme.scale))
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    private func cell(_ w: JSON) -> some View {
        let center = w["center"] as? Double ?? 0
        let style = StarView.style(w["state"] as? String ?? "")
        let on = selected == center
        let thin = w["state"] as? String == "too_little_data"
        return Button { pick(center) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(thin ? Color.clear : style.color.opacity(on ? 0.9 : 0.55))
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(on ? Theme.text : thin ? Theme.faint.opacity(0.6) : Color.clear,
                                  style: StrokeStyle(lineWidth: on ? 2 : 1, dash: thin && !on ? [3, 2] : []))
            }
            .frame(width: 26, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(String(format: "Sector %@, BTJD %.3f: %@", w["sector"] as? String ?? "?", center, w["words"] as? String ?? ""))
        .accessibilityLabel("Sector \(w["sector"] as? String ?? ""), \(w["words"] as? String ?? "")")
        .animation(Motion.ease(0.15), value: on)
    }
}
