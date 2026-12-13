import Foundation
import PathKit
import XcodeProj

struct WorkspaceReport: Codable {
    let workspacePath: String
    let sharedSchemes: [String]
    let projects: [ProjectReport]
}

struct ProjectReport: Codable {
    let projectPath: String
    let format: String
    let projectName: String
    let sharedSchemes: [String]
    let packageDependencies: [String]
    let targets: [TargetReport]
}

struct TargetReport: Codable {
    let name: String
    let productType: String?
    let configurations: [ConfigurationReport]
    let dependencies: [String]
    let explicitBuildFiles: [BuildFileReport]
    let synchronizedGroupRoots: [String]
}

struct ConfigurationReport: Codable {
    let name: String
    let safeBuildSettings: [String: String]
}

struct BuildFileReport: Codable {
    let path: String
    let phase: String
}

struct FileMembershipReport: Codable {
    let filePath: String
    let explicitMemberships: [Membership]
    let inferredMemberships: [Membership]
    let note: String?
}

struct Membership: Codable {
    let projectPath: String
    let target: String
    let buildPhase: String?
    let evidence: String
}

struct DependencyReport: Codable {
    let projectPath: String
    let target: String
    let directDependencies: [String]
    let reachableTargets: [String]
}

enum ProjectInspectorError: LocalizedError {
    case unsupportedPath(String)
    case workspaceHasNoProjects(String)
    case targetNotFound(String)
    case ambiguousTarget(String)

    var errorDescription: String? {
        switch self {
        case let .unsupportedPath(path):
            return "Expected a path to an .xcodeproj or .xcworkspace: \(path)"
        case let .workspaceHasNoProjects(path):
            return "No .xcodeproj references were found in workspace: \(path)"
        case let .targetNotFound(name):
            return "Target not found: \(name)"
        case let .ambiguousTarget(name):
            return "Target name is ambiguous in this workspace: \(name). Use a project path instead of the workspace path."
        }
    }
}

struct ProjectInspector {
    private static let reportedBuildSettings: Set<String> = [
        "PRODUCT_BUNDLE_IDENTIFIER",
        "PRODUCT_NAME",
        "SDKROOT",
        "SUPPORTED_PLATFORMS",
        "SWIFT_VERSION",
        "IPHONEOS_DEPLOYMENT_TARGET",
        "MACOSX_DEPLOYMENT_TARGET",
        "TVOS_DEPLOYMENT_TARGET",
        "WATCHOS_DEPLOYMENT_TARGET",
        "XROS_DEPLOYMENT_TARGET",
        "TARGETED_DEVICE_FAMILY",
        "GENERATE_INFOPLIST_FILE",
    ]

    func inspect(path: String) throws -> WorkspaceReport {
        let inputURL = URL(fileURLWithPath: path).standardizedFileURL
        let projects: [URL]

        switch inputURL.pathExtension.lowercased() {
        case "xcodeproj":
            projects = [inputURL]
        case "xcworkspace":
            projects = try workspaceProjects(at: inputURL)
            guard !projects.isEmpty else {
                throw ProjectInspectorError.workspaceHasNoProjects(inputURL.path)
            }
        default:
            throw ProjectInspectorError.unsupportedPath(inputURL.path)
        }

        return WorkspaceReport(
            workspacePath: inputURL.path,
            sharedSchemes: sharedSchemes(at: inputURL),
            projects: try projects.map(inspectProject(at:))
        )
    }

    func findFileTargets(projectPath: String, filePath: String) throws -> FileMembershipReport {
        let projectURLs = try projectURLs(at: URL(fileURLWithPath: projectPath).standardizedFileURL)
        guard !projectURLs.isEmpty else {
            throw ProjectInspectorError.workspaceHasNoProjects(projectPath)
        }
        let requestedURL = URL(fileURLWithPath: filePath)
        let firstProject = try XcodeProj(path: Path(projectURLs[0].path))
        let firstSourceRoot = sourceRootURL(for: firstProject, projectURL: projectURLs[0])
        let requestedPath = (requestedURL.path.hasPrefix("/")
            ? requestedURL
            : firstSourceRoot.appendingPathComponent(filePath)).standardizedFileURL.path

        var explicit: [Membership] = []
        var inferred: [Membership] = []

        for projectURL in projectURLs {
            let project = try XcodeProj(path: Path(projectURL.path))
            let sourceRoot = sourceRootURL(for: project, projectURL: projectURL)
            for target in project.pbxproj.rootObject?.targets.compactMap({ $0 as? PBXNativeTarget }) ?? [] {
                for phase in target.buildPhases {
                    for buildFile in phase.files ?? [] {
                        guard let element = buildFile.file,
                              let absolutePath = try? element.fullPath(sourceRoot: sourceRoot.path),
                              URL(fileURLWithPath: absolutePath).standardizedFileURL.path == requestedPath else {
                            continue
                        }
                        explicit.append(Membership(
                            projectPath: projectURL.path,
                            target: target.name,
                            buildPhase: String(describing: phase.buildPhase),
                            evidence: "explicit build-phase file reference"
                        ))
                    }
                }

                for group in target.fileSystemSynchronizedGroups ?? [] {
                    guard let root = try? group.fullPath(sourceRoot: sourceRoot.path) else { continue }
                    let normalizedRoot = URL(fileURLWithPath: root).standardizedFileURL.path
                    if requestedPath == normalizedRoot || requestedPath.hasPrefix(normalizedRoot + "/") {
                        inferred.append(Membership(
                            projectPath: projectURL.path,
                            target: target.name,
                            buildPhase: nil,
                            evidence: "file is under a target's Xcode-synchronized group; group exceptions were not resolved"
                        ))
                    }
                }
            }
        }

        return FileMembershipReport(
            filePath: requestedPath,
            explicitMemberships: unique(explicit),
            inferredMemberships: unique(inferred),
            note: inferred.isEmpty ? nil : "Synchronized-group membership is inferred. Xcode exception sets can exclude files or alter their build-phase membership."
        )
    }

    func traceDependencies(projectPath: String, targetName: String) throws -> DependencyReport {
        let projectURLs = try projectURLs(at: URL(fileURLWithPath: projectPath).standardizedFileURL)
        let matchingProjects = projectURLs.filter { url in
            (try? XcodeProj(path: Path(url.path)).pbxproj.rootObject?.targets.contains(where: { $0.name == targetName })) == true
        }
        guard !matchingProjects.isEmpty else {
            throw ProjectInspectorError.targetNotFound(targetName)
        }
        guard matchingProjects.count == 1, let projectURL = matchingProjects.first else {
            throw ProjectInspectorError.ambiguousTarget(targetName)
        }

        let project = try XcodeProj(path: Path(projectURL.path))
        let targets = project.pbxproj.rootObject?.targets ?? []
        guard let target = targets.first(where: { $0.name == targetName }) else {
            throw ProjectInspectorError.targetNotFound(targetName)
        }

        let byName = Dictionary(targets.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        func dependencyNames(_ item: PBXTarget) -> [String] {
            item.dependencies.compactMap { dependency in
                dependency.target?.name ?? dependency.name
            }.sorted()
        }

        var visited = Set<String>()
        var queue = dependencyNames(target)
        let direct = queue
        while let current = queue.first {
            queue.removeFirst()
            guard visited.insert(current).inserted, let dependency = byName[current] else { continue }
            queue.append(contentsOf: dependencyNames(dependency))
        }

        return DependencyReport(
            projectPath: projectURL.path,
            target: targetName,
            directDependencies: direct,
            reachableTargets: visited.sorted()
        )
    }

    private func inspectProject(at projectURL: URL) throws -> ProjectReport {
        let project = try XcodeProj(path: Path(projectURL.path))
        let pbxProject = project.pbxproj.rootObject
        let sourceRoot = sourceRootURL(for: project, projectURL: projectURL)
        let targets = (pbxProject?.targets ?? []).map { target -> TargetReport in
            let buildFiles = target.buildPhases.flatMap { phase in
                (phase.files ?? []).compactMap { buildFile -> BuildFileReport? in
                    guard let element = buildFile.file,
                          let path = try? element.fullPath(sourceRoot: sourceRoot.path) else { return nil }
                    return BuildFileReport(
                        path: path,
                        phase: String(describing: phase.buildPhase)
                    )
                }
            }
            let synchronizedRoots = (target.fileSystemSynchronizedGroups ?? []).compactMap {
                try? $0.fullPath(sourceRoot: sourceRoot.path)
            }
            let configurations: [ConfigurationReport] = target.buildConfigurationList?.buildConfigurations.map { configuration in
                let safeSettings = Self.reportedBuildSettings.reduce(into: [String: String]()) { result, key in
                    if let value = configuration.buildSettings[key] {
                        if let string = value as? String {
                            result[key] = string
                        } else if let strings = value as? [String] {
                            result[key] = strings.joined(separator: " ")
                        } else {
                            result[key] = String(describing: value)
                        }
                    }
                }
                return ConfigurationReport(name: configuration.name, safeBuildSettings: safeSettings)
            } ?? []

            return TargetReport(
                name: target.name,
                productType: target.productType.map { String(describing: $0) },
                configurations: configurations,
                dependencies: target.dependencies.compactMap { $0.target?.name ?? $0.name }.sorted(),
                explicitBuildFiles: buildFiles.sorted { $0.path < $1.path },
                synchronizedGroupRoots: synchronizedRoots.sorted()
            )
        }.sorted { $0.name < $1.name }

        return ProjectReport(
            projectPath: projectURL.path,
            format: FileManager.default.fileExists(atPath: projectURL.appendingPathComponent("project.xcproj").path)
                ? "xcproj (JSON)"
                : "pbxproj (OpenStep plist)",
            projectName: pbxProject?.name ?? projectURL.deletingPathExtension().lastPathComponent,
            sharedSchemes: project.sharedData?.schemes.map(\.name).sorted() ?? [],
            packageDependencies: (pbxProject?.remotePackages.compactMap(\.repositoryURL) ?? []).sorted(),
            targets: targets
        )
    }

    private func projectURLs(at inputURL: URL) throws -> [URL] {
        switch inputURL.pathExtension.lowercased() {
        case "xcodeproj":
            return [inputURL]
        case "xcworkspace":
            return try workspaceProjects(at: inputURL)
        default:
            throw ProjectInspectorError.unsupportedPath(inputURL.path)
        }
    }

    private func workspaceProjects(at workspaceURL: URL) throws -> [URL] {
        let workspace = try XCWorkspace(path: Path(workspaceURL.path))
        let workspaceContainer = workspaceURL.deletingLastPathComponent()
        var results: [URL] = []

        func resolve(_ location: XCWorkspaceDataElementLocationType, relativeTo base: URL) -> URL? {
            switch location {
            case let .absolute(path):
                return URL(fileURLWithPath: path).standardizedFileURL
            case let .container(path):
                return workspaceContainer.appendingPathComponent(path).standardizedFileURL
            case let .group(path), let .current(path):
                return base.appendingPathComponent(path).standardizedFileURL
            case .developer, .other:
                return nil
            }
        }

        func walk(_ elements: [XCWorkspaceDataElement], relativeTo base: URL) {
            for element in elements {
                switch element {
                case let .file(file):
                    guard let url = resolve(file.location, relativeTo: base),
                          url.pathExtension.lowercased() == "xcodeproj" else { continue }
                    results.append(url)
                case let .group(group):
                    guard let groupURL = resolve(group.location, relativeTo: base) else { continue }
                    walk(group.children, relativeTo: groupURL)
                }
            }
        }

        walk(workspace.data.children, relativeTo: workspaceURL)
        return Array(Set(results.map(\.standardizedFileURL))).sorted { $0.path < $1.path }
    }

    private func sharedSchemes(at url: URL) -> [String] {
        let sharedDataPath = Path(url.appendingPathComponent("xcshareddata").path)
        return (try? XCSharedData(path: sharedDataPath).schemes.map(\.name).sorted()) ?? []
    }

    private func sourceRootURL(for project: XcodeProj, projectURL: URL) -> URL {
        let projectDirectory = projectURL.deletingLastPathComponent()
        let projectDirPath = project.pbxproj.rootObject?.projectDirPath ?? ""
        return projectDirectory.appendingPathComponent(projectDirPath).standardizedFileURL
    }

    private func unique(_ memberships: [Membership]) -> [Membership] {
        var seen = Set<String>()
        return memberships.filter { item in
            let key = [item.projectPath, item.target, item.buildPhase ?? "", item.evidence].joined(separator: "\u{0}")
            return seen.insert(key).inserted
        }
    }
}
