import CifrasCore
import SwiftUI

enum InkToolKind { case pen, highlighter, eraser }

/// Anotações à mão sobre a cifra: traços em unidades do tamanho da fonte, um desenho por número de colunas.
struct SongInkLayer: View {
    let strokes: [InkStroke]
    let unit: CGFloat
    let inking: Bool
    let tool: InkToolKind
    let color: Int64
    let onStrokes: ([InkStroke]) -> Void

    @State private var live: [Double] = []

    private var width: Double { tool == .highlighter ? 0.9 : 0.12 }

    var body: some View {
        Canvas { ctx, _ in
            for s in strokes { draw(&ctx, s.points, Color(argb: s.color), s.width, s.highlighter) }
            if !live.isEmpty && tool != .eraser {
                draw(&ctx, live, Color(argb: tool == .highlighter ? InkPalette.yellow : color), width, tool == .highlighter)
            }
        }
        .allowsHitTesting(inking)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in live += [Double(v.location.x / unit), Double(v.location.y / unit)] }
            .onEnded { _ in finish() }, isEnabled: inking)
    }

    private func finish() {
        let points = live
        live = []
        guard points.count >= 2 else { return }
        if tool == .eraser {
            let kept = strokes.filter { s in
                !stride(from: 0, to: s.points.count - 1, by: 2).contains { i in
                    stride(from: 0, to: points.count - 1, by: 2).contains { j in
                        let dx = s.points[i] - points[j], dy = s.points[i + 1] - points[j + 1]
                        return dx * dx + dy * dy < 0.6 * 0.6
                    }
                }
            }
            if kept.count != strokes.count { onStrokes(kept) }
        } else {
            onStrokes(strokes + [InkStroke(color: tool == .highlighter ? InkPalette.yellow : color, width: width,
                                           points: points, highlighter: tool == .highlighter)])
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ pts: [Double], _ color: Color, _ width: Double, _ highlighter: Bool) {
        guard pts.count >= 2 else { return }
        var path = Path()
        path.move(to: CGPoint(x: pts[0] * unit, y: pts[1] * unit))
        if pts.count == 2 { path.addLine(to: CGPoint(x: pts[0] * unit + 0.1, y: pts[1] * unit)) }
        for i in stride(from: 2, to: pts.count - 1, by: 2) { path.addLine(to: CGPoint(x: pts[i] * unit, y: pts[i + 1] * unit)) }
        ctx.stroke(path, with: .color(highlighter ? color.opacity(0.4) : color),
                   style: StrokeStyle(lineWidth: max(width * unit, 1), lineCap: .round, lineJoin: .round))
    }
}

/// Barra da caneta da cifra.
struct SongInkBar: View {
    @Binding var tool: InkToolKind
    @Binding var color: Int64
    let canUndo: Bool
    let onUndo: () -> Void
    let onClear: () -> Void
    let onDone: () -> Void
    @State private var confirmClear = false

    var body: some View {
        HStack(spacing: 16) {
            toolButton(.pen, "Caneta", "pencil.tip")
            toolButton(.highlighter, "Marca-texto", "highlighter")
            toolButton(.eraser, "Borracha", "eraser")
            Divider().frame(height: 24)
            ForEach([InkPalette.red, InkPalette.blue, InkPalette.black], id: \.self) { c in
                Button { color = c; tool = .pen } label: {
                    Circle().fill(Color(argb: c)).frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.white, lineWidth: color == c && tool == .pen ? 3 : 0))
                        .overlay(Circle().stroke(Color.secondary, lineWidth: 1))
                }
            }
            Divider().frame(height: 24)
            Button("Desfazer", systemImage: "arrow.uturn.backward", action: onUndo).disabled(!canUndo)
            Button("Limpar", systemImage: "trash") { confirmClear = true }.disabled(!canUndo)
            Spacer()
            Button("Pronto", action: onDone).buttonStyle(.borderedProminent)
        }
        .labelStyle(.iconOnly)
        .padding(.horizontal, 20).padding(.vertical, 8)
        .background(.bar)
        .confirmationDialog("Apagar as anotações deste desenho?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Limpar", role: .destructive, action: onClear)
            Button("Cancelar", role: .cancel) {}
        }
    }

    private func toolButton(_ t: InkToolKind, _ label: String, _ icon: String) -> some View {
        Button(label, systemImage: icon) { tool = t }
            .tint(tool == t ? Palette.orange : nil)
            .buttonStyle(.bordered)
    }
}
