import FirebaseAuth
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ProfileView: View {

    @EnvironmentObject private var store: CollectionStore
    @EnvironmentObject private var socialStore: SocialStore
    @ObservedObject private var profileStore = ProfileStore.shared

    @State private var showingEditProfile = false
    @State private var showingJoinCollection = false
    @State private var bioExpanded = false
    /// Bumped by the COLLECTIONS count to scroll down to My Collections.
    @State private var collectionsScrollRequest = 0

    private static let myCollectionsAnchor = "myCollections"
    @State private var updatingVisibility: UUID?
    @State private var visibilityError: String?

    /// The user's real collections (P04): ones they created, plus a default
    /// shelf only once it holds something. Not the four fixed hobbies.
    private var myCollections: [PersonalCollection] {
        store.visibleCollections()
    }

    private var publicCollections: [PersonalCollection] {
        myCollections.filter { profileStore.visibility(forCollection: $0) == .isPublic }
    }

    /// Counts are only shown once the account has loaded (P03).
    private var objectCount: Int? { store.cloudReady ? store.activeItems.count : nil }
    private var collectionCount: Int? { store.cloudReady && store.catalogReady ? myCollections.count : nil }
    private var friendCount: Int? { socialStore.friendsState == .ready ? socialStore.friends.count : nil }

    private func publishStats() {
        guard store.cloudReady, store.catalogReady else { return }
        socialStore.publishStats(
            objectCount: store.activeItems.count,
            collectionCount: myCollections.count,
            publicCollections: publicCollections.map {
                .init(name: $0.name, count: store.items(in: $0.id).count, layout: $0.layout.rawValue,
                      id: $0.id.uuidString)
            }
        )
        PublicCollectionPublisher.shared.update(store: store, profile: profileStore)
    }

    private var hasHandle: Bool { !profileStore.profile.handle.isEmpty }

    var body: some View {
        NavigationStack {
            ZStack {
                ArchiveTheme.ivory
                    .ignoresSafeArea()

                ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: 0) {
                        topBar
                        profileHeader
                        socialActionSection
                        myCollectionsSection
                            .id(Self.myCollectionsAnchor)
                        sharedCollectionsSection
                        PastCollectionSection()
                        // Sync details sit at the bottom,
                        // collapsed, so they don't crowd the profile (P05/P06).
                        CloudAccountPanel()
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, MonoTabBar.contentBottomInset)
                    // Keeps the layout readable on iPad and large phones.
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .refreshable { await profileStore.reload() }
                .onChange(of: collectionsScrollRequest) { _, _ in
                    withAnimation(.easeInOut(duration: 0.35)) {
                        scroller.scrollTo(Self.myCollectionsAnchor, anchor: .top)
                    }
                }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingEditProfile) {
                EditProfileView(profileStore: profileStore)
            }
            .sheet(isPresented: $showingJoinCollection) {
                JoinSharedCollectionSheet()
                    .environmentObject(socialStore)
            }
            .task { await profileStore.loadIfNeeded() }
            .onAppear {
                publishStats()
            }
            .onChange(of: store.activeItems.count) { _, _ in publishStats() }
            .onChange(of: publicCollections.map(\.id)) { _, _ in publishStats() }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            Text("PROFILE")
                .font(ArchiveTheme.display(32))
                .foregroundStyle(ArchiveTheme.ink)

            Spacer()

            NavigationLink {
                ProfileSettingsView(profileStore: profileStore)
            } label: {
                circleIcon("line.3.horizontal")
            }
            .buttonStyle(.plain)
            .disabled(profileStore.loadState != .loaded)
            .accessibilityLabel("Settings")
        }
        .padding(.top, 18)
        .padding(.bottom, 16)
    }

    private func circleIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(ArchiveTheme.ink)
            .frame(width: 46, height: 46)
            .background(Color.white.opacity(0.72))
            .clipShape(Circle())
            .overlay {
                Circle().stroke(ArchiveTheme.catalogGray.opacity(0.15), lineWidth: 1)
            }
    }

    // MARK: - Profile Card (loading / error / loaded)

    @ViewBuilder
    private var profileHeader: some View {
        switch profileStore.loadState {
        case .idle, .loading:
            profileCardShell {
                HStack(spacing: 15) {
                    RoundedRectangle(cornerRadius: 23)
                        .fill(ArchiveTheme.paperTan.opacity(0.35))
                        .frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(ArchiveTheme.catalogGray.opacity(0.15)).frame(width: 140, height: 16)
                        Capsule().fill(ArchiveTheme.catalogGray.opacity(0.12)).frame(width: 100, height: 11)
                        Capsule().fill(ArchiveTheme.catalogGray.opacity(0.10)).frame(width: 180, height: 11)
                    }
                    Spacer(minLength: 0)
                    ProgressView()
                        .tint(ArchiveTheme.collectedRed)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading profile")
            }

        case .failed(let message):
            profileCardShell {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 24))
                        .foregroundStyle(ArchiveTheme.collectedRed)
                    Text("COULDN'T LOAD YOUR PROFILE")
                        .font(ArchiveTheme.label(11))
                        .tracking(0.7)
                        .foregroundStyle(ArchiveTheme.ink)
                    Text(message)
                        .font(ArchiveTheme.body(12))
                        .foregroundStyle(ArchiveTheme.catalogGray)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await profileStore.reload() }
                    } label: {
                        Text("TRY AGAIN")
                            .font(ArchiveTheme.label(11))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 22)
                            .frame(height: 40)
                            .background(ArchiveTheme.collectedRed, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
            }

        case .loaded:
            profileCard
        }
    }

    private func profileCardShell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(18)
            .background(Color.white.opacity(0.76))
            .clipShape(RoundedRectangle(cornerRadius: 25))
            .overlay {
                RoundedRectangle(cornerRadius: 25)
                    .stroke(ArchiveTheme.catalogGray.opacity(0.10), lineWidth: 1)
            }
            .shadow(color: ArchiveTheme.ink.opacity(0.06), radius: 14, y: 6)
    }

    private var profileCard: some View {
        let profile = profileStore.profile
        let subtitle = [profileStore.displayHandle, profile.location]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")

        return profileCardShell {
            VStack(spacing: 18) {
                HStack(alignment: .top, spacing: 15) {
                    Button {
                        showingEditProfile = true
                    } label: {
                        ProfileAvatarView(
                            image: profileStore.avatar,
                            initials: profileStore.initials,
                            size: 76
                        )
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 24, height: 24)
                                .background(ArchiveTheme.cabinet, in: Circle())
                                .overlay { Circle().stroke(Color.white, lineWidth: 2) }
                                .offset(x: 4, y: 4)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change profile photo")

                    // Name, handle and bio sit together beside the photo.
                    VStack(alignment: .leading, spacing: 6) {
                    Button {
                        showingEditProfile = true
                    } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.name.isEmpty ? "Add your name" : profile.name)
                            .font(ArchiveTheme.heading(21))
                            .foregroundStyle(profile.name.isEmpty ? ArchiveTheme.catalogGray : ArchiveTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Text(subtitle.isEmpty ? "Add a handle so friends can find you" : subtitle)
                            .font(ArchiveTheme.body(12))
                            .foregroundStyle(ArchiveTheme.catalogGray)
                            .lineLimit(1)

                        if profile.bio.isEmpty {
                            Text("Add a short bio")
                                .font(ArchiveTheme.body(12))
                                .foregroundStyle(ArchiveTheme.catalogGray.opacity(0.7))
                                .padding(.top, 3)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit profile")
                    .accessibilityValue(profile.name)

                    // Long bios show two lines with "more"; tap to read the rest.
                    if !profile.bio.isEmpty {
                        bioText(profile.bio)
                    }
                    }
                    .padding(.top, 2)

                    // The one edit entry (P01): photo, name, handle, bio.
                    Button {
                        showingEditProfile = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ArchiveTheme.ink)
                            .frame(width: 34, height: 34)
                            .background(ArchiveTheme.ivory, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, -6)
                    .padding(.trailing, -8)
                    .accessibilityLabel("Edit profile")
                }

                Rectangle()
                    .fill(ArchiveTheme.catalogGray.opacity(0.15))
                    .frame(height: 1)

                HStack(spacing: 0) {
                    // Each count opens what it counts, like Instagram.
                    NavigationLink {
                        ArchiveSearchView()
                    } label: {
                        ProfileStat(value: objectCount, label: "OBJECTS")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(objectCount.map { "\($0) objects" } ?? "Objects loading")
                    .accessibilityHint("Opens all your objects")
                    statDivider
                    Button {
                        collectionsScrollRequest += 1
                    } label: {
                        ProfileStat(value: collectionCount, label: "COLLECTIONS")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(collectionCount.map { "\($0) collections" } ?? "Collections loading")
                    .accessibilityHint("Scrolls to My Collections")
                    statDivider
                    NavigationLink {
                        FriendsView()
                    } label: {
                        ProfileStat(value: friendCount, label: "FRIENDS")
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(friendCount.map { "\($0) friends" } ?? "Friends loading")
                    .accessibilityHint("Opens your friends list")
                }
            }
        }
    }

    private func bioText(_ bio: String) -> some View {
        // Roughly when two lines aren't enough to show the whole bio.
        let isLong = bio.count > 50 || bio.contains("\n")
        return Button {
            guard isLong else { return }
            withAnimation(.easeInOut(duration: 0.2)) { bioExpanded.toggle() }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(bio)
                    .font(ArchiveTheme.body(12))
                    .foregroundStyle(ArchiveTheme.ink.opacity(0.82))
                    .lineLimit(bioExpanded ? nil : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if isLong {
                    Text(bioExpanded ? "less" : "more")
                        .font(ArchiveTheme.heading(12))
                        .foregroundStyle(ArchiveTheme.catalogGray)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isLong)
        .accessibilityLabel(bio)
        .accessibilityHint(isLong ? (bioExpanded ? "Shows less of your bio" : "Shows your full bio") : "")
    }

    private var statDivider: some View {
        Rectangle()
            .fill(ArchiveTheme.catalogGray.opacity(0.15))
            .frame(width: 1, height: 34)
    }

    // MARK: - Edit Profile / Share Profile / Find Friends

    private var shareMessage: String {
        let name = profileStore.profile.name.isEmpty ? "my" : "\(profileStore.profile.name)'s"
        return "See \(name) collection on MONO."
    }

    private var socialActionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Laid out like Instagram: two text buttons, then a small
            // "discover people" icon button at the end.
            HStack(spacing: 8) {
                if let url = profileStore.shareURL {
                    // The share sheet also has Copy, so no separate button.
                    ShareLink(
                        item: url,
                        subject: Text("My MONO profile"),
                        message: Text(shareMessage)
                    ) {
                        actionLabel("SHARE PROFILE", systemImage: "square.and.arrow.up", primary: false)
                    }
                    .buttonStyle(.plain)
                } else {
                    // No handle yet, so there's no link to share.
                    Button { showingEditProfile = true } label: {
                        actionLabel("SHARE PROFILE", systemImage: "square.and.arrow.up", primary: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Add a handle first to share your profile")
                }

                NavigationLink {
                    FriendsView()
                } label: {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ArchiveTheme.ink)
                        .frame(width: 44, height: 40)
                        .background(Color.white.opacity(0.76))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(ArchiveTheme.catalogGray.opacity(0.15), lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Friends")
                .overlay(alignment: .topTrailing) {
                    if !socialStore.friendRequests.isEmpty {
                        Circle().fill(ArchiveTheme.collectedRed).frame(width: 9, height: 9).offset(x: 2, y: -2)
                            .accessibilityHidden(true)
                    }
                }
            }
            .disabled(profileStore.loadState != .loaded)

            if profileStore.loadState == .loaded && !hasHandle {
                Text("Add a handle to share your profile.")
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(ArchiveTheme.catalogGray)
                    .padding(.horizontal, 3)
            }
        }
        .padding(.top, 14)
    }

    private func actionLabel(_ title: String, systemImage: String?, primary: Bool) -> some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
        }
            .font(ArchiveTheme.label(11))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .foregroundStyle(primary ? Color.white : ArchiveTheme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(primary ? ArchiveTheme.collectedRed : Color.white.opacity(0.76))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                if !primary {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(ArchiveTheme.catalogGray.opacity(0.15), lineWidth: 1)
                }
            }
    }

    // MARK: - My Collections (Profile → Collection, public / private)

    private var myCollectionsSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("MY COLLECTIONS")
                    .font(ArchiveTheme.heading(18))
                    .foregroundStyle(ArchiveTheme.ink)
                Spacer()
                if !myCollections.isEmpty {
                    Text("\(publicCollections.count) PUBLIC")
                        .font(ArchiveTheme.label(10))
                        .tracking(0.7)
                        .foregroundStyle(ArchiveTheme.catalogGray)
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, 3)

            if !store.cloudReady || !store.catalogReady {
                ProgressView()
                    .tint(ArchiveTheme.collectedRed)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
            } else if myCollections.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.system(size: 27))
                        .foregroundStyle(ArchiveTheme.collectedRed)
                    Text("NO COLLECTIONS YET")
                        .font(ArchiveTheme.label(11))
                        .foregroundStyle(ArchiveTheme.ink)
                    Text("Add your first object with the + button.\nYour collections will show up here.")
                        .font(ArchiveTheme.body(12))
                        .foregroundStyle(ArchiveTheme.catalogGray)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .background(Color.white.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(myCollections) { collection in
                    myCollectionRow(collection)
                }

                Text(visibilityError ?? "Private collections are only visible to you. Public ones show on your profile for other collectors.")
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(visibilityError == nil ? ArchiveTheme.catalogGray : ArchiveTheme.collectedRed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 3)
            }
        }
    }

    private func myCollectionRow(_ collection: PersonalCollection) -> some View {
        let count = store.items(in: collection.id).count
        return HStack(spacing: 12) {
            NavigationLink {
                ShelfDetailView(category: collection.layout, collectionID: collection.id)
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 13)
                            .fill(ArchiveTheme.paperTan.opacity(0.45))
                        Image(systemName: collection.layout.systemImage)
                            .font(.system(size: 21))
                            .foregroundStyle(ArchiveTheme.ink)
                    }
                    .frame(width: 52, height: 52)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(collection.name)
                            .font(ArchiveTheme.heading(16))
                            .foregroundStyle(ArchiveTheme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text("\(count) OBJECT\(count == 1 ? "" : "S")")
                            .font(ArchiveTheme.label(9))
                            .tracking(0.5)
                            .foregroundStyle(ArchiveTheme.catalogGray)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this collection")

            visibilityMenu(for: collection)
        }
        .padding(14)
        .background(Color.white.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay {
            RoundedRectangle(cornerRadius: 17)
                .stroke(ArchiveTheme.catalogGray.opacity(0.10), lineWidth: 1)
        }
    }

    private func visibilityMenu(for collection: PersonalCollection) -> some View {
        let current = profileStore.visibility(forCollection: collection)
        let selection = Binding<CollectionVisibility>(
            get: { profileStore.visibility(forCollection: collection) },
            set: { newValue in setVisibility(newValue, for: collection) }
        )

        return Menu {
            Picker("Who can see this", selection: selection) {
                ForEach(CollectionVisibility.allCases) { option in
                    Label(option.title, systemImage: option.systemImage).tag(option)
                }
            }
        } label: {
            HStack(spacing: 5) {
                if updatingVisibility == collection.id {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: current.systemImage)
                        .font(.system(size: 10, weight: .semibold))
                }
                Text(current.title.uppercased())
                    .font(ArchiveTheme.label(9))
                    .tracking(0.6)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(current == .isPublic ? Color.white : ArchiveTheme.ink)
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                current == .isPublic ? ArchiveTheme.collectedRed : ArchiveTheme.ivory,
                in: Capsule()
            )
        }
        .disabled(updatingVisibility != nil)
        .accessibilityLabel("\(collection.name) is \(current.title.lowercased())")
        .accessibilityHint("Change who can see this collection")
    }

    private func setVisibility(_ visibility: CollectionVisibility, for collection: PersonalCollection) {
        guard visibility != profileStore.visibility(forCollection: collection) else { return }
        updatingVisibility = collection.id
        visibilityError = nil
        Task { @MainActor in
            do {
                try await profileStore.setVisibility(visibility, forCollection: collection)
                Haptics.selection()
            } catch {
                visibilityError = "Couldn't update \(collection.name). \(error.localizedDescription)"
            }
            updatingVisibility = nil
        }
    }

    // MARK: - Shared Collections

    private var sharedCollectionsSection: some View {
        VStack(spacing: 12) {
            HStack {
                Text("SHARED COLLECTIONS")
                    .font(ArchiveTheme.heading(18))
                    .foregroundStyle(ArchiveTheme.ink)

                Spacer()

                Button {
                    showingJoinCollection = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ArchiveTheme.collectedRed)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.72))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Join a shared collection")

                NavigationLink {
                    CreateSharedCollectionView()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ArchiveTheme.collectedRed)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.72))
                        .clipShape(Circle())
                }
                .accessibilityLabel("Create a shared collection")
            }
            .padding(.top, 26)
            .padding(.horizontal, 3)

            if socialStore.sharedCollections.isEmpty {
                NavigationLink {
                    CreateSharedCollectionView()
                } label: {
                    VStack(spacing: 10) {
                        Image(systemName: "person.2.badge.plus")
                            .font(.system(size: 27))
                            .foregroundStyle(ArchiveTheme.collectedRed)
                        Text("CREATE A SHARED COLLECTION")
                            .font(ArchiveTheme.label(11))
                            .foregroundStyle(ArchiveTheme.ink)
                        Text("Collect together with your friends.")
                            .font(ArchiveTheme.body(12))
                            .foregroundStyle(ArchiveTheme.catalogGray)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 26)
                    .background(Color.white.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            } else {
                ForEach(socialStore.sharedCollections) { collection in
                    NavigationLink {
                        SharedCollectionDetailView(collectionID: collection.id)
                    } label: {
                        sharedCollectionRow(collection)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func sharedCollectionRow(_ collection: SharedCollection) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(
                        LinearGradient(
                            colors: [ArchiveTheme.collectedRed, ArchiveTheme.paperTan],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: "rectangle.stack.fill")
                    .font(.system(size: 23))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 62, height: 62)

            VStack(alignment: .leading, spacing: 5) {
                Text(collection.name)
                    .font(ArchiveTheme.heading(16))
                    .foregroundStyle(ArchiveTheme.ink)
                    .lineLimit(1)

                // memberIDs already includes the current user.
                Text("\(collection.memberIDs.count) MEMBERS · \(collection.itemIDs.count) OBJECTS")
                    .font(ArchiveTheme.label(9))
                    .tracking(0.5)
                    .foregroundStyle(ArchiveTheme.catalogGray)
                    .lineLimit(1)

                HStack(spacing: -7) {
                    ProfileAvatarView(
                        image: profileStore.avatar,
                        initials: "ME",
                        size: 25
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 7.5)
                            .stroke(ArchiveTheme.ivory, lineWidth: 2)
                    }

                    ForEach(Array(socialStore.members(of: collection).prefix(3))) { member in
                        SocialAvatarView(user: member, size: 25)
                            .overlay {
                                RoundedRectangle(cornerRadius: 7.5)
                                    .stroke(ArchiveTheme.ivory, lineWidth: 2)
                            }
                    }
                }
            }

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ArchiveTheme.catalogGray)
        }
        .padding(14)
        .background(Color.white.opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 17))
        .overlay {
            RoundedRectangle(cornerRadius: 17)
                .stroke(ArchiveTheme.catalogGray.opacity(0.10), lineWidth: 1)
        }
    }
}

// MARK: - Settings (hamburger menu)

private struct ProfileSettingsView: View {
    @EnvironmentObject private var store: CollectionStore
    @ObservedObject var profileStore: ProfileStore

    @State private var showingEditProfile = false
    @State private var linkCopied = false
    @State private var importingCSV = false
    @State private var importMessage: String?
    @State private var confirmingSignOut = false
    @State private var signOutError: String?
    @AppStorage(Haptics.settingKey) private var hapticsEnabled = true
    @AppStorage(AppTourReplay.key) private var replayTourRequested = false

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                Button { showingEditProfile = true } label: {
                    settingsRow("Edit profile", systemImage: "person.crop.circle")
                }

                Button(action: copyLink) {
                    settingsRow(
                        linkCopied ? "Link copied" : "Copy profile link",
                        systemImage: linkCopied ? "checkmark" : "link",
                        detail: profileStore.shareURL == nil ? "Add a handle first" : nil
                    )
                }
            } header: {
                sectionHeader("ACCOUNT")
            }
            .listRowBackground(Color.white)

            Section {
                Picker(selection: $profileStore.defaultVisibility) {
                    ForEach(CollectionVisibility.allCases) { option in
                        Text(option.title).tag(option)
                    }
                } label: {
                    settingsRow(
                        "Default visibility",
                        systemImage: profileStore.defaultVisibility.systemImage,
                        detail: "For collections you haven't set yourself"
                    )
                }
                .pickerStyle(.menu)
            } header: {
                sectionHeader("PRIVACY")
            } footer: {
                Text("You can still change each collection under My Collections on your profile.")
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(ArchiveTheme.catalogGray)
            }
            .listRowBackground(Color.white)

            Section {
                Toggle(isOn: $hapticsEnabled) {
                    settingsRow("Haptics", systemImage: "iphone.radiowaves.left.and.right", detail: "Small vibrations when you tap")
                }
                .tint(ArchiveTheme.collectedRed)

                Button {
                    // AppRootView watches this and plays the tour.
                    replayTourRequested = true
                } label: {
                    settingsRow("Replay app tour", systemImage: "play.circle", detail: "See the 5-step intro again")
                }
            } header: {
                sectionHeader("APP")
            }
            .listRowBackground(Color.white)

            Section {
                ShareLink(item: store.archiveURL) {
                    settingsRow("Export archive (JSON)", systemImage: "square.and.arrow.up")
                }

                Button { importingCSV = true } label: {
                    settingsRow("Import from CSV", systemImage: "square.and.arrow.down")
                }
            } header: {
                sectionHeader("ARCHIVE DATA")
            } footer: {
                Text("Your objects, memories and photos sync to your account, so they're there when you sign in on another device. Export makes a JSON copy (photos aren't included). CSV columns: title, category, creator, year, price, condition, rarity, meaning, note, date, place, place_type, with, memory_note.")
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(ArchiveTheme.catalogGray)
            }
            .listRowBackground(Color.white)

            Section {
                HStack {
                    settingsRow("Version", systemImage: "info.circle")
                    Spacer()
                    Text(appVersion)
                        .font(ArchiveTheme.body(13))
                        .foregroundStyle(ArchiveTheme.catalogGray)
                }
            } header: {
                sectionHeader("ABOUT")
            }
            .listRowBackground(Color.white)

            Section {
                Button(role: .destructive) {
                    confirmingSignOut = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 16))
                            .frame(width: 24)
                        Text("Sign out")
                            .font(ArchiveTheme.body(15))
                    }
                    .foregroundStyle(ArchiveTheme.collectedRed)
                    .contentShape(Rectangle())
                }
            }
            .listRowBackground(Color.white)
        }
        .confirmationDialog("Sign out of MONO?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                do { try Auth.auth().signOut() }
                catch { signOutError = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Couldn't sign out", isPresented: Binding(
            get: { signOutError != nil }, set: { if !$0 { signOutError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(signOutError ?? "") }
        .scrollContentBackground(.hidden)
        // Room for the floating tab bar, so the last row (Sign out) clears it.
        .contentMargins(.bottom, MonoTabBar.height + 28, for: .scrollContent)
        .background(ArchiveTheme.ivory.ignoresSafeArea())
        .tint(ArchiveTheme.ink)
        .foregroundStyle(ArchiveTheme.ink)
        .environment(\.colorScheme, .light)
        .navigationTitle("SETTINGS")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showingEditProfile) {
            EditProfileView(profileStore: profileStore)
        }
        .fileImporter(
            isPresented: $importingCSV,
            allowedContentTypes: [.commaSeparatedText, .plainText]
        ) { result in
            importCSV(result)
        }
        .alert(
            "Import",
            isPresented: Binding(
                get: { importMessage != nil },
                set: { if !$0 { importMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importMessage ?? "")
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(ArchiveTheme.label(10))
            .tracking(0.8)
            .foregroundStyle(ArchiveTheme.catalogGray)
    }

    private func settingsRow(_ title: String, systemImage: String, detail: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16))
                .foregroundStyle(ArchiveTheme.ink)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(ArchiveTheme.body(15))
                    .foregroundStyle(ArchiveTheme.ink)
                if let detail {
                    Text(detail)
                        .font(ArchiveTheme.body(11))
                        .foregroundStyle(ArchiveTheme.catalogGray)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func copyLink() {
        guard let url = profileStore.shareURL else {
            showingEditProfile = true
            return
        }
        UIPasteboard.general.string = url.absoluteString
        Haptics.light()
        withAnimation { linkCopied = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { linkCopied = false }
        }
    }

    private func importCSV(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            do {
                let imported = try CSVImporter.importFile(at: url)
                store.importItems(imported.items, moments: imported.moments)
                var message = "Added \(imported.items.count) objects and \(imported.moments.count) memories."
                if !imported.skippedRows.isEmpty {
                    let rows = imported.skippedRows.map(String.init).joined(separator: ", ")
                    message += " Skipped rows without a title: \(rows)."
                }
                importMessage = message
            } catch {
                importMessage = error.localizedDescription
            }
        case .failure(let error):
            importMessage = error.localizedDescription
        }
    }
}

// MARK: - Statistics

private struct ProfileStat: View {

    /// nil while loading or after a failed load, so it never shows a false 0.
    let value: Int?

    let label: String

    var body: some View {

        VStack(spacing: 3) {

            Text(value.map(String.init) ?? "–")

                .font(ArchiveTheme.heading(20))

                .foregroundStyle(ArchiveTheme.ink)

            Text(label)

                .font(ArchiveTheme.label(10))

                .foregroundStyle(ArchiveTheme.catalogGray)

                .tracking(0.6)

        }

        .frame(maxWidth: .infinity)

    }

}

// MARK: - Edit Profile

private struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var profileStore: ProfileStore

    // Edits go into a draft, so CANCEL really cancels.
    @State private var name: String
    @State private var handle: String
    @State private var location: String
    @State private var bio: String

    @State private var avatarPreview: UIImage?
    @State private var avatarChange: ProfileStore.AvatarChange = .keep
    @State private var photoItem: PhotosPickerItem?
    @State private var choosingPhotoSource = false
    @State private var showingLibrary = false
    @State private var showingCamera = false
    @State private var isLoadingPhoto = false
    @State private var photoError: String?

    @State private var handleStatus: HandleStatus = .unchanged
    @State private var isSaving = false
    @State private var saveError: String?

    private static let bioLimit = 150

    enum HandleStatus: Equatable {
        case unchanged
        case invalid(String)
        case checking
        case available
        case taken
        case failed
    }

    init(profileStore: ProfileStore) {
        self.profileStore = profileStore
        let profile = profileStore.profile
        _name = State(initialValue: profile.name)
        _handle = State(initialValue: profile.handle)
        _location = State(initialValue: profile.location)
        _bio = State(initialValue: profile.bio)
        _avatarPreview = State(initialValue: profileStore.avatar)
    }

    private var normalizedHandle: String { HandleRules.normalized(handle) }

    private var canSave: Bool {
        guard !isSaving, !isLoadingPhoto else { return false }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch handleStatus {
        case .unchanged, .available: return true
        default: return false
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ArchiveTheme.ivory
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        avatarEditor

                        EditProfileField(
                            title: "NAME",
                            placeholder: "Your name",
                            text: $name
                        )
                        .textContentType(.name)

                        handleField

                        EditProfileField(
                            title: "LOCATION",
                            placeholder: "City (optional)",
                            text: $location
                        )

                        bioField

                        if let saveError {
                            Label(saveError, systemImage: "exclamationmark.triangle")
                                .font(ArchiveTheme.body(12))
                                .foregroundStyle(ArchiveTheme.collectedRed)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)

                if isSaving {
                    Color.black.opacity(0.08).ignoresSafeArea()
                    ProgressView("Saving…")
                        .font(ArchiveTheme.body(13))
                        .padding(20)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle("EDIT PROFILE")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("CANCEL") { dismiss() }
                        .foregroundStyle(ArchiveTheme.catalogGray)
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("SAVE", action: save)
                        .font(ArchiveTheme.label(13))
                        .foregroundStyle(canSave ? ArchiveTheme.collectedRed : ArchiveTheme.catalogGray)
                        .disabled(!canSave)
                }
            }
            .task(id: handle) { await checkHandle() }
            .task(id: photoItem) { await loadPhoto() }
        }
        .interactiveDismissDisabled(isSaving)
        .presentationDetents([.large])
    }

    // MARK: Avatar

    private var avatarEditor: some View {
        VStack(spacing: 12) {
            ZStack {
                ProfileAvatarView(
                    image: avatarPreview,
                    initials: initials(for: name),
                    size: 104
                )
                if isLoadingPhoto {
                    RoundedRectangle(cornerRadius: 31)
                        .fill(Color.black.opacity(0.35))
                        .frame(width: 104, height: 104)
                    ProgressView().tint(.white)
                }
            }

            HStack(spacing: 10) {
                Button {
                    if CameraPicker.isAvailable {
                        choosingPhotoSource = true
                    } else {
                        showingLibrary = true
                    }
                } label: {
                    Text(avatarPreview == nil ? "ADD PHOTO" : "CHANGE PHOTO")
                        .font(ArchiveTheme.label(10))
                        .foregroundStyle(ArchiveTheme.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.white.opacity(0.78), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isLoadingPhoto || isSaving)
                .confirmationDialog("Profile photo", isPresented: $choosingPhotoSource) {
                    Button("Take Photo") { showingCamera = true }
                    Button("Choose from Library") { showingLibrary = true }
                    Button("Cancel", role: .cancel) {}
                }
                .photosPicker(isPresented: $showingLibrary, selection: $photoItem, matching: .images)
                .fullScreenCover(isPresented: $showingCamera) {
                    CameraPicker { image in useCameraPhoto(image) }
                        .ignoresSafeArea()
                }

                if avatarPreview != nil {
                    Button {
                        avatarPreview = nil
                        avatarChange = .remove
                        photoItem = nil
                    } label: {
                        Text("REMOVE")
                            .font(ArchiveTheme.label(10))
                            .foregroundStyle(ArchiveTheme.collectedRed)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingPhoto || isSaving)
                }
            }

            if let photoError {
                Text(photoError)
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(ArchiveTheme.collectedRed)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
    }

    private func loadPhoto() async {
        guard let photoItem else { return }
        isLoadingPhoto = true
        photoError = nil
        defer { isLoadingPhoto = false }
        do {
            guard let data = try await photoItem.loadTransferable(type: Data.self),
                  let prepared = AvatarImage.prepare(data),
                  let image = UIImage(data: prepared) else {
                photoError = ProfileServiceError.avatarUnreadable.localizedDescription
                return
            }
            avatarPreview = image
            avatarChange = .replace(prepared)
        } catch {
            photoError = ProfileServiceError.avatarUnreadable.localizedDescription
        }
    }

    private func useCameraPhoto(_ image: UIImage) {
        photoError = nil
        guard let data = image.jpegData(compressionQuality: 0.9),
              let prepared = AvatarImage.prepare(data),
              let preview = UIImage(data: prepared) else {
            photoError = ProfileServiceError.avatarUnreadable.localizedDescription
            return
        }
        photoItem = nil
        avatarPreview = preview
        avatarChange = .replace(prepared)
    }

    private func initials(for name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "M" : letters.map(String.init).joined().uppercased()
    }

    // MARK: Handle

    private var handleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HANDLE")
                .font(ArchiveTheme.label(11))
                .foregroundStyle(ArchiveTheme.catalogGray)
                .tracking(0.8)

            HStack(spacing: 2) {
                Text("@")
                    .font(ArchiveTheme.body(15))
                    .foregroundStyle(ArchiveTheme.catalogGray)
                TextField("yourhandle", text: $handle)
                    .font(ArchiveTheme.body(15))
                    .foregroundStyle(ArchiveTheme.ink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .onChange(of: handle) { _, newValue in
                        // Strip a typed "@" and capitals as the user types.
                        let cleaned = HandleRules.normalized(newValue)
                        if cleaned != newValue { handle = cleaned }
                    }
                handleStatusIcon
            }
            .padding(.horizontal, 14)
            .frame(height: 50)
            .background(Color.white.opacity(0.78))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(handleBorderColor, lineWidth: 1)
            }

            if let message = handleMessage {
                Text(message)
                    .font(ArchiveTheme.body(11))
                    .foregroundStyle(handleMessageColor)
            }
        }
    }

    @ViewBuilder
    private var handleStatusIcon: some View {
        switch handleStatus {
        case .checking:
            ProgressView().controlSize(.small)
        case .available:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.green)
                .accessibilityLabel("Handle available")
        case .taken, .invalid:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(ArchiveTheme.collectedRed)
                .accessibilityLabel("Handle not available")
        case .unchanged, .failed:
            EmptyView()
        }
    }

    private var handleMessage: String? {
        switch handleStatus {
        case .unchanged: return nil
        case .invalid(let message): return message
        case .checking: return "Checking…"
        case .available: return "\(HandleRules.display(normalizedHandle)) is available."
        case .taken: return "\(HandleRules.display(normalizedHandle)) is already taken."
        case .failed: return "Couldn't check this handle. Check your connection."
        }
    }

    private var handleMessageColor: Color {
        switch handleStatus {
        case .available: return Color.green
        case .invalid, .taken, .failed: return ArchiveTheme.collectedRed
        default: return ArchiveTheme.catalogGray
        }
    }

    private var handleBorderColor: Color {
        switch handleStatus {
        case .invalid, .taken: return ArchiveTheme.collectedRed.opacity(0.6)
        default: return Color.clear
        }
    }

    private func checkHandle() async {
        let candidate = normalizedHandle
        if candidate == profileStore.profile.handle && !candidate.isEmpty {
            handleStatus = .unchanged
            return
        }
        if let problem = HandleRules.problem(with: candidate) {
            handleStatus = .invalid(problem)
            return
        }
        handleStatus = .checking
        // Wait until the user pauses typing.
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        do {
            let available = try await profileStore.isHandleAvailable(candidate)
            guard !Task.isCancelled else { return }
            handleStatus = available ? .available : .taken
        } catch {
            guard !Task.isCancelled else { return }
            handleStatus = .failed
        }
    }

    // MARK: Bio

    private var bioField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("BIO")
                    .font(ArchiveTheme.label(11))
                    .foregroundStyle(ArchiveTheme.catalogGray)
                    .tracking(0.8)
                Spacer()
                Text("\(bio.count)/\(Self.bioLimit)")
                    .font(ArchiveTheme.label(10))
                    .foregroundStyle(ArchiveTheme.catalogGray)
            }

            TextEditor(text: $bio)
                .font(ArchiveTheme.body(15))
                .foregroundStyle(ArchiveTheme.ink)
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 115)
                .background(Color.white.opacity(0.78))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .onChange(of: bio) { _, newValue in
                    if newValue.count > Self.bioLimit {
                        bio = String(newValue.prefix(Self.bioLimit))
                    }
                }
        }
    }

    // MARK: Save

    private func save() {
        guard canSave else { return }
        isSaving = true
        saveError = nil
        let updated = UserProfile(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            handle: normalizedHandle,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            avatarFileName: profileStore.profile.avatarFileName
        )
        let change = avatarChange
        Task { @MainActor in
            do {
                try await profileStore.save(updated, avatarChange: change)
                Haptics.light()
                isSaving = false
                dismiss()
            } catch {
                isSaving = false
                saveError = error.localizedDescription
                if (error as? ProfileServiceError) == .handleTaken {
                    handleStatus = .taken
                }
            }
        }
    }
}

private struct EditProfileField: View {

    let title: String
    var placeholder: String = ""
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(ArchiveTheme.label(11))
                .foregroundStyle(ArchiveTheme.catalogGray)
                .tracking(0.8)

            TextField(placeholder, text: $text)
                .font(ArchiveTheme.body(15))
                .foregroundStyle(ArchiveTheme.ink)
                .padding(.horizontal, 14)
                .frame(height: 50)
                .background(Color.white.opacity(0.78))
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
}

#Preview {
    ProfileView()
        .environmentObject(CollectionStore())
        .environmentObject(SocialStore())
        .environmentObject(CloudProfileStore())
}


private struct JoinSharedCollectionSheet: View {
    @EnvironmentObject private var socialStore: SocialStore
    @Environment(\.dismiss) private var dismiss
    @State private var invitation = ""
    @State private var joinMessage: String?
    @State private var joinFailed = false
    @State private var joining = false
    @State private var joinedSuccessfully = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("JOIN A SHARED COLLECTION")
                        .font(ArchiveTheme.label(10))
                        .tracking(0.6)
                        .foregroundStyle(ArchiveTheme.catalogGray)
                    TextField("Paste an invitation link or code", text: $invitation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(ArchiveTheme.body(13))
                        .padding(.horizontal, 12)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 10))
                        .onChange(of: invitation) { _, _ in joinMessage = nil }
                    Button {
                        join()
                    } label: {
                        Text(joining ? "Joining…" : "Join collection")
                            .font(ArchiveTheme.label(11))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(ArchiveTheme.collectedRed.opacity(canJoin ? 1 : 0.4), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canJoin)
                    if let joinMessage {
                        Text(joinMessage)
                            .font(ArchiveTheme.body(12))
                            .foregroundStyle(joinFailed ? ArchiveTheme.collectedRed : Color.green)
                    }
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(ArchiveTheme.ivory.ignoresSafeArea())
            .navigationTitle("Join Shared Collection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(ArchiveTheme.ink)
                }
            }
        }
        .preferredColorScheme(.light)
        .alert("You're in!", isPresented: $joinedSuccessfully) {
            Button("Done") { dismiss() }
        } message: {
            Text("You've successfully joined the shared collection. You can find it in Shared Collections.")
        }
    }

    private var canJoin: Bool {
        !joining && !invitation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func invitationToken(from raw: String) throws -> String {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"(?i)(?:mono://collection\?invite=)?([0-9a-f]{64})(?![0-9a-f])"#
        if input.count == 64, input.allSatisfy({ $0.isASCII && $0.isHexDigit }) {
            return input.uppercased()
        }
        if let range = input.range(of: pattern, options: .regularExpression) {
            let candidate = String(input[range])
            if candidate.lowercased().hasPrefix("mono://collection?invite=") {
                return String(candidate.suffix(64)).uppercased()
            }
        }
        throw CollectionStore.CloudFailure.message("Paste a valid MONO invitation link or code.")
    }

    private func join() {
        joining = true
        joinMessage = nil
        Task { @MainActor in
            defer { joining = false }
            do {
                let token = try invitationToken(from: invitation)
                try await socialStore.joinCollection(invitation: token)
                joinFailed = false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                joinedSuccessfully = true
            } catch {
                joinFailed = true
                joinMessage = error.localizedDescription
            }
        }
    }
}
