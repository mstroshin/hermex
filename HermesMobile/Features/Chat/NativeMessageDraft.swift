import SwiftUI

final class NativeMessageDraftAction: Equatable {
    var append: ((String) -> Void)?

    static func == (lhs: NativeMessageDraftAction, rhs: NativeMessageDraftAction) -> Bool { lhs === rhs }
}

extension EnvironmentValues {
    @Entry var presentsNativeMessageBlocks = false
    @Entry var nativeMessageDraftAction: NativeMessageDraftAction?
}

private struct NativeMessageDraftModifier: ViewModifier {
    let append: ((String) -> Void)?
    @State private var action = NativeMessageDraftAction()

    func body(content: Content) -> some View {
        action.append = append
        return content.environment(\.nativeMessageDraftAction, append == nil ? nil : action)
    }
}

extension View {
    func nativeMessageDraft(_ append: ((String) -> Void)?) -> some View {
        modifier(NativeMessageDraftModifier(append: append))
    }
}
