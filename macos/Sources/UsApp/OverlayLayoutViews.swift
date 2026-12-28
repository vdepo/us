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
    @Binding var normalizedPosition: RoomStore.NormalizedPosition?
    let isEditing: Bool
    let label: String
    let defaultAlignment: Alignment
    let defaultPadding: EdgeInsets
    let edgeMargin: CGSize
    @ViewBuilder let content: () -> Content

    @State private var dragTranslation: CGSize = .zero
    @State private var isDragging: Bool = false
    @State private var contentSize: CGSize = .zero

    private let safeEdgeInset: CGFloat = 8

    init(
        normalizedPosition: Binding<RoomStore.NormalizedPosition?>,
        isEditing: Bool,
        label: String,
        defaultAlignment: Alignment,
        defaultPadding: EdgeInsets = EdgeInsets(),
        edgeMargin: CGSize = CGSize(width: 34, height: 34),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self._normalizedPosition = normalizedPosition
        self.isEditing = isEditing
        self.label = label
        self.defaultAlignment = defaultAlignment
        self.defaultPadding = defaultPadding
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
                let minX = min(size.width / 2, halfW + safeEdgeInset)
                let maxX = max(size.width / 2, size.width - halfW - safeEdgeInset)
                let minY = min(size.height / 2, halfH + safeEdgeInset)
                let maxY = max(size.height / 2, size.height - halfH - safeEdgeInset)

                let basePoint = resolvedCenter(in: size, halfW: halfW, halfH: halfH)
                let clampedX = min(max(minX, basePoint.x + dragTranslation.width), maxX)
                let clampedY = min(max(minY, basePoint.y + dragTranslation.height), maxY)
                let labelBelow = (clampedY - halfH) < 26

                styledContent(labelBelow: labelBelow)
                    .position(x: clampedX, y: clampedY)
                    .gesture(
                        DragGesture(minimumDistance: 2, coordinateSpace: .named("overlayAnchorCanvas"))
                            .onChanged { value in
                                guard isEditing else { return }
                                isDragging = true
                                dragTranslation = value.translation
                            }
                            .onEnded { value in
                                guard isEditing else { return }
                                isDragging = false
                                let finalX = min(max(minX, basePoint.x + value.translation.width), maxX)
                                let finalY = min(max(minY, basePoint.y + value.translation.height), maxY)
                                dragTranslation = .zero
                                guard size.width > 1, size.height > 1 else { return }
                                normalizedPosition = RoomStore.NormalizedPosition(
                                    x: Double(finalX / size.width),
                                    y: Double(finalY / size.height)
                                )
                            }
                    )
            } else {
                measuredContent
                    .padding(defaultPadding)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: defaultAlignment)
            }
        }
        .coordinateSpace(name: "overlayAnchorCanvas")
        .onPreferenceChange(OverlayContentSizeKey.self) { newSize in
            if abs(newSize.width - contentSize.width) > 0.5 || abs(newSize.height - contentSize.height) > 0.5 {
                contentSize = newSize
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
    private func styledContent(labelBelow: Bool) -> some View {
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
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(AppPalette.accent.opacity(0.92)))
                        .offset(y: labelBelow ? 22 : -22)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .scaleEffect(isDragging ? 1.03 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isDragging)
        } else {
            measuredContent
        }
    }

    private func resolvedCenter(in size: CGSize, halfW: CGFloat, halfH: CGFloat) -> CGPoint {
        if let pos = normalizedPosition {
            return CGPoint(x: CGFloat(pos.x) * size.width, y: CGFloat(pos.y) * size.height)
        }
        let x: CGFloat
        switch defaultAlignment.horizontal {
        case .leading:
            x = defaultPadding.leading + halfW
        case .trailing:
            x = size.width - defaultPadding.trailing - halfW
        default:
            x = size.width * 0.5
        }
        let y: CGFloat
        switch defaultAlignment.vertical {
        case .top:
            y = defaultPadding.top + halfH
        case .bottom:
            y = size.height - defaultPadding.bottom - halfH
        default:
            y = size.height * 0.5
        }
        return CGPoint(x: x, y: y)
    }
}

struct LayoutEditBanner: View {
    @Bindable var store: RoomStore

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppPalette.accent)

            Text("перетащи таблетки куда удобно")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)

            Divider()
                .frame(height: 14)
                .overlay(Color.white.opacity(0.2))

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
                }
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.14)))
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    store.resetAllOverlayPositions()
                }
            } label: {
                Text("сбросить")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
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
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AppPalette.accentGradient))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.82))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        )
        .shadow(color: Color.black.opacity(0.42), radius: 14, y: 6)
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
