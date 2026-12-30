import CifrasCore
import SwiftUI

/// Mostra uma cifra: acordes sobre a letra, alinhados por coluna (fonte monoespaçada),
/// rótulos de seção coloridos e tablaturas, em 1 a 3 colunas.
struct ChordSheetView: View {
    let content: SongContent
    var fontSize: CGFloat = 18
    var columns: Int = 1
    var chordColor: Color?
    /// Partes recolhidas (por `Section.key`); tocar na etiqueta chama `onToggle`.
    var collapsed: Set<Int> = []
    var onToggle: ((Int) -> Void)?

    @Environment(\.colorScheme) private var scheme
    @AppStorage(Prefs.fontStyle) private var fontStyle = "mono"
    @AppStorage(Prefs.chordColor) private var chordPref = ""
    /// Sem cor escolhida, os acordes usam a cor das cifras.
    @AppStorage(Prefs.colorSongs) private var songsPref = ""
    @AppStorage(Prefs.chordStyle) private var chordStyle = "color"

    private var color: Color { chordColor ?? Color(pref: chordPref) ?? AreaStyle.color(.accent, Color(pref: songsPref) ?? Palette.orange, dark: scheme == .dark) }
    private var proportional: Bool { fontStyle == "prop" }

    /// Acorde colorido, com fundo marcado se for o estilo escolhido.
    @ViewBuilder private func chordText(_ text: String, _ font: Font) -> some View {
        if chordStyle == "badge" {
            Text(text).font(font.bold()).foregroundStyle(color)
                .padding(.horizontal, 3).background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
        } else {
            Text(text).font(font.bold()).foregroundStyle(color)
        }
    }

    var body: some View {
        let parts = columns > 1 ? SheetColumns.split(SheetColumns.withoutTabs(content), columns: columns) : [content]
        HStack(alignment: .top, spacing: fontSize * 2) {
            ForEach(parts.indices, id: \.self) { i in
                column(parts[i])
            }
        }
    }

    private func column(_ part: SongContent) -> some View {
        VStack(alignment: .leading, spacing: fontSize * 0.25) {
            ForEach(part.sections.indices, id: \.self) { s in
                let section = part.sections[s]
                VStack(alignment: .leading, spacing: 0) {
                    if let label = section.label {
                        sectionLabel(label, section.type, key: section.key, canFold: SectionFolding.canFold(section))
                    }
                    ForEach(section.lines.indices, id: \.self) { l in
                        lineView(section.lines[l])
                    }
                }
                .padding(.bottom, fontSize * 0.6)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func sectionLabel(_ label: String, _ type: SectionType, key: Int, canFold: Bool) -> some View {
        let color = Palette.section(type, dark: scheme == .dark)
        let folded = collapsed.contains(key)
        let chip = HStack(spacing: 4) {
            if onToggle != nil && canFold {
                Image(systemName: folded ? "chevron.right" : "chevron.down").font(.system(size: fontSize * 0.6, weight: .bold))
            }
            Text(type == .chorus ? label.uppercased() : label)
        }
        .font(.system(size: fontSize * 0.85, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(color.opacity(0.12), in: Capsule())
        .padding(.bottom, fontSize * 0.3)
        if let onToggle, canFold {
            Button { onToggle(key) } label: { chip }.buttonStyle(.plain)
        } else {
            chip
        }
    }

    @ViewBuilder
    private func lineView(_ line: Line) -> some View {
        let mono = Font.system(size: fontSize, design: .monospaced)
        switch line {
        case .tab(let text):
            Text(text).font(mono).foregroundStyle(Palette.tab(dark: scheme == .dark))
        case .comment(let text):
            Text(text).font(mono).italic()
        case .chords(let l) where l.isBlank:
            Text(" ").font(mono)
        case .chords(let l) where proportional:
            // Fonte proporcional: cada trecho da letra leva o acorde dele em cima.
            let body = Font.system(size: fontSize)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(l.segments.indices, id: \.self) { i in
                    let seg = l.segments[i]
                    VStack(alignment: .leading, spacing: 0) {
                        if l.hasChords {
                            if let chord = seg.chord { chordText(chord + " ", body) } else { Text(" ").font(body) }
                        }
                        Text(seg.lyric).font(body)
                    }
                }
            }
        case .chords:
            let rows = ChordSheetFormatter.formatLine(line)
            let hasChords = { if case .chords(let c) = line { c.hasChords } else { false } }()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    if hasChords && r == 0 {
                        chordText(rows[r], mono)
                    } else {
                        Text(rows[r]).font(mono)
                    }
                }
            }
            .lineSpacing(fontSize * 0.25)
        }
    }
}
