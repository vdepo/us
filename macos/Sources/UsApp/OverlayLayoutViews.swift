import AppKit
import SwiftUI

private struct OverlayContentSizeKey: PreferenceKey {
    nonisolated(unsafe) static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 || next.height > 0 {
            value = next
        }
    }
}

struct DraggableOverlayAnchor<Content: View>: View {
    private struct SafeBounds {
        let minX: CGFloat
        let maxX: CGFloat
        let minY: CGFloat
        let maxY: CGFloat
    }

    @Environment(\.colorScheme) private var colorScheme
    @Binding var normalizedPosition: RoomStore.NormalizedPosition?
    let isEditing: Bool
    let label: String
    let defaultAlignment: Alignment
    let safeInsets: EdgeInsets
    let edgeMargin: CGSize
    @ViewBuilder let content: () -> Content

    @State private var dragTranslation: CGSize = .zero
    @State private var isDragging: Bool = false
    @State private var contentSize: CGSize = .zero
    @State private var snappedGuideX: CGFloat? = nil
    @State private var snappedGuideY: CGFloat? = nil
    @State private var lastSnapKey: String = ""

    private var snapThreshold: CGFloat { 14 }

    init(
        normalizedPosition: Binding<RoomStore.NormalizedPosition?>,
        isEditing: Bool,
        label: String,
        defaultAlignment: Alignment,
        safeInsets: EdgeInsets = EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12),
        edgeMargin: CGSize = CGSize(width: 34, height: 34),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self._normalizedPosition = normalizedPosition
        self.isEditing = isEditing
        self.label = label
        self.defaultAlignment = defaultAlignment
        self.safeInsets = safeInsets
        self.edgeMargin = edgeMargin
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let useExplicitPosition = normalizedPosition != nil || isEditing

            if useExplicitPosition {
                let halfW = contentSize.width > 1 ? contentSize.width / 2 : edgeMargin.width
                let halfH = contentSize.height > 1 ? contentSize.height / 2 : edgeMargin.height
                let bounds = resolvedBounds(in: size, halfW: halfW, halfH: halfH)
                let basePoint = resolvedCenter(in: bounds)
                let rawX = min(max(bounds.minX, basePoint.x + dragTranslation.width), bounds.maxX)
                let rawY = min(max(bounds.minY, basePoint.y + dragTranslation.height), bounds.maxY)
                let snapped = isDragging ? snapPoint(x: rawX, y: rawY, in: bounds) : (rawX, rawY, nil as CGFloat?, nil as CGFloat?, "")
                let clampedX = snapped.0
                let clampedY = snapped.1
                let labelBelow = (clampedY - halfH) < (safeInsets.top + 24)

                ZStack {
                    if isEditing && isDragging {
                        if let gx = snappedGuideX {
                            Path { p in
                                p.move(to: CGPoint(x: gx, y: safeInsets.top))
                                p.addLine(to: CGPoint(x: gx, y: size.height - safeInsets.bottom))
                            }
                            .stroke(AppPalette.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .allowsHitTesting(false)
                        }
                        if let gy = snappedGuideY {
                            Path { p in
                                p.move(to: CGPoint(x: safeInsets.leading, y: gy))
                                p.addLine(to: CGPoint(x: size.width - safeInsets.trailing, y: gy))
                            }
                            .stroke(AppPalette.accent.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .allowsHitTesting(false)
                        }
                    }

                    pillContent(
                        labelBelow: labelBelow,
                        bounds: bounds,
                        basePoint: basePoint
                    )
                    .position(x: clampedX, y: clampedY)
                }
            } else {
                measuredContent
                    .padding(safeInsets)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: defaultAlignment)
            }
        }
        .coordinateSpace(name: "overlayAnchorCanvas")
        .onPreferenceChange(OverlayContentSizeKey.self) { newSize in
            if abs(newSize.width - contentSize.width) > 0.5 || abs(newSize.height - contentSize.height) > 0.5 {
                contentSize = newSize
            }
        }
        .onChange(of: isEditing) { _, editing in
            if !editing {
                isDragging = false
                dragTranslation = .zero
                snappedGuideX = nil
                snappedGuideY = nil
                lastSnapKey = ""
            }
        }
    }

    private var measuredContent: some View {
        content()
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: OverlayContentSizeKey.self, value: geo.size)
                }
            )
    }

    @ViewBuilder
    private func pillContent(
        labelBelow: Bool,
        bounds: SafeBounds,
        basePoint: CGPoint
    ) -> some View {
        if isEditing {
            measuredContent
                .allowsHitTesting(false)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppPalette.accent.opacity(isDragging ? 0.22 : 0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    AppPalette.accent,
                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
                                )
                        )
                        .padding(-4)
                        .allowsHitTesting(false)
                }
                .overlay(alignment: labelBelow ? .bottom : .top) {
                    Text(label)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(AppPalette(colorScheme: colorScheme).accentForeground)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppPalette.accent.opacity(0.92)))
                        .offset(y: labelBelow ? 22 : -22)
                        .allowsHitTesting(false)
                }
                .padding(4)
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .scaleEffect(isDragging ? 1.03 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isDragging)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("overlayAnchorCanvas"))
                        .onChanged { value in
                            isDragging = true
                            dragTranslation = value.translation
                            let rawX = min(max(bounds.minX, basePoint.x + value.translation.width), bounds.maxX)
                            let rawY = min(max(bounds.minY, basePoint.y + value.translation.height), bounds.maxY)
                            let res = snapPoint(x: rawX, y: rawY, in: bounds)
                            snappedGuideX = res.2
                            snappedGuideY = res.3
                            if res.4 != lastSnapKey {
                                if !res.4.isEmpty {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                }
                                lastSnapKey = res.4
                            }
                        }
                        .onEnded { value in
                            isDragging = false
                            let rawX = min(max(bounds.minX, basePoint.x + value.translation.width), bounds.maxX)
                            let rawY = min(max(bounds.minY, basePoint.y + value.translation.height), bounds.maxY)
                            let res = snapPoint(x: rawX, y: rawY, in: bounds)
                            let finalX = res.0
                            let finalY = res.1
                            dragTranslation = .zero
                            snappedGuideX = nil
                            snappedGuideY = nil
                            lastSnapKey = ""
                            let spanX = bounds.maxX - bounds.minX
                            let spanY = bounds.maxY - bounds.minY
                            let nx = spanX > 1 ? Double((finalX - bounds.minX) / spanX) : 0.5
                            let ny = spanY > 1 ? Double((finalY - bounds.minY) / spanY) : 0.5
                            normalizedPosition = RoomStore.NormalizedPosition(
                                x: min(max(nx, 0), 1),
                                y: min(max(ny, 0), 1)
                            )
                        }
                )
        } else {
            measuredContent
        }
    }

    private func snapPoint(
        x: CGFloat,
        y: CGFloat,
        in bounds: SafeBounds
    ) -> (CGFloat, CGFloat, CGFloat?, CGFloat?, String) {
        let midX = (bounds.minX + bounds.maxX) * 0.5
        let midY = (bounds.minY + bounds.maxY) * 0.5
        let xTargets: [(CGFloat, String)] = [(bounds.minX, "L"), (midX, "CX"), (bounds.maxX, "R")]
        let yTargets: [(CGFloat, String)] = [(bounds.minY, "T"), (midY, "CY"), (bounds.maxY, "B")]

        var outX = x
        var guideX: CGFloat? = nil
        var keyX = ""
        for (target, label) in xTargets where abs(x - target) <= snapThreshold {
            outX = target
            guideX = target
            keyX = label
            break
        }

        var outY = y
        var guideY: CGFloat? = nil
        var keyY = ""
        for (target, label) in yTargets where abs(y - target) <= snapThreshold {
            outY = target
            guideY = target
            keyY = label
            break
        }

        return (outX, outY, guideX, guideY, keyX + keyY)
    }

    private func resolvedBounds(in size: CGSize, halfW: CGFloat, halfH: CGFloat) -> SafeBounds {
        let rawMinX = safeInsets.leading + halfW
        let rawMaxX = size.width - safeInsets.trailing - halfW
        let minX: CGFloat
        let maxX: CGFloat
        if rawMinX <= rawMaxX {
            minX = rawMinX
            maxX = rawMaxX
        } else {
            let centerX = max(halfW, min(size.width - halfW, (rawMinX + rawMaxX) * 0.5))
            minX = centerX
            maxX = centerX
        }

        let rawMinY = safeInsets.top + halfH
        let rawMaxY = size.height - safeInsets.bottom - halfH
        let minY: CGFloat
        let maxY: CGFloat
        if rawMinY <= rawMaxY {
            minY = rawMinY
            maxY = rawMaxY
        } else {
            let centerY = max(halfH, min(size.height - halfH, (rawMinY + rawMaxY) * 0.5))
            minY = centerY
            maxY = centerY
        }

        return SafeBounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    private func resolvedCenter(in bounds: SafeBounds) -> CGPoint {
        if let pos = normalizedPosition {
            let nx = CGFloat(min(max(pos.x, 0), 1))
            let ny = CGFloat(min(max(pos.y, 0), 1))
            return CGPoint(
                x: bounds.minX + nx * (bounds.maxX - bounds.minX),
                y: bounds.minY + ny * (bounds.maxY - bounds.minY)
            )
        }
        let x: CGFloat
        switch defaultAlignment.horizontal {
        case .leading:
            x = bounds.minX
        case .trailing:
            x = bounds.maxX
        default:
            x = (bounds.minX + bounds.maxX) * 0.5
        }
        let y: CGFloat
        switch defaultAlignment.vertical {
        case .top:
            y = bounds.minY
        case .bottom:
            y = bounds.maxY
        default:
            y = (bounds.minY + bounds.maxY) * 0.5
        }
        return CGPoint(x: x, y: y)
    }
}

struct LayoutEditBanner: View {
    @Bindable var store: RoomStore
    @Environment(\.colorScheme) private var colorScheme

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.accent)

            Text("перетащи таблетки куда удобно")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.foreground)
                .lineLimit(1)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    store.reactionBarVertical.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: store.reactionBarVertical ? "rectangle.split.1x2" : "rectangle.split.2x1")
                        .font(.system(size: 11, weight: .semibold))
                    Text(store.reactionBarVertical ? "вертикально" : "горизонтально")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(palette.foreground.opacity(0.92))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(palette.surfaceMuted))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    store.resetAllOverlayPositions()
                }
            } label: {
                Text("сбросить")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(palette.surfaceMuted))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    store.isLayoutEditMode = false
                }
            } label: {
                Text("готово")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(palette.accentGradient))
            }
            .buttonStyle(.plain)
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                titleRow
                Divider()
                    .frame(height: 14)
                    .overlay(palette.divider)
                actionButtons
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(spacing: 7) {
                titleRow
                actionButtons
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(palette.surface.opacity(0.94))
                .overlay(Capsule().strokeBorder(palette.border, lineWidth: 1))
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.16), radius: 14, y: 6)
    }
}

struct ReactionBarEditorPopover: View {
    @Bindable var store: RoomStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSlot: Int = 0
    @State private var customEmojiInput: String = ""

    private var palette: AppPalette {
        AppPalette(colorScheme: colorScheme)
    }

    private let columns = Array(repeating: GridItem(.fixed(32), spacing: 4), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("мои 6 реакций")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.foreground)
                Spacer()
                Button {
                    store.resetCustomVideoReactions()
                } label: {
                    Text("сброс")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.secondary)
                }
                .buttonStyle(.plain)
            }

            // 6 editable slots
            HStack(spacing: 6) {
                ForEach(0..<store.customVideoReactions.count, id: \.self) { index in
                    let isSelected = selectedSlot == index
                    Button {
                        selectedSlot = index
                    } label: {
                        Text(store.customVideoReactions[index])
                            .font(.system(size: 19))
                            .frame(width: 38, height: 38)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? AppPalette.accent.opacity(0.22) : palette.surfaceMuted)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(isSelected ? AppPalette.accent : palette.border, lineWidth: isSelected ? 1.5 : 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Palette grid
            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(RoomStore.videoReactionPalette, id: \.self) { emoji in
                        let isCurrent = store.customVideoReactions.indices.contains(selectedSlot)
                            && store.customVideoReactions[selectedSlot] == emoji
                        Button {
                            store.setCustomVideoReaction(emoji, at: selectedSlot)
                            if selectedSlot < store.customVideoReactions.count - 1 {
                                selectedSlot += 1
                            }
                        } label: {
                            Text(emoji)
                                .font(.system(size: 17))
                                .frame(width: 32, height: 32)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isCurrent ? AppPalette.accent.opacity(0.24) : Color.clear)
                                )
                                .subtleHoverBackground(cornerRadius: 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 170)

            // Custom emoji input (supports ⌃⌘Space picker)
            HStack(spacing: 6) {
                TextField("свой эмодзи (⌃⌘Space)", text: $customEmojiInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(palette.inputBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.border, lineWidth: 0.8)
                            )
                    )
                    .onSubmit {
                        applyCustomEmoji()
                    }

                Button {
                    applyCustomEmoji()
                } label: {
                    Text("поставить")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(AppPalette.accentGradient))
                }
                .buttonStyle(.plain)
                .disabled(customEmojiInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.reactionBarVertical.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.reactionBarVertical ? "rectangle.split.1x2" : "rectangle.split.2x1")
                            .font(.system(size: 10.5))
                        Text(store.reactionBarVertical ? "вертикально" : "горизонтально")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(palette.foreground)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(palette.surfaceMuted)
                            .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    store.isLayoutEditMode = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                            .font(.system(size: 10.5))
                        Text("двигать панель")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(palette.foreground)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(palette.surfaceMuted)
                            .overlay(Capsule().strokeBorder(palette.border, lineWidth: 0.8))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 304)
        .background(palette.background)
        .foregroundStyle(palette.foreground)
    }

    private func applyCustomEmoji() {
        let trimmed = customEmojiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.setCustomVideoReaction(trimmed, at: selectedSlot)
        customEmojiInput = ""
    }
}
