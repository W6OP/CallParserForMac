//
//  MaskBitset.swift
//  CallParser
//
//  Prototype bitset-based mask matcher. Built alongside the existing
//  shape-pattern dictionary so the two paths can be A/B benchmarked.
//
//  Bit layout for one position:
//    bits  0..25  = letters A..Z
//    bits 26..35  = digits 0..9
//    bit  36      = portable indicator '/'
//    bit  37      = stop indicator '.'
//

import Foundation

// MARK: - Symbol encoding

/// Maps a callsign character into a 0..<38 bit index used by ``MaskBitset``.
public enum CallSymbol {
  @usableFromInline static let letterBase: UInt8 = 0
  @usableFromInline static let digitBase: UInt8 = 26
  @usableFromInline static let portable: UInt8 = 36
  @usableFromInline static let stop: UInt8 = 37

  /// Bitset of every letter A..Z.
  public static let anyLetter: UInt64 = ((UInt64(1) << 26) - 1)
  /// Bitset of every digit 0..9.
  public static let anyDigit: UInt64 = ((UInt64(1) << 10) - 1) << 26
  /// Bitset of every letter or digit.
  public static let anyAlphanumeric: UInt64 = anyLetter | anyDigit
  /// Single-bit set for the portable `/` indicator.
  public static let portableBit: UInt64 = UInt64(1) << 36
  /// Single-bit set for the `.` stop indicator.
  public static let stopBit: UInt64 = UInt64(1) << 37

  /// Bit index for a callsign character, or `nil` if the character is not
  /// part of the supported alphabet. Lowercase letters fold to uppercase.
  @inlinable
  public static func bit(for character: Character) -> UInt8? {
    guard let ascii = character.asciiValue else { return nil }
    switch ascii {
    case 0x41...0x5A: return letterBase + (ascii - 0x41)   // A..Z
    case 0x61...0x7A: return letterBase + (ascii - 0x61)   // a..z folded
    case 0x30...0x39: return digitBase  + (ascii - 0x30)   // 0..9
    case 0x2F:        return portable                  // /
    case 0x2E:        return stop                      // .
    default:          return nil
    }
  }
}

// MARK: - MaskBitset

/// A callsign mask compiled into one `UInt64` bitset per character position.
///
/// Matching is a fixed number of `AND` operations — no string scanning, no
/// range expansion, no per-character class dispatch.
public struct MaskBitset: Sendable, Hashable {
  public let positions: [UInt64]
  /// Hoisted copy of `positions[0]` for fast bucket lookup. Zero for empty masks.
  public let firstCharSet: UInt64
  /// `true` if the final position is the portable `/` indicator.
  public let endsWithPortable: Bool

  /// Test whether a callsign (expressed as one single-bit value per
  /// character) matches this mask. Length must match exactly.
  @inlinable
  public func matches(_ callBits: [UInt64]) -> Bool {
    matches(callBits[...])
  }

  /// ArraySlice overload — lets callers reuse a single bit buffer across
  /// multiple length-varying lookups without re-encoding the input.
  @inlinable
  public func matches(_ callBits: ArraySlice<UInt64>) -> Bool {
    guard callBits.count == positions.count else { return false }
    var positionIndex = 0
    for callBit in callBits {
      if positions[positionIndex] & callBit == 0 { return false }
      positionIndex &+= 1
    }
    return true
  }

  /// Shape pattern derived from the compiled positions — `'@'` for a slot
  /// that accepts any letter, `'#'` for any digit, `'?'` for either, `'/'`
  /// for the portable indicator, `'.'` for the stop indicator. Mirrors the
  /// pattern format that ``CallStructure/buildPattern(candidate:)`` produces
  /// from a callsign string, so the two can be compared directly.
  public var shapePattern: String {
    var pattern = ""
    pattern.reserveCapacity(positions.count)
    for pos in positions {
      let hasLetter = (pos & CallSymbol.anyLetter) != 0
      let hasDigit  = (pos & CallSymbol.anyDigit)  != 0
      if pos == CallSymbol.portableBit { pattern.append("/"); continue }
      if pos == CallSymbol.stopBit { pattern.append("."); continue }
      if hasLetter && hasDigit {
        pattern.append("?")
      } else if hasLetter {
        pattern.append("@")
      } else if hasDigit {
        pattern.append("#")
      } else {
        pattern.append("*")
      }
    }
    return pattern
  }
}

extension MaskBitset {

  /// Compile a mask string from PrefixList.xml into a ``MaskBitset``.
  ///
  /// Supported syntax:
  /// - literal characters: `A`, `7`, etc.
  /// - meta-chars: `@` (any letter), `#` (any digit), `?` (any alphanumeric)
  /// - groups: `[ABC]`, `[A-G]`, `[#A-LRTYZ]`
  /// - indicators: `/` (portable), `.` (stop)
  ///
  /// Returns `nil` if the mask contains an unrecognised construct.
  public static func compile(_ mask: String) -> MaskBitset? {
    let trimmed = mask.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    var positions: [UInt64] = []
    var endsWithPortable = false
    let chars = Array(trimmed)
    var index = 0

    while index < chars.count {
      switch chars[index] {
      case "[":
        // Find matching ']' — slice indices share the parent's index space.
        guard let close = chars[(index + 1)...].firstIndex(of: "]") else { return nil }
        positions.append(groupBits(chars, start: index + 1, end: close))
        index = close + 1

      case "@": positions.append(CallSymbol.anyLetter);        index += 1
      case "#": positions.append(CallSymbol.anyDigit);         index += 1
      case "?": positions.append(CallSymbol.anyAlphanumeric);  index += 1
      case "/":
        positions.append(CallSymbol.portableBit)
        endsWithPortable = true
        index += 1
      case ".": positions.append(CallSymbol.stopBit);          index += 1
      default:  positions.append(literalBits(chars[index]));       index += 1
      }
    }

    return MaskBitset(
      positions: positions,
      firstCharSet: positions.first ?? 0,
      endsWithPortable: endsWithPortable
    )
  }

  private static func groupBits(_ characters: [Character], start: Int, end: Int) -> UInt64 {
    var bits: UInt64 = 0
    var previous: Character?
    var index = start
    while index < end {
      let character = characters[index]
      if character == "-", let prior = previous, index + 1 < end {
        bits |= rangeBits(from: prior, to: characters[index + 1])
        previous = characters[index + 1]
        index += 2
      } else {
        bits |= literalBits(character)
        previous = character
        index += 1
      }
    }
    return bits
  }

  /// Bitset for a single literal character (handles meta-chars inside groups).
  private static func literalBits(_ character: Character) -> UInt64 {
    switch character {
    case "@": return CallSymbol.anyLetter
    case "#": return CallSymbol.anyDigit
    case "?": return CallSymbol.anyAlphanumeric
    case "/": return CallSymbol.portableBit
    case ".": return CallSymbol.stopBit
    default:
      guard let bit = CallSymbol.bit(for: character) else { return 0 }
      return UInt64(1) << UInt64(bit)
    }
  }

  /// Bitset for a character range. Ports the quirky semantics in
  /// ``PrefixFileParser/expandRange`` so behaviour matches the legacy path:
  ///
  /// - alpha→alpha and digit→digit: standard inclusive range
  /// - digit→alpha (`[0-C]`): letters strictly before `C`
  /// - alpha→digit (`[W-3]`): letters from after `W` up to (but excluding) `Z`
  private static func rangeBits(from start: Character, to end: Character) -> UInt64 {
    let aDigit = start.isASCII && start.isNumber
    let aAlpha = start.isASCII && start.isLetter
    let bDigit = end.isASCII && end.isNumber
    let bAlpha = end.isASCII && end.isLetter

    if (aAlpha && bAlpha) || (aDigit && bDigit) {
      guard let aBit = CallSymbol.bit(for: start),
            let bBit = CallSymbol.bit(for: end) else { return 0 }
      let (lower, upper) = aBit <= bBit ? (aBit, bBit) : (bBit, aBit)
      let count = UInt64(upper - lower + 1)
      let mask = count >= 64 ? UInt64.max : ((UInt64(1) << count) - 1)
      return mask << UInt64(lower)
    }

    if aDigit && bAlpha {
      guard let scalar = end.asciiValue else { return 0 }
      let endIdx = Int(scalar) - 0x41   // index of end in A..Z
      guard endIdx > 0 else { return 0 }
      return (UInt64(1) << UInt64(endIdx)) - 1
    }

    if aAlpha && bDigit {
      guard let scalar = start.asciiValue else { return 0 }
      let startIdx = Int(scalar) - 0x41 + 1   // position after start
      let endIdx = 25
      guard startIdx < endIdx else { return 0 }
      let count = UInt64(endIdx - startIdx)
      return ((UInt64(1) << count) - 1) << UInt64(startIdx)
    }

    return 0
  }
}

// MARK: - BitsetMaskIndex

/// Mask index keyed by `(maskLength, firstCharBitIndex)`.
///
/// A mask whose first position accepts multiple characters (e.g. `[AKNW]L`)
/// gets registered under every matching first-character bucket, so each
/// lookup only tests masks that could possibly start with the call's first
/// character.
public struct BitsetMaskIndex: Sendable {
  public typealias Entry = (mask: MaskBitset, data: PrefixData)

  private var buckets: [Int: [Entry]] = [:]

  public init() {}

  public mutating func insert(_ mask: MaskBitset, data: PrefixData) {
    var bits = mask.firstCharSet
    while bits != 0 {
      let firstBit = bits.trailingZeroBitCount
      let key = (mask.positions.count << 8) | firstBit
      buckets[key, default: []].append((mask, data))
      bits &= bits &- 1   // clear lowest set bit
    }
  }

  /// Return every ``PrefixData`` whose mask accepts the given callsign bits.
  /// `callBits` must contain one single-bit value per character of the call.
  public func candidates(for callBits: [UInt64]) -> [PrefixData] {
    candidates(for: callBits[...])
  }

  /// ArraySlice overload. Lets callers encode a callsign into bits once and
  /// then probe at multiple lengths (e.g. for progressive shrinking) without
  /// reallocating the bit buffer.
  public func candidates(for callBits: ArraySlice<UInt64>) -> [PrefixData] {
    guard let first = callBits.first, first != 0 else { return [] }
    let key = (callBits.count << 8) | first.trailingZeroBitCount
    guard let bucket = buckets[key] else { return [] }
    var hits: [PrefixData] = []
    hits.reserveCapacity(4)
    for entry in bucket where entry.mask.matches(callBits) {
      hits.append(entry.data)
    }
    return hits
  }

  /// Resolves an incomplete portable prefix only when all compatible masks
  /// identify the same entity. Return an entity-level record when available.
  func unambiguousEntityCandidates(forPrefix bits: [UInt64]) -> [PrefixData] {
    guard let first = bits.first, first != 0 else { return [] }
    let firstBit = first.trailingZeroBitCount
    var candidates: [PrefixData] = []
    for (key, bucket) in buckets where key & 255 == firstBit && key >> 8 >= bits.count {
      for entry in bucket where zip(entry.mask.positions, bits).allSatisfy({ $0 & $1 != 0 }) {
        candidates.append(entry.data)
      }
    }
    let entities = Set(candidates.map(\.dxccEntity))
    guard entities.count == 1 else { return [] }
    return candidates
  }

  /// Total number of stored entries across all buckets. A single mask may
  /// be present under multiple first-character buckets.
  public var entryCount: Int { buckets.values.reduce(0) { $0 + $1.count } }

  /// Number of distinct `(length, firstChar)` buckets.
  public var bucketCount: Int { buckets.count }
}

// MARK: - Callsign → bit array

extension String {
  /// Convert a callsign string into per-position single-bit values for
  /// ``MaskBitset/matches(_:)``. Returns `nil` if the call contains any
  /// character outside the supported alphabet (A–Z, 0–9, `/`, `.`).
  public func toCallBits() -> [UInt64]? {
    var bits: [UInt64] = []
    bits.reserveCapacity(count)
    for character in self {
      guard let bit = CallSymbol.bit(for: character) else { return nil }
      bits.append(UInt64(1) << UInt64(bit))
    }
    return bits
  }
}
