import Testing
@testable import CallParser

@Suite("Prefix matching regressions")
struct PrefixMatchingRegressionTests {
    let lookup: CallLookup

    init() {
        lookup = CallLookup(parsedData: PrefixFileParser.parse(), useCallParserOnly: true)
        lookup.bigCTYData = nil
    }

    @Test(arguments: [
        ("UA0LQE", 15), ("RA0ACM", 15), ("VP2MAA", 96), ("VP2EAA", 12),
        ("VP2VI", 65), ("4U1UN", 289), ("RA2F", 126), ("KG4AA", 105),
        ("KG4AAA", 291), ("W6OP", 291), ("KH6LC", 110), ("KL7AA", 6)
    ])
    func singleCountry(call: String, dxcc: Int) async {
        let entities = Set(await lookup.lookupCall(callSign: call).map(\.dxcc_entity))
        #expect(entities == [dxcc], "\(call)")
    }

    @Test(arguments: [
        ("GB7Z", 223), ("GB2GP", 223), ("GB0YAM", 223),
        ("EG0BIN", 281), ("AN0AT", 281), ("9M4DXX", 299),
        ("RI1ANH", 13), ("RI1ANT", 13), ("VP6ZXG", 172), ("HK0A", 216),
        ("IG0NFU", 248), ("IG0ZZZ", 248), ("DT8A", 241)
    ])
    func sharedPrefixFirstHit(call: String, dxcc: Int) async {
        let hits = await lookup.lookupCall(callSign: call)
        #expect(hits.first?.dxcc_entity == dxcc, "\(call): \(hits.map(\.dxcc_entity))")
    }

    @Test func sharedPrefixesKeepAllEntities() async {
        let spain = Set(await lookup.lookupCall(callSign: "EG0BIN").map(\.dxcc_entity))
        let italy = Set(await lookup.lookupCall(callSign: "IG0NFU").map(\.dxcc_entity))
        #expect(spain == [281, 29, 32])
        #expect(italy == [248, 225])
    }

    @Test(arguments: [("U5AA", 288), ("U5EB", 288),
                      ("RY1A/8", 15), ("RW3BO/7", 54), ("W6OP/4", 291),
                      ("B4/BD7MDK", 318), ("YH6/G4KHG/M", 327), ("B5/BA4WL", 318),
                      ("YH6/G4KHG", 327), ("YB6/G4KHG/M", 327),
                      ("YH6/G4KHG/P", 327), ("G4KHG/M", 223)])
    func otherForms(call: String, dxcc: Int) async {
        let hits = await lookup.lookupCall(callSign: call)
        #expect(hits.first?.dxcc_entity == dxcc, "\(call): \(hits.map(\.dxcc_entity))")
    }
}
