#if os(iOS)
import CloudKit
import StrandAnalytics
import StrandDesign
import SwiftUI
import UIKit

/// Me and my friend side by side.
struct DuoScores: View {
    let mine: [DuoDay]
    let friend: DuoFriend

    var body: some View {
        let today = Repository.logicalDayKey(Date())
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                DuoColumn(title: String(localized: "You"), card: DuoSummary.card(from: mine, today: today))
                DuoColumn(title: friend.name.isEmpty ? String(localized: "Friend") : friend.name,
                          card: DuoSummary.card(from: friend.days, today: today))
            }
            if let updated = friend.updated {
                Text("Friend updated \(updated, style: .relative) ago")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
    }
}

private struct DuoColumn: View {
    let title: String
    let card: DuoCard
    @AppStorage(UnitPrefs.effortScaleKey) private var effortScaleRaw = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1)
            row("Recovery", card.recovery.map { "\($0)%" },
                card.recovery.map { StrandPalette.recoveryColor(Double($0)) })
            row("Strain", card.strain.map(strainText), StrandPalette.strain066)
            row("Sleep", card.sleep.map { "\($0)%" }, StrandPalette.restBright)
            if card.fromYesterday {
                Text("Last night not scored yet")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Shared values are on the 0-100 axis; each phone shows them on its owner's chosen scale.
    private func strainText(_ value: Int) -> String {
        let scale = UnitPrefs.resolveEffortScale(effortScaleRaw)
        return scale == .whoop
            ? String(format: "%.1f", UnitFormatter.effortValue(Double(value), scale: .whoop))
            : "\(value)"
    }

    private func row(_ label: LocalizedStringKey, _ value: String?, _ color: Color?) -> some View {
        HStack {
            Text(label)
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textSecondary)
            Spacer(minLength: 8)
            Text(value ?? "–")
                .font(StrandFont.bodyNumber)
                .foregroundStyle(value == nil ? StrandPalette.textTertiary : (color ?? StrandPalette.textPrimary))
        }
        .accessibilityElement(children: .combine)
    }
}

/// The card at the top of Today. Always there: it either shows us both or says what is missing.
struct DuoTodayCard: View {
    @ObservedObject private var duo = DuoController.shared

    var body: some View {
        NoopCard(tint: StrandPalette.strain066) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Duo", systemImage: "flame.fill")
                    .font(StrandFont.title2)
                    .foregroundStyle(StrandPalette.strain100)
                if let friend = duo.friend {
                    DuoScores(mine: duo.mine, friend: friend)
                    if !duo.sharing {
                        Text("Your friend can't see your scores yet.")
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                        NoopButton("Share mine", systemImage: "flame.fill", fullWidth: true, action: open)
                    }
                } else if duo.sharing {
                    Text("Waiting for your friend's invite.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                    NoopButton("Open Duo", kind: .secondary, fullWidth: true, action: open)
                } else {
                    Text("Do this together. Your friend can't see how you're doing until you join.")
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                    NoopButton("Set up Duo", systemImage: "flame.fill", fullWidth: true, action: open)
                }
            }
        }
    }

    private func open() { duo.openRequests.send() }
}

/// Full-screen nudge every time the app is opened, until my own sharing is on. "Not now" always works:
/// nothing is shared without a deliberate tap on the Duo tab.
struct DuoLaunchPrompt: View {
    /// False while onboarding, terms or What's New are still up.
    let ready: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var presented = false
    @State private var offeredThisOpening = false

    /// A layer in the shell rather than a cover, so a sheet opened at launch (a Home Screen quick
    /// action) still opens above it instead of competing with it.
    var body: some View {
        ZStack {
            if presented {
                prompt
            } else {
                Color.clear.allowsHitTesting(false)
            }
        }
        .onChange(of: ready, initial: true) { _, _ in offer() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { offer() }
            if phase == .background { offeredThisOpening = false }
        }
    }

    private func offer() {
        guard ready, !offeredThisOpening, !DuoController.shared.sharing else { return }
        offeredThisOpening = true
        presented = true
    }

    private var prompt: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "flame.fill")
                .font(StrandFont.display())
                .foregroundStyle(StrandPalette.strain100)
                .accessibilityHidden(true)
            Text("Do this together")
                .font(StrandFont.title1)
                .foregroundStyle(StrandPalette.textPrimary)
            Text("Turn on Duo so you and your friend can see each other's recovery, strain and sleep.")
                .font(StrandFont.body)
                .foregroundStyle(StrandPalette.textSecondary)
                .multilineTextAlignment(.center)
            Spacer()
            NoopButton("Set up Duo", systemImage: "flame.fill", fullWidth: true) {
                presented = false
                DuoController.shared.openRequests.send()
            }
            NoopButton("Not now", kind: .tertiary, fullWidth: true) { presented = false }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(StrandPalette.surfaceBase.ignoresSafeArea())
    }
}

/// The Duo tab: turn sharing on and off, invite, join and remove.
struct DuoView: View {
    @ObservedObject private var duo = DuoController.shared
    @AppStorage(DuoController.nameKey) private var name = ""
    @State private var link = ""
    @State private var invite: DuoInvite?
    @State private var confirmStop = false
    @State private var confirmRemove = false

    var body: some View {
        ScreenScaffold(title: "Duo", subtitle: "You and one friend",
                       onRefresh: { duo.refresh() }) {
            if let message = duo.errorMessage {
                Text(message)
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.recovery000)
            }
            if let friend = duo.friend {
                NoopCard {
                    DuoScores(mine: duo.mine, friend: friend)
                }
            }
            sharingCard
            friendCard
        }
        .task { duo.refresh() }
        .sheet(item: $invite) { invite in
            DuoInviteSheet(invite: invite).ignoresSafeArea()
        }
        .confirmationDialog("Stop sharing?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop and delete my data", role: .destructive) { duo.stopSharing() }
        } message: {
            Text("Your shared scores are deleted from iCloud and your friend loses access.")
        }
        .confirmationDialog("Remove friend?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { duo.removeFriend() }
        } message: {
            Text("You stop seeing their scores. They have to invite you again to undo this.")
        }
    }

    private var sharingCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("My scores").font(StrandFont.headline)
                Text("Shares your name and your daily recovery, strain and sleep scores through iCloud, only with people you invite. No heart rate, location or journal.")
                    .font(StrandFont.subhead)
                    .foregroundStyle(StrandPalette.textSecondary)
                TextField("Your name", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { duo.refresh() }
                if duo.sharing {
                    NoopButton("Invite friend", systemImage: "person.badge.plus", fullWidth: true) {
                        Task {
                            if let prepared = await duo.inviteShare() {
                                invite = DuoInvite(share: prepared.share, container: prepared.container)
                            }
                        }
                    }
                    .disabled(duo.busy)
                    Button("Stop sharing", role: .destructive) { confirmStop = true }
                        .disabled(duo.busy)
                } else {
                    NoopButton("Turn on sharing", systemImage: "flame.fill", fullWidth: true) {
                        duo.startSharing()
                    }
                    .disabled(duo.busy)
                }
            }
        }
    }

    private var friendCard: some View {
        NoopCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("My friend").font(StrandFont.headline)
                if duo.friend == nil {
                    Text("Open your friend's invite on this iPhone. If the link doesn't open Pulso, paste it here.")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                    TextField("Invite link", text: $link)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    NoopButton("Join", kind: .secondary, fullWidth: true) { duo.accept(link: link) }
                        .disabled(link.isEmpty || duo.busy)
                } else {
                    Button("Remove friend", role: .destructive) { confirmRemove = true }
                        .disabled(duo.busy)
                }
            }
        }
    }
}

struct DuoInvite: Identifiable {
    let share: CKShare
    let container: CKContainer
    var id: CKRecord.ID { share.recordID }
}

/// The system sheet that sends the invite and manages who has access.
private struct DuoInviteSheet: UIViewControllerRepresentable {
    let invite: DuoInvite

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: invite.share, container: invite.container)
        controller.availablePermissions = [.allowPrivate, .allowReadOnly]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        func itemTitle(for csc: UICloudSharingController) -> String? { "Pulso Duo" }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
            Task { @MainActor in DuoController.shared.errorMessage = error.localizedDescription }
        }

        /// "Stop Sharing" inside the system sheet only removes the share. Delete the data too.
        func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
            Task { @MainActor in DuoController.shared.stopSharing() }
        }
    }
}
#endif
