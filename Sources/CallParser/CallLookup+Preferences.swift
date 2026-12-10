import Foundation

extension CallLookup {
  /// Defaults for overlapping masks; other candidates remain in the result.
  func preferredEntity(for candidate: String) -> Int? {
    let call = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    if call.hasPrefix("GB") { return 223 }
    if isSpanishPortablePrefix(call) { return 281 }

    if call.hasPrefix("9M4") { return 299 }
    if call.hasPrefix("RI1AN") { return 13 }
    if call.hasPrefix("VP6"), !call.hasPrefix("VP6D") { return 172 }
    if call.hasPrefix("HK0"), !call.hasPrefix("HK0M") { return 216 }
    if call.hasPrefix("IG0") { return 248 }
    if call.hasPrefix("DT8") { return 241 }
    if call == "R7" || call == "UA7" { return 54 }
    return nil
  }

  private func isSpanishPortablePrefix(_ call: String) -> Bool {
    guard call.count >= 3 else { return false }
    let first = call.prefix(1)
    let second = call.dropFirst().first
    let third = call.dropFirst(2).first
    guard let second, third == "0" else { return false }
    return (first == "E" && ("A"..."H").contains(second)) ||
      (first == "A" && "MNO".contains(second))
  }
}
