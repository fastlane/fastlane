// main.swift
// Copyright (c) 2026 FastlaneTools

import Fastlane
import Foundation

class Fastfile: LaneFile {
    /// Records whether fastlane ran through `bundle exec`
    func recordLane() {
        sh(command: "echo \"bundler=${BUNDLE_BIN_PATH:-none}\" > \(ProcessInfo.processInfo.environment["SPM_RUNNER_MARKER"]!)")
    }

    /// Fails, so the runner's exit status can be checked
    func failLane() {
        sh(command: "exit 3")
    }

    /// Fails, then keeps running past the failed action, as a lane can
    func failThenContinueLane() {
        sh(command: "exit 3")
        Thread.sleep(forTimeInterval: 0.5)
    }

    /// Calls the project's custom actions the way the wrappers written by `fastlane generate_swift` do, and records what they returned
    func customActionLane() {
        func call(_ action: String, _ args: [RubyCommand.Argument] = []) -> String {
            runner.executeCommand(RubyCommand(commandID: "", methodName: action, className: nil, args: args))
        }
        let hash: [String: String] = parseDictionary(fromString: call("spm_runner_hash", [RubyCommand.Argument(name: "text", value: "hello")]))
        let array = parseArray(fromString: call("spm_runner_array"))
        let bool = parseBool(fromString: call("spm_runner_bool"))
        let int = parseInt(fromString: call("spm_runner_int"))
        let result = "hash=\(hash["text"] ?? "none") array=\(array.joined(separator: ",")) bool=\(bool) int=\(int)"
        try! result.write(toFile: ProcessInfo.processInfo.environment["SPM_RUNNER_MARKER"]!, atomically: true, encoding: .utf8)
    }
}

Main().run(with: Fastfile())
