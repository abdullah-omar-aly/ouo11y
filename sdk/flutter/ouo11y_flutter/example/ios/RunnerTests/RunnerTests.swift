import Flutter
import UIKit
import XCTest

@testable import ouo11y_flutter

// Unit tests of the Swift half, run from Xcode (the Runner scheme's test action).

class RunnerTests: XCTestCase {

  func testStorageDirectoryIsCreatedAndExcludedFromBackup() throws {
    let dir = try XCTUnwrap(Ouo11yFlutterPlugin.storageDirectory())

    XCTAssertTrue(dir.path.hasSuffix("Application Support/ouo/flutter"))
    var isDirectory: ObjCBool = false
    XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDirectory))
    XCTAssertTrue(isDirectory.boolValue)
    let values = try dir.resourceValues(forKeys: [.isExcludedFromBackupKey])
    XCTAssertEqual(values.isExcludedFromBackup, true)
  }

  func testStorageDirectoryAnswersOverTheChannel() {
    let call = FlutterMethodCall(methodName: "storageDirectory", arguments: nil)
    let answered = expectation(description: "the channel answers")
    Ouo11yFlutterPlugin().handle(call) { result in
      XCTAssertEqual(result as? String, Ouo11yFlutterPlugin.storageDirectory()?.path)
      answered.fulfill()
    }
    waitForExpectations(timeout: 2)
  }

  func testBackgroundTaskBeginsAndEndsOnce() throws {
    let plugin = Ouo11yFlutterPlugin()

    let id = try XCTUnwrap(plugin.beginBackgroundTask())
    XCTAssertEqual(plugin.runningBackgroundTasks, 1)

    plugin.endBackgroundTask(id)
    plugin.endBackgroundTask(id)  // a second end (after an expiry) is ignored
    XCTAssertEqual(plugin.runningBackgroundTasks, 0)
  }

  func testBackgroundTaskOverTheChannel() {
    let plugin = Ouo11yFlutterPlugin()
    let begun = expectation(description: "begin answers")
    var id: Int?
    plugin.handle(FlutterMethodCall(methodName: "beginBackgroundTask", arguments: nil)) { result in
      id = result as? Int
      begun.fulfill()
    }
    wait(for: [begun], timeout: 1)
    XCTAssertNotNil(id)

    let ended = expectation(description: "end answers")
    plugin.handle(FlutterMethodCall(methodName: "endBackgroundTask", arguments: id)) { result in
      XCTAssertNil(result)
      ended.fulfill()
    }
    wait(for: [ended], timeout: 1)
    XCTAssertEqual(plugin.runningBackgroundTasks, 0)
  }

  func testDeviceInfoOnTheSimulator() throws {
    let info = Ouo11yFlutterPlugin.deviceInfo()
    let simulated = try XCTUnwrap(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"])

    XCTAssertEqual(info["model"] as? String, simulated)
    XCTAssertEqual(info["osName"] as? String, simulated.hasPrefix("iPad") ? "iPadOS" : "iOS")
    XCTAssertEqual(info["osVersion"] as? String, UIDevice.current.systemVersion)
    XCTAssertEqual(info["manufacturer"] as? String, "Apple")
    XCTAssertEqual(info["simulator"] as? Bool, true)
  }

  func testDeviceInfoOnADevice() {
    // No SIMULATOR_MODEL_IDENTIFIER: the hardware identifier, and no simulator flag.
    let info = Ouo11yFlutterPlugin.deviceInfo(environment: [:])

    XCTAssertFalse((info["model"] as? String ?? "").isEmpty)
    XCTAssertNil(info["simulator"])
  }

  func testOsName() {
    XCTAssertEqual(Ouo11yFlutterPlugin.osName(model: "iPad14,1"), "iPadOS")
    XCTAssertEqual(Ouo11yFlutterPlugin.osName(model: "iPhone17,1"), "iOS")
  }

  func testUnknownMethodIsNotImplemented() {
    let call = FlutterMethodCall(methodName: "nope", arguments: nil)
    let answered = expectation(description: "the channel answers")
    Ouo11yFlutterPlugin().handle(call) { result in
      XCTAssertTrue(result as AnyObject === FlutterMethodNotImplemented as AnyObject)
      answered.fulfill()
    }
    waitForExpectations(timeout: 1)
  }
}
