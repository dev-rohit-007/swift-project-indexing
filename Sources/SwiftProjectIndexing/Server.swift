import Foundation
import MCP

private enum ToolName: String {
    case inspectProject = "inspect_project"
    case findFileTargets = "find_file_targets"
    case traceTargetDependencies = "trace_target_dependencies"
}

func registerTools(on server: Server) async {
    await server.withMethodHandler(ListTools.self) { _ in
        .init(tools: [
            Tool(
                name: ToolName.inspectProject.rawValue,
                description: "Read an .xcodeproj or .xcworkspace and summarize projects, shared schemes, targets, configurations, package references, target dependencies, explicit build-phase files, and synchronized group roots. Does not build or modify the project.",
                inputSchema: objectSchema(["projectPath": "Absolute path to an .xcodeproj or .xcworkspace"]),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true)
            ),
            Tool(
                name: ToolName.findFileTargets.rawValue,
                description: "Find explicit build-phase membership for a file across a project or workspace. Also reports possible membership under Xcode-synchronized groups as inferred, because their exception sets can alter membership.",
                inputSchema: objectSchema([
                    "projectPath": "Absolute path to an .xcodeproj or .xcworkspace",
                    "filePath": "Absolute file path, or a path relative to the project root",
                ]),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true)
            ),
            Tool(
                name: ToolName.traceTargetDependencies.rawValue,
                description: "List the direct and transitive target dependencies for a target in a project or workspace.",
                inputSchema: objectSchema([
                    "projectPath": "Absolute path to an .xcodeproj or .xcworkspace",
                    "targetName": "Exact Xcode target name",
                ]),
                annotations: .init(readOnlyHint: true, destructiveHint: false, idempotentHint: true)
            ),
        ])
    }

    await server.withMethodHandler(CallTool.self) { params in
        let arguments = params.arguments ?? [:]
        guard let tool = ToolName(rawValue: params.name) else {
            return toolError("Unknown tool: \(params.name)")
        }

        do {
            let inspector = ProjectInspector()
            switch tool {
            case .inspectProject:
                let path = try requiredString("projectPath", from: arguments)
                return try jsonResult(inspector.inspect(path: path))
            case .findFileTargets:
                let projectPath = try requiredString("projectPath", from: arguments)
                let filePath = try requiredString("filePath", from: arguments)
                return try jsonResult(inspector.findFileTargets(projectPath: projectPath, filePath: filePath))
            case .traceTargetDependencies:
                let projectPath = try requiredString("projectPath", from: arguments)
                let targetName = try requiredString("targetName", from: arguments)
                return try jsonResult(inspector.traceDependencies(projectPath: projectPath, targetName: targetName))
            }
        } catch {
            return toolError(error.localizedDescription)
        }
    }
}

private func objectSchema(_ properties: [String: String]) -> Value {
    .object([
        "type": .string("object"),
        "properties": .object(Dictionary(uniqueKeysWithValues: properties.map { key, description in
            (key, .object(["type": .string("string"), "description": .string(description)]))
        })),
        "required": .array(properties.keys.sorted().map(Value.string)),
    ])
}

private func requiredString(_ name: String, from arguments: [String: Value]) throws -> String {
    guard let value = arguments[name]?.stringValue, !value.isEmpty else {
        throw ToolInputError.missing(name)
    }
    return value
}

private func jsonResult<T: Codable>(_ value: T) throws -> CallTool.Result {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(value)
    guard let text = String(data: data, encoding: .utf8) else {
        throw ToolInputError.encoding
    }
    return try CallTool.Result(
        content: [.text(text: text, annotations: nil, _meta: nil)],
        structuredContent: value
    )
}

private func toolError(_ message: String) -> CallTool.Result {
    CallTool.Result(
        content: [.text(text: message, annotations: nil, _meta: nil)],
        isError: true
    )
}

private enum ToolInputError: LocalizedError {
    case missing(String)
    case encoding

    var errorDescription: String? {
        switch self {
        case let .missing(name): return "Missing required string argument: \(name)"
        case .encoding: return "Could not encode the project report as UTF-8 JSON"
        }
    }
}
