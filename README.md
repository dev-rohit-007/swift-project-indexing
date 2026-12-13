# swift-project-indexing

A read-only MCP server for inspecting Xcode project configuration. It complements source-code graph tools such as [CodeGraph](https://github.com/colbymchenry/codegraph) and compiler-index tools such as [swift-index-store-mcp](https://github.com/hrdkp/swift-index-store-mcp): this server reports what the Xcode project declares about targets, files, schemes, and dependencies.

It reads `.xcodeproj` and `.xcworkspace` metadata using [Tuist/XcodeProj](https://github.com/tuist/XcodeProj). It does not build projects, modify project files, or require the target project to have been built.

## MCP tools

### `inspect_project`

Input: `projectPath`, an absolute path to an `.xcodeproj` or `.xcworkspace`.

Returns referenced projects, shared schemes, targets, build configurations, selected non-sensitive build settings, remote Swift package URLs, target dependencies, explicit build-phase file membership, and synchronized-group roots.

### `find_file_targets`

Input: `projectPath` and `filePath` (absolute or relative to the first project's source root).

Returns explicit build-phase memberships separately from possible memberships under Xcode-synchronized groups. Synchronized-group results are marked inferred because Xcode exception sets can change file membership or build-phase behavior.

### `trace_target_dependencies`

Input: `projectPath` and exact `targetName`.

Returns direct and transitive dependencies resolved within the selected project.

All tools are read-only. Build settings are limited to a small allowlist; signing credentials and arbitrary custom settings are not returned.

## Build

Requires Swift 6 and macOS 14 or later.

```sh
swift build -c release
```

The executable is available at `.build/release/swift-project-indexing`.

## MCP client configuration

Configure the client to launch the executable using its absolute path. For clients that use the `mcpServers` JSON format:

```json
{
  "mcpServers": {
    "swift-project-indexing": {
      "command": "/absolute/path/to/swift-project-indexing/.build/release/swift-project-indexing"
    }
  }
}
```

After connecting, ask the assistant to call `inspect_project` with the absolute workspace or project path. For example, to check target membership, call `find_file_targets` with the workspace path and the source file path.

## Evidence and limitations

- Explicit build-phase file references are reported as explicit evidence.
- Files under a target's synchronized group are reported as inferred. The current version lists group roots but does not fully apply per-file exception sets.
- Project-level shared schemes are included per project; workspace-level shared scheme names are reported on the workspace summary.
- Target dependency traversal is scoped to the project where the named target is defined. If a workspace has duplicate target names, pass the specific `.xcodeproj` path.
- The format label identifies `project.pbxproj` or `project.xcproj`; JSON `.xcproj` support depends on the XcodeProj library version in use.

## Development

```sh
swift build
```

