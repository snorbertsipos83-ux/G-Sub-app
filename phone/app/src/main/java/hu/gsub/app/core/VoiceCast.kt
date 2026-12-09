package hu.gsub.app.core

import kotlinx.serialization.Serializable

/** Egy játék szereplőlistája: a szereplők, a kézzel megadott nemük és a választott hangjuk. */
@Serializable
data class GameCast(val speakers: List<String> = emptyList(), val genders: Map<String, String> = emptyMap(), val voices: Map<String, String> = emptyMap())

/**
 * Melyik szereplő melyik hangon szólal meg.
 * 1. Ha van a szereplő nevével egyező hang (pl. „Jason”), mindig az.
 * 2. Egyébként a neme szerint a „többi férfi” vagy „többi női” hang.
 * 3. Ha a nemét nem tudjuk, az alap hang. Így egy szereplőnek mindig egyetlen hangja van.
 */
object VoiceCast {
    fun key(speaker: String): String = speaker.replace(":", "").trim().lowercase()

    private fun firstWord(s: String): String = s.lowercase().split(Regex("[^\\p{L}']+")).firstOrNull { it.isNotEmpty() } ?: ""

    fun namedVoice(name: String, voices: List<VoiceInfo>): VoiceInfo? {
        val first = firstWord(name)
        if (first.length < 2) return null
        return voices.firstOrNull { it.name.lowercase() == name } ?: voices.firstOrNull { firstWord(it.name) == first }
    }

    /** "m" = férfi, "f" = nő, null = nem tudjuk. */
    fun guess(name: String): String? {
        val first = firstWord(name)
        return when { first in maleNames -> "m"; first in femaleNames -> "f"; else -> null }
    }

    fun gender(name: String, overrides: Map<String, String>): String? = overrides[name]?.takeIf { it == "m" || it == "f" } ?: guess(name)

    /** Magyar stílusszavak angol megfelelői (az ElevenLabs-hangok címkéi angolok). */
    val styleWords = mapOf("mély" to "deep", "mely" to "deep", "rekedt" to "raspy gravelly husky", "reszelős" to "raspy gravelly", "idős" to "old elderly mature", "öreg" to "old elderly", "fiatal" to "young youthful", "középkorú" to "middle aged middle-aged", "nyugodt" to "calm relaxed", "laza" to "casual laid-back relaxed", "erős" to "strong powerful", "kemény" to "tough strong gruff", "durva" to "rough gruff", "lágy" to "soft gentle", "kedves" to "friendly warm", "meleg" to "warm", "magas" to "high", "vidám" to "cheerful upbeat happy", "komoly" to "serious", "mesélő" to "narrat storyteller", "suttogó" to "whisper", "brit" to "british", "amerikai" to "american", "déli" to "southern", "energikus" to "energetic", "sötét" to "dark", "fenyegető" to "menacing villain dark", "gonosz" to "villain evil menacing", "magabiztos" to "confident", "nyers" to "raw gritty", "határozott" to "assertive confident", "szexi" to "seductive sultry", "rekedtes" to "husky raspy", "dörmögő" to "gruff deep", "gyors" to "fast", "lassú" to "slow", "izgatott" to "excited", "szomorú" to "sad", "bölcs" to "wise", "hivatalos" to "professional formal", "rendőr" to "authoritative", "zsaru" to "authoritative", "gengszter" to "gritty tough street", "utcai" to "street urban", "lezser" to "casual", "szarkasztikus" to "sarcastic", "ideges" to "nervous anxious", "barátságos" to "friendly", "érett" to "mature", "mesterkélt" to "theatrical")

    /** Hang választása a megadott nem ("m"/"f"/null) és stílus alapján. A már kiosztott és más szereplő nevét viselő hangokat kerüli. */
    fun pick(gender: String?, style: String, voices: List<VoiceInfo>, avoid: Set<String>, otherNames: List<String>): VoiceInfo? {
        val words = mutableListOf<String>()
        style.lowercase().split(Regex("[^\\p{L}-]+")).filter { it.isNotEmpty() }.forEach { w ->
            words += w; styleWords[w]?.let { en -> words += en.split(" ") }
        }
        val others = otherNames.map { firstWord(it) }.toSet()
        val wanted = when (gender) { "m" -> "male"; "f" -> "female"; else -> null }
        var best: VoiceInfo? = null; var bestScore = Int.MIN_VALUE
        for (v in voices) {
            if (firstWord(v.name) in others) continue
            val text = (v.name + " " + (v.traits ?: "")).lowercase()
            var score = 0
            if (wanted != null && v.gender != null) score += if (v.gender == wanted) 20 else -100
            words.filter { it.length >= 3 && text.contains(it) }.forEach { score += 5 }
            if (v.id in avoid) score -= 8
            if (score > bestScore) { best = v; bestScore = score }
        }
        return if (bestScore > -50) best else null
    }

    /** Semleges hang az ismeretlen szereplőknek: nem jelölt vagy "neutral" nemű, ha van ilyen. */
    fun neutral(voices: List<VoiceInfo>, otherNames: List<String>): VoiceInfo? {
        val others = otherNames.map { firstWord(it) }.toSet()
        val free = voices.filter { firstWord(it.name) !in others }
        return free.firstOrNull { it.gender == "neutral" || it.gender == "non-binary" } ?: free.firstOrNull { it.gender == null } ?: free.firstOrNull()
    }

    val maleNames = setOf("aaron", "adam", "alan", "albert", "alejandro", "andre", "andrew", "andy", "anthony", "antonio", "arthur", "austin", "ben", "benjamin", "bill", "billy", "bob", "bobby", "boobie", "boss", "brian", "brother", "bruce", "bryan", "bubba", "cal", "carl", "carlos", "charles", "charlie", "chris", "christian", "christopher", "dad", "dan", "daniel", "danny", "darnell", "dave", "david", "dennis", "deshawn", "diego", "don", "donald", "doug", "douglas", "dre", "dre'quan", "dutch", "dylan", "ed", "eddie", "eduardo", "edward", "elijah", "eric", "ethan", "eugene", "father", "fernando", "frank", "franklin", "gabriel", "george", "gerald", "greg", "gregory", "guy", "harold", "hector", "henry", "hosea", "jack", "jamal", "james", "jason", "javier", "jay", "jeff", "jeffrey", "jeremy", "jerry", "jesse", "jim", "jimmy", "joe", "john", "johnny", "jordan", "jorge", "jose", "joseph", "josh", "joshua", "josiah", "juan", "keith", "ken", "kenneth", "kevin", "kieran", "king", "kyle", "lamar", "larry", "lawrence", "lenny", "leon", "leopold", "logan", "lord", "louis", "luis", "malik", "man", "manuel", "marco", "marcus", "mario", "mark", "matt", "matthew", "micah", "michael", "miguel", "mike", "nate", "nathan", "noah", "orville", "oscar", "pablo", "pat", "patrick", "paul", "pearson", "pete", "peter", "phil", "philip", "quan", "rafael", "ralph", "randy", "raul", "ray", "raymond", "ricardo", "rich", "richard", "rick", "robert", "roberto", "roger", "ron", "ronald", "roy", "russell", "sam", "samuel", "scott", "sean", "sergio", "sheriff", "simon", "stephen", "steve", "steven", "strauss", "swanson", "terrell", "terry", "thomas", "tim", "timothy", "tom", "tommy", "tony", "trevor", "tyler", "tyrone", "uncle", "victor", "vincent", "walter", "wayne", "will", "william", "willie", "zach", "zachary")
    val femaleNames = setOf("aaliyah", "abigail", "alexis", "alice", "ally", "amanda", "amber", "amy", "ana", "andrea", "angela", "ann", "anna", "annabelle", "ashley", "ava", "barbara", "betty", "beverly", "brenda", "brittany", "camila", "carmen", "carol", "carolyn", "catherine", "charlotte", "cheryl", "chloe", "christina", "christine", "claudia", "cynthia", "daniela", "danielle", "deborah", "debra", "denise", "destiny", "diana", "diane", "donna", "doris", "dorothy", "elena", "elizabeth", "ella", "emily", "emma", "evelyn", "frances", "gabriela", "girl", "gloria", "grace", "grimshaw", "hannah", "heather", "helen", "isabel", "isabella", "jacqueline", "janet", "janice", "jasmine", "jean", "jen", "jennifer", "jessica", "joan", "joyce", "judith", "judy", "julia", "julie", "karen", "kate", "katherine", "kathleen", "kathryn", "kayla", "keisha", "kelly", "kim", "kimberly", "lady", "latoya", "laura", "lauren", "linda", "lisa", "liz", "lola", "lori", "lucia", "lucy", "luna", "madam", "madison", "mama", "margaret", "maria", "marie", "marilyn", "martha", "mary", "mary-beth", "megan", "melissa", "mia", "michelle", "miss", "molly", "mom", "monica", "mother", "mrs", "ms", "nancy", "natalie", "nicole", "olivia", "pamela", "patricia", "paula", "queen", "rachel", "rebecca", "rosa", "rose", "ruth", "sadie", "samantha", "sandra", "sara", "sarah", "sharon", "shirley", "sister", "sofia", "sophia", "sophie", "stephanie", "susan", "tanya", "tasha", "teresa", "theresa", "tilly", "tracey", "valentina", "veronica", "victoria", "virginia", "woman", "zoe")
}
