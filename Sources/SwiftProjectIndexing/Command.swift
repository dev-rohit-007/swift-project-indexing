import MCP

@main
struct Command {
    static func main() async throws {
        let server = Server(
            name: "swift-project-indexing",
            version: "0.1.0",
            capabilities: Server.Capabilities(tools: .init())
        )

        await registerTools(on: server)
        try await server.start(transport: StdioTransport())
        await server.waitUntilCompleted()
    }
}
