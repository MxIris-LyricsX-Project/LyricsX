import Foundation
import Testing

/// The extension's plists and its place in the Xcode project. A mistake in any
/// of them still compiles; the preview just never appears.
@Suite("Quick Look extension configuration")
struct QuickLookExtensionConfigurationTests {
    private static let repositoryURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // QuickLookExtensionConfigurationTests.swift
        .deletingLastPathComponent() // LyricsQuickLookTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // LyricsXPackage

    /// `PropertyListSerialization` also reads the Xcode project, an old-style
    /// property list.
    private static func propertyList(at relativePath: String) throws -> [String: Any] {
        let data = try Data(contentsOf: repositoryURL.appending(path: relativePath))
        return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private static func previewExtension() throws -> [String: Any] {
        let information = try propertyList(at: "LyricsXQuickLook/Supporting Files/Info.plist")
        return try #require(information["NSExtension"] as? [String: Any])
    }

    @Test("the extension is a Quick Look preview of exactly the lyrics type the app exports")
    func supportsTheExportedLyricsType() throws {
        let application = try Self.propertyList(at: "LyricsX/Supporting Files/Info.plist")
        let exportedTypes = try #require(application["UTExportedTypeDeclarations"] as? [[String: Any]])
        let attributes = try #require(Self.previewExtension()["NSExtensionAttributes"] as? [String: Any])

        #expect(try Self.previewExtension()["NSExtensionPointIdentifier"] as? String == "com.apple.quicklook.preview")
        #expect(attributes["QLSupportedContentTypes"] as? [String] == exportedTypes.compactMap { $0["UTTypeIdentifier"] as? String })
        #expect(attributes["QLIsDataBasedPreview"] as? Bool == true)
    }

    @Test("the class the extension names as its entry exists in its sources")
    func namesAnExistingPrincipalClass() throws {
        let principalClass = try #require(Self.previewExtension()["NSExtensionPrincipalClass"] as? String)
        let className = try #require(principalClass.split(separator: ".").last)
        #expect(principalClass == "$(PRODUCT_MODULE_NAME).\(className)")

        let source = try String(contentsOf: Self.repositoryURL.appending(path: "LyricsXQuickLook/\(className).swift"), encoding: .utf8)
        #expect(source.contains("class \(className): QLPreviewProvider, QLPreviewingController"))
    }

    @Test("the app embeds the extension in its PlugIns folder")
    func isEmbeddedInTheApp() throws {
        let project = try Self.propertyList(at: "LyricsX.xcodeproj/project.pbxproj")
        let objects = try #require(project["objects"] as? [String: [String: Any]])
        let application = try #require(objects.values.first {
            $0["isa"] as? String == "PBXNativeTarget" && $0["name"] as? String == "LyricsX"
        })
        let phases = try #require(application["buildPhases"] as? [String]).compactMap { objects[$0] }
        let embeddedProducts = phases
            .filter { $0["dstSubfolder"] as? String == "PlugIns" }
            .flatMap { $0["files"] as? [String] ?? [] }
            .compactMap { objects[$0]?["fileRef"] as? String }
            .compactMap { objects[$0]?["path"] as? String }

        #expect(embeddedProducts.contains("LyricsXQuickLook.appex"))
    }

    /// Release signs the extension without a provisioning profile, so an
    /// entitlement that needs one would be rejected on other Macs.
    @Test("the extension is sandboxed, reads the previewed file and asks for nothing else")
    func asksOnlyForTheSandboxAndTheFile() throws {
        let entitlements = try Self.propertyList(at: "LyricsXQuickLook/Supporting Files/LyricsXQuickLook.entitlements")

        #expect(entitlements.keys.sorted() == [
            "com.apple.security.app-sandbox",
            "com.apple.security.files.user-selected.read-only",
        ])
        #expect(entitlements.values.allSatisfy { $0 as? Bool == true })
    }
}
