import SwiftUI

/// The station list: tap to play and open Now Playing, swipe left to bring
/// back Now Playing (as Discord does), Edit to delete, reorder, add, and tap a
/// row to change it (the Alarms pattern).
/// Deliberately no NavigationStack, toolbar or .searchable, which are where
/// iOS 26 puts Liquid Glass; the header and search bar are drawn here instead.
struct StationList: View {
    @State private var store = StationStore()
    @State private var editMode = EditMode.inactive
    @State private var showSettings = false
    @State private var showAdd = false
    /// The row whose Edit Station sheet is open.
    @State private var editing: StationStore.Row?
    @State private var showNowPlaying = false
    @State private var query = ""
    /// The player state the list keeps showing while Now Playing slides in,
    /// so the tapped row's accent and the bar land behind it rather than
    /// during the slide.
    @State private var heldPlayer: Player.State?
    @FocusState private var searching: Bool
    /// Follows the on-screen keyboard rather than the search field's focus:
    /// with a hardware keyboard the field can be focused with no keyboard up,
    /// and then there's no reason to hide the now-playing bar.
    @State private var keyboardUp = false

    init() {
        #if DEBUG
        // A screenshot fixture opens on its own screen (see Fixture).
        if let fixture = Fixture.current {
            let store = StationStore()
            _store = State(initialValue: store)
            _editMode = State(initialValue: fixture.editMode == true ? .active : .inactive)
            _deletable = State(initialValue: fixture.editMode == true)
            _query = State(initialValue: fixture.query ?? "")
            _showNowPlaying = State(initialValue: fixture.screen == .nowPlaying)
            _showSettings = State(initialValue: fixture.screen == .settings)
            _showAdd = State(initialValue: fixture.screen == .add)
            if fixture.screen == .edit {
                _editing = State(initialValue: store.rows[fixture.editStation ?? 0])
            }
        }
        #endif
    }

    /// Filters live as you type; there's no search button to commit.
    private var visibleRows: [StationStore.Row] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.rows }
        return store.rows.filter { $0.station.name.localizedStandardContains(q) }
    }

    /// Now Playing slides in and out over the list.
    private let slideDuration = 0.3
    private var slide: Animation { .easeInOut(duration: slideDuration) }

    private var isFiltering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack {
            list
            if showNowPlaying || revealX != nil {
                NowPlaying(
                    player: store.player,
                    onPlayPause: { store.playPause() },
                    onBack: {
                        // Back before the slide in finished: the list catches
                        // up now, while Now Playing still covers it.
                        catchUpBehindNowPlaying()
                        withAnimation(slide) { showNowPlaying = false }
                    }
                )
                .offset(x: revealX ?? 0)
                .transition(.move(edge: .trailing))
                .zIndex(1)
            }
        }
        // A drag the system cancels (Home, Control Center, a call) never
        // reaches onEnded, so it would leave Now Playing part-way over the
        // list. The gesture state resets either way; finding the drag still
        // set when it does means it was cancelled.
        .onChange(of: revealTracking) { _, tracking in
            guard !tracking, dragIsReveal != nil else { return }
            dragIsReveal = nil
            springBack()
        }
    }

    /// While a left swipe on the list is pulling Now Playing in, how far it
    /// still is from the left edge; nil otherwise.
    @State private var revealX: CGFloat?
    /// Set once per drag from its first movement, as in Now Playing's swipe
    /// back: only a mostly-horizontal, leftward drag pulls it in.
    @State private var dragIsReveal: Bool?
    /// True while swipeToNowPlaying is in progress, ended or cancelled.
    @GestureState private var revealTracking = false

    /// Only with a station to open, and not in Edit mode (no bar there to
    /// stand for). Works with the keyboard up, which goes as the swipe starts.
    private var canReveal: Bool {
        store.player.station != nil && !editMode.isEditing && !showNowPlaying
    }

    /// Slides Now Playing in over the list, from wherever a reveal has got it
    /// to (revealX goes too, so one still springing back turns around and
    /// comes in). The list catches up once it's covered.
    private func openNowPlaying() {
        withAnimation(slide) {
            showNowPlaying = true
            revealX = nil
        }
        // A timer, not withAnimation's completion, which let the list's
        // changes show during the slide. Stored, so back before it fires can
        // cancel it: left running, it would clear keyboardUp under a keyboard
        // brought up since, and the bar would show through it.
        covered?.cancel()
        covered = Task {
            try? await Task.sleep(for: .seconds(slideDuration))
            guard !Task.isCancelled else { return }
            catchUpBehindNowPlaying()
        }
    }

    @State private var covered: Task<Void, Never>?

    /// Called once Now Playing covers the list, or on back if that's sooner.
    /// The tapped row's accent lands, and the bar comes back, unanimated,
    /// behind it, not by fading in as the keyboard finishes going down
    /// mid-slide (keyboardWillHide skips it while Now Playing is coming in).
    private func catchUpBehindNowPlaying() {
        covered?.cancel()
        covered = nil
        heldPlayer = nil
        keyboardUp = false
    }

    /// The mirror of Now Playing's swipe back: Now Playing follows the finger
    /// in from the right, then either finishes arriving or springs back out.
    /// Simultaneous with the list's scrolling until the first change decides
    /// the direction; a reveal then turns scrolling off (see `list`).
    private var swipeToNowPlaying: some Gesture {
        DragGesture(minimumDistance: 10)
            .updating($revealTracking) { _, tracking, _ in tracking = true }
            .onChanged { drag in
                let t = drag.translation
                if dragIsReveal == nil {
                    dragIsReveal = -t.width > abs(t.height)
                    if dragIsReveal == true { searching = false }
                }
                guard dragIsReveal == true else { return }
                let width = UIScreen.main.bounds.width
                revealX = max(0, width + min(0, t.width))
            }
            .onEnded { drag in
                defer { dragIsReveal = nil }
                guard dragIsReveal == true, let x = revealX else { return }
                let width = UIScreen.main.bounds.width
                // Past a third of the way, or flicked hard enough to get past
                // halfway on momentum.
                if width - x > width / 3 || -drag.predictedEndTranslation.width > width / 2 {
                    openNowPlaying()
                } else {
                    springBack()
                }
            }
    }

    /// Sends a part-way Now Playing back out to the right.
    private func springBack() {
        guard revealX != nil else { return }
        // The keyboard (if it was up) went as the drag started, and
        // keyboardWillHide left the bar hidden in case it went through. It's
        // back now, as Now Playing starts out, so leaving uncovers it, as
        // back does; at the end of the spring it would pop in late.
        keyboardUp = false
        withAnimation(.spring(duration: 0.3)) {
            revealX = UIScreen.main.bounds.width
        } completion: {
            // Unless a new reveal has picked it up meanwhile. Any other drag
            // (a scroll) leaves it to be cleared here: nothing else would,
            // and a leftover offset keeps Now Playing off screen when it's
            // next opened.
            if dragIsReveal != true { revealX = nil }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(visibleRows) { row in
                    StationRow(
                        station: row.station,
                        player: heldPlayer ?? store.player,
                        editing: editMode.isEditing)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            // In Edit mode a tap changes the station instead
                            // of playing it.
                            if editMode.isEditing {
                                editing = row
                                return
                            }
                            // The search stays, so back from Now Playing is
                            // the same results to pick another from. The
                            // keyboard goes now so it isn't left over Now
                            // Playing; the list itself changes once it's
                            // covered.
                            searching = false
                            heldPlayer = store.player
                            store.open(row.station)
                            openNowPlaying()
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Palette.bg)
                        .listRowSeparator(.hidden)
                        // Reordering is Edit mode only: outside it, onMove
                        // would also turn on long-press drag. Offsets in a
                        // filtered list aren't offsets in the full one, so it
                        // also waits until the search is cleared.
                        .moveDisabled(!editMode.isEditing || isFiltering)
                        // Deleting is Edit mode only (the red minus buttons):
                        // outside it, onDelete would also turn on swipe to
                        // delete, and a left swipe on the list belongs to Now
                        // Playing. (Empty swipeActions don't stop it; it
                        // falls back to onDelete's.) See `deletable` for why
                        // this isn't just editMode.
                        .deleteDisabled(!deletable)
                }
                // Both handlers are always on, and the rows keep them to Edit
                // mode (above). Offsets are into the visible rows, so they go
                // by id.
                .onDelete { offsets in
                    let rows = visibleRows
                    for i in offsets { store.delete(rows[i].id) }
                }
                .onMove { store.move(from: $0, to: $1) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Palette.bg)
            .scrollDismissesKeyboard(.immediately)
            // A tap anywhere in the list ends the search, for when there's too
            // little to scroll. Simultaneous, so rows still get their taps.
            // Off in Edit mode (no search bar there): a tap gesture on the
            // whole List swallows taps on the red minus buttons.
            .simultaneousGesture(
                TapGesture().onEnded { searching = false },
                including: editMode.isEditing ? .subviews : .all)
            .simultaneousGesture(swipeToNowPlaying, including: canReveal ? .all : .subviews)
            // Once a drag turns out to be a reveal, the list stops scrolling,
            // so vertical drift in a sideways swipe doesn't move it.
            // Disabling mid-drag cancels the scroll view's pan, not ours.
            .scrollDisabled(dragIsReveal == true)
            .overlay {
                if isFiltering && visibleRows.isEmpty {
                    Text("No stations match")
                        .font(.body)
                        .foregroundStyle(Palette.muted)
                }
            }
            .environment(\.editMode, $editMode)
            .safeAreaInset(edge: .top, spacing: 0) { header }
            // The keyboard is part of the bottom safe area, so the bar rides
            // up with it.
            // Edit swaps search for Add: reordering doesn't work while
            // filtered anyway, and Add is the louder of the two.
            // The now-playing bar sits above it, so pausing never means
            // scrolling to the station. It's hidden while the keyboard is up,
            // which has already taken most of the screen. It's only ever seen
            // where it lives: gone at once as the keyboard starts up, so it
            // never rides up with it, and back as the keyboard starts down,
            // so the keyboard uncovers it. Hidden, not just left under the
            // keyboard: the keyboard is translucent, and the bar showed
            // through it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !keyboardUp, let station = (heldPlayer ?? store.player).station {
                        nowPlayingBar(station, player: heldPlayer ?? store.player)
                            .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                    // The ground is shared and stays put; only the field and
                    // the button crossfade, so rows never show through.
                    ZStack {
                        if editMode.isEditing { addBar } else { searchBar }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Palette.bg)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardUp = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                // A station pick sends the keyboard down while Now Playing
                // slides in, and so does a swipe pulling it in, before it's
                // known whether it'll arrive; openNowPlaying or springBack
                // brings the bar back.
                guard !showNowPlaying, dragIsReveal != true else { return }
                // Unanimated, as the keyboard starts down: the bar takes its
                // final place behind the keyboard, which uncovers it. An
                // animated change here, mid-scroll, cut the scroll short.
                keyboardUp = false
            }
            .tint(Palette.accent)
            .sheet(isPresented: $showSettings) { SettingsView(store: store) }
            .sheet(isPresented: $showAdd) {
                StationForm { station in
                    let id = store.add(station)
                    withAnimation { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            .sheet(item: $editing) { row in
                StationForm(editing: row.station) { store.update(row.id, to: $0) }
            }
        }
    }

    /// Fixed sizes, not Dynamic Type: it stands in for UIKit's inline
    /// navigation bar, whose title and buttons don't scale either.
    private var header: some View {
        // The title sits in its own layer so it stays centered however wide
        // the buttons on either side are.
        ZStack {
            Text("Pudding")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.fg)
            HStack {
                Button("Settings") { showSettings = true }
                Spacer()
                Button(editMode.isEditing ? "Done" : "Edit") {
                    // Editing works on the whole list, so it ends any search.
                    searching = false
                    query = ""
                    toggleEdit()
                }
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Palette.accent)
        }
        // UIKit's standard inline navigation bar: 44pt with the contents
        // centered in it, which also sets the gap above the first row.
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Palette.bg)
    }

    /// Whether rows can be deleted: Edit mode, but switched separately from
    /// it. Changing it makes List rebuild its rows, and rows rebuilt already
    /// in Edit jump there instead of sliding over. So it goes on a moment
    /// before Edit starts and off once Edit has finished going, both while
    /// the rows are out of Edit and it can't be seen.
    @State private var deletable = false
    @State private var deletableOff: Task<Void, Never>?

    private func toggleEdit() {
        deletableOff?.cancel()
        if editMode.isEditing {
            withAnimation { editMode = .inactive }
            deletableOff = Task {
                // The length of the rows' Edit slide, and a little over.
                try? await Task.sleep(for: .seconds(0.4))
                guard !Task.isCancelled else { return }
                deletable = false
            }
        } else if deletable {
            // Still on from an Edit just left.
            withAnimation { editMode = .active }
        } else {
            deletable = true
            // The next turn of the run loop, once the rows have been rebuilt.
            DispatchQueue.main.async {
                withAnimation { editMode = .active }
            }
        }
    }

    /// What's on, with play/pause on the right; tap the rest to open Now
    /// Playing. Stays after a pause (the player keeps its station), so play
    /// rejoins the station, like Now Playing's button.
    private func nowPlayingBar(_ station: Station, player: Player.State) -> some View {
        let isOn = player.status == .playing || player.status == .loading
        let detail: String? = switch player.status {
        case .loading: player.waitingLabel
        case .error: player.error ?? "Couldn't play this station"
        case .playing: [player.artist, player.song].compactMap { $0 }.joined(separator: " — ")
        case .stopped: nil
        }
        return HStack(spacing: 0) {
            Button {
                searching = false
                openNowPlaying()
            } label: {
                HStack(spacing: 10) {
                    Artwork(url: station.image, name: station.name, size: 40)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(station.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.fg)
                        if let detail, !detail.isEmpty {
                            Text(detail)
                                .font(.footnote)
                                .foregroundStyle(player.status == .error ? Palette.accent : Palette.muted)
                                .transition(.opacity)
                        }
                    }
                    .lineLimit(1)
                    // The detail line fades in and out and the name slides to
                    // make room, rather than both snapping when a song title
                    // arrives or goes. A new title crossfades over the old.
                    .animation(.easeInOut(duration: 0.3), value: detail)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Now Playing")
            Button { store.playPause() } label: {
                Image(systemName: isOn ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Palette.accent)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isOn ? "Pause" : "Play")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(Palette.bg)
    }

    /// Same frame as the search bar it replaces, filled with the accent so
    /// it reads as the thing to tap. Colored like the play button: a solid
    /// accent with the label in the ground color, as the play glyph is a
    /// cutout showing the bg behind it.
    private var addBar: some View {
        Button { showAdd = true } label: {
            Label("Add Station", systemImage: "plus")
                .font(.headline)
                .foregroundStyle(Palette.bg)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 36)
                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Palette.muted)
            TextField("Search", text: $query)
                .focused($searching)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .foregroundStyle(Palette.fg)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.muted)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.body)
        .padding(.horizontal, 10)
        .frame(minHeight: 36)
        .background(Palette.chip, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture { searching = true }
    }
}

private struct StationRow: View {
    let station: Station
    let player: Player.State
    let editing: Bool

    var body: some View {
        HStack(spacing: 12) {
            // 40 + the 6pt insets above and below make a 52pt row: denser
            // than the old 64 for long lists without leaving a short one
            // huddled at the top. Same size as the now-playing bar's art.
            Artwork(url: station.image, name: station.name, size: 40, editing: editing)
            // The accent marks the now-playing bar's station; the bar carries its
            // song and the pause button.
            Text(station.name)
                .font(.body.weight(isActive ? .medium : .regular))
                .foregroundStyle(isActive ? Palette.accent : Palette.fg)
            Spacer(minLength: 0)
        }
        // The list makes the row tappable with onTapGesture, which VoiceOver
        // doesn't know is a button; the art says nothing the name doesn't.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(station.name)
        .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(editing ? "Edits this station" : "Plays this station")
    }

    /// Whether this row's station is the now-playing bar's, playing or not:
    /// the highlight follows the bar, not the sound.
    private var isActive: Bool {
        station.isSame(as: player.station)
    }
}

private struct Artwork: View {
    let url: String?
    /// Stands in for missing art as a monogram.
    let name: String
    var size: CGFloat = 48
    /// Darkens the art under a pencil, for the station list's Edit mode.
    var editing = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Same always-both structure as Now Playing's art, so an image landing
        // during a slide doesn't insert a view.
        StationImage(url: url) { image in
            ZStack {
                // No art: the station's initial on an accent tile. An identity,
                // not a control; play/pause lives in the now-playing bar.
                RoundedRectangle(cornerRadius: 6)
                    .fill(Palette.accent)
                    .overlay {
                        Text(initial)
                            .font(.system(size: size * 0.5, weight: .semibold))
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    }
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(image == nil ? 1 : 0) }
                // As in Now Playing: the whole logo, fit, on a square of its
                // border's color, so a logo that isn't square isn't
                // cropped. Only the fade is animated, not the image's change
                // of shape.
                Rectangle()
                    .fill(image?.edgeColor ?? .clear)
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(image == nil ? 0 : 1) }
                Image(uiImage: image ?? UIImage.clearPixel).resizable().scaledToFit()
                    .animation(.easeInOut(duration: 0.25)) { $0.opacity(image == nil ? 0 : 1) }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay {
                // Says what a tap does in Edit mode. The whole row is the
                // target; the art (or monogram) darkens so the white pencil
                // reads on anything.
                EditPencil(shown: editing)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
        // Always beside the station's name, so the monogram would only repeat
        // its first letter.
        .accessibilityHidden(true)
    }

    /// The name's first letter or digit, so "(BBC) Radio 6" isn't "(".
    private var initial: String {
        name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? ""
    }
}

/// Artwork's Edit mode pencil, faded by Core Animation rather than SwiftUI.
/// The rows' Edit slide is UIKit's, and a SwiftUI animation inside a List row
/// doesn't keep pace with it: toggling Edit quickly left the pencil stalled
/// part-way, then snapping off well after the rows had settled. A UIKit fade
/// runs like the red minus buttons' own, picking up from wherever the last
/// one got to.
private struct EditPencil: UIViewRepresentable {
    let shown: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        let pencil = UIImageView(image: UIImage(
            systemName: "pencil",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)))
        pencil.tintColor = .white
        pencil.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pencil)
        NSLayoutConstraint.activate([
            pencil.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pencil.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        // The first state is just there, as a fixture's Edit mode is.
        view.alpha = shown ? 1 : 0
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let alpha: CGFloat = shown ? 1 : 0
        guard view.alpha != alpha else { return }
        // The length of the rows' Edit slide.
        UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
            view.alpha = alpha
        }
    }
}

// MARK: Model

@MainActor
@Observable
final class StationStore {
    /// Stations carry no id of their own (two can share a URL), so each row
    /// gets one for the list's identity.
    struct Row: Identifiable {
        let id = UUID()
        var station: Station
    }

    private(set) var rows: [Row]
    /// Read through so views observe `Player` directly; nothing to subscribe.
    var player: Player.State { Player.shared.state }

    /// Where every change is written. Tests hand in their own so they don't
    /// overwrite the stations saved in the simulator they run in.
    private let persist: ([Station]) -> Void

    init(stations: [Station] = Stations.load(), persist: @escaping ([Station]) -> Void = StationStore.saveAndTellSiri) {
        rows = stations.map { Row(station: $0) }
        self.persist = persist
    }

    private var isOn: Bool { player.status == .playing || player.status == .loading }

    func open(_ station: Station) {
        Player.shared.open(station)
    }

    /// Now Playing's button: stop what's on, or play the last station again.
    func playPause() {
        if isOn {
            Player.shared.stop()
        } else if let station = player.station {
            Player.shared.play(station)
        }
    }

    /// Adds to the end of the list and returns the new row's id.
    @discardableResult
    func add(_ station: Station) -> Row.ID {
        let row = Row(station: station)
        rows.append(row)
        save()
        return row.id
    }

    /// The player knows its station by name and URL, so an edit to the one
    /// that's current is handed on: a new stream restarts it if it's on, and
    /// a new name or image just relabels it.
    func update(_ id: Row.ID, to station: Station) {
        guard let i = rows.firstIndex(where: { $0.id == id }) else { return }
        let old = rows[i].station
        rows[i].station = station
        save()
        if old.isSame(as: player.station) {
            if isOn && station.url != old.url {
                Player.shared.play(station)
            } else {
                Player.shared.relabel(station)
            }
        }
    }

    func delete(_ id: Row.ID) {
        rows.removeAll { $0.id == id }
        save()
    }

    /// Import's Replace: the pasted list, each station once, becomes the list.
    /// What's playing keeps playing, as it does when its row is deleted.
    func replace(with stations: [Station]) {
        rows = Self.distinct(stations).map { Row(station: $0) }
        save()
    }

    /// Import's Add: appends the stations the list doesn't already have.
    func add(contentsOf stations: [Station]) {
        rows += newStations(stations).map { Row(station: $0) }
        save()
    }

    /// What Add would append: those not already in the list, each once.
    func newStations(_ stations: [Station]) -> [Station] {
        Self.distinct(stations, excluding: rows.map(\.station))
    }

    /// `stations` with repeats dropped, keeping the first, and without any
    /// already in `known`. Stations are known by name and URL, as the player
    /// knows them, so two rows can't both be the one playing.
    static func distinct(_ stations: [Station], excluding known: [Station] = []) -> [Station] {
        var seen = known
        var out: [Station] = []
        for s in stations where !seen.contains(where: { $0.isSame(as: s) }) {
            seen.append(s)
            out.append(s)
        }
        return out
    }

    func move(from source: IndexSet, to destination: Int) {
        rows.move(fromOffsets: source, toOffset: destination)
        save()
    }

    private func save() {
        persist(rows.map(\.station))
    }

    /// Saves, then has Siri relearn the station names (MediaIntent.swift),
    /// so a new or renamed station can be asked for by name.
    nonisolated static func saveAndTellSiri(_ stations: [Station]) {
        Stations.save(stations)
        SiriStations.learn(stations)
    }
}

// MARK: Colors

/// bg is desktop's MODE_BG; fg and muted are desktop's --text and
/// --text-muted. accent is the theme chosen in Settings for each mode
/// (Theme.swift).
enum Palette {
    static let bgHex: (light: UInt32, dark: UInt32) = (0xffffff, 0x000000)
    static let bg = dynamic(light: bgHex.light, dark: bgHex.dark)
    static let fg = dynamic(light: 0x1c1c1e, dark: 0xf1f1f1)
    static let muted = dynamic(light: 0x55555b, dark: 0xaaaaaa)
    /// The ground of a sheet that sits on bg. Dark is desktop's --panel;
    /// light is darker than desktop's 0xf7f7f7, which left the white raised
    /// rows on it with too little contrast on a phone.
    static let panel = dynamic(light: 0xf3f3f3, dark: 0x0f0f0f)
    /// Desktop's --surface-raised: an element lifted off a panel.
    static let raised = dynamic(light: 0xffffff, dark: 0x1a1a1a)
    /// Small fills on bg: the search field and the playing bar. Not a
    /// desktop color: desktop's panel is too dark to read at this size on a
    /// phone, and anything lighter washes out the muted "Search" placeholder.
    /// Also the floor for a station tile's fill, so it never fades into the
    /// page (see `UIImage.edgeColor`).
    static let chipHex: (light: UInt32, dark: UInt32) = (0xf1f1f1, 0x171717)
    static let chip = dynamic(light: chipHex.light, dark: chipHex.dark)

    /// Reads both accents here rather than inside the UIColor closure, so a
    /// view using it redraws when either changes.
    @MainActor static var accent: Color {
        let theme = Theme.shared
        return dynamic(light: theme.accent(for: .light).accent, dark: theme.accent(for: .dark).accent)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }

    static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xff) / 255,
            green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255,
            alpha: 1)
    }
}
