import SwiftUI

struct NativeCardImageContext {
    var namespace: String
    var loadKey: Int? = nil
    var loadHost: ((TranscriptMediaReference) async -> Data?)? = nil

    struct Identity: Hashable {
        let namespace: String
        let loadKey: Int?
        let canLoadHost: Bool
    }

    var identity: Identity { .init(namespace: namespace, loadKey: loadKey, canLoadHost: loadHost != nil) }

    func cacheKey(for reference: TranscriptMediaReference) -> String {
        let key = TranscriptMediaImageCacheKey(namespace: namespace, reference: reference).cacheKey
        switch reference.source {
        case .remoteURL: return "public-card|" + key
        case .localPath: return "host-card|\(loadKey.map(String.init) ?? "detached")|" + key
        }
    }

    func data(for reference: TranscriptMediaReference, publicSession: URLSession = APIClient.sharedPublicMediaSession) async -> Data? {
        switch reference.source {
        case let .remoteURL(url):
            guard let request = PublicCardImageRequest.make(url) else { return nil }
            return try? await BotArtifactDownload.data(session: publicSession, request: request, delegate: PublicCardImageRequest())
        case let .localPath(path):
            guard BotAttachmentUpload.isHostAbsolute(path), !path.hasPrefix("//"), reference.isRasterImageCandidate else { return nil }
            return await loadHost?(reference)
        }
    }
}

final class PublicCardImageRequest: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static func make(_ url: URL) -> URLRequest? {
        guard url.scheme?.lowercased() == "https", url.host?.isEmpty == false, url.user == nil, url.password == nil else { return nil }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        return request
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.flatMap(Self.make))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

extension EnvironmentValues {
    @Entry var nativeCardImageContext: NativeCardImageContext?
}

struct NativeCardImageView: View {
    let image: NativeMessageCard.Image

    @Environment(\.nativeCardImageContext) private var context
    @State private var admitted: LoadID?
    @State private var result: (id: LoadID, thumbnail: UIImage?)?

    private struct LoadID: Equatable {
        let key: String
        let scope: NativeCardImageContext.Identity
    }

    var body: some View {
        let context = context ?? NativeCardImageContext(namespace: "public")
        let reference = image.reference
        let id = LoadID(key: context.cacheKey(for: reference), scope: context.identity)
        Rectangle()
            .fill(Color.secondary.opacity(0.08))
            .overlay {
                if result?.id == id, let thumbnail = result?.thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: result?.id == id ? "exclamationmark.triangle" : "photo")
                        Text(verbatim: image.alt)
                            .font(AppFont.caption())
                            .lineLimit(3)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.appSecondary)
                    .padding(4)
                }
            }
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: image.alt))
            .accessibilityAddTraits(.isImage)
            .loadsOnceVisible(id: id) { admitted = $0 }
            .task(id: admitted) {
                guard admitted == id else { return }
                if case .localPath = reference.source, context.loadHost == nil {
                    result = (id, nil)
                    return
                }
                let thumbnail = await TranscriptImageCache.shared.image(forKey: id.key) {
                    await context.data(for: reference)
                }
                guard !Task.isCancelled, admitted == id else { return }
                result = (id, thumbnail)
            }
    }
}
