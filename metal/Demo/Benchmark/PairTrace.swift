import Foundation

// Optional two-sample look-ahead for the already specialized trace. No
// external shader content is needed here. Caller must supply a real SHA256
// digest function; nil always means fall back to the single-step shader.
enum PairTrace {
    static let input = "e20b04019dfdeea8ef35ecf86679c049da5c9bc3c59077be47df567bc40b17b5"
    static let output = "5933d5137238ab2951c8f6607324146599870ca0fe6834c4d551b7540fed68ff"
    static func source(_ text: String, digest: (Data) -> String) -> String? {
        guard digest(Data(text.utf8)) == input else { return nil }
        var cursor = text.startIndex
        var positions = [String.Index]()
        for mark in ["  for(int i=0;i<1024;++i){", "    if(t>=bounds.y",
                     "    float ds=", "    float3 p=", "    float d=", "    float skirt=",
                     "    if(d< -skirt", "){", "    if(d<.39", "    t+=ds;",
                     "  T*=smoothstep("] {
            guard let range = text.range(of:mark, range:cursor..<text.endIndex) else { return nil }
            positions.append(range.lowerBound)
            cursor = range.upperBound
        }
        func piece(_ i: Int) -> String {
            var section = text[positions[i]..<positions[i+1]]
            while section.last?.isWhitespace == true { section.removeLast() }
            return String(section)
        }
        func next(_ x: String, _ t: String) -> String {
            var result = x
            for token in ["ds", "p", "d", "t"] {
                let pat = #"\b"# + token + #"\b"#
                result = result.replacingOccurrences(of:pat, with:token == "t" ? t : token+"B",
                                                     options:.regularExpression)
            }
            return result
        }
        let accept = "    if(!(" + String(piece(6).dropFirst(7)) + ")){\n" + piece(8) + "\n    }"
        let lines = [
            piece(5), piece(0).replacingOccurrences(of:"++i", with:"i+=2"),
            piece(1), piece(2), "    float nextT=t+ds;",
            "    float probeT=nextT<bounds.y?nextT:t;", next(piece(2),"probeT"),
            piece(3), next(piece(3),"probeT"), piece(4), next(piece(4),"probeT"),
            accept, next(piece(1),"nextT"), next(accept,"nextT"),
            "    t=nextT+dsB;", "  }\n"
        ]
        var result = text
        result.replaceSubrange(positions[0]..<positions[10], with:lines.joined(separator:"\n"))
        guard digest(Data(result.utf8)) == output else { return nil }
        return result
    }
}
