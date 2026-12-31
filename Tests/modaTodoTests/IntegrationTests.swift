import AppKit
import ModaAppCore
import ModaDiagnostics
import ModaUpdate
import Testing
@testable import modaTodo

@MainActor
struct IntegrationTests {
    @Test func signedUpdateConfiguration() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Resources/Info.plist"))
        let info = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(ModaUpdateConfigurationValidator.validate(infoDictionary: info, forbidGitHubFeed: true).isEmpty)
        #expect(info["CFBundleIdentifier"] as? String == TodoProduct.app.bundleID)
        #expect(info["CFBundleName"] as? String == TodoProduct.app.displayName)
        #expect(info["SUFeedURL"] as? String == "https://modainnovation.com/modatodo/releases/latest/download/appcast.xml")
        #expect(info["SUEnableAutomaticChecks"] as? Bool == true)
    }

    @Test func draftAndEditorBlockRestart() {
        let workspace = Workspace()
        let updates = UpdateCenter()
        updates.updateBlocker = { workspace.updateBlocker }
        var accepted = false
        updates.showReady { _ in accepted = true }
        workspace.draft = UUID().uuidString
        updates.install()
        #expect(!accepted && updates.blocker != nil)
        workspace.draft = ""
        workspace.editing = Todo(title: UUID().uuidString)
        updates.install()
        #expect(!accepted && updates.blocker != nil)
        workspace.editing = nil
        updates.install()
        #expect(accepted && updates.blocker == nil)
    }

    @Test func offlineAndPublishedCatalogRoutes() throws {
        let app = TodoProduct.app
        let sibling = try #require(ModaEcosystemCatalog.apps.first { $0.slug == "modazip" })
        let recommender = ModaEcosystemRecommender()
        let catalog = ModaEcosystemCatalog.mergeCatalog(builtin: ModaEcosystemCatalog.builtinProducts, remote: [app])
        let current = ModaEcosystemCatalog.currentProduct(bundleID: app.bundleID, in: catalog)
        #expect(current?.productID == "moda.todo")
        let published = ModaEcosystemSnapshot(products: catalog, currentSlug: current?.slug)
        #expect(!recommender.uninstalledSiblings(in: published).contains(app))
        let installed = URL(filePath: "/Applications/Moda Hub.app")
        let hub = ModaEcosystemSnapshot(currentSlug: app.slug, installedURLsBySlug: ["modahub": installed])
        #expect(recommender.destination(for: ModaEcosystemCatalog.hub, in: hub, slot: .moreApps) == .openInstalledApp(installed))
        let deepLink = try #require(URL(string: "modahub://install/modazip"))
        #expect(recommender.destination(for: sibling, in: hub, slot: .update) == .openInHub(deepLink))
        #expect(TodoProduct.attributed(deepLink) == deepLink)

        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let locale = ModaLocale(defaults: defaults, observeSystemLocaleChanges: false)
        for (language, suffix) in [(ModaLanguage.english, ""), (.chinese, "/zh")] {
            locale.preference = language
            for snapshot in [ModaEcosystemSnapshot(), published] {
                for slot in [ModaEcosystemSlot.update, .moreApps] {
                    let action = recommender.destination(for: sibling, in: snapshot, slot: slot, locale: locale)
                    guard case .openWebDownload(let url) = action else {
                        Issue.record("Expected a web download without Hub")
                        return
                    }
                    let expected = "https://modainnovation.com/downloads/modazip\(suffix)?from=modatodo&slot=\(slot.rawValue)"
                    #expect(TodoProduct.attributed(url).absoluteString == expected)
                }
            }
        }
    }

    @Test func diagnosticArchiveExcludesTaskContentAndPaths() async throws {
        _ = NSApplication.shared
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let center = DiagnosticCenter(directoryURL: directory, appName: "modaTodo")
        let diagnostics = TodoDiagnostics(center: center)
        let markers = (0..<5).map { _ in UUID().uuidString.replacing("-", with: "") }
        let file = directory.appending(path: markers[0]).appending(path: "tasks.json")
        diagnostics.start()
        let board = try Board(file: file, diagnostics: diagnostics)
        let window = NSWindow()
        window.title = markers[1]
        diagnostics.show(.main, window: window)
        let item = Todo(title: markers[1], project: markers[2])
        try #require(board.add([item], first: true))
        board.undo()
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
        #expect(!board.add([item], first: false))
        diagnostics.update(.error(file.path))
        diagnostics.update(.blocked(markers[3]))
        diagnostics.update(.startFailed(markers[4]))
        diagnostics.hide(.main)
        diagnostics.finish()
        let archive = directory.appending(path: "report.zip")
        let sections = diagnostics.sections(taskCount: board.items.count, shortcutActive: true)
        try await DiagnosticBundleExporter.exportArchiveAsync(
            center: center, extraSectionsProvider: { sections }, to: archive
        )
        let unzip = Process()
        unzip.executableURL = URL(filePath: "/usr/bin/unzip")
        unzip.arguments = ["-p", archive.path]
        let output = Pipe()
        unzip.standardOutput = output
        try unzip.run()
        let exported = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        unzip.waitUntilExit()
        #expect(unzip.terminationStatus == 0)
        let safe = !markers.contains(where: { exported.contains($0) }) && !exported.contains(directory.path)
        #expect(safe)
        for field in ["operation", "failed", "undo", "activity_finished", "taskCount", "panelVisible"] {
            #expect(exported.contains(field))
        }
    }

    @Test func diagnosticArchiveExcludesRecurringTasksAndRules() async throws {
        _ = NSApplication.shared
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let center = DiagnosticCenter(directoryURL: directory, appName: "modaTodo")
        let diagnostics = TodoDiagnostics(center: center)
        let markers = (0..<6).map { _ in UUID().uuidString.replacing("-", with: "") }
        let file = directory.appending(path: markers[0]).appending(path: "tasks.json")
        diagnostics.start()
        let board = try Board(file: file, diagnostics: diagnostics)
        let workspace = Workspace()
        workspace.query = markers[5]
        let items = [
            Todo(title: markers[1], project: markers[2], lane: .upcoming, date: Date.now, timed: true, recurrence: .daily),
            Todo(title: markers[3], project: markers[2], lane: .upcoming, date: Date.now, recurrence: .weekdays),
            Todo(title: markers[4], project: markers[2], lane: .upcoming, date: Date.now, recurrence: Recurrence(kind: .weekly, interval: 2)),
            Todo(title: "\(markers[1])m", project: markers[2], lane: .upcoming, date: Date.now, recurrence: Recurrence(kind: .monthly, interval: 3, anchorDay: 31)),
        ]
        try #require(board.add(items, first: false))
        #expect(board.setRecurrence(items[0], to: Recurrence(kind: .daily, interval: 4)))
        let updatedFirst = try #require(board.items.first { $0.id == items[0].id })
        try #require(board.togglePending(updatedFirst))
        let pending = try #require(board.todayList.first { $0.id == items[0].id })
        board.toggle(pending)
        board.undo()
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
        #expect(!board.add([items[0]], first: false))
        diagnostics.finish()
        let archive = directory.appending(path: "recurring-report.zip")
        let sections = diagnostics.sections(taskCount: board.items.count, shortcutActive: true)
        try await DiagnosticBundleExporter.exportArchiveAsync(
            center: center, extraSectionsProvider: { sections }, to: archive
        )
        let unzip = Process()
        unzip.executableURL = URL(filePath: "/usr/bin/unzip")
        unzip.arguments = ["-p", archive.path]
        let output = Pipe()
        unzip.standardOutput = output
        try unzip.run()
        let exported = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        unzip.waitUntilExit()
        #expect(unzip.terminationStatus == 0)
        let leakedMarkers = markers.contains(where: { exported.contains($0) }) || exported.contains(directory.path)
        let leakedRules = ["recurrence", "anchorDay", "daily", "weekdays", "weekly", "monthly"]
            .contains(where: { exported.localizedCaseInsensitiveContains($0) })
        #expect(!leakedMarkers)
        #expect(!leakedRules)
        #expect(exported.contains("operation"))
        #expect(exported.contains("taskCount"))
    }
}
