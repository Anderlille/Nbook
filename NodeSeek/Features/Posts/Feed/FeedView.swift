import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct FeedView: View {
    var isSearch = false
    var recommended = false
    var isLinkedPage = false
    var selectedPostID: Int? = nil
    let scrollToTopRequest: UUID?
    @Environment(\.openPost) private var openPost
    @Environment(\.openMemberDestination) private var openMember
    @Environment(AccountSession.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if targetEnvironment(macCatalyst)
    @Environment(MacToolbarModel.self) private var macToolbar: MacToolbarModel?
    #endif
    @AppStorage("showsBlockedContent") private var showsBlocked = false
    private var categories: CategoryStore { account.categories }
    /// The list column's width, which the Mac toolbar search field follows.
    @State private var listWidth: CGFloat = 0
    @State private var posts: [PostSummary] = []
    @State private var pinnedPosts: [PostSummary] = []
    @State private var category = ""
    @State private var sort = FeedSort.postTime
    @State private var query = ""
    @State private var submittedQuery = ""
    /// Whether the search field looks through posts or members.
    @State private var searchScope: FeedSearchScope = .posts
    @State private var page = 1
    @State private var hasNextPage = false
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var error: LoadFailure?
    @State private var nextPageError: String?
    @State private var showsVerification = false
    @State private var showsSignIn = false
    @State private var collectionError: (postID: Int, collected: Bool, revision: Int, message: String)?
    @State private var showsCollectionError = false
    @State private var refreshID = UUID()
    @State private var loadID = UUID()
    @State private var loadedKey: SiteRequestKey?
    @State private var loadedRefreshID: UUID?
    @State private var showsCategories = false
    /// The board a search runs in, kept apart from the feed's own board.
    @State private var searchCategory = ""
    @State private var picksSearchCategory = false
    /// Pinned posts stay folded until the reader pulls the list down or taps the bar.
    @State private var showsPinnedPosts = false
    // TEMPORARY diagnostics: the largest single-step change seen in each scroll value.
    @State private var debugMaxOffsetDelta: CGFloat = 0
    @State private var debugMaxInsetDelta: CGFloat = 0
    @State private var isSearchExpanded = false
    @FocusState private var isSearchFocused: Bool
    @ScaledMetric(relativeTo: .body) private var actionSymbolSize = 20.0
    @State private var showsEditor = false
    @State private var openingNewPost = false
    @State private var newPostError: String?
    @State private var showsNewPostError = false

    init(
        isSearch: Bool = false,
        recommended: Bool = false,
        initialCategory: String = "",
        initialSort: FeedSort = .postTime,
        initialQuery: String = "",
        isLinkedPage: Bool = false,
        selectedPostID: Int? = nil,
        scrollToTopRequest: UUID? = nil
    ) {
        self.isSearch = isSearch
        self.recommended = recommended
        self.isLinkedPage = isLinkedPage
        self.selectedPostID = selectedPostID
        self.scrollToTopRequest = scrollToTopRequest
        _category = State(initialValue:initialCategory); _sort = State(initialValue:initialSort)
        _query = State(initialValue:initialQuery); _submittedQuery = State(initialValue:initialQuery)
    }

    private var requestKey: String {
        // The search's own board belongs in the key, otherwise picking one leaves the old results
        // on screen until the reader refreshes by hand.
        "\(showsBlocked)|\(category)|\(searchCategory)|\(sort.rawValue)|\(submittedQuery)|\(refreshID)|\(account.revision)"
    }
    private var feedKind: String { showsBlocked ? "feed-including-blocked" : "feed" }
    private var firstPageKey: SiteRequestKey {
        account.website.feedKey(route(page: 1), includeBlocked: showsBlocked, viewerID: account.user?.id)
    }
    private var showsSortInCategoryPicker: Bool { !isSearch && !isLinkedPage }
    /// The community home on a Mac keeps New Post and its category in the sidebar and search in the toolbar over the list, not a row above it.
    private var usesMacToolbar: Bool {
        #if targetEnvironment(macCatalyst)
        !isSearch && !isLinkedPage && !recommended
        #else
        false
        #endif
    }

    var body: some View {
        Group {
            if isSearch {
                postList
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索帖子")
                    .navigationTitle("搜索")
                    .toolbar(.visible,for:.navigationBar)
                    .hidesTabBarWhenPushed()
            } else if isLinkedPage {
                postList.navigationTitle(recommended ? "推荐阅读" : (categories.items.first { $0.id == category }?.title ?? "社区"))
                    .toolbar(.visible,for:.navigationBar).hidesTabBarWhenPushed()
            } else {
                postList
                    .navigationTitle("社区")
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSearch {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("搜索选项", image: .inkSearchOptions) {
                        searchOptions
                    }
                }
            } else if recommended {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: NodeSeekRoute.recommended(page: 1).url) {
                        Label("分享推荐阅读", image: .inkShareFeatured)
                    }
                }
            }
        }
        // With a sidebar the category heads it under New Post and search sits in the toolbar over the list, filling the
        // strip above it; a narrow window folds the sidebar into a tab bar, so New Post and the category join search there.
        .macToolbar(.sidebar, items: usesMacToolbar && showsMacSidebar ? [macCategoryItem] : [])
        .macToolbar(.leading, items: usesMacToolbar ? (showsMacSidebar ? [macSearchItem] : [macSearchItem, macCategoryItem, macComposeItem]) : [])
        #if targetEnvironment(macCatalyst)
        .onChange(of: macToolbar?.composeRequests) { if usesMacToolbar { openingNewPost = true } }
        #endif
        .onSubmit(of: .search, submitSearch)
        .onChange(of: query) { if query.isEmpty { submittedQuery = "" } }
        .refreshable { await load(reset: true, force: true) }
        .onScrollGeometryChange(for: CGSize.self) { geometry in
            CGSize(width: geometry.contentOffset.y, height: geometry.contentInsets.top)
        } action: { old, new in
            debugMaxOffsetDelta = max(debugMaxOffsetDelta, abs(new.width - old.width))
            debugMaxInsetDelta = max(debugMaxInsetDelta, abs(new.height - old.height))
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                Text(String(format: "位移 %.0f ｜ 内边距 %.0f",
                            debugMaxOffsetDelta, debugMaxInsetDelta))
                    .font(.caption2.monospaced())
                Button("清零") {
                    debugMaxOffsetDelta = 0
                    debugMaxInsetDelta = 0
                }
                .font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.75), in: .capsule)
            .foregroundStyle(.white)
            .padding(.bottom, 8)
        }
        .menuRefreshable { await load(reset: true, force: true) }
        .task(id: requestKey) { await load(reset: true) }
        .task(id: account.revision) { if !recommended { await categories.refresh() } }
        .task(id: openingNewPost) {
            if openingNewPost { await openNewPost() }
        }
        .onDisappear { openingNewPost = false }
        .sheet(isPresented: $showsVerification, onDismiss: { refreshID = UUID() }) { WebsiteView(initialURL: NodeSeekRoute.home.url) }
        .sheet(isPresented: $showsSignIn) { SignInView() }
        .alert("无法打开发帖编辑器", isPresented: $showsNewPostError) {
            Button("重试") { openingNewPost = true }
            Button("取消", role: .cancel) { }
        } message: { Text(newPostError ?? "") }
        .alert("收藏操作未完成", isPresented: $showsCollectionError, presenting: collectionError) { failure in
            Button("重试") {
                guard account.revision == failure.revision else { return }
                Task { await setCollection(failure.collected, for: failure.postID) }
            }
            Button("取消", role: .cancel) { }
        } message: { failure in
            Text(failure.message)
        }
        .sheet(isPresented: $showsCategories, onDismiss: {
            // Picking a board after typing should search straight away, without a second return.
            if picksSearchCategory {
                let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !typed.isEmpty, typed != submittedQuery { submittedQuery = typed }
            }
        }) {
            // An explicit binding rather than a conditional one: the first presentation used to
            // capture the wrong side and write the choice into the feed's board.
            CategoryPicker(selection: categorySelection,
                           sort: showsSortInCategoryPicker ? $sort : nil)
        }
        .sheet(isPresented: $showsEditor) {
            ForumEditorView(request: .init(mode: .newPost, seed: EditorDraft(category: category.isEmpty ? "daily" : category))) { result in
                refreshID = UUID()
                if let redirect = result.redirect, let address = PostAddress(redirect) { openPost(address.summary) }
            }
        }
    }

    @ViewBuilder private var searchOptions: some View {
        if let url = googleURL { Link("在 Google 搜索", destination: url) }
    }

    private func submitSearch() {
        submittedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        isSearchFocused = false
    }

    private var searchAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.25)
    }

    private func openSearch() {
        // Expand now, then focus on the next turn of the run loop: asking in the same pass is too
        // early, because the field has not been added to the hierarchy yet and the keyboard never
        // comes up until the reader taps again.
        isSearchExpanded = true
        DispatchQueue.main.async { isSearchFocused = true }
    }

    private func closeSearch() {
        isSearchFocused = false
        withAnimation(searchAnimation) { isSearchExpanded = false }
        query = ""
        submittedQuery = ""
        searchScope = .posts
    }

    private var googleURL: URL? {
        guard !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        var c = URLComponents(string:"https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name:"q",value:"site:www.nodeseek.com " + query)]
        return c?.url
    }

    private enum FeedScrollTarget: Hashable {
        case top
    }

    private var postList: some View {
        ScrollViewReader { proxy in
            feedList
                .onChange(of: scrollToTopRequest) {
                    guard scrollToTopRequest != nil else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                        proxy.scrollTo(FeedScrollTarget.top, anchor: .top)
                    }
                }
        }
    }

    private var feedList: some View {
        let matchesVisibility = loadedKey?.kind == feedKind
        let isSwitchingVisibility = !matchesVisibility && (!isSearch || !submittedQuery.isEmpty)
        let verticalMargin: CGFloat = recommended ? 8 : 6
        return List {
            if let error, hasContent {
                topMargin(visualHeight: verticalMargin)
                // A failed refresh keeps the posts already on screen and notes the problem above them.
                LoadFailureBanner(failure: error, isRetrying: isLoading) { refreshID = UUID() }
                    .listRowInsets(EdgeInsets(top: 4, leading: SeekLayout.gutter, bottom: 6, trailing: SeekLayout.gutter))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            Section {
                if error == nil || !hasContent {
                    topMargin(visualHeight: verticalMargin)
                }
                if showsSearchScope {
                    searchScopePicker
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 2, leading: SeekLayout.gutter, bottom: 8, trailing: SeekLayout.gutter))
                }
                if showsSearchScope, searchScope == .users {
                    if submittedQuery.isEmpty {
                        ContentUnavailableView("搜索社区用户", image: .inkFindMember, description: Text("输入用户名或 UID。"))
                            .listRowSeparator(.hidden)
                    } else {
                        FeedMemberSearchResults(query: submittedQuery)
                    }
                } else {
                    if matchesVisibility, !pinnedPosts.isEmpty {
                        pinnedBar
                        if showsPinnedPosts {
                            if pinnedPosts.count > 1 {
                                PinnedPostCarousel(posts: pinnedPosts, card: postButton)
                                    .id(loadedKey)
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets())
                            } else if let post = pinnedPosts.first {
                                postRow(post)
                            }
                        }
                    }
                    ForEach(matchesVisibility ? posts : []) { post in
                        postRow(post)
                    }
                    if (isLoading && !isLoadingMore) || isSwitchingVisibility {
                        // Keep the current list visible while refreshing.
                        if isSwitchingVisibility || (posts.isEmpty && pinnedPosts.isEmpty) {
                            HStack { Spacer(); ProgressView("正在加载"); Spacer() }.listRowSeparator(.hidden)
                        }
                    } else if isSearch && submittedQuery.isEmpty {
                        ContentUnavailableView("搜索社区帖子", image: .inkSearchPosts, description: Text("输入标题或关键词。"))
                            .listRowSeparator(.hidden)
                    } else if hasNextPage, error == nil, loadedKey == firstPageKey, loadedRefreshID == refreshID,
                              hasContent {
                        // An empty page has to fall through to the "no results" row: otherwise a search
                        // that matches nothing keeps asking for the next page and spins forever.
                        LoadMoreRow(error: nextPageError) {
                            await load(reset: false, force: nextPageError != nil)
                        }
                        .id(page)
                    } else if posts.isEmpty && pinnedPosts.isEmpty && error == nil {
                        if recommended {
                            ContentUnavailableView("暂无推荐阅读", image: .inkFeatured, description: Text("下拉刷新以重新获取社区精选主题。"))
                                .listRowSeparator(.hidden)
                        } else {
                            ContentUnavailableView("没有找到帖子", image: .inkNoMatchingPosts, description: Text("换个关键词，或浏览其他版块。"))
                                .listRowSeparator(.hidden)
                        }
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .overlay {
            if let error, !hasContent, !isSwitchingVisibility {
                LoadFailureView(failure: error, isRetrying: isLoading,
                                offersWebsite: account.website.needsWebsite,
                                websiteURL: recommended ? NodeSeekRoute.recommended(page: 1).url : NodeSeekRoute.home.url,
                                retry: { refreshID = UUID() }, verify: { showsVerification = true })
            }
        }
        .seekCanvas(margins: .keepsGutter)
        .contentMargins(.top, scrollToTopRequest == nil ? verticalMargin : 0, for: .scrollContent)
        .contentMargins(.bottom, verticalMargin, for: .scrollContent)
        .transformEnvironment(\.defaultMinListRowHeight) { height in
            if scrollToTopRequest != nil { height = 0 }
        }
        // On a Mac the filter row's controls live in the window toolbar and sidebar, so the list starts right under the toolbar.
        .modifier(OptionalFeedFilterBar(isEnabled: !recommended && !usesMacToolbar) { filterBar })
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { listWidth = $0 }
        // An open search folds away once the reader scrolls, taps outside it or leaves the page;
        // a search with results only drops the keyboard.
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { foldSearchIfEmpty() }
        }
        // The pinned bar only unfolds when it is tapped; a pull-to-refresh must not open it.
        .onChange(of: pinnedPosts.map(\.id)) { _, _ in
            // A different board's pinned posts start folded again.
            showsPinnedPosts = false
        }

        .onAppear { isSearchFocused = false }
        .onDisappear {
            isSearchFocused = false
            foldSearchIfEmpty()
        }
        #if DEBUG
        .modifier(UITestPostOpener(posts: posts, isEnabled: !isSearch && !recommended && !isLinkedPage))
        #endif
    }

    @ViewBuilder private func topMargin(visualHeight: CGFloat) -> some View {
        if scrollToTopRequest != nil {
            // A row at the top lets the list scroll back to the margin above the first post.
            Color.clear.frame(height: visualHeight)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityHidden(true)
                .id(FeedScrollTarget.top)
        }
    }

    private var hasContent: Bool { !posts.isEmpty || !pinnedPosts.isEmpty }

    private func foldSearchIfEmpty() {
        guard isSearchExpanded else { return }
        isSearchFocused = false
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { closeSearch() }
    }

    /// The scope picker belongs to the search field, whether the field is the page's own or the
    /// one that unfolds over the feed.
    private var showsSearchScope: Bool { isSearch || isSearchExpanded || !submittedQuery.isEmpty }

    /// Chooses whether the field above looks through posts or members.
    /// Reads and writes whichever board the picker was opened for, resolved at access time so the
    /// very first presentation cannot land on the wrong one.
    private var categorySelection: Binding<String> {
        Binding(get: { picksSearchCategory ? searchCategory : category },
                set: { value in
                    if picksSearchCategory { searchCategory = value } else { category = value }
                })
    }

    private var searchCategoryTitle: String {
        searchCategory.isEmpty ? "全部板块" : (categories.items.first { $0.id == searchCategory }?.title ?? searchCategory)
    }

    private var searchScopePicker: some View {
        SeekSegmentedPicker(title: "搜索范围", selection: $searchScope,
                            options: FeedSearchScope.allCases, label: \.title)
            .accessibilityIdentifier("feed-search-scope")
    }

    /// A thin handle that keeps the pinned posts out of the way until they are wanted.
    private var pinnedBar: some View {
        Button {
            withAnimation(.snappy(duration: 0.26)) { showsPinnedPosts.toggle() }
        } label: {
            HStack(spacing: 6) {
                Image(.inkPinnedPost)
                    .imageScale(.small)
                    .foregroundStyle(Color.seekGreen)
                    .accessibilityHidden(true)
                Text("置顶 \(pinnedPosts.count) 条")
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .rotationEffect(.degrees(showsPinnedPosts ? 180 : 0))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 26)
            .background(Color.seekTray.opacity(0.6), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 4, trailing: 16))
        .accessibilityLabel(showsPinnedPosts ? "收起置顶帖子" : "展开 \(pinnedPosts.count) 条置顶帖子")
    }

    private func postRow(_ post: PostSummary) -> some View {
        postButton(post)
            .postCardRow()
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                collectionButton(for: post.id).tint(.seekGreen)
            }
    }

    private func selectPost(_ post: PostSummary) {
        isSearchFocused = false
        foldSearchIfEmpty()
        openPost(post)
    }

    private func postButton(_ post: PostSummary) -> some View {
        let isSelected = selectedPostID == post.id
        return Button { selectPost(post) } label: { PostRow(post: post, isSelected: isSelected) }
            .buttonStyle(.seekCard)
            .hoverEffect(.highlight)
            .postTransitionSource(post)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contextMenu {
                Button("阅读全文", image: .inkReadPost) { selectPost(post) }
                if let id = post.authorID {
                    Button { openMember(.profile(id)) } label: {
                        Label("查看作者主页", image: .inkProfile)
                    }
                }
                collectionButton(for: post.id)
                ShareLink(item: post.url) { Label("分享帖子", image: .inkSharePost) }
            } preview: {
                PostPreview(post: post)
                    .environment(account)
            }
    }

    private func collectionButton(for postID: Int) -> some View {
        let isCollected = account.collections.status(postID) == true
        return Button(isCollected ? "取消收藏" : "收藏", image: isCollected ? .inkUnsavePost : .inkSavePost) {
            Task { await setCollection(!isCollected, for: postID) }
        }
        .disabled(account.collections.updating.contains(postID))
    }

    private func setCollection(_ collected: Bool, for postID: Int) async {
        do {
            if try await account.confirmSignedIn() {
                try await account.collections.setCollected(collected, postID: postID)
            } else {
                showsSignIn = true
            }
        } catch is CancellationError {
        } catch {
            collectionError = (postID, collected, account.revision, SiteError.displayMessage(for: error))
            showsCollectionError = true
        }
    }

    private func openNewPost() async {
        defer { if !Task.isCancelled { openingNewPost = false } }
        do {
            try await account.withConfirmedSignIn(onSignedOut: { showsSignIn = true }) { _ in
                showsEditor = true
            }
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            newPostError = SiteError.displayMessage(for: error)
            showsNewPostError = true
        }
    }

    private var filterBar: some View {
        // While the search field is open the chip shows, and edits, the board the search runs in.
        let shownCategory = isSearchExpanded ? searchCategory : category
        let categoryTitle = categories.items.first { $0.id == shownCategory }?.title ?? shownCategory
        let sortSelection = showsSortInCategoryPicker ? nil : $sort
        return FeedFilterBar(category: categoryTitle, sort: sortSelection, onCategories: {
            picksSearchCategory = isSearchExpanded || isSearch
            showsCategories = true
        },
                             isSearchExpanded: isSearchExpanded) {
            FeedSearchBar(query: $query, isExpanded: isSearchExpanded, focus: $isSearchFocused,
                          placeholder: searchScope.prompt,
                          onSubmit: submitSearch, onOpen: openSearch, onClose: closeSearch)
        } actions: {
            if !isSearch {
                if isSearchExpanded { categoryIconButton } else { newPostButton }
            }
        }
    }

    private var showsMacSidebar: Bool {
        #if targetEnvironment(macCatalyst)
        macToolbar?.tracksSidebar ?? true
        #else
        false
        #endif
    }

    private var macComposeItem: MacToolbarItem {
        MacToolbarItem(id: MacToolbarItem.composeID, label: "发布帖子", image: .inkComposePost,
                       isEnabled: !openingNewPost) { openingNewPost = true }
    }

    private var macSearchItem: MacToolbarItem {
        // Beside the sidebar the field sits alone over the list, so it spans the cards below it.
        let cardWidth = min(listWidth - 2 * SeekLayout.gutter, SeekLayout.readableWidth)
        return MacToolbarItem(id: "search", label: "搜索帖子", image: .inkSearchPosts,
                              kind: .search(prompt: "搜索帖子", text: query),
                              width: showsMacSidebar && cardWidth > 0 ? cardWidth.rounded() : nil,
                              action: submitSearch, onTextChange: { query = $0 })
    }

    private var macCategoryItem: MacToolbarItem {
        let categoryTitle = categories.items.first { $0.id == category }?.title ?? category
        var sections: [[MacToolbarMenuEntry]] = []
        if showsSortInCategoryPicker {
            sections.append(FeedSort.allCases.map { option in
                MacToolbarMenuEntry(id: "sort.\(option.rawValue)", title: option.title, isOn: sort == option) { sort = option }
            })
        }
        sections.append(categories.items.map { item in
            MacToolbarMenuEntry(id: "category.\(item.id)", title: item.title, image: item.inkIcon,
                                isOn: category == item.id) { category = item.id }
        })
        return MacToolbarItem(id: "category", label: "选择版块，当前\(categoryTitle)", image: .inkFilter,
                              kind: .menu(title: categoryTitle, sections: sections))
    }

    /// Takes the compose button's place while the search field is open: same size, board icon.
    private var categoryIconButton: some View {
        let size = min(actionSymbolSize, 32)
        return Button {
            picksSearchCategory = true
            showsCategories = true
        } label: {
            Image(.inkAllBoards)
                .resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.seekButtonIconOnDark)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("选择搜索板块，当前\(searchCategoryTitle)")
        .glassEffect(.clear.tint(.black).interactive(), in: .circle)
    }

    private var newPostButton: some View {
        let size = min(actionSymbolSize, 32)
        return Button {
            openingNewPost = true
        } label: {
            Image(.inkComposePost)
                .resizable().scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color.seekButtonIconOnDark)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("发布帖子")
        .keyboardShortcut("n", modifiers: .command)
        .disabled(openingNewPost)
        .glassEffect(.clear.tint(.black).interactive(), in: .circle)
    }

    private func route(page: Int) -> NodeSeekRoute {
        if recommended { return .recommended(page: page) }
        if submittedQuery.isEmpty { return .feed(category: category, sort: sort, page: page) }
        return .search(query: submittedQuery, category: searchCategory, sort: sort, page: page)
    }

    /// One page of results, straight from the site. Multi-word lookups used to fan out into
    /// several requests, which the site answers with a rate-limit error, so it stays one call.
    private func fetchPage(page requestedPage: Int, force: Bool) async throws
        -> (posts: [PostSummary], pinnedPosts: [PostSummary], hasNextPage: Bool) {
        let result = try await account.website.feed(route(page: requestedPage), includeBlocked: showsBlocked, force: force)
        return (result.posts, result.pinnedPosts, result.hasNextPage)
    }

    private func load(reset: Bool, force: Bool = false) async {
        let key = firstPageKey
        let request = requestKey
        let force = force || (loadedRefreshID != nil && loadedRefreshID != refreshID)
        if reset {
            if !force, loadedKey == key, !posts.isEmpty || !pinnedPosts.isEmpty { return }
        } else {
            guard !isLoading, hasNextPage, error == nil, loadedKey == key, loadedRefreshID == refreshID else { return }
        }
        let operation = UUID()
        loadID = operation
        defer {
            if loadID == operation {
                isLoading = false
                isLoadingMore = false
            }
        }
        nextPageError = nil
        // The member scope has its own loader, so the post pipeline stays out of its way.
        if (isSearch && submittedQuery.isEmpty) || (searchScope == .users && !submittedQuery.isEmpty) {
            posts = []
            pinnedPosts = []
            error = nil
            hasNextPage = false
            return
        }
        let requestedPage = reset ? 1 : page + 1
        loadedRefreshID = refreshID
        if reset {
            if loadedKey != key { posts = []; pinnedPosts = []; hasNextPage = false; page = 1 }
            if posts.isEmpty, pinnedPosts.isEmpty, let cached: FeedPage = account.website.cached(key: key) {
                posts = cached.posts; pinnedPosts = cached.pinnedPosts; hasNextPage = cached.hasNextPage
            }
            loadedKey = key
        }
        isLoading = true
        isLoadingMore = !reset
        error = nil
        let sessionRevision = account.revision
        do {
            let result = try await fetchPage(page: requestedPage, force: force)
            try Task.checkCancellation()
            guard loadID == operation, requestKey == request else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            guard account.revision == sessionRevision else { return }
            if reset {
                posts = result.posts
                pinnedPosts = result.pinnedPosts
            } else {
                var pinnedIDs = Set(pinnedPosts.map(\.id))
                let newPins = result.pinnedPosts.filter { pinnedIDs.insert($0.id).inserted }
                if !newPins.isEmpty {
                    pinnedPosts += newPins
                    posts.removeAll { pinnedIDs.contains($0.id) }
                }
                var existingIDs = pinnedIDs
                existingIDs.formUnion(posts.map(\.id))
                posts += result.posts.filter { existingIDs.insert($0.id).inserted }
            }
            page = requestedPage
            // A page that adds nothing means the listing has run out, whatever the pager claims.
            hasNextPage = result.hasNextPage && !(result.posts.isEmpty && result.pinnedPosts.isEmpty)
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled, loadID == operation, requestKey == request else { return }
            account.synchronizeAfterRequest(expectedRevision: sessionRevision)
            if reset { self.error = LoadFailure(error) }
            else { nextPageError = SiteError.displayMessage(for: error) }
        }
    }
}

private struct OptionalFeedFilterBar<Bar: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let bar: () -> Bar

    func body(content: Content) -> some View {
        if isEnabled {
            content.safeAreaBar(edge: .top, spacing: 0, content: bar)
        } else {
            content
        }
    }
}
