//
//  CallParser_DemoTests.swift
//  CallParser DemoTests
//
//  Created by Peter Bourget on 7/29/21.
//  Copyright © 2021 Peter Bourget. All rights reserved.
//

import Testing
@testable import CallParser

@Suite("CallParser tests")
// The existing suite groups integration coverage for the public lookup API.
// swiftlint:disable:next type_body_length
struct CallParserDemoTests {

  let callLookup: CallLookup

  init() {
    callLookup = CallLookup(parsedData: PrefixFileParser.parse())
    // Keep the CallParser-only tests hermetic: `CallLookup.init` auto-loads any
    // cty.csv present in Application Support, which would otherwise change
    // results on machines that have downloaded BigCTY. Tests that exercise
    // BigCTY set `bigCTYData` explicitly.
    callLookup.bigCTYData = nil
  }

  @Test func callLookup_returnsExpectedHitCounts() async throws {
    // Add calls where mask ends with '.' ie: KG4AA and as compare KG4AAA.
    // Note: `OEM3SGU` and `OEM3SGU/3` are long-standing typos for `OE3SGU`
    // (Austria) and resolve to no hits under strict bitset matching, since
    // `OEM` is not a registered Austrian prefix shape.
    let testCallSigns = [
      "TX9", "TX4YKP/R", "/KH0PR", "W6OP/4", "OEM3SGU/3", "AM70URE/8", "5N31/OK3CLA",
      "BV100", "BY1PK/VE6LB", "VE6LB/BY1PK", "DC3RJ/P/W3", "RAEM", "AJ3M/BY1RX", "4D71/N0NM", "OEM3SGU"
    ]

    let testResult = [0, 7, 1, 1, 0, 1, 1, 0, 0, 1, 1, 0, 1, 1, 0]

    for (index, callSign) in testCallSigns.enumerated() {
      let result = await callLookup.lookupCall(callSign: callSign)
      let expected = testResult[index]
      print("Call: \(callSign) Expected: \(expected) :: Result: \(result.count)")
      #expect(expected == result.count, "Expected: \(expected) :: Result: \(result.count)")
    }
  }

  @Test func callLookup_doesNotCacheLocalResults() async throws {
    // Without a QRZ session every hit comes from the local parser. Only QRZ
    // results may be cached, so the cache must stay empty and a repeat lookup
    // must return the full local result again.
    let first = await callLookup.lookupCall(callSign: "TX4YKP/R")
    let second = await callLookup.lookupCall(callSign: "TX4YKP/R")
    _ = await callLookup.lookupCall(callSign: "W6OP")

    #expect(await callLookup.hitCache.count == 0)
    #expect(first.count == 7)
    #expect(second.count == first.count)
  }

  @Test(arguments: [
    ("IO93ob", 53.0625, -0.7917),
    ("FN31pr", 41.7292, -72.7083),
    ("CM97", 37.5, -121.0),
    ("cm97ax", 37.9792, -121.9583)
  ])
  func maidenhead_returnsGridCentre(grid: String, latitude: Double, longitude: Double) throws {
    let coordinates = try #require(Maidenhead.coordinates(for: grid))
    #expect(abs(coordinates.latitude - latitude) < 0.001)
    #expect(abs(coordinates.longitude - longitude) < 0.001)
  }

  @Test(arguments: ["", "CM9", "ZZ99", "CM9X", "C197"])
  func maidenhead_rejectsMalformedGrid(grid: String) {
    #expect(Maidenhead.coordinates(for: grid) == nil)
  }

  @Test func qrzLocation_usesGridWhenGeolocIsCoarse() {
    for geoloc in ["state", "dxcc", "none", "State"] {
      var record = ["lat": "31.0", "lon": "-99.9", "geoloc": geoloc, "grid": "EM12kp"]
      #expect(QRZSession.useGridSquareIfLocationIsCoarse(&record))
      #expect(record["lat"] != "31.0")
      #expect(record["lon"] != "-99.9")
    }
  }

  @Test func qrzLocation_usesGridWhenCoordinatesMissing() {
    var record = ["grid": "EM12kp"]
    #expect(QRZSession.useGridSquareIfLocationIsCoarse(&record))
    #expect(record["lat"] != nil && record["lon"] != nil)
  }

  @Test func qrzLocation_keepsPreciseOrUnusableLocation() {
    // A user-set / geocoded location beats a grid square.
    for geoloc in ["user", "geocode", "grid", "zip"] {
      var record = ["lat": "32.8", "lon": "-96.8", "geoloc": geoloc, "grid": "EM12kp"]
      #expect(!QRZSession.useGridSquareIfLocationIsCoarse(&record))
      #expect(record["lat"] == "32.8")
    }
    // Coarse location but no usable grid: leave it alone.
    var noGrid = ["lat": "31.0", "lon": "-99.9", "geoloc": "state"]
    #expect(!QRZSession.useGridSquareIfLocationIsCoarse(&noGrid))
    var badGrid = ["lat": "31.0", "lon": "-99.9", "geoloc": "state", "grid": "XX"]
    #expect(!QRZSession.useGridSquareIfLocationIsCoarse(&badGrid))
    #expect(badGrid["lat"] == "31.0")
  }

  @Test func callLookup_matchesGoodDataCheck() async throws {
    // Iterate every entry in `goodDataCheck` and assert independently per
    // iteration so failures are deterministic and surface the offending
    // call sign. Entries that legitimately produce no hits are listed in
    // `badDataCheck` and are not exercised here.
    for callSign in goodDataCheck.keys.sorted() {
      let expected = goodDataCheck[callSign]!
      let result = await callLookup.lookupCall(callSign: callSign)
      print("testing good calls \(callSign)")

      switch result.count {
      case 0:
        Issue.record("\(callSign): no hits returned; expected \(expected)")
      case 1:
        let hit = result[0]
        let actual: (Int, String) = hit.kind == .province
          ? (hit.dxcc_entity, hit.province)
          : (hit.dxcc_entity, hit.country)
        #expect(
          actual.0 == expected.0,
          "\(callSign) DXCC entity: expected \(expected), got \(actual)"
        )
        #expect(
          actual.1 == expected.1,
          "\(callSign) label: expected \(expected), got \(actual)"
        )
      default:
        let isMatchFound = result.contains { hit in
          let candidate: (Int, String) = hit.kind == .province
            ? (hit.dxcc_entity, hit.province)
            : (hit.dxcc_entity, hit.country)
          return candidate == expected
        }
        #expect(
          isMatchFound,
          "\(callSign): no hit matched expected \(expected) among \(result.count) hits"
        )
      }
    }
  }

  let goodDataCheck = ["AM70URE/8": (029, "Canary Is."),
                       "PU2Z": (108, "Call Area 2"),
                       "IG0NFQ": (248, "Lazio;Umbria"),
                       "IG0NFU": (225, "Sardinia"),
                       "W6OP": (291, "CA"),
                       "K6YK": (291, "CA"),
                       "TJ/W6OP": (406, "Cameroon"),
                       "W6OP/3B7": (004, "St. Brandon"),
                       "KL6OP": (006, "Alaska"),
                       "YA6AA": (003, "Afghanistan"),
                       "3Y2/W6OP": (024, "Bouvet I."),
                       "W6OP/VA6": (001, "Alberta"),
                       "VA6AY": (001, "Alberta"),
                       "CE7AA": (112, "Aisen;Los Lagos (Llanquihue, Isla Chiloe and Palena)"),
                       "3G0DA": (112, "Chile"),
                       "FK6DA": (512, "Chesterfield Is."),
                       "BA6V": (318, "Hu Bei"),
                       "5J7AA": (116, "Arauca;Boyaca;Casanare;Santander"),
                       "TX4YKP/R": (298, "Wallis & Futuna Is."),
                       "TX4YKP/B": (162, "New Caledonia"),
                       "TX4YKP": (509, "Marquesas I."),
                       "TX5YKP": (175, "French Polynesia"),
                       "TX6YKP": (036, "Clipperton I."),
                       "TX7YKP": (512, "Chesterfield Is."),
                       "TX8YKP": (508, "Austral I."),
                       "KG4AA": (105, "Guantanamo Bay"),
                       "KG4AAA": (291, "AL;FL;GA;KY;NC;SC;TN;VA"),
                       "BS4BAY/P": (506, "Scarborough Reef"),
                       "CT8AA": (149, "Azores"),
                       "BU7JP": (386, "Taiwan"),
                       "BU7JP/P": (386, "Kaohsiung"),
                       "VE0AAA": (001, "Canada"),
                       "VE3NEA": (001, "Ontario"),
                       "VK9O": (150, "External territories"),
                       "VK9OZ": (150, "External territories"),
                       "VK9OC": (038, "Cocos-Keeling Is."),
                       "VK0M/MB5KET": (153, "Macquarie I."),
                       "VK0H/MB5KET": (111, "Heard I."),
                       "WK0B": (291, "CO;IA;KS;MN;MO;ND;NE;SD"),
                       "VP2V/MB5KET": (065, "British Virgin Is."),
                       "VP2M/MB5KET": (096, "Montserrat"),
                       "VK9X/W6OP": (035, "Christmas Is."),
                       "VK9/W6OP": (035, "Christmas Is."),
                       "VK9/W6OA": (303, "Willis I."),
                       "VK9/W6OB": (150, "External territories"),
                       "VK9/W6OC": (038, "Cocos-Keeling Is."),
                       "VK9/W6OD": (147, "Lord Howe I."),
                       "VK9/W6OE": (171, "Mellish Reef"),
                       "VK9/W6OF": (189, "Norfolk I."),
                       "RA9BW": (015, "Chelyabinskaya oblast"),
                       "RA9BW/3": (054, "Central"),
                       "WP5QOV/P": (43, "Desecheo I."),
                       "F/HB9NBG/P": (227, "France")
                       // NJY8/QV3ZBY, QZ5U/IG0NFQ, Z42OIO -- see badDataCheck
  ]

  // MARK: - Parallel lookup tests

  @Test func lookupCallPairGrouped_returnsSpotterAndDxHits() async throws {
    let result = await callLookup.lookupCallPairGrouped(spotter: "W6OP", dx: "VA6AY")

    #expect(!result.spotter.isEmpty, "Spotter should have hits")
    #expect(!result.dx.isEmpty, "DX should have hits")
    #expect(result.spotter.first?.call == "W6OP")
    #expect(result.dx.first?.call == "VA6AY")
  }

  @Test func lookupBatch_returnsResultForEveryCallSign() async throws {
    let callSigns = ["W6OP", "VA6AY", "KG4AA", "CT8AA"]
    let results = await callLookup.lookupBatch(callSigns: callSigns)

    #expect(results.count == callSigns.count, "Should have results for all call signs")
    for call in callSigns {
      let hits = results[call]
      #expect(hits != nil, "Missing result for \(call)")
      #expect(hits?.isEmpty == false, "Result for \(call) should not be empty")
    }
  }

  // MARK: - BigCTY last-resort tests

  /// The whole-USA centroid stored in cty.csv (37.60 / -91.87) must never
  /// replace the parser's province-level California coordinates for K6YK.
  private func usEntityRecord() -> CTYRecord {
    CTYRecord(
      prefix: "K",
      country: "United States",
      dxcc: 291,
      continent: "NA",
      cqZone: 5,
      ituZone: 8,
      latitude: 37.60,
      longitude: -91.87,
      timeZone: 5.0
    )
  }

  @Test func bigCTYDoesNotClobberCallParserCoordinates() async throws {
    // BigCTY loaded with the coarse US entity centroid.
    callLookup.bigCTYData = BigCTYData(
      entities: ["K": usEntityRecord()],
      exactMatches: [:]
    )

    let result = await callLookup.lookupCall(callSign: "K6YK")
    let hit = try #require(result.first)

    #expect(hit.province == "CA")
    #expect(hit.latitude == "36.000", "K6YK must keep California coordinates, got \(hit.latitude)")
    #expect(hit.longitude == "-120.000", "K6YK must keep California coordinates, got \(hit.longitude)")
  }

  @Test func bigCTYPrefixMatchBuildsCoarseHit() throws {
    callLookup.bigCTYData = BigCTYData(
      entities: ["K": usEntityRecord()],
      exactMatches: [:]
    )

    // The prefix (country) resolver is the coarse last resort.
    let fallback = try #require(callLookup.resolveFromBigCTYPrefix(call: "K6YK"))
    #expect(fallback.dxcc_entity == 291)
    #expect(fallback.latitude == "37.6")
  }

  @Test func bigCTYExactMatchBeatsCallParser() async throws {
    // OR4TN resolves to Belgium by prefix, but an exact BigCTY entry pins it
    // to Antarctica — the exact match must win over the CallParser.
    let antarctica = CTYRecord(
      prefix: "CE9",
      country: "Antarctica",
      dxcc: 13,
      continent: "SA",
      cqZone: 13,
      ituZone: 74,
      latitude: -90.0,
      longitude: 0.0,
      timeZone: 0.0
    )
    let exact = CTYExactMatch(
      callSign: "OR4TN",
      entity: antarctica,
      cqZoneOverride: 38,
      ituZoneOverride: 67
    )
    callLookup.bigCTYData = BigCTYData(entities: [:], exactMatches: ["OR4TN": exact])

    let result = await callLookup.lookupCall(callSign: "OR4TN")
    let hit = try #require(result.first)
    #expect(hit.country == "Antarctica")
    #expect(hit.dxcc_entity == 13)
    #expect(hit.cq_zone == Set([38]))
    #expect(hit.itu_zone == Set([67]))
  }

  @Test func qrzResponseErrorDescription_preservesServerMessage() {
    let message = "Password incorrect\nA subscription is required to obtain the complete data."
    let error = QRZManagerError.qrzResponse(message)

    #expect(error.errorDescription == message)
  }

  @Test func parseCallSignData_preservesSessionKey() {
    let html = """
    <?xml version=\"1.0\" encoding=\"utf-8\" ?>
    <QRZDatabase version=\"1.34\" xmlns=\"http://xmldata.qrz.com\">
      <Callsign>
        <call>W6OP</call>
      </Callsign>
      <Session>
        <Key>abc123</Key>
      </Session>
    </QRZDatabase>
    """

    let dictionary = DataParser().parseCallSignData(html: html)

    #expect(dictionary["Key"] == "abc123")
  }

  let badDataCheck = [ "QZ5U/IG0NFQ": "valid prefix pattern but invalid prefix",
                       "NJY8/QV3ZBY": "invalid prefix pattern and invalid call",
                       "Z42OIO": "Unassigned prefix",
                       "LR9B/22QIR": "invalid prefix pattern and invalid call",
                       "6KDJ/UW5XMY": "invalid prefix pattern and invalid call"
  ]
}
