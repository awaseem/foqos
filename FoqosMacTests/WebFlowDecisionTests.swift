import Darwin
import XCTest

final class WebFlowDecisionTests: XCTestCase {
  private let rules = FilterRules(isEnabled: true, domains: ["blocked.example"])

  func testGivenUnlistedSocketHostname_WhenConnectingOverHTTPS_ThenInspectsTLS() {
    XCTAssertEqual(decision("cdn.example", port: "443", protocol: IPPROTO_TCP), .inspectTLS)
  }

  func testGivenBlockedHostname_WhenConnectingOverHTTPS_ThenDropsImmediately() {
    XCTAssertEqual(decision("www.blocked.example", port: "443", protocol: IPPROTO_TCP), .drop)
  }

  func testGivenMissingHostname_WhenConnectingOverHTTPS_ThenInspectsTLS() {
    XCTAssertEqual(decision(nil, port: "443", protocol: IPPROTO_TCP), .inspectTLS)
  }

  func testUDP443UsesSocketHostname() {
    XCTAssertEqual(decision("www.blocked.example", port: "443", protocol: IPPROTO_UDP), .drop)
    XCTAssertEqual(decision("cdn.example", port: "443", protocol: IPPROTO_UDP), .allow)
    XCTAssertEqual(decision(nil, port: "443", protocol: IPPROTO_UDP), .drop)
  }

  func testHTTPUsesSocketHostname() {
    XCTAssertEqual(decision("www.blocked.example", port: "80", protocol: IPPROTO_TCP), .drop)
    XCTAssertEqual(decision("cdn.example", port: "80", protocol: IPPROTO_TCP), .allow)
    XCTAssertEqual(decision(nil, port: "80", protocol: IPPROTO_TCP), .allow)
  }

  private func decision(_ hostname: String?, port: String, protocol socketProtocol: Int32)
    -> WebFlowDecision
  {
    WebFlowDecision.evaluate(
      hostname: hostname, port: port, socketProtocol: socketProtocol, rules: rules)
  }
}
