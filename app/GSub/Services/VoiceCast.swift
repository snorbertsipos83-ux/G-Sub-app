import Foundation

/// A szereplő neme a hangválasztáshoz.
enum SpeakerGender: String, Codable, CaseIterable {
    case male = "m", female = "f"
}

/// Melyik szereplő melyik hangon szólal meg.
/// 1. Ha van a szereplő nevével egyező hang (pl. „Jason”), mindig az.
/// 2. Egyébként a neme szerint a „többi férfi” vagy „többi női” hang.
/// 3. Ha a nemét nem tudjuk, az alap hang. Így egy szereplőnek mindig egyetlen hangja van.
enum VoiceCast {
    static func key(_ speaker: String) -> String {
        speaker.replacingOccurrences(of: ":", with: "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    private static func firstWord(_ s: String) -> String {
        String(s.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).first ?? "")
    }

    /// A szereplő nevével egyező hang (a hang nevének első szava = a szereplő nevének első szava).
    static func namedVoice(for name: String, in voices: [VoiceInfo]) -> VoiceInfo? {
        let first = firstWord(name)
        guard first.count >= 2 else { return nil }
        return voices.first { $0.name.lowercased() == name } ?? voices.first { firstWord($0.name) == first }
    }

    /// A név alapján becsült nem (ismert keresztnevek és a GTA-szereplők).
    static func guess(_ name: String) -> SpeakerGender? {
        let first = firstWord(name)
        if maleNames.contains(first) { return .male }
        if femaleNames.contains(first) { return .female }
        return nil
    }

    static func gender(of name: String, overrides: [String: String]) -> SpeakerGender? {
        if let raw = overrides[name], let g = SpeakerGender(rawValue: raw) { return g }
        return guess(name)
    }

    /// Magyar stílusszavak angol megfelelői (az ElevenLabs-hangok címkéi angolok).
    static let styleWords: [String: String] = ["mély": "deep", "mely": "deep", "rekedt": "raspy gravelly husky", "reszelős": "raspy gravelly", "idős": "old elderly mature", "öreg": "old elderly", "fiatal": "young youthful", "középkorú": "middle aged middle-aged", "nyugodt": "calm relaxed", "laza": "casual laid-back relaxed", "erős": "strong powerful", "kemény": "tough strong gruff", "durva": "rough gruff", "lágy": "soft gentle", "kedves": "friendly warm", "meleg": "warm", "magas": "high", "vidám": "cheerful upbeat happy", "komoly": "serious", "mesélő": "narrat storyteller", "suttogó": "whisper", "brit": "british", "amerikai": "american", "déli": "southern", "energikus": "energetic", "sötét": "dark", "fenyegető": "menacing villain dark", "gonosz": "villain evil menacing", "magabiztos": "confident", "nyers": "raw gritty", "határozott": "assertive confident", "szexi": "seductive sultry", "rekedtes": "husky raspy", "dörmögő": "gruff deep", "gyors": "fast", "lassú": "slow", "izgatott": "excited", "szomorú": "sad", "bölcs": "wise", "hivatalos": "professional formal", "rendőr": "authoritative", "zsaru": "authoritative", "gengszter": "gritty tough street", "utcai": "street urban", "lezser": "casual", "szarkasztikus": "sarcastic", "ideges": "nervous anxious", "barátságos": "friendly", "érett": "mature", "mesterkélt": "theatrical"]

    /// Hang választása a megadott nem és stílus alapján. A már kiosztott és a más szereplő nevét viselő hangokat kerüli.
    static func pick(gender: SpeakerGender?, style: String, voices: [VoiceInfo], avoid: Set<String>, otherNames: [String]) -> VoiceInfo? {
        var words: [String] = []
        for raw in style.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
            let w = String(raw)
            words.append(w)
            if let en = styleWords[w] { words.append(contentsOf: en.split(separator: " ").map(String.init)) }
        }
        let others = Set(otherNames.map { firstWord($0) })
        let wanted = gender.map { $0 == .male ? "male" : "female" }
        var best: (VoiceInfo, Int)?
        for v in voices {
            if others.contains(firstWord(v.name)) { continue }
            let text = (v.name + " " + (v.traits ?? "")).lowercased()
            var score = 0
            if let wanted {
                if let g = v.gender { score += g == wanted ? 20 : -100 }
            }
            for w in words where w.count >= 3 && text.contains(w) { score += 5 }
            if avoid.contains(v.id) { score -= 8 }
            if best == nil || score > best!.1 { best = (v, score) }
        }
        guard let best, best.1 > -50 else { return nil }
        return best.0
    }

    /// Semleges hang az ismeretlen szereplőknek: nem jelölt vagy "neutral" nemű, ha van ilyen.
    static func neutral(in voices: [VoiceInfo], otherNames: [String]) -> VoiceInfo? {
        let others = Set(otherNames.map { firstWord($0) })
        let free = voices.filter { !others.contains(firstWord($0.name)) }
        return free.first { $0.gender == "neutral" || $0.gender == "non-binary" } ?? free.first { $0.gender == nil } ?? free.first
    }

    static let maleNames: Set<String> = ["aaron", "adam", "alan", "albert", "alejandro", "andre", "andrew", "andy", "anthony", "antonio", "arthur", "austin", "ben", "benjamin", "bill", "billy", "bob", "bobby", "boobie", "boss", "brian", "brother", "bruce", "bryan", "bubba", "cal", "carl", "carlos", "charles", "charlie", "chris", "christian", "christopher", "dad", "dan", "daniel", "danny", "darnell", "dave", "david", "dennis", "deshawn", "diego", "don", "donald", "doug", "douglas", "dre", "dre'quan", "dutch", "dylan", "ed", "eddie", "eduardo", "edward", "elijah", "eric", "ethan", "eugene", "father", "fernando", "frank", "franklin", "gabriel", "george", "gerald", "greg", "gregory", "guy", "harold", "hector", "henry", "hosea", "jack", "jamal", "james", "jason", "javier", "jay", "jeff", "jeffrey", "jeremy", "jerry", "jesse", "jim", "jimmy", "joe", "john", "johnny", "jordan", "jorge", "jose", "joseph", "josh", "joshua", "josiah", "juan", "keith", "ken", "kenneth", "kevin", "kieran", "king", "kyle", "lamar", "larry", "lawrence", "lenny", "leon", "leopold", "logan", "lord", "louis", "luis", "malik", "man", "manuel", "marco", "marcus", "mario", "mark", "matt", "matthew", "micah", "michael", "miguel", "mike", "nate", "nathan", "noah", "orville", "oscar", "pablo", "pat", "patrick", "paul", "pearson", "pete", "peter", "phil", "philip", "quan", "rafael", "ralph", "randy", "raul", "ray", "raymond", "ricardo", "rich", "richard", "rick", "robert", "roberto", "roger", "ron", "ronald", "roy", "russell", "sam", "samuel", "scott", "sean", "sergio", "sheriff", "simon", "stephen", "steve", "steven", "strauss", "swanson", "terrell", "terry", "thomas", "tim", "timothy", "tom", "tommy", "tony", "trevor", "tyler", "tyrone", "uncle", "victor", "vincent", "walter", "wayne", "will", "william", "willie", "zach", "zachary"]
    static let femaleNames: Set<String> = ["aaliyah", "abigail", "alexis", "alice", "ally", "amanda", "amber", "amy", "ana", "andrea", "angela", "ann", "anna", "annabelle", "ashley", "ava", "barbara", "betty", "beverly", "brenda", "brittany", "camila", "carmen", "carol", "carolyn", "catherine", "charlotte", "cheryl", "chloe", "christina", "christine", "claudia", "cynthia", "daniela", "danielle", "deborah", "debra", "denise", "destiny", "diana", "diane", "donna", "doris", "dorothy", "elena", "elizabeth", "ella", "emily", "emma", "evelyn", "frances", "gabriela", "girl", "gloria", "grace", "grimshaw", "hannah", "heather", "helen", "isabel", "isabella", "jacqueline", "janet", "janice", "jasmine", "jean", "jen", "jennifer", "jessica", "joan", "joyce", "judith", "judy", "julia", "julie", "karen", "kate", "katherine", "kathleen", "kathryn", "kayla", "keisha", "kelly", "kim", "kimberly", "lady", "latoya", "laura", "lauren", "linda", "lisa", "liz", "lola", "lori", "lucia", "lucy", "luna", "madam", "madison", "mama", "margaret", "maria", "marie", "marilyn", "martha", "mary", "mary-beth", "megan", "melissa", "mia", "michelle", "miss", "molly", "mom", "monica", "mother", "mrs", "ms", "nancy", "natalie", "nicole", "olivia", "pamela", "patricia", "paula", "queen", "rachel", "rebecca", "rosa", "rose", "ruth", "sadie", "samantha", "sandra", "sara", "sarah", "sharon", "shirley", "sister", "sofia", "sophia", "sophie", "stephanie", "susan", "tanya", "tasha", "teresa", "theresa", "tilly", "tracey", "valentina", "veronica", "victoria", "virginia", "woman", "zoe"]
}
