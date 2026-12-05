import Darwin

enum WebFlowDecision: Equatable {
  case allow
  case drop
  case inspectTLS

  static func evaluate(
    hostname: String?, port: String, socketProtocol: Int32, rules: FilterRules
  ) -> Self {
    if let hostname, rules.shouldBlock(hostname) {
      return .drop
    }

    guard port == "443" else { return .allow }

    switch socketProtocol {
    case IPPROTO_TCP:
      // Socket metadata can name a CDN while the TLS handshake names the requested site.
      return .inspectTLS
    case IPPROTO_UDP where hostname == nil:
      return .drop
    default:
      return .allow
    }
  }
}
