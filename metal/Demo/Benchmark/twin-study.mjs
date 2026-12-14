// Study only: keep the original and single-range deck paths independently
// selectable; use a matching fragment only for the paired interval layout.
export function attachTwins(once) {
  once('    let deckTiles: MTLComputePipelineState?',
`    let deckTiles: MTLComputePipelineState?
    let twinTrace: MTLRenderPipelineState?`);
  once('               let extra = try? device.makeLibrary(source:enlarged,options:options),',
`               let program = TwinDeck.choose(enlarged),
               let extra = try? device.makeLibrary(source:program,options:options),`);
  once(`                deckTiles = pipeline
            } else { deckTiles = nil }
        } else { otherFlight = nil; deckTiles = nil }`,
`                deckTiles = pipeline
                twinTrace = Probe.twins ? try Self.render(extra,"traceFrame") : nil
            } else { deckTiles = nil; twinTrace = nil }
        } else { otherFlight = nil; deckTiles = nil; twinTrace = nil }`);
  once('        let pipeline = base ? programs.envelope?.trace : programs.otherFlight',
`        let kind = args[Slot.kind.rawValue].x
        let twin = Probe.twins && (kind == 5 || kind == 7)
        let pipeline = twin ? programs.twinTrace : (base ? programs.envelope?.trace : programs.otherFlight)`);
  once('    static let decks = CommandLine.arguments.last == "decks"',
`    static let twins = CommandLine.arguments.last == "twins"
    static let decks = twins || CommandLine.arguments.last == "decks"`);
  once('"mode":decks ? "decks"','"mode":decks ? (twins ? "twins" : "decks")');
  once('"program":decks ? DeckRanges.output','"program":decks ? (twins ? TwinDeck.output : DeckRanges.output)');
  once('(r.programs.deckTiles != nil) == decks else', '(r.programs.deckTiles != nil) == decks, (r.programs.twinTrace != nil) == twins else');
  once('["base","front","decks"]','["base","front","decks","twins"]');
  once('audit|timing base|front|decks','audit|timing base|front|decks|twins');
  once('        if let ready { object["ready"] = ready }',`
        let executable = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
        let manifest = executable.deletingLastPathComponent().appendingPathComponent("SHA256SUMS")
        object["executable"] = digest(try Data(contentsOf:executable,options:.mappedIfSafe))
        object["manifest"] = digest(try Data(contentsOf:manifest))
        if let ready { object["ready"] = ready }`);
  // Report the path actually encoded, not just whether it was eligible.
  once('    var usedEnvelope = false','    var usedEnvelope = false\n    var usedTwin = false');
  once('        let render = try encoder(command,target)\n        render.label = "Trace + construction"',
       '        usedTwin = twin && ranges != nil\n        let render = try encoder(command,target)\n        render.label = "Trace + construction"');
  once('                var row = truth[i]', '                var row = truth[i]\n                row["twin"] = r.usedTwin');
  once('records.append(["submit":submit-from,',
       'records.append(["twin":renderer.resources?.usedTwin == true,"submit":submit-from,');
}
