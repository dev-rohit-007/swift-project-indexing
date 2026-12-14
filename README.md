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

## How to use

This is a local stdio MCP server. Clone the repository and build it on the Mac where your MCP client runs; GitHub hosts the source, not a remote MCP endpoint. Requires Swift 6 and macOS 14 or later.

```sh
git clone https://github.com/dev-rohit-007/swift-project-indexing.git
cd swift-project-indexing
swift build -c release
```

### Codex

Register the built executable with Codex (replace the path if you cloned the repository elsewhere):

```sh
codex mcp add swift-project-indexing -- \
  "$PWD/.build/release/swift-project-indexing"
```

Check the registration with `codex mcp list`. Codex Desktop and Codex CLI share this MCP configuration. Restart Codex if the server does not appear.

### Other MCP clients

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

### Ask it to inspect a project

Pass an absolute path to an `.xcodeproj` or `.xcworkspace`. Example prompts:

- “Inspect `/path/to/MyApp.xcodeproj` and summarize its targets, schemes, and dependencies.”
- “Find which targets include `/path/to/MyApp/Sources/HomeView.swift`.”
- “Trace the direct and transitive dependencies of the `MyApp` target in `/path/to/MyApp.xcodeproj`.”

The server is read-only: it inspects project metadata but does not build or modify the project. See [MCP tools](#mcp-tools) and [Evidence and limitations](#evidence-and-limitations) for tool behavior and interpretation.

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

