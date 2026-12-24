// Licensed under GPL-3.0. See LICENSE.
//
//  TabOrganizerManager.swift
//  Nook
//
//  Public coordinator for tab organization on the system language model.
//  Collects the loose tabs, asks the model for folders and titles, applies the plan.
//

import Foundation
import OSLog
import NookTabsCore
import NookWeb

// MARK: - TabOrganizerManager

@Observable
@MainActor
final class TabOrganizerManager {

    // MARK: - Properties

    private static let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Nook",
        category: "TabOrganizerManager"
    )

    /// False when Apple Intelligence is off or the Mac is not eligible and the person's Claude plan is
    /// not connected either; the UI hides the feature then.
    /// Albor: Apple's on-device model always comes first; Claude Haiku only stands in when it is missing.
    var isAvailable: Bool { TabOrganizationModel.isAvailable || TabOrganizationModel.haikuReady }

    /// Albor: the group names come from Claude Haiku on the person's plan, because Apple's model isn't there.
    private var usesHaiku: Bool { !TabOrganizationModel.isAvailable && TabOrganizationModel.haikuReady }

    static var maxTabs: Int { TabOrganizationModel.maxTabs }

    /// Whether an organization run is currently in progress.
    private(set) var isOrganizing: Bool = false

    /// The last error message, if any.
    private(set) var error: String?

    /// Whether a previous organization can be undone.
    private(set) var canUndo: Bool = false

    /// The change that reverts the last organization, applied with `TabsController.apply(_:)`.
    private var undoChange: Change?
    /// Albor: names the change `undoChange` holds, so the Albor AI reply that made it can offer
    /// Undo only while it is still the latest.
    private(set) var undoID: UUID?

    /// Albor: keeps the change that reverts a reorganisation Albor AI applied. Returns its id.
    @discardableResult
    func record(undo change: Change) -> UUID? {
        guard !change.isEmpty else { return nil }
        undoChange = change
        canUndo = true
        let id = UUID()
        undoID = id
        return id
    }

    // MARK: - Organize

    /// Run the full tab organization flow for a space's tabs section.
    ///
    /// 1. Collects the loose tabs (not in a folder) of the space's tabs section.
    /// 2. Finds duplicates by URL.
    /// 3. Asks the model for folders and short titles.
    /// 4. Applies the plan.
    ///
    /// Albor: `guidance` is how the person asked for it ("by school subject"), and `confirm` is
    /// shown the plan first (Albor AI asks the person once); a nil `confirm` applies at once, as
    /// the menu command does. Returns a summary of what changed, or why nothing did.
    @discardableResult
    func organizeTabs(in spaceID: UUID, using tabs: TabsController, guidance: String? = nil,
                      confirm: ((_ lines: [String]) async -> Bool)? = nil) async -> String {
        guard isAvailable else { return "Organize Tabs needs Apple Intelligence or a connected Claude plan." }
        guard !isOrganizing else {
            Self.log.warning("Organization already in progress, ignoring request")
            return "An organization is already running."
        }
        error = nil

        guard let space = tabs.space(spaceID) else { return "No space to organize." }
        let section = tabs.children(of: .tabs(spaceID: spaceID))
        let loose = section.filter { !$0.isFolder }

        guard loose.count >= 3 else {
            error = "Need at least 3 unfiled tabs to organize (found \(loose.count))."
            Self.log.info("Too few tabs to organize: \(loose.count)")
            return error ?? ""
        }
        guard loose.count <= Self.maxTabs else {
            error = "Too many tabs (\(loose.count)). Maximum is \(Self.maxTabs)."
            Self.log.info("Too many tabs to organize: \(loose.count)")
            return error ?? ""
        }

        let haiku = usesHaiku
        isOrganizing = true
        defer { isOrganizing = false }
        Self.log.info("Starting tab organization for space '\(space.name)' with \(loose.count) tabs")

        do {
            var mapping: [Int: UUID] = [:]
            var inputs: [TabInput] = []
            var renamable = Set<Int>()
            for (offset, item) in loose.enumerated() {
                let index = offset + 1
                let session = tabs.session(for: item.id)
                let custom = item.customTitle.flatMap { $0.isEmpty ? nil : $0 }
                let title = custom ?? session?.title ?? item.displayTitle
                guard let url = session?.url ?? item.url else { continue }
                // Albor: nothing from a private window or an agent's page leaves the Mac.
                if haiku, session?.isPrivate == true || session?.isAgentPage == true { continue }
                mapping[index] = item.id
                inputs.append(TabInput(index: index, itemID: item.id, title: title, url: url))
                // A title the user typed stays; a short one needs no help.
                if custom == nil, title.count > TabOrganizationModel.cleanTitleLength { renamable.insert(index) }
            }

            let folderIDs = section.filter(\.isFolder).map(\.id)
            let filed = folderIDs.flatMap { tabs.tree.subtree(of: $0) }
                .compactMap { id in tabs.session(for: id)?.url ?? tabs.item(id)?.url }
            let duplicates = TabOrganizationPlan.duplicates(in: inputs, filed: filed)
            let kept = inputs.filter { !duplicates.contains($0.index) }
            // Up to 10 titles per folder, fewer when there are many folders, to keep the prompt bounded.
            let perFolder = min(10, max(3, 48 / max(1, folderIDs.count)))
            let folders = section.filter(\.isFolder).map { folder in
                ExistingFolder(
                    id: folder.id,
                    name: folder.displayTitle,
                    sampleTitles: tabs.children(of: .folder(itemID: folder.id)).filter { !$0.isFolder }.prefix(perFolder).map(\.displayTitle)
                )
            }

            // Titles run beside the grouping. They are a bonus: an error there must not cost the grouping.
            async let titled: [TabOrganizationPlan.Rename] = {
                // Albor: titles stay on Apple's model; on Claude Haiku only the groups are named.
                guard !haiku, #available(macOS 26, *) else { return [] }
                do {
                    return try await TabOrganizationModel.renames(for: kept.filter { renamable.contains($0.index) })
                } catch {
                    Self.log.error("Renames failed: \(error.localizedDescription)")
                    return []
                }
            }()
            let groups: [TabOrganizationPlan.Group]
            if haiku {
                groups = try await TabOrganizationModel.haikuGroups(for: kept, guidance: guidance)
            } else if #available(macOS 26, *) {
                groups = try await TabOrganizationModel.groups(for: kept, existingFolders: folders, guidance: guidance)
            } else {
                groups = []
            }
            let renames = await titled
            try Task.checkCancellation()

            let plan = TabOrganizationPlan(groups: groups, renames: renames, duplicates: duplicates)
            Self.log.info("Organization plan ready: \(plan.groups.count) groups, \(plan.renames.count) renames, \(plan.duplicates.count) duplicates")

            let title: (Int) -> String = { index in inputs.first { $0.index == index }?.title ?? "tab \(index)" }
            var lines = plan.groups.map { group in
                (group.existingFolderID == nil ? "New folder" : "Into folder") + " \u{201C}\(group.name)\u{201D}: "
                    + group.tabs.map(title).joined(separator: ", ")
            }
            lines += plan.renames.map { "Rename \u{201C}\(title($0.tab))\u{201D} to \u{201C}\($0.name)\u{201D}" }
            if !plan.duplicates.isEmpty { lines.append("Close duplicates: " + plan.duplicates.map(title).joined(separator: ", ")) }
            guard !lines.isEmpty else { return "Nothing to change: no folders fit these tabs." }
            if let confirm, !(await confirm(lines)) { return "The person cancelled the reorganisation; nothing changed." }

            let undo = TabOrganizationApplier.apply(plan: plan, tabMapping: mapping, spaceID: spaceID, tabs: tabs)

            undoChange = undo.isEmpty ? nil : undo
            canUndo = undoChange != nil
            undoID = undoChange == nil ? nil : UUID()

            Self.log.info("Organization applied")
            return "Applied:\n" + lines.map { "- " + $0 }.joined(separator: "\n")

        } catch is CancellationError {
            // Cancellation is not an organization failure.
            return "Cancelled."
        } catch {
            let message = error.localizedDescription
            self.error = message
            Self.log.error("Organization failed: \(message)")
            return "Organization failed: \(message)"
        }
    }

    // MARK: - Auto-Rename

    /// Shortens the titles of tabs that were just pinned. Skips titles the user typed and short
    /// ones, and drops a result when the tab was renamed, moved out or navigated meanwhile.
    func autoRename(_ itemIDs: [UUID], using tabs: TabsController) {
        guard #available(macOS 26, *), TabOrganizationModel.isAvailable else { return }
        var inputs: [TabInput] = []
        for itemID in itemIDs.prefix(Self.maxTabs) {
            guard let item = tabs.item(itemID), let url = tabs.session(for: itemID)?.url ?? item.url else { continue }
            let title = tabs.session(for: itemID)?.title ?? item.displayTitle
            guard item.customTitle?.isEmpty != false else {
                Self.log.info("Auto-rename skipped: the tab already has a custom title")
                continue
            }
            guard title.count > TabOrganizationModel.cleanTitleLength else {
                Self.log.info("Auto-rename skipped: title is \(title.count) characters, short enough")
                continue
            }
            inputs.append(TabInput(index: inputs.count + 1, itemID: itemID, title: title, url: url))
        }
        guard !inputs.isEmpty else { return }
        Task {
            do {
                for rename in try await TabOrganizationModel.renames(for: inputs) {
                    let input = inputs[rename.tab - 1]
                    guard let item = tabs.item(input.itemID), item.customTitle?.isEmpty != false,
                          case .pinned = tabs.tree.section(of: input.itemID),
                          (tabs.session(for: input.itemID)?.title ?? item.displayTitle) == input.title else { continue }
                    tabs.rename(input.itemID, rename.name)
                    Self.log.info("Auto-renamed a pinned tab")
                }
            } catch {
                Self.log.error("Auto-rename failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Undo

    /// Reverts the last organization: folders it created go away, moved and renamed tabs go back,
    /// closed duplicates return with their ids.
    func undoLastOrganization(using tabs: TabsController) {
        guard let change = undoChange else {
            Self.log.warning("undoLastOrganization called with nothing to undo")
            return
        }
        Self.log.info("Undoing last organization")
        tabs.apply(change)
        undoChange = nil
        canUndo = false
        undoID = nil
        Self.log.info("Undo complete")
    }
}
