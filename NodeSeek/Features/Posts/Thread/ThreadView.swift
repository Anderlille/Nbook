import NodeSeekCore
import NodeSeekClient
import SwiftUI
import UIKit

enum ThreadPresentation {
    /// Pushed onto a single-column feed with the card zoom transition and floating back bar.
    case zoom
    /// Pushed from notifications, a profile or another thread with a standard navigation bar.
    case pushed
    /// Shown side by side with the feed on iPad, with a floating author/menu bar and no back arrow.
    case splitDetail
}

struct ThreadView: View {
    let post: PostSummary
    private let presentation: ThreadPresentation
    private let sharedTabRow: ReaderTabRow?
    private let onClose: (() -> Void)?
    @Environment(AccountSession.self) private var account
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.openMemberDestination) private var openMember
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showsBlockedContent") private var showsBlocked = false
    @AppStorage(DisplaySettings.density) private var density: ForumDensity = .relaxed
    @State private var pages: ThreadPages?
    private var detail: PostDetail? { pages?.detail }
    @State private var createdDate: Date?
    @State private var page = 1
    @State private var requestedCommentPage: Int?
    @State private var commentPageErrors: [Int: String] = [:]
    @State private var error: (any Error)?
    @State private var isLoading = true
    @State private var showsVerification = false
    @State private var showsSignIn = false
    @State private var isWritingReply = false
    @State private var pendingReply: ThreadReplyRequest?
    @State private var editorRequest: EditorRequest?
    @State private var collectionError: (collected: Bool, revision: Int, message: String)?
    @State private var showsCollectionError = false
    @State private var requestedFloor: Int?
    @State private var hasVisibleReplies = false
    @State private var threadHeadingHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(idType: Int.self)
    /// The floor a link or notification opened, held at the top until the reader scrolls. On a tall screen the
    /// earlier-page loader is already visible above it, and the replies it inserts would push the floor away.
    @State private var heldFloor: Int?
    @State private var openingEditor = false
    @State private var refreshID = UUID()
    @State private var loadedKey: SiteRequestKey?
    @State private var loadedRefreshID: UUID?
    @State private var loadID = UUID()
    @State private var busyCommentID: Int?
    @State private var expandedActionsCommentID: Int?
    @State private var reactionToPrepare: (commentID: Int, reaction: CommentReaction)?
    @State private var pendingReaction: PendingReaction?
    @State private var showsReactionConfirmation = false
    /// A missing floor is retried once with a fresh page before the notice is shown.
    @State private var didRetryMissingFloor = false
    @State private var pendingReplies: [PendingReply] = []
    /// Fresh copy fetched in the background, offered as a pill instead of replacing the list.
    @State private var pendingDetail: PostDetail?
    @State private var actionError: String?
    @State private var showsActionError = false
    @State private var gallery: ImageGallery?
    @State private var galleryDestinationFloor: Int?
    @State private var commentImagePages: [Task<ImageGallery.CommentImages, Never>] = []
    @State private var openingGallery: Task<Void, Never>?

    private var authorID: Int? { detail?.op.uid ?? post.authorID }
    private var accessError: PostAccessError? { error as? PostAccessError }
    private var isCollected: Bool { account.collections.status(post.id) == true }
    private var threadKind: String { showsBlocked ? "thread-including-blocked" : "thread" }
    /// The Mac puts back, reply and the post menu in its window toolbar, so the page keeps no bars of its own.
    private var usesMacToolbar: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }
    private var usesFloatingTopBar: Bool { !usesMacToolbar && (presentation == .zoom || presentation == .splitDetail) }
    /// The split view's detail pane has no stack entry to pop, so only pushed and zoomed posts swipe back.
    private var canSwipeBack: Bool { presentation != .splitDetail && !isWritingReply }
    private var showsCollapsedBackButton: Bool { presentation == .splitDetail && horizontalSizeClass == .compact }
    private var usesNavigationBar: Bool { !usesMacToolbar && !usesFloatingTopBar }

    init(
        post: PostSummary,
        initialPage: Int = 1,
        initialFloor: Int? = nil,
        usesZoomTransition: Bool = false,
        presentation: ThreadPresentation? = nil,
        sharedTabRow: ReaderTabRow? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.post = post
        self.sharedTabRow = sharedTabRow
        self.presentation = presentation ?? (usesZoomTransition ? .zoom : .pushed)
        self.onClose = onClose
        _page = State(initialValue: max(1, initialPage))
        _requestedFloor = State(initialValue: initialFloor)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: density.commentSpacing) {
                VStack(alignment: .leading, spacing: 0) {
                    ThreadHeader(post: post, detail: detail, createdDate: createdDate, showsRank: accessError == nil || accessError == .signInRequired)
                    if let accessError {
                        VStack(alignment: .leading, spacing: 12) {
                            Label(accessError.localizedDescription, image: .inkRestrictedPost)
                                .font(.headline)
                            if case .levelRequired = accessError, let level = account.user?.level {
                                Text("当前等级 Lv \(level)").font(.subheadline).foregroundStyle(.secondary)
                            }
                            if accessError == .signInRequired {
                                Button("登录") { showsSignIn = true }.buttonStyle(.seekPill)
                            }
                        }
                        .padding(20)
                    } else if let error {
                        if detail == nil {
                            LoadFailureView(failure: LoadFailure(error), isRetrying: isLoading,
                                            offersWebsite: account.website.needsWebsite, websiteURL: post.url,
                                            retry: { refreshID = UUID() }, verify: { showsVerification = true })
                                .padding(.top, 12).padding(.bottom, 32)
                        } else {
                            LoadFailureBanner(failure: LoadFailure(error), isRetrying: isLoading) { refreshID = UUID() }
                                .padding(.horizontal, 16).padding(.bottom, 12)
                        }
                    }
                    if isLoading && detail == nil {
                        ProgressView("正在读取帖子").frame(maxWidth: .infinity).padding(40)
                    }
                    if let original = detail?.comments.first(where: { $0.floorIndex == 0 }), showsBlocked || !original.blocked {
                        commentView(original, showsHeader: false)
                    }
                }.seekCard(padding: 0).id(0)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                        threadHeadingHeight = height
                        if page == 1, !isLoading, requestedFloor == nil, let heldFloor, heldFloor > 0 {
                            // An image can resize the opening post after we have reached the reply.
                            scrollPosition = ScrollPosition(idType: Int.self)
                            requestedFloor = heldFloor
                        } else if !hasVisibleReplies {
                            locateRequestedFloor()
                        }
                    }
                if let pages {
                    if !visibleReplies(in: pages.detail).isEmpty {
                        discussionHeader
                    }
                    if !isLoading, error == nil, pages.loaded.lowerBound > 1 {
                        commentsLoader(for: pages.loaded.lowerBound - 1, loadingEarlier: true)
                    }
                    ForEach(visibleReplies(in: pages.detail), id: \.floorIndex) { comment in
                        commentView(comment, drawsCard: false)
                    }
                    // The site does not return the new reply, so it is shown at once and the
                    // reload below replaces it with the real one.
                    ForEach(pendingReplies) { reply in
                        pendingReplyView(reply)
                    }
                    if !isLoading && error == nil {
                        if pages.loaded.upperBound < pages.total {
                            commentsLoader(for: pages.loaded.upperBound + 1, loadingEarlier: false)
                        } else if pages.total > 1 {
                            Text("没有更多评论了").font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                    }
                }
            }
            .scrollTargetLayout()
            // The post and its replies share one surface, so the discussion reads as a continuation
            // of the post instead of a stack of unrelated cards.
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.seekCard)
            }
            .frame(maxWidth: SeekLayout.readableWidth).frame(maxWidth: .infinity)
            .padding(.horizontal, SeekLayout.gutter).padding(.vertical, 12)
        }
        .gesture(PageSwipe(direction: .left, isEnabled: authorID != nil && !isWritingReply) { completed in
            if completed, let authorID { openMember(.profile(authorID)) }
        })
        .scrollDismissesKeyboard(.interactively)
        .scrollPosition($scrollPosition)
        // An open reaction dock folds away once the reader scrolls or taps anywhere outside it.
        // Touch tracking is left out so a tap on the dock's own buttons isn't cancelled.
        .onScrollPhaseChange { _, phase in
            if phase == .interacting || phase == .decelerating || phase == .animating { foldActionDock() }
            if phase == .interacting {
                if requestedFloor == heldFloor { requestedFloor = nil }
                heldFloor = nil
            }
        }
        .onScrollTargetVisibilityChange(idType: Int.self, threshold: 0.01) { ids in
            hasVisibleReplies = ids.contains { $0 > 0 }
        }
        .task(id: hasVisibleReplies) {
            // Let the scroll view finish laying out the replies before issuing a second scroll.
            if hasVisibleReplies { locateRequestedFloor() }
        }
        .task(id: requestedFloor) {
            locateRequestedFloor()
        }
        .gesture(TapGesture().onEnded { foldActionDock() },
                 including: expandedActionsCommentID != nil ? .all : .subviews)
        .seekCanvas(margins: .keepsGutter, in: .scrollView)
        .environment(\.forumDocumentURL,NodeSeekRoute.thread(id:post.id,page:page).url)
        .environment(\.openURL, OpenURLAction { url in
            switch ForumLink.parse(url.absoluteString) {
            case .native(.post(let address)) where address.id == post.id:
                if let floor = address.floor, floor >= 0 {
                    jumpToFloor(floor)
                } else {
                    openURL(url)
                }
            case .native(.mention(let name)):
                if let id = memberID(matching: name) {
                    openMember(.profile(id))
                } else {
                    openURL(url)
                }
            default:
                openURL(url)
            }
            return .handled
        })
        .onChange(of: isLoading) { _, loading in
            if !loading { locateRequestedFloor() }
        }
        .contentMargins(.bottom, usesMacToolbar ? 24 : 0, for: .scrollContent)
        .id(page)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(showsCollapsedBackButton)
        .toolbarVisibility(usesNavigationBar || showsCollapsedBackButton ? .visible : .hidden, for: .navigationBar)
        .macToolbar(.leading, items: presentation == .splitDetail ? [] : [
            MacToolbarItem(id: "back", label: "返回", image: .inkBack, isNavigational: true) { dismiss() }
        ])
        .macToolbar(.trailing, items: macToolbarItems)
        .hidesTabBarWhenPushed()
        .safeAreaBar(edge: .top, spacing: 0) {
            if usesFloatingTopBar {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if presentation == .zoom {
                            ThreadBackButton { dismiss() }
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: .circle)
                        }
                        Spacer(minLength: 0)
                        Menu {
                            postMenuItems
                        } label: {
                            Image(.inkPostActions)
                                .font(.headline.weight(.semibold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.seekButtonIcon)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("更多")
                    }
                    .padding(.horizontal, SeekLayout.gutter)
                    .padding(.vertical, sharedTabRow != nil ? 0 : (presentation == .splitDetail ? 10 : 4))
                    .readableColumn()
                }
            }
        }
        .safeAreaPadding(.top, sharedTabRow?.topInset ?? 0)
        .ignoresSafeArea(.container, edges: sharedTabRow == nil ? [] : .top)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !usesMacToolbar || pendingReply != nil || isWritingReply {
                ThreadActionBar(
                    post: post,
                    threadTitle: detail?.title ?? post.title,
                    canReply: detail != nil,
                    showsReply: accessError == nil,
                    isCollected: isCollected,
                    isUpdatingCollection: account.collections.updating.contains(post.id),
                    request: $pendingReply,
                    isWriting: $isWritingReply,
                    onCollection: {
                        let collected = !isCollected
                        Task { await setCollection(collected) }
                    },
                    onSignIn: { showsSignIn = true },
                    onPublished: { text in publish(text) }
                )
                .padding(.horizontal, 20)
                .readableColumn()
                .padding(.bottom, 12)
            }
        }
        .toolbar {
            if showsCollapsedBackButton, let onClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回", image: .inkBack, action: onClose)
                        .tint(.primary)
                }
            } else if usesNavigationBar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("更多", image: .inkPostActions) {
                        postMenuItems
                    }
                }
            }
        }
        .task(id: "\(post.id)|\(showsBlocked)|\(page)|\(refreshID)|\(account.revision)") { await load() }
        .menuRefreshable { await load(force: true) }
        .overlay(alignment: .bottom) { newCommentsPill }
        .onChange(of: page) { pendingDetail = nil }
        .onChange(of: post.id) { didRetryMissingFloor = false }
        .task(id: post.id) {
            // The site pushes new comments; without a socket the closest we get is a quiet poll
            // that only reports the count, so the list never re-anchors under the reader's finger.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, !isLoading, error == nil, !isWritingReply else { continue }
                await lookForNewComments()
            }
        }
        .task(id: requestedCommentPage) {
            if let requestedCommentPage { await loadCommentPage(requestedCommentPage) }
        }
        .task(id: reactionToPrepare?.commentID) {
            if let reactionToPrepare { await prepare(reactionToPrepare.reaction, commentID: reactionToPrepare.commentID) }
        }
        .onDisappear {
            openingGallery?.cancel()
            requestedCommentPage = nil
            pendingReply = nil
            isWritingReply = false
            reactionToPrepare = nil
        }
        .sheet(isPresented: $showsVerification, onDismiss: { refreshID = UUID() }) {
            WebsiteView(initialURL: post.url)
        }
        .sheet(isPresented: $showsSignIn, onDismiss: {
            if accessError == .signInRequired, account.isLoggedIn { refreshID = UUID() }
        }) { SignInView() }
        .sheet(item: $editorRequest) { request in
            ForumEditorView(request: request) { _ in refreshID = UUID() }
        }
        .fullScreenCover(item: $gallery, onDismiss: {
            if let floor = galleryDestinationFloor {
                galleryDestinationFloor = nil
                jumpToFloor(floor)
            }
        }) { images in
            ImageViewer(gallery: images, postTitle: detail?.title ?? post.title) { floor in
                galleryDestinationFloor = floor
                gallery = nil
            }
        }
        .alert("操作未完成", isPresented: $showsActionError) {
            Button("知道了", role: .cancel) { actionError = nil }
        } message: { Text(actionError ?? "") }
        .alert("收藏操作未完成", isPresented: $showsCollectionError, presenting: collectionError) { failure in
            Button("重试") {
                guard account.revision == failure.revision else { return }
                Task { await setCollection(failure.collected) }
            }
            Button("取消", role: .cancel) { }
        } message: { failure in
            Text(failure.message)
        }
    }

    private func memberID(matching name: String) -> Int? {
        guard let detail else { return nil }
        if detail.op.name.caseInsensitiveCompare(name) == .orderedSame { return detail.op.uid }
        return detail.comments.first { $0.poster.name.caseInsensitiveCompare(name) == .orderedSame }?.poster.uid
    }

    private func jumpToFloor(_ floor: Int) {
        if scrollToFloor(floor) {
            requestedFloor = nil
            return
        }
        let targetPage = PostAddress.page(forFloor: floor)
        if let pages, targetPage > pages.total || pages.loaded.contains(targetPage) {
            showMissingFloor()
        } else {
            requestedFloor = floor
            scrollPosition = ScrollPosition(idType: Int.self)
            page = targetPage
        }
    }

    private func locateRequestedFloor() {
        guard !isLoading, error == nil, detail?.postPage == page, let floor = requestedFloor else { return }
        if floor > 0, page == 1, !hasVisibleReplies, hasVisibleFloor(floor) {
            // Lay out the first replies before SwiftUI estimates a target below a long post body.
            scrollPosition.scrollTo(y: threadHeadingHeight)
            return
        }
        if !scrollToFloor(floor) {
            // The reply may be newer than the cached page: fetch once more before giving up.
            if !didRetryMissingFloor {
                didRetryMissingFloor = true
                Task {
                    await load(force: true)
                    requestedFloor = floor
                    // Setting the same value does not retrigger the task, so look again here.
                    locateRequestedFloor()
                }
                return
            }
            showMissingFloor()
        }
        requestedFloor = nil
    }

    /// Shows the reply straight away, then reloads the page and lets the real one take its place.
    private func publish(_ text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty { pendingReplies.append(PendingReply(text: body, date: .now)) }
        Task {
            await load(reset: true, force: true)
            // Keep the local copy if the reload failed, so the reply never seems to vanish.
            if error == nil { pendingReplies.removeAll() }
        }
    }

    private func pendingReplyView(_ reply: PendingReply) -> some View {
        HStack(alignment: .top, spacing: 10) {
            AvatarView(name: account.user?.name ?? "", url: account.user?.avatarURL, size: 33)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(account.user?.name ?? "我").font(.subheadline.weight(.semibold))
                    Text("刚刚").font(.caption).foregroundStyle(.secondary)
                }
                ForumMarkdown(markdown: reply.text, loadsBlocksOnScroll: false) { _ in }
                    .environment(\.selectsMarkdownText, true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, density.commentHorizontalPadding(showsHeader: true))
        .padding(.vertical, density.commentTopPadding(showsHeader: true))
        .opacity(0.75)
    }

    private func hasVisibleFloor(_ floor: Int) -> Bool {
        detail?.comments.contains { $0.floorIndex == floor && (showsBlocked || !$0.blocked) } == true
    }

    private func scrollToFloor(_ floor: Int) -> Bool {
        guard hasVisibleFloor(floor) else { return false }
        scrollPosition.scrollTo(id: floor, anchor: .top)
        heldFloor = floor
        return true
    }

    private func showMissingFloor() {
        actionError = "没有找到这条回复。"
        showsActionError = true
    }

    private var macToolbarItems: [MacToolbarItem] {
        var items: [MacToolbarItem] = []
        if accessError == nil {
            items.append(MacToolbarItem(id: MacToolbarItem.replyID,
                                        label: account.signInStatus == .signedOut ? "登录后回复" : "写回复",
                                        image: .inkReply,
                                        isEnabled: detail != nil && pendingReply == nil) { pendingReply = .write })
        }
        items.append(MacToolbarItem(id: MacToolbarItem.collectionID, label: isCollected ? "取消收藏" : "收藏",
                                    image: isCollected ? .inkSavedPost : .inkSavePost,
                                    isEnabled: !account.collections.updating.contains(post.id)) {
            let collected = !isCollected
            Task { await setCollection(collected) }
        })
        items.append(MacToolbarItem(id: "share", label: "分享帖子", image: .inkSharePost, kind: .share(post.url)))
        var menu: [[MacToolbarMenuEntry]] = [[]]
        if let detail, detail.op.uid == account.user?.id, detail.locked != true, !openingEditor {
            menu[0].append(MacToolbarMenuEntry(id: "edit", title: "编辑帖子", image: .inkEditPost) {
                Task { await openPostEditor() }
            })
        }
        menu[0].append(MacToolbarMenuEntry(id: "website", title: "在官网查看", image: .inkWebsite) { Browser.open(post.url) })
        if let onClose {
            menu.append([MacToolbarMenuEntry(id: "close", title: "关闭帖子", image: .inkClose) { onClose() }])
        }
        items.append(MacToolbarItem(id: "more", label: "更多", image: .inkPostActions, kind: .menu(title: nil, sections: menu)))
        return items
    }

    @ViewBuilder private var postMenuItems: some View {
        if let detail, detail.op.uid == account.user?.id {
            Button("编辑帖子", image: .inkEditPost) { Task { await openPostEditor() } }
                .disabled(detail.locked == true || openingEditor)
        }
        Button("在官网查看", image: .inkWebsite) { Browser.open(post.url) }
        Button("复制帖子链接", image: .inkCopyLink) {
            UIPasteboard.general.string = post.url.absoluteString
        }
        if let onClose {
            Divider()
            Button("关闭帖子", image: .inkClose) { onClose() }
        }
    }

    private func commentView(_ comment: ForumComment, showsHeader: Bool = true, drawsCard: Bool = true) -> some View {
        CommentView(comment: comment, showsHeader: showsHeader, drawsCard: drawsCard, isAuthor: comment.poster.uid == detail?.op.uid, isBusy: busyCommentID == comment.id || reactionToPrepare?.commentID == comment.id, actionsDisabled: busyCommentID != nil || reactionToPrepare != nil || isLoading, canEdit: comment.poster.uid == account.user?.id && detail?.locked != true, canPin: comment.floorIndex > 0 && detail?.op.uid == account.user?.id, actionsExpanded: actionsExpanded(for: comment), pendingReaction: $pendingReaction, showsReactionConfirmation: $showsReactionConfirmation, onReply: { quote in
            pendingReply = .respond(ThreadReplyTarget(name: comment.poster.name, floor: comment.floorIndex,
                                                       quote: quote ? comment.markdown : nil))
            foldActionDock()
        }, onEdit: { edit(comment) }, onPin: {
            Task { await pin(comment) }
        }, onOpenImages: { images in
            openImages(images, from: comment)
        }, onConfirmReaction: { pending in Task { await submit(pending) } }) { reaction in
            guard busyCommentID == nil, reactionToPrepare == nil, !comment.hasReacted(reaction) else { return }
            reactionToPrepare = (comment.id, reaction)
        }
    }

    private func actionsExpanded(for comment: ForumComment) -> Binding<Bool> {
        Binding {
            expandedActionsCommentID == comment.id
        } set: { expanded in
            if expanded { expandedActionsCommentID = comment.id }
            else if expandedActionsCommentID == comment.id { expandedActionsCommentID = nil }
        }
    }

    private func foldActionDock() {
        guard expandedActionsCommentID != nil else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.2)) { expandedActionsCommentID = nil }
    }

    /// Marks where the opening post ends and the replies begin, inside the same surface.
    private var discussionHeader: some View {
        HStack(spacing: 6) {
            Text("全部回复")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.seekInk)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private func visibleReplies(in detail: PostDetail) -> [ForumComment] {
        detail.replies.filter { showsBlocked || !$0.blocked }
    }

    private func openImages(_ opened: ImageGallery, from comment: ForumComment) {
        openingGallery?.cancel()
        guard let detail else { return }
        var commentIDs = visibleReplies(in: detail).map(\.id)
        if let original = detail.comments.first(where: { $0.floorIndex == 0 && (showsBlocked || !$0.blocked) }) {
            commentIDs.insert(original.id, at: 0)
        }
        guard let index = commentIDs.firstIndex(of: comment.id) else { return }
        let pages = commentImagePages
        let key = loadedKey
        let revision = account.revision
        let kind = threadKind
        openingGallery = Task {
            let result = await opened.includingComments(commentIDs, at: index, openedFrom: comment, from: pages)
            guard !Task.isCancelled, loadedKey == key, account.revision == revision, threadKind == kind else { return }
            gallery = result
        }
    }

    @ViewBuilder
    private var newCommentsPill: some View {
        if let pendingDetail, let current = detail, pendingDetail.comments.count > current.comments.count {
            Button {
                setDetail(pendingDetail)
                self.pendingDetail = nil
            } label: {
                Text("\(pendingDetail.comments.count - current.comments.count) 条新回复")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.seekOnInk)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Color.seekGreen, in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 84)
            .accessibilityLabel("查看新回复")
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    /// Fetches a fresh copy without touching the visible list, so scrolling stays put.
    private func lookForNewComments() async {
        guard let current = detail else { return }
        do {
            let fresh = try await account.website.thread(id: post.id, page: page, includeBlocked: showsBlocked,
                                                         force: true, summary: post)
            guard !Task.isCancelled, fresh.comments.count > current.comments.count else { return }
            pendingDetail = fresh
        } catch is CancellationError {
        } catch {
            // A failed background check is silent: the reader can still pull to refresh.
        }
    }

    private func setDetail(_ value: PostDetail?) {
        if value == nil {
            openingGallery?.cancel()
            for page in commentImagePages { page.cancel() }
        }
        commentImagePages = value.map { [ImageGallery.prepareCommentImages($0.comments.filter { showsBlocked || !$0.blocked })] } ?? []
        pages = value.map(ThreadPages.init)
    }

    private func openPostEditor() async {
        guard !openingEditor else { return }; openingEditor = true; defer { openingEditor = false }
        do {
            let first = try await account.website.thread(id:post.id,page:1)
            guard first.op.uid == account.user?.id,first.locked != true,let original = first.comments.first(where:{ $0.floorIndex == 0 }) else { throw SiteError.message("这篇帖子暂时不能编辑。") }
            editorRequest = .init(mode:.editPost(postID:post.id,originalRank:first.rank ?? 0),seed:EditorDraft(title:first.title,content:original.markdown,category:first.category ?? "daily",rank:first.rank ?? 0))
        } catch { actionError = SiteError.displayMessage(for: error); showsActionError = true }
    }

    private func edit(_ comment: ForumComment) {
        let mode: EditorMode = comment.floorIndex == 0 ? .editPost(postID: post.id, originalRank: detail?.rank ?? 0) : .editComment(commentID: comment.id)
        editorRequest = .init(mode: mode, seed: EditorDraft(title: detail?.title ?? post.title, content: comment.markdown, category: detail?.category ?? "daily", rank: detail?.rank ?? 0), affectedPostID: post.id)
    }
    private func pin(_ comment: ForumComment) async {
        guard let userID = account.user?.id, detail?.op.uid == userID, busyCommentID == nil else { return }
        busyCommentID = comment.id
        defer { busyCommentID = nil }
        do {
            let _: ReactionResponse = try await account.website.perform(.pinComment(id: comment.id, pinned: comment.pined == true), userID: userID, affectedPostID: post.id)
            page = 1; refreshID = UUID(); await account.refresh(force: true)
        } catch { actionError = SiteError.displayMessage(for: error); showsActionError = true }
    }
    private func setCollection(_ collected: Bool) async {
        do {
            if try await account.confirmSignedIn() {
                try await account.collections.setCollected(collected, postID: post.id)
            } else {
                showsSignIn = true
            }
        } catch is CancellationError {
        } catch {
            collectionError = (collected, account.revision, SiteError.displayMessage(for: error))
            showsCollectionError = true
        }
    }

    private func prepare(_ reaction: CommentReaction, commentID: Int) async {
        defer { if !Task.isCancelled { reactionToPrepare = nil } }
        do {
            try await account.withConfirmedSignIn(onSignedOut: { showsSignIn = true }) { _ in
                let revision = account.revision
                if let detail, !detail.comments.contains(where: { $0.id == commentID && !$0.hasReacted(reaction) }) { return }
                if reaction == .upvote {
                    await submit(PendingReaction(commentID: commentID, reaction: reaction, cost: 0, accountRevision: revision))
                } else {
                    let cost = reaction == .like ? try await account.website.chickenCost() : 2
                    try Task.checkCancellation()
                    guard account.revision == revision, account.signInStatus == .signedIn else { return }
                    pendingReaction = PendingReaction(commentID: commentID, reaction: reaction, cost: cost, accountRevision: revision)
                    showsReactionConfirmation = true
                }
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            actionError = SiteError.displayMessage(for: error)
            showsActionError = true
        }
    }

    private func submit(_ pending: PendingReaction) async {
        guard busyCommentID == nil, accessError == nil, account.revision == pending.accountRevision,
              account.signInStatus == .signedIn, let userID = account.user?.id else { return }
        if let detail, !detail.comments.contains(where: { $0.id == pending.commentID && !$0.hasReacted(pending.reaction) }) { return }
        busyCommentID = pending.commentID
        defer { busyCommentID = nil }
        do {
            if pending.reaction == .like {
                let cost = try await account.website.chickenCost()
                guard account.revision == pending.accountRevision, account.signInStatus == .signedIn else { return }
                if cost > pending.cost {
                    pendingReaction = PendingReaction(commentID: pending.commentID, reaction: pending.reaction, cost: cost, accountRevision: pending.accountRevision)
                    showsReactionConfirmation = true
                    return
                }
            }
            try Task.checkCancellation()
            let response = try await account.website.react(commentID: pending.commentID, postID: post.id, reaction: pending.reaction, userID: userID)
            guard account.revision == pending.accountRevision else { return }
            if let count = response.current {
                pages?.apply(pending.reaction, count: count, to: pending.commentID)
            }
            account.updateCoins(response.coin)
            pendingReaction = nil
            Task { await account.refresh(force: true) }
        } catch is CancellationError {
        } catch {
            actionError = SiteError.displayMessage(for: error)
            showsActionError = true
            await account.refresh()
        }
    }

    private func commentsLoader(for page: Int, loadingEarlier: Bool) -> some View {
        ThreadCommentsLoader(page: page, loadingEarlier: loadingEarlier, error: commentPageErrors[page],
                             canLoad: requestedFloor == nil && requestedCommentPage == nil) {
            guard requestedCommentPage == nil else { return }
            requestedCommentPage = page
        }
    }

    private func loadCommentPage(_ requestedPage: Int) async {
        let generation = loadID
        defer {
            if !Task.isCancelled, loadID == generation, requestedCommentPage == requestedPage {
                requestedCommentPage = nil
            }
        }
        let kind = threadKind
        guard loadedKey?.kind == kind, !isLoading, let loadedPages = pages?.loaded,
              pages?.canLoad(requestedPage) == true else { return }
        let loadingEarlier = requestedPage < loadedPages.lowerBound
        let sessionRevision = account.revision
        let force = commentPageErrors.removeValue(forKey: requestedPage) != nil
        do {
            let result = try await account.website.thread(id: post.id, page: requestedPage, includeBlocked: showsBlocked, force: force)
            try Task.checkCancellation()
            guard loadID == generation, requestedCommentPage == requestedPage, threadKind == kind,
                  account.revision == sessionRevision else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            guard let comments = pages?.merge(result, requestedPage: requestedPage) else { throw SiteError.invalidResponse }
            commentImagePages.append(ImageGallery.prepareCommentImages(comments.filter { showsBlocked || !$0.blocked }))
            if loadingEarlier {
                if let heldFloor {
                    // The position still names the held floor, so scrolling to it again would change nothing.
                    // Clear it, then scroll back once the inserted replies are laid out.
                    scrollPosition = ScrollPosition(idType: Int.self)
                    Task { scrollPosition.scrollTo(id: heldFloor, anchor: .top) }
                }
                if let date = comments.first(where: { $0.floorIndex == 0 })?.time.date { createdDate = date }
            }
        } catch is CancellationError { }
        catch {
            guard !Task.isCancelled, loadID == generation, requestedCommentPage == requestedPage, threadKind == kind else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            if let accessError = error as? PostAccessError { showAccessError(accessError) }
            else { commentPageErrors[requestedPage] = SiteError.displayMessage(for: error) }
        }
    }

    private func showAccessError(_ error: PostAccessError) {
        setDetail(nil)
        createdDate = nil
        self.error = error
    }

    private func load(force: Bool = false) async {
        let key = account.website.threadKey(id: post.id, page: page, includeBlocked: showsBlocked, viewerID: account.user?.id)
        let force = force || (loadedRefreshID != nil && loadedRefreshID != refreshID)
        if !force, loadedKey == key, loadedRefreshID == refreshID, detail != nil, error == nil { return }
        let operation = UUID()
        loadID = operation
        requestedCommentPage = nil
        commentPageErrors.removeAll()
        if loadedKey != key { setDetail(nil) }
        loadedKey = key
        if detail == nil, let cached: PostDetail = account.website.cached(key: key) { setDetail(cached) }
        if let date = detail?.comments.first(where: { $0.floorIndex == 0 })?.time.date { createdDate = date }
        loadedRefreshID = refreshID
        isLoading = true
        error = nil
        defer { if loadID == operation { isLoading = false } }
        let sessionRevision = account.revision
        let collectionRevision = account.collections.revision
        do {
            let result = try await account.website.thread(id: post.id, page: page, includeBlocked: showsBlocked,
                                                          force: force, summary: post)
            try Task.checkCancellation()
            guard loadID == operation, threadKind == key.kind else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            setDetail(result)
            account.collections.observe([post.id], collected: result.collected == true, expectedRevision: collectionRevision)
            if let date = result.comments.first(where: { $0.floorIndex == 0 })?.time.date { createdDate = date }
        } catch is CancellationError { }
        catch {
            guard !Task.isCancelled, loadID == operation, threadKind == key.kind else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            if let accessError = error as? PostAccessError { showAccessError(accessError) }
            else { self.error = error }
        }
    }
}

private struct PendingReply: Identifiable {
    let id = UUID()
    let text: String
    let date: Date
}
