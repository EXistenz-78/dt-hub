import Foundation
import Testing

@testable import BatchPlus

/// The LoRAs and the scheduler each pass can have of its own.
@MainActor
@Suite("Batch plus pass choices")
struct PassChoicesTests {
  let suite = "bp-choices-\(UUID().uuidString)"

  func state() -> BatchPlusState {
    BatchPlusState(store: BatchPlusStore(defaults: UserDefaults(suiteName: suite)!))
  }

  /// A context of the app; `old` leaves out what an older app does not send.
  func context(family: String? = "krea_2", old: Bool = false, customServer: Bool = true, sampler: Int = 5) -> Data {
    var object: [String: Any] = [
      "type": "context", "tempFolder": "/t", "model": "m.ckpt",
      "parameters": [
        "width": 832, "height": 1216, "steps": 8, "guidanceScale": 1.5, "seed": 99, "sampler": sampler, "scheduler": 1,
        "resolutionDependentShift": false, "shift": 3,
        "loras": [["file": "x.ckpt", "weight": 0.4, "mode": 0, "trigger": ""]],
      ] as [String: Any],
    ]
    if let family { object["family"] = family }
    if !old {
      object["schedulerField"] = true
      object["customServer"] = customServer
      object["loraCatalog"] = [
        ["file": "b.ckpt", "name": "Beta", "family": "krea_2", "trigger": "", "weight": 0.5],
        ["file": "a.ckpt", "name": "Alpha", "family": "krea_2", "trigger": "alpha style", "weight": 0.8],
        ["file": "x.ckpt", "name": "Tab", "family": "krea_2", "trigger": "tab word", "weight": 1],
        ["file": "u.ckpt", "name": "Unknown", "trigger": "", "weight": 1],
        ["file": "z.ckpt", "name": "Zed", "family": "z_image", "trigger": "", "weight": 1],
      ]
    }
    return try! JSONSerialization.data(withJSONObject: object)
  }

  func ready() -> BatchPlusState {
    let s = state()
    s.apply(context: context())
    return s
  }

  func steps(_ s: BatchPlusState) -> [[String: Any]] { s.pipeline(italian: false)?["steps"] as? [[String: Any]] ?? [] }
  func loras(_ step: [String: Any]) -> [[String: Any]] { step["loras"] as? [[String: Any]] ?? [] }
  func scheduler(_ step: [String: Any]) -> Int? { (step["fields"] as? [String: Any])?["scheduler"] as? Int }

  @Test func theLoRAsOfferedAreThoseOfTheFamilyThenTheUnknownOnes() {
    let s = ready()
    #expect(s.availableLoRAs.map(\.file) == ["a.ckpt", "b.ckpt", "x.ckpt", "u.ckpt"])
    s.apply(context: context(family: "ming_image"))
    #expect(s.availableLoRAs.map(\.file) == ["z.ckpt", "u.ckpt"], "Ming-Image runs the Z-Image LoRAs")
    s.apply(context: context(family: nil))
    #expect(s.availableLoRAs.count == 5)
  }

  @Test func eachPassSendsItsOwnLoRAsWithTheirTrigger() {
    let s = ready()
    s.addLoRA("a.ckpt", toPass: 1)
    s.addLoRA("a.ckpt", toPass: 3)
    s.addLoRA("b.ckpt", toPass: 3)
    s.addLoRA("b.ckpt", toPass: 3)
    let sent = steps(s)
    #expect(sent.count == 3)
    #expect(loras(sent[0]).map { $0["file"] as? String } == ["a.ckpt"])
    #expect(loras(sent[0]).first?["weight"] as? Double == 0.8)
    #expect(loras(sent[0]).first?["trigger"] as? String == "alpha style")
    #expect(sent[1]["loras"] == nil)
    #expect(loras(sent[2]).map { $0["file"] as? String } == ["a.ckpt", "b.ckpt"])
    #expect(sent[2]["title"] as? String == "a 0.8 · b 0.5")
    s.session.remove(file: "a.ckpt", fromPass: 3)
    #expect(loras(steps(s)[2]).map { $0["file"] as? String } == ["b.ckpt"])
  }

  @Test func aChosenLoRAWinsOverTheIncrementOfTheSameFile() throws {
    let s = ready()
    s.session.increments["lora:x.ckpt"] = "0.1"
    s.session.add(PassLoRA(file: "x.ckpt", weight: 0.9), toPass: 2)
    let sent = steps(s)
    #expect(loras(sent[1]).count == 1)
    #expect(loras(sent[1]).first?["weight"] as? Double == 0.9)
    #expect(loras(sent[1]).first?["trigger"] as? String == "tab word")
    #expect(sent[1]["title"] as? String == "x 0.9")
    #expect(loras(sent[0]).first?["weight"] as? Double == 0.4)
    let base = try #require(s.base)
    #expect(BatchPlusBuilder.preview(s.resolved.batch, from: base)[1]["lora:x.ckpt"] == 0.9)
    #expect(BatchPlusBuilder.chosenLoRAs(s.resolved.batch, notIn: ["lora:x.ckpt"], pass: 1).isEmpty)
  }

  @Test func schedulersFollowTheirOrderThenTheTabs() {
    let s = ready()
    s.session.schedulers = [4, 0]
    let sent = steps(s)
    #expect(sent.map { scheduler($0) } == [4, 0, 1])
    #expect(sent[0]["title"] as? String == "Scheduler Karras")
    #expect(sent[1]["title"] as? String == "Scheduler Own")
  }

  @Test func aSeriesOfOnlyLoRAsOrOnlySchedulersCanGo() {
    let s = ready()
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    s.addLoRA("a.ckpt", toPass: 2)
    #expect(s.blocker(italian: false) == nil)
    #expect(s.pipeline(italian: false)?["name"] as? String == "Batch plus · LoRA")
    s.session.passLoras = []
    s.session.schedulers = [2]
    #expect(s.blocker(italian: false) == nil)
    #expect(s.pipeline(italian: false)?["name"] as? String == "Batch plus · Scheduler")
  }

  @Test func choicesBeyondThePassesStayButAreNotSent() {
    let s = ready()
    s.session.count = 4
    s.addLoRA("a.ckpt", toPass: 4)
    s.session.schedulers = [1, 2, 3, 4]
    s.session.count = 3
    #expect(s.session.schedulers == [1, 2, 3])
    s.session.schedulers = []
    #expect(s.session.passLoras.count == 4)
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    s.session.count = 4
    #expect(loras(steps(s)[3]).count == 1)
  }

  @Test func aLoRAOfAnotherFamilyIsKeptButNotSent() {
    let s = ready()
    s.addLoRA("a.ckpt", toPass: 1)
    s.apply(context: context(family: "z_image"))
    #expect(!s.isAvailable("a.ckpt"))
    #expect(s.session.passLoras.first?.map(\.file) == ["a.ckpt"])
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    s.apply(context: context())
    #expect(s.isAvailable("a.ckpt"))
    #expect(loras(steps(s)[0]).count == 1)
  }

  @Test func anOldAppOffersNothingAndSendsNothing() {
    let s = ready()
    s.addLoRA("a.ckpt", toPass: 1)
    s.session.schedulers = [4]
    s.session.increments["steps"] = "1"
    s.apply(context: context(old: true))
    #expect(!s.schedulerSupported && !s.hasLoRACatalog && s.availableLoRAs.isEmpty)
    #expect(steps(s).allSatisfy { scheduler($0) == nil && $0["loras"] == nil })
    #expect(s.pipeline(italian: false)?["name"] as? String == "Batch plus · Steps")
  }

  @Test func anOldOrBrokenStateStillLoads() throws {
    let old = Data(#"{"mode":"parameters","increments":{"steps":"2"},"count":5,"samplers":[1]}"#.utf8)
    let read = try JSONDecoder().decode(BatchPlusSession.self, from: old)
    #expect(read.schedulers.isEmpty && read.passLoras.isEmpty && read.count == 5 && read.samplers == [1])
    let broken = Data(#"{"count":4,"increments":{"steps":"2"},"passLoras":"x","schedulers":{"a":1}}"#.utf8)
    let kept = try JSONDecoder().decode(BatchPlusSession.self, from: broken)
    #expect(kept.count == 4 && kept.increments["steps"] == "2" && kept.passLoras.isEmpty && kept.schedulers.isEmpty)
  }

  @Test func theWarningNamesTheIgnoredSchedulers() {
    let s = ready()
    s.session.schedulers = [4, 2]
    s.session.samplers = [5, 7]
    #expect(!s.ignoredSchedulerPasses.server && s.ignoredSchedulerPasses.substep == [2])
    s.apply(context: context(customServer: false))
    #expect(s.ignoredSchedulerPasses.server)
    s.session.schedulers = [0, 0]
    #expect(!s.ignoredSchedulerPasses.server && s.ignoredSchedulerPasses.substep.isEmpty, "the sampler's own is never ignored")
  }

  @Test func aWeightStaysWithinTheLimits() {
    let s = ready()
    s.addLoRA("a.ckpt", toPass: 1)
    s.setWeight(12, of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == 9)
    s.setWeight(-0.25, of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == -0.25)
    s.setWeight(.nan, of: "a.ckpt", pass: 1)
    s.setWeight(1, of: "a.ckpt", pass: 9)
    #expect(s.session.passLoras == [[PassLoRA(file: "a.ckpt", weight: -0.25)]])
  }

  @Test func theUsersLimitsHold() {
    let s = state()
    s.apply(
      context: Data(
        #"{"type":"context","tempFolder":"/t","schedulerField":true,"loraCatalog":[{"file":"a.ckpt","name":"A","weight":1,"minWeight":0.5,"maxWeight":1.2}]}"#.utf8))
    s.addLoRA("a.ckpt", toPass: 1)
    s.setWeight(3, of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == 1.2)
    s.setWeight(0, of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == 0.5)
  }

  /// The field writes at every key, so that "Send" takes what is on screen without a Return first.
  @Test func whatIsTypedInTheWeightFieldIsWhatGoes() {
    let s = ready()
    s.addLoRA("a.ckpt", toPass: 1)
    s.typeWeight("0,6", of: "a.ckpt", pass: 1)
    #expect(loras(steps(s)[0]).first?["weight"] as? Double == 0.6)
    for unfinished in ["", "-", "x", "inf"] { s.typeWeight(unfinished, of: "a.ckpt", pass: 1) }
    #expect(s.session.passLoras[0][0].weight == 0.6)
    s.typeWeight("\u{2212}0.5", of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == -0.5)
    s.typeWeight("12", of: "a.ckpt", pass: 1)
    #expect(s.session.passLoras[0][0].weight == 9)
    #expect(BatchPlusState.weightText(0.8) == "0.8" && BatchPlusState.weightText(4) == "4")
  }

  @Test func oneBrokenChoiceDoesNotTakeTheOthersAway() throws {
    let data = Data(
      #"{"count":4,"passLoras":[[{"file":"a","weight":0.5}],[{"file":"b"},{"file":"c","weight":1}],"x",[{"file":"d","weight":1}]],"schedulers":[1,99,"x",4,-1]}"#.utf8)
    let read = try JSONDecoder().decode(BatchPlusSession.self, from: data)
    #expect(
      read.passLoras == [
        [PassLoRA(file: "a", weight: 0.5)], [PassLoRA(file: "c", weight: 1)], [], [PassLoRA(file: "d", weight: 1)],
      ])
    #expect(read.schedulers == [1, 4])
  }

  /// The tab asks for the list at every redraw: a large catalog must not be sorted each time.
  @Test func aLargeCatalogIsNotSortedAtEveryQuestion() {
    let s = state()
    let catalog = (0..<2000).map { ["file": "l\($0).ckpt", "name": "LoRA \(($0 * 7919) % 2000)", "weight": 1] as [String: Any] }
    s.apply(context: try! JSONSerialization.data(withJSONObject: ["type": "context", "tempFolder": "/t", "loraCatalog": catalog]))
    #expect(s.availableLoRAs.count == 2000)
    let time = ContinuousClock().measure {
      for k in 0..<300 { #expect(s.isAvailable("l\(k).ckpt")) }
    }
    #expect(time < .milliseconds(200))
  }

  // MARK: All the passes

  func weights(_ s: BatchPlusState, _ file: String) -> [Double?] {
    steps(s).map { loras($0).first { $0["file"] as? String == file }?["weight"] as? Double }
  }

  @Test func aLoRAForAllThePassesGoesToEachWithItsTrigger() {
    let s = ready()
    s.addLoRAToAll("a.ckpt")
    s.addLoRAToAll("a.ckpt")
    s.addLoRAToAll("b.ckpt")
    s.session.increments["steps"] = "1"
    #expect(s.session.allLoras.map(\.file) == ["a.ckpt", "b.ckpt"])
    #expect(weights(s, "a.ckpt") == [0.8, 0.8, 0.8] && weights(s, "b.ckpt") == [0.5, 0.5, 0.5])
    #expect(steps(s).allSatisfy { loras($0).first?["trigger"] as? String == "alpha style" })
    s.session.removeFromAll(file: "a.ckpt")
    #expect(weights(s, "a.ckpt") == [nil, nil, nil])
  }

  @Test func itsIncrementMakesTheWeightGrowWithinTheLimits() {
    let s = ready()
    s.addLoRAToAll("a.ckpt")
    s.setIncrement("0,2", ofAll: "a.ckpt")
    #expect(s.blocker(italian: false) == nil, "an increment alone is a reason to send")
    #expect(weights(s, "a.ckpt") == [0.8, 1.0, 1.2])
    #expect(steps(s).map { $0["title"] as? String } == ["a 0.8", "a 1", "a 1.2"])
    #expect(s.pipeline(italian: false)?["name"] as? String == "Batch plus · LoRA")
    s.typeAllWeight("8.9", of: "a.ckpt")
    #expect(weights(s, "a.ckpt") == [8.9, 9, 9])
    s.setIncrement("-0.5", ofAll: "a.ckpt")
    #expect(weights(s, "a.ckpt") == [8.9, 8.4, 7.9])
  }

  @Test func withoutAnIncrementItAloneDoesNotMakeASeriesAndAWrongOneStopsIt() {
    let s = ready()
    s.addLoRAToAll("a.ckpt")
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    s.setIncrement("0", ofAll: "a.ckpt")
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    s.setIncrement("abc", ofAll: "a.ckpt")
    #expect(s.blocker(italian: false) == L.text(.invalidIncrement, italian: false))
    #expect(s.resolved.invalid == ["all:a.ckpt"])
  }

  @Test func theChoiceOfAPassWinsOverTheOneForAll() {
    let s = ready()
    s.addLoRAToAll("x.ckpt")
    s.setIncrement("0.1", ofAll: "x.ckpt")
    s.session.increments["lora:x.ckpt"] = "1"
    s.session.add(PassLoRA(file: "x.ckpt", weight: 0.2), toPass: 2)
    #expect(weights(s, "x.ckpt") == [1, 0.2, 1.2], "the tab's increment gives way to the choice for all")
    #expect(steps(s).allSatisfy { loras($0).count == 1 })
    #expect(steps(s).map { $0["title"] as? String } == ["x 1", "x 0.2", "x 1.2"])
  }

  @Test func theLoRAsForAllFollowTheModelAndAreSaved() throws {
    let s = ready()
    s.addLoRAToAll("a.ckpt")
    s.setIncrement("0.1", ofAll: "a.ckpt")
    s.apply(context: context(family: "z_image"))
    #expect(s.blocker(italian: false) == L.text(.noIncrements, italian: false))
    #expect(state().session.allLoras == [AllPassLoRA(file: "a.ckpt", weight: 0.8, increment: "0.1")])
    let broken = Data(#"{"allLoras":[{"file":"a"},{"file":"b","weight":1}]}"#.utf8)
    #expect(try JSONDecoder().decode(BatchPlusSession.self, from: broken).allLoras == [AllPassLoRA(file: "b", weight: 1)])
  }

  @Test func theChoicesSurviveAStoreRoundTrip() {
    let s = ready()
    s.addLoRA("b.ckpt", toPass: 2)
    s.session.schedulers = [7]
    let again = state()
    #expect(again.session.schedulers == [7])
    #expect(again.session.passLoras == [[], [PassLoRA(file: "b.ckpt", weight: 0.5)]])
  }
}
