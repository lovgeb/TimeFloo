import Foundation
import TimeFlooCLILib

let result = TimeFlooCLIRunner.run(arguments: Array(CommandLine.arguments.dropFirst()))
if !result.stdout.isEmpty {
    FileHandle.standardOutput.write(Data(result.stdout.utf8))
}
if !result.stderr.isEmpty {
    FileHandle.standardError.write(Data(result.stderr.utf8))
}
if result.exitCode != 0 {
    exit(result.exitCode)
}
