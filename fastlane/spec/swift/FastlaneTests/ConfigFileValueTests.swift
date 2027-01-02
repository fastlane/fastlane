// ConfigFileValueTests.swift
// Copyright (c) 2026 FastlaneTools

import XCTest
@testable import Fastlane

final class ConfigFileValueTests: XCTestCase {
    func testSendsAValueTheConfigFileSets() {
        let value = OptionalConfigValue<String?>.configFile("MyScheme", default: nil)

        XCTAssertEqual(value.asRubyArgument(name: "scheme")?.value as? String, "MyScheme")
    }

    func testDoesNotSendADefaultTheConfigFileLeavesAlone() {
        XCTAssertNil(OptionalConfigValue<String?>.configFile(nil, default: nil).asRubyArgument(name: "scheme"))
        XCTAssertNil(OptionalConfigValue<Bool>.configFile(false, default: false).asRubyArgument(name: "clean"))
    }

    func testSendsABoolTheConfigFileChanges() {
        XCTAssertEqual(OptionalConfigValue<Bool>.configFile(true, default: false).asRubyArgument(name: "clean")?.value as? Bool, true)
    }

    func testComparesDictionaries() {
        XCTAssertNil(OptionalConfigValue<[String: Any]?>.configFile(nil, default: nil).asRubyArgument(name: "exportOptions"))
        XCTAssertNotNil(OptionalConfigValue<[String: Any]?>.configFile(["method": "app-store"], default: nil).asRubyArgument(name: "exportOptions"))
    }

    func testAValueGivenInTheCallIsSent() {
        let value: OptionalConfigValue<String?> = "MyScheme"

        XCTAssertNotNil(value.asRubyArgument(name: "scheme"))
    }
}
