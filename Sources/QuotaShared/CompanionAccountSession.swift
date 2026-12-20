import Foundation

@MainActor
public final class CompanionAccountSession {
    private var verifiedUser: String?
    private let invalidate: @MainActor () -> Void

    public init(invalidate: @escaping @MainActor () -> Void) {
        self.invalidate = invalidate
    }

    public func verify(_ user: String, cachedUser: String?) {
        guard !Task.isCancelled else { return }
        if [verifiedUser, cachedUser].contains(where: { $0 != nil && $0 != user }) {
            clear()
        }
        verifiedUser = user
    }

    public func clear() {
        verifiedUser = nil
        invalidate()
    }
}
