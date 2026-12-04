import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct NoticesListView: View {
    let userID: Int
    let isSelected: Bool
    @Environment(AccountSession.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openAccountPost) private var openPost
    @Environment(\.openMemberDestination) private var openMember
    @State private var isLoading = false
    @State private var hasLoadedOnce = false
    @State private var isVisible = false
    @State private var isUpdating = false
    @State private var loadErrors: [NoticeKind: LoadFailure] = [:]
    @State private var updateError: LoadFailure?
    @State private var inFlight: Task<Void, Never>?
    @State private var loadToken: UUID?

    var body: some View {
        let items = activity
        InboxList(items: items, emptyTitle: "暂无互动通知", emptySymbol: .inkNoActivity,
                  error: updateError ?? loadErrors[.replies] ?? loadErrors[.mentions],
                  isBusy: isLoading || isUpdating, reload: { await load(force: true) },
                  isSelected: isSelected, leadingContent: EmptyView()) { item in
            let notice = item.notice
            let action = item.kind == .replies ? "回复了你" : "提到了你"

            Button {
                openPost(notice.post)
                if !notice.viewed {
                    // Marking re-renders the whole list, which stalled the push animation when it
                    // ran in the same frame as the tap.
                    Task {
                        try? await Task.sleep(for: .milliseconds(400))
                        await mark(notice.id, kind: item.kind)
                    }
                }
            } label: {
                InboxRow(name: notice.author,
                         avatarURL: MessageRecipient(id: notice.authorID, name: notice.author).avatarURL,
                         title: notice.title, detail: "\(notice.author)\(action)",
                         date: item.date, isUnread: !notice.viewed)
            }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            .contextMenu {
                Button("查看作者主页", image: .inkProfile) { openMember(.profile(notice.authorID)) }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !notice.viewed {
                    Button("标为已读", image: .inkMarkRead) {
                        Task { await mark(notice.id, kind: item.kind) }
                    }
                    .tint(.seekGreen)
                    .disabled(isUpdating)
                }
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .task {
            await load()
            hasLoadedOnce = !Task.isCancelled
        }
        .task(id: isSelected) {
            guard isSelected else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                guard !Task.isCancelled, scenePhase.isPollingActive else { continue }
                // Skip while the reader's own request is using the shared page.
                guard !account.website.isBusy else { continue }
                await load(force: true)
            }
        }
        .onChange(of: scenePhase) { previous, phase in
            if previous != .active, phase == .active, isSelected, isVisible, hasLoadedOnce {
                Task { await load(force: true) }
            }
        }
    }

    private var activity: [InboxNotice]? {
        let pages = account.inbox.notices
        guard !pages.isEmpty else { return nil }
        let items = NoticeKind.allCases.flatMap { kind in
            (pages[kind]?.items ?? []).map { InboxNotice(notice: $0, kind: kind) }
        }
        return items.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    private func load(force: Bool = false) async {
        // A background poll may already be running. Join it instead of returning at once: a pull
        // that finished in two frames retracted the refresh control mid-gesture and read as a hitch.
        if let inFlight {
            // A pull must fetch fresh data: waiting for the poll in flight would hand back the
            // answer it already started with, which is exactly what the reader just asked past.
            if force { inFlight.cancel() } else { await inFlight.value; return }
        }
        let task = Task { @MainActor in await performLoad(force: force) }
        inFlight = task
        let token = UUID()
        loadToken = token
        await task.value
        // A cancelled load finishes after its replacement started; only clear its own entry.
        if loadToken == token { inFlight = nil }
    }

    private func performLoad(force: Bool) async {
        isLoading = true
        defer { isLoading = false }
        updateError = nil
        loadErrors.removeAll()
        async let replies: Void = load(.replies, force: force)
        async let mentions: Void = load(.mentions, force: force)
        _ = await (replies, mentions)
    }

    private func load(_ kind: NoticeKind, force: Bool) async {
        do { try await account.inbox.loadNotices(kind, userID: userID, force: force) }
        catch is CancellationError { }
        catch { if !Task.isCancelled { loadErrors[kind] = LoadFailure(error) } }
    }

    private func mark(_ id: Int, kind: NoticeKind) async {
        guard !isUpdating else { return }
        isUpdating = true
        defer { isUpdating = false }
        updateError = nil
        do { try await account.inbox.markNoticesRead(kind, ids: [id], userID: userID) }
        catch is CancellationError { }
        catch { updateError = LoadFailure(error) }
    }
}
