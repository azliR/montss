import Darwin
import Foundation
import Testing

@testable import MontssCore

struct ProcessDetailsTests {
    private func procArgs(argc: Int32, _ strings: [String], padding: Int = 3) -> [UInt8] {
        var bytes = withUnsafeBytes(of: argc) { Array($0) }
        bytes += Array(strings[0].utf8) + [0] + [UInt8](repeating: 0, count: padding)
        for s in strings.dropFirst() { bytes += Array(s.utf8) + [0] }
        return bytes
    }

    @Test func parsesProcArgsAndSkipsEnvironment() {
        let bytes = procArgs(argc: 3, ["/opt/bin/bun", "bun", "run", "dev", "HOME=/Users/x", "PATH=/bin"])
        let parsed = parseProcArgs(bytes)
        #expect(parsed?.executable == "/opt/bin/bun")
        #expect(parsed?.arguments == ["bun", "run", "dev"])
    }

    @Test func rejectsTruncatedProcArgs() {
        #expect(parseProcArgs([1, 0]) == nil)
        let bytes = procArgs(argc: 4, ["/bin/sh", "sh", "-c"])
        #expect(parseProcArgs(bytes) == nil)
    }

    @Test func readsOwnLaunchInfo() {
        let info = readLaunchInfo(pid: getpid())
        #expect(info.executablePath?.isEmpty == false)
        #expect(info.arguments?.isEmpty == false)
        #expect(info.workingDirectory == FileManager.default.currentDirectoryPath)
    }

    @Test func recognizesGenericRuntimes() {
        #expect(isGenericRuntime("bun"))
        #expect(isGenericRuntime("node"))
        #expect(isGenericRuntime("Python"))
        #expect(isGenericRuntime("python3.12"))
        #expect(!isGenericRuntime("Google Chrome"))
    }

    @Test func shortensArguments() {
        #expect(shortenArgument("dev") == "dev")
        #expect(shortenArgument("/a/b/server.ts") == "server.ts")
        #expect(shortenArgument("/p/node_modules/.bin/vite") == "vite")
        #expect(shortenArgument("/p/node_modules/@scope/pkg/dist/cli.js") == "@scope/pkg")
        #expect(shortenArgument("/p/node_modules/typescript/lib/tsserver.js") == "typescript")
    }

    @Test func buildsCommandHint() {
        #expect(
            commandHint(arguments: ["bun", "run", "dev"], workingDirectory: "/Users/x/montss") == "montss · run dev")
        #expect(
            commandHint(arguments: ["node", "--inspect", "/p/node_modules/.bin/vite"], workingDirectory: "/")
                == "vite"
        )
        #expect(commandHint(arguments: ["bun"], workingDirectory: nil) == nil)
    }
}
