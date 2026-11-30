import SwiftUI

struct NativeMessageComponents: View {
    let blocks: [NativeMessageBlock]
    let onSubmit: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .card(let card):
                    NativeMessageCardView(card: card)
                case .table(let table):
                    NativeMessageTableView(table: table)
                case .form(let form):
                    NativeMessageFormView(form: form, onSubmit: onSubmit)
                        .id(form)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NativeMessagePanel<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NativeMessageHeading(title: title, symbol: symbol)
            content
        }
        .nativeMessagePanelSurface()
    }
}

private struct NativeMessageHeading: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.appSecondary)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .foregroundStyle(.appPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(AppFont.headline())
        .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    func nativeMessagePanelSurface() -> some View {
        font(AppFont.subheadline())
            .foregroundStyle(.appPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .chatTimelineAccessorySurface(fallbackMaterial: .thinMaterial, cornerRadius: 12)
    }
}

private struct NativeMessageCardView: View {
    let card: NativeMessageCard

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var minimumTextWidth: CGFloat = 176

    var body: some View {
        Group {
            if let image = card.image {
                illustratedCard(image)
            } else {
                copy
            }
        }
        .nativeMessagePanelSurface()
    }

    @ViewBuilder
    private func illustratedCard(_ image: NativeMessageCard.Image) -> some View {
        switch card.layout {
        case .imageTop:
            verticalCard(image, imageFirst: true)
        case .imageBottom:
            verticalCard(image, imageFirst: false)
        case .imageLeading, .imageTrailing:
            if dynamicTypeSize.isAccessibilitySize {
                verticalCard(image, imageFirst: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    let imageWidth: CGFloat = 104
                    let spacing: CGFloat = 12
                    let minimumWidth = imageWidth + spacing + minimumTextWidth
                    HStack(alignment: .top, spacing: spacing) {
                        if card.layout == .imageLeading { thumbnail(image, width: imageWidth) }
                        copy.frame(maxWidth: .infinity, alignment: .leading)
                        if card.layout == .imageTrailing { thumbnail(image, width: imageWidth) }
                    }
                    .frame(minWidth: minimumWidth, idealWidth: minimumWidth, maxWidth: .infinity)
                    verticalCard(image, imageFirst: true)
                }
            }
        }
    }

    private func verticalCard(_ image: NativeMessageCard.Image, imageFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if imageFirst { wideImage(image) }
            copy
            if !imageFirst { wideImage(image) }
        }
    }

    private func wideImage(_ image: NativeMessageCard.Image) -> some View {
        Color.clear
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay { NativeCardImageView(image: image) }
            .clipShape(.rect(cornerRadius: 8))
    }

    private func thumbnail(_ image: NativeMessageCard.Image, width: CGFloat) -> some View {
        NativeCardImageView(image: image)
            .frame(width: width, height: width * 1.2)
            .clipShape(.rect(cornerRadius: 8))
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 10) {
            NativeMessageHeading(title: card.title, symbol: "rectangle.on.rectangle")
            if let detail = card.body {
                Text(verbatim: detail)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if let facts = card.facts {
                ForEach(facts.indices, id: \.self) { index in
                    Divider()
                    let fact = facts[index]
                    let stacked = dynamicTypeSize.isAccessibilitySize
                    let layout = stacked
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                    layout {
                        Text(verbatim: fact.label)
                            .foregroundStyle(.appSecondary)
                        if !stacked { Spacer(minLength: 0) }
                        Text(verbatim: fact.value)
                            .font(AppFont.subheadline(weight: .medium))
                            .multilineTextAlignment(stacked ? .leading : .trailing)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

private struct NativeMessageTableView: View {
    let table: NativeMessageTable

    @ScaledMetric(relativeTo: .subheadline) private var minimumColumnWidth: CGFloat = 86
    @ScaledMetric(relativeTo: .subheadline) private var maximumColumnWidth: CGFloat = 212

    var body: some View {
        NativeMessagePanel(title: table.title, symbol: "tablecells") {
            ViewThatFits(in: .horizontal) {
                grid(fillsWidth: true)
                ScrollView(.horizontal) {
                    grid(fillsWidth: false)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .horizontalOverflowFades(.mask)
            }
        }
    }

    private func grid(fillsWidth: Bool) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(table.columns.indices, id: \.self) { column in
                    cell(table.columns[column], header: true, fillsWidth: fillsWidth)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .background(Color(.appFillSecondary))
            ForEach(table.rows.indices, id: \.self) { index in
                Divider().gridCellUnsizedAxes(.horizontal)
                let row = table.rows[index]
                GridRow {
                    ForEach(row.indices, id: \.self) { column in
                        cell(row[column], header: false, fillsWidth: fillsWidth)
                            .accessibilityLabel(Text(verbatim: table.columns[column]))
                            .accessibilityValue(Text(verbatim: row[column]))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ value: String, header: Bool, fillsWidth: Bool) -> some View {
        let label = Text(verbatim: value)
            .font(AppFont.subheadline(weight: header ? .semibold : .regular))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
        if fillsWidth {
            label.frame(minWidth: minimumColumnWidth, idealWidth: minimumColumnWidth,
                        maxWidth: .infinity, alignment: .leading)
        } else {
            TableCellWidthCap(minWidth: minimumColumnWidth, maxWidth: maximumColumnWidth) { label }
        }
    }
}

private struct NativeMessageFormView: View {
    let form: NativeMessageForm
    let onSubmit: ((String) -> Void)?

    @State private var values = [String: String]()
    @State private var showsErrors = false
    @FocusState private var focusedField: String?
    @AccessibilityFocusState private var accessibleField: String?

    var body: some View {
        NativeMessagePanel(title: form.title, symbol: "list.clipboard") {
            ForEach(form.fields, id: \.id) { field in
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: field.required == true ? field.label + " *" : field.label)
                        .font(AppFont.footnote(weight: .medium))
                        .foregroundStyle(.appSecondary)
                        .accessibilityHidden(onSubmit != nil)
                    if onSubmit != nil {
                        control(field)
                            .accessibilityLabel(Text(verbatim: field.label))
                            .accessibilityHint(Text(verbatim: field.required == true ? String(localized: "Required") : ""))
                            .accessibilityFocused($accessibleField, equals: field.id)
                    } else if let value = values[field.id], !value.isEmpty {
                        Text(verbatim: value)
                    } else if let choices = field.options {
                        Text(verbatim: choices.formatted(.list(type: .or)))
                    }
                    if onSubmit != nil, showsErrors, let issue = validationError(for: field) {
                        Text(verbatim: issue)
                            .font(AppFont.caption())
                            .foregroundStyle(.red)
                    }
                }
            }
            if let onSubmit {
                Button {
                    if let response = form.response(values: values) {
                        focusedField = nil
                        showsErrors = false
                        onSubmit(response)
                    } else {
                        showsErrors = true
                        if let invalid = form.fields.first(where: { validationError(for: $0) != nil }) {
                            focusedField = invalid.type == .choice ? nil : invalid.id
                            accessibleField = invalid.id
                        }
                    }
                } label: {
                    Label {
                        Text(verbatim: form.submit ?? String(localized: "Add Reply"))
                    } icon: {
                        Image(systemName: "text.badge.plus")
                    }
                    .font(AppFont.subheadline(weight: .semibold))
                    .frame(minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func validationError(for field: NativeMessageForm.Field) -> String? {
        form.validationError(for: field, value: values[field.id, default: ""])
    }

    @ViewBuilder
    private func control(_ field: NativeMessageForm.Field) -> some View {
        let value = Binding(get: { values[field.id, default: ""] }, set: { values[field.id] = $0 })
        switch field.type {
        case .text:
            TextField(text: value, axis: .vertical) { Text(verbatim: field.label) }
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: field.id)
                .pendingRequestFieldSurface()
        case .number:
            TextField(text: value) { Text(verbatim: field.label) }
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.plain)
                .focused($focusedField, equals: field.id)
                .pendingRequestFieldSurface()
        case .choice:
            Picker(selection: value) {
                Text("Choose…").tag("")
                ForEach(field.options ?? [], id: \.self) { option in
                    Text(verbatim: option).tag(option)
                }
            } label: {
                Text(verbatim: field.label)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .pendingRequestFieldSurface()
        }
    }
}
