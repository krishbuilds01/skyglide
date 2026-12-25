import Foundation

/// Scheduled routines, mirroring shared/schedule.js on Linux/Windows.
/// "every weekday at 9, run my morning routine" — stored on-device,
/// checked by a 30 s timer in the app, fired through the same submit
/// path as the type box. Only saved routines can be scheduled, and the
/// confirm gate still applies to send/pay/delete steps when they run.
/// Specs (local time): daily 09:00 | weekdays 09:30 | weekends 10:00 |
/// weekly mon 18:00 | every 2h | every 45m | in 30m | in 2d (one-shot)
enum Schedules {
    struct Entry: Codable {
        var name: String
        var spec: String
        var nextAt: String
    }

    private struct Store: Codable { var entries: [Entry] }

    // Formatters built once: ISO8601DateFormatter()/DateFormatter()
    // were rebuilt per load row, per list row and per due check.
    private static let isoFormatter = ISO8601DateFormatter()
    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()
    // Parse tables built once, not dictionary literals per parse
    // (load() parses every stored spec on every check).
    private static let wordNums: [String: String] = ["one": "1", "two": "2", "three": "3",
        "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
        "nine": "9", "ten": "10", "eleven": "11", "twelve": "12",
        // Hinglish counts: "in paanch minute" is "in 5 minutes".
        "ek": "1", "do": "2", "teen": "3", "chaar": "4", "paanch": "5",
        "chhe": "6", "saat": "7", "aath": "8", "nau": "9", "das": "10",
        "gyarah": "11", "barah": "12",
        // Past twelve people still say it in words: "in twenty
        // five minutes" / "bees minute baad" waited for the model.
        "thirteen": "13", "fourteen": "14", "fifteen": "15",
        "sixteen": "16", "seventeen": "17", "eighteen": "18",
        "nineteen": "19", "twenty": "20", "thirty": "30",
        "forty": "40", "fifty": "50", "sixty": "60",
        "seventy": "70", "eighty": "80", "ninety": "90",
        "terah": "13", "chaudah": "14", "pandrah": "15",
        "solah": "16", "satrah": "17", "atharah": "18",
        "unnees": "19", "bees": "20", "tees": "30",
        "chalis": "40", "pachaas": "50", "saath": "60",
        "sattar": "70", "assi": "80", "nabbe": "90", "sau": "100",
        // "pachis minute baad": Hinglish past twenty, said whole.
        "ikkis": "21", "bais": "22", "teis": "23",
        "chaubees": "24", "pachis": "25", "pachchees": "25",
        "chhabis": "26", "sattais": "27", "atthais": "28",
        "untis": "29", "iktis": "31", "battis": "32",
        "taintis": "33", "chauntis": "34", "paintis": "35",
        "chhattis": "36", "saintis": "37", "artis": "38",
        "untalis": "39", "iktalis": "41", "bayalis": "42",
        "taintalis": "43", "chaualis": "44", "paintalis": "45",
        "chhiyalis": "46", "saintalis": "47", "artalis": "48",
        "unchaas": "49", "ikyaavan": "51", "bavan": "52",
        "tirpan": "53", "chauvan": "54", "pachpan": "55",
        "chhappan": "56", "sattaavan": "57", "athavan": "58",
        "unsath": "59",
        // Past sixty said whole: "iksath minute baad".
        "iksath": "61", "basath": "62", "tirsath": "63",
        "chausath": "64", "painsath": "65",
        "chhiyasath": "66", "sarsath": "67",
        "arsath": "68", "unhattar": "69",
        "ikhattar": "71", "bahattar": "72",
        "tihattar": "73", "chauhattar": "74",
        "pachhattar": "75", "chhihattar": "76",
        "sathattar": "77", "athhattar": "78",
        "unasi": "79", "ikyasi": "81", "bayasi": "82",
        "tirasi": "83", "chaurasi": "84",
        "pachasi": "85", "chhiyasi": "86",
        "sattasi": "87", "athasi": "88", "nawasi": "89",
        "ikyanve": "91", "banve": "92", "tiranve": "93",
        "chauranve": "94", "pachanve": "95",
        "chhiyanve": "96", "sattanve": "97",
        "athanve": "98", "ninyanve": "99",
        "hundred": "100",
        // Spelling variants said whole: chaalis, ikkees.
        "chaalis": "40", "chaalees": "40",
        "ikkees": "21", "baees": "22",
        "chhabbees": "26", "sattaees": "27",
        "atthaaees": "28", "untees": "29",
        "iktees": "31",
        // More spelling variants: paintees, chhattees.
        "paintees": "35", "chhattees": "36",
        "saintees": "37", "adtees": "38",
        "untaalees": "39", "iktaalees": "41",
        // More spelling variants: bayalees, paitaalees.
        "bayalees": "42", "taintaalees": "43",
        "chavaalees": "44", "paitaalees": "45",
        "chhiyaalees": "46", "saitaalees": "47",
        "artaalees": "48", "baavan": "52",
        // Aa spellings past sixty: iksaath, baasath.
        "iksaath": "61", "baasath": "62",
        "tirsaath": "63", "chaunsath": "64",
        "painsaath": "65", "unhaattar": "69",
        "ikhaattar": "71", "bahaattar": "72",
        "tihaattar": "73", "chauhaattar": "74",
        "pachhaattar": "75", "unaasi": "79",
        "ikyaasi": "81", "bayaasi": "82",
        "tiraasi": "83", "chauraasi": "84",
        "ikyaanve": "91", "baanve": "92",
        "tiraanve": "93", "ninyaanve": "99",
        // Aa spellings 66-98: chhiyaasaath, pachhaasi.
        "chhiyaasaath": "66", "sarsaath": "67",
        "arsaath": "68", "sataattar": "77",
        "athaattar": "78", "pachhaasi": "85",
        "chhiyaasi": "86", "sataasi": "87",
        "athaasi": "88", "nawaasi": "89",
        "chauraanve": "94", "pachaanve": "95",
        "chhiyaanve": "96", "sattaanve": "97",
        "athaanve": "98"]
    // "har teesre din" is every 3 days, ordinal said Hinglish.
    private static let ordinalEvery: [String: String] = ["doosre": "2", "dusre": "2",
        "doosra": "2", "dusra": "2", "teesre": "3", "teesra": "3",
        "tisre": "3", "tisra": "3", "chauthhe": "4", "chautha": "4",
        "paanchve": "5", "paanchva": "5", "panchve": "5",
        "chhathe": "6", "chhatha": "6", "saatve": "7", "saatva": "7",
        "chauthe": "4", "paanchven": "5", "chhathve": "6",
        "saatven": "7", "aathve": "8", "aathva": "8",
        "aathven": "8", "nauve": "9", "nauva": "9",
        "dasve": "10", "dasva": "10",
        "gyarahve": "11", "gyarahva": "11",
        "barahve": "12", "barahva": "12",
        "terahve": "13", "chaudahve": "14",
        "pandrahve": "15",
        "solahve": "16", "satrahve": "17", "atharahve": "18",
        "unneesve": "19", "beesve": "20", "ikkeesve": "21",
        "baeesve": "22", "teeesve": "23", "chaubeesve": "24",
        "pachcheesve": "25", "chhabbeesve": "26",
        "sattaeesve": "27", "atthaeesve": "28",
        "unteesve": "29", "teesve": "30", "ikteesve": "31",
        // Va forms past twelve, said whole too.
        "terahva": "13", "chaudahva": "14", "pandrahva": "15",
        "solahva": "16", "satrahva": "17", "atharahva": "18",
        "unneesva": "19", "beesva": "20", "ikkeesva": "21",
        "baeesva": "22", "teeesva": "23", "chaubeesva": "24",
        "pachcheesva": "25", "chhabbeesva": "26", "sattaeesva": "27",
        "atthaeesva": "28", "unteesva": "29", "teesva": "30",
        "ikteesva": "31",
        // Ven forms, said whole too: terahven din.
        "dasven": "10", "gyarahven": "11", "barahven": "12", "terahven": "13", "chaudahven": "14", "pandrahven": "15", "solahven": "16", "satrahven": "17", "atharahven": "18", "unneesven": "19", "beesven": "20", "ikkeesven": "21", "baeesven": "22", "teeesven": "23", "chaubeesven": "24", "pachcheesven": "25", "chhabbeesven": "26", "sattaeesven": "27", "atthaeesven": "28", "unteesven": "29", "teesven": "30", "ikteesven": "31"]
    private static let pluralDays = ["sundays": "sunday",
        "mondays": "monday", "tuesdays": "tuesday",
        "wednesdays": "wednesday", "thursdays": "thursday",
        "fridays": "friday", "saturdays": "saturday"]
    private static let hinglishDayparts: [String: String] = ["subah": "morning",
        "savere": "morning", "savera": "morning",
        "dopahar": "afternoon", "shaam": "evening",
        "sham": "evening", "raat": "night",
        // "har tadke 5 baje" / "sandhya 6 baje".
        "tadke": "morning", "bhor": "morning",
        "sandhya": "evening", "dupahar": "afternoon",
        "sanjh": "evening",
        // Subha/shyam/dopahr spellings, said plainly.
        "subha": "morning", "shyam": "evening",
        "dopahr": "afternoon",
        // Subeh/saanjh/dupahr spellings, said plainly.
        "subeh": "morning", "saanjh": "evening",
        "dupahr": "afternoon",
        // Prabhat/godhuli/raatri, said plainly.
        "prabhat": "morning", "godhuli": "evening",
        "raatri": "night",
        // Pratah/madhyahna/sayam/nisha, said plainly.
        "pratah": "morning", "usha": "morning",
        "madhyahna": "afternoon", "aparahna": "afternoon",
        "sayam": "evening", "saayam": "evening",
        "nisha": "night",
        // Fajr/maghrib/isha, said plainly all day.
        "fajr": "morning", "maghrib": "evening",
        "isha": "night", "zuhr": "afternoon",
        "asr": "afternoon",
        // Ardharaatri/dawn/dusk, said plainly.
        "ardharaatri": "night", "aadhiraat": "night",
        "dawn": "morning", "dusk": "evening",
        "midday": "afternoon",
        // Bhorwa/dopahariya/shamiya/ratri, said plainly.
        "bhorwa": "morning", "dopahariya": "afternoon",
        "shamiya": "evening", "ratri": "night",
        "yamini": "night", "sandhyaa": "evening",
        // Bhinsar/parbhat/shamko, said plainly.
        "bhinsar": "morning", "parbhat": "morning",
        "dopahari": "afternoon", "andhera": "night",
        "saveraa": "morning", "shamko": "evening",
        "subahko": "morning", "raatko": "night",
        "dopaharko": "afternoon",
        // Bhorbela/sawera/madhyan/nishi, said plainly.
        "bhorbela": "morning", "pratahkaal": "morning",
        "sawera": "morning", "sawere": "morning",
        "madhyan": "afternoon", "madhyahn": "afternoon",
        "aparahn": "afternoon", "sandhyakaal": "evening",
        "godhulibela": "evening", "nishi": "night",
        // Sunrise/sunset, said plainly.
        "sunrise": "morning", "sunset": "evening",
        "dinbhar": "afternoon", "ratbhar": "night",
        // Madhyaratri, said plainly.
        "madhyaratri": "night", "ardharatri": "night",
        // Ushakaal/pradosh/nishitha/sehri, said plainly.
        "ushakaal": "morning", "sehri": "morning",
        "pradosh": "evening", "nishitha": "night",
        // Iftar/taraweeh/chandni, said plainly.
        "iftar": "evening", "taraweeh": "night",
        "chandni": "night", "raatbhar": "night",
        // Dhuhr/tahajjud/iftaar, said plainly.
        "dhuhr": "afternoon", "tahajjud": "night",
        "iftaar": "evening", "taraaveeh": "night",
        // Seheri/saheri/iftaari, said plainly.
        "seheri": "morning", "saheri": "morning",
        "iftaari": "evening",
        // Fajar/zuhar/asar/esha, said plainly.
        "fajar": "morning", "zuhar": "afternoon",
        "asar": "afternoon", "esha": "night",
        "iftari": "evening",
        // Tahajud/fajarr/eshaa, said plainly.
        "tahajud": "night", "fajarr": "morning",
        "zuharr": "afternoon", "asarr": "afternoon",
        "eshaa": "night", "maghribb": "evening",
        "sehrii": "morning", "iftarii": "evening",
        // Sehriii/iftariii/fajarrr, said plainly.
        "tahajuud": "night", "fajarrr": "morning",
        "zuharrr": "afternoon", "asarrr": "afternoon",
        "eshaaa": "night", "maghribbb": "evening",
        "sehriii": "morning", "iftariii": "evening",
        // Sehriiii/iftariiii/fajarrrr, said plainly.
        "tahajuuud": "night", "fajarrrr": "morning",
        "zuharrrr": "afternoon", "asarrrr": "afternoon",
        "eshaaaa": "night", "maghribbbb": "evening",
        "sehriiii": "morning", "iftariiii": "evening",
        // Sehriiiii/iftariiiii/fajarrrrr, said plainly.
        "tahajuuuud": "night", "fajarrrrr": "morning",
        "zuharrrrr": "afternoon", "asarrrrr": "afternoon",
        "eshaaaaa": "night", "maghribbbbb": "evening",
        "sehriiiii": "morning", "iftariiiii": "evening"]
    private static let daypartTime = ["morning": "9:00am",
        "mornings": "9:00am", "afternoon": "2:00pm",
        "afternoons": "2:00pm", "evening": "6:00pm",
        "evenings": "6:00pm", "night": "9:00pm", "nights": "9:00pm"]

    // Parse tables built once, not literals per parse (load() parses
    // every stored spec; bench/cont12-mac.js).
    private static let dayNames: Set<String> = ["sun", "sunday", "mon",
        "monday", "tue", "tues", "tuesday", "wed", "wednesday", "thu",
        "thur", "thurs", "thursday", "fri", "friday", "sat", "saturday",
        // Hindi weekday names, said Hinglish: "agle somvaar".
        "ravivaar", "ravivar", "somvaar", "somvar", "mangalvaar",
        "mangalvar", "budhvaar", "budhvar", "guruvaar", "guruvar",
        "shukravaar", "shukravar", "shanivaar", "shanivar",
        // Short weekday, said Hinglish: "har som subah 9".
        "ravi", "som", "mangal", "budh", "guru",
        "shukra", "shani",
        // Waar spelling: "har somwaar subah 9".
        "raviwaar", "somwaar", "mangalwaar", "budhwaar",
        "guruwaar", "shukrawaar", "shaniwaar",
        // Itvaar/peer/juma, said plainly all week.
        "itvaar", "itvar", "aitvaar", "peer",
        "jumeraat", "juma",
        // Biraspati/shukkar/sanichar, said plainly.
        "biraspati", "brihaspati", "shukkar",
        "sanichar", "aitwaar",
        // War spellings, said plainly all week.
        "somwar", "mangalwar", "budhwar",
        "shukkarvaar",
        // War/chandravar spellings, said plainly.
        "shaniwar", "raviwar", "shukrawar",
        "chandravar", "chandravaar", "angarakvar",
        // Bhanuvar/sombar/jumerat, said plainly.
        "bhanuvar", "bhaumvar", "saumyavar", "bhriguvar", "sthirvar", "mandvar", "gurubar", "shukrabar", "shanibar", "sombar", "mangalbar", "budhbar", "robibar", "shombar", "mongolbar", "shukrobar", "shonibar", "jumerat", "itwaar",
        // Shukrvaar/jumma/aetwaar, said plainly.
        "shukrvaar", "jumma", "jummah", "aetwaar", "aetvar",
        // Suryavaar/bhoumavaar, said plainly.
        "suryavaar", "suryavar", "bhoumavaar",
        "budhavaar", "somavaara", "mangalavaara",
        // Ravivaara/bhanuvaar, said plainly.
        "ravivaara", "bhanuvaar", "bhanuvara",
        "somvaara", "mangalvaara", "budhvaara",
        "guruvaara", "shukravaara", "shanivaara",
        // Chandravaara/suryavaara, said plainly.
        "chandravaara", "angarakvaara", "bhaumavaara",
        "saumyavaara", "bhriguvaara", "sthirvaara",
        "mandvaara", "suryavaara",
        // Adityavaara/bhaumavaar, said plainly.
        "adityavaara", "adityavaar", "bhaumavaar",
        "saumyavaar", "bhriguvaar", "sthirvaar",
        "mandvaar", "angarakvaar",
        // Somavaar/mangalavaar, said plainly.
        "somavaar", "mangalavaar", "budhavaara",
        // Somabaar/mangalabaar, said plainly.
        "somabaar", "mangalabaar", "budhabaar",
        "gurubaar", "shukrabaar", "shanibaar",
        "rabibaar",
        // Sombaara/peerwaar, said plainly.
        "sombaara", "mangalbaara", "budhbaara",
        "gurubaara", "shukrabaara", "shanibaara",
        "rabibaara", "peerwaar", "jummewaara",
        "itwaara", "brihoshpotibar",
        // Somwaara/jummewaar, said plainly.
        "somwaara", "mangalwaara", "budhwaara",
        "guruwaara", "shukrawaara", "shaniwaara",
        "raviwaara", "jummewaar", "peerwaara",
        // Somwaaraa/jummawaaraa, said plainly.
        "somwaaraa", "mangalwaaraa", "budhwaaraa",
        "guruwaaraa", "shukrawaaraa", "shaniwaaraa",
        "raviwaaraa", "jummawaaraa", "peerwaaraa",
        // Somwaaraaa/jummawaaraaa, said plainly.
        "somwaaraaa", "mangalwaaraaa", "budhwaaraaa",
        "guruwaaraaa", "shukrawaaraaa", "shaniwaaraaa",
        "raviwaaraaa", "jummawaaraaa", "peerwaaraaa",
        // Somwaaraaaa/jummawaaraaaa, said plainly.
        "somwaaraaaa", "mangalwaaraaaa", "budhwaaraaaa",
        "guruwaaraaaa", "shukrawaaraaaa", "shaniwaaraaaa",
        "raviwaaraaaa", "jummawaaraaaa", "peerwaaraaaa"]
    private static let dayMap: [String: Int] = ["sun": 1, "sunday": 1, "mon": 2,
        "monday": 2, "tue": 3, "tues": 3, "tuesday": 3, "wed": 4,
        "wednesday": 4, "thu": 5, "thur": 5, "thurs": 5, "thursday": 5,
        "fri": 6, "friday": 6, "sat": 7, "saturday": 7,
        "ravivaar": 1, "ravivar": 1, "somvaar": 2, "somvar": 2,
        "mangalvaar": 3, "mangalvar": 3, "budhvaar": 4, "budhvar": 4,
        "guruvaar": 5, "guruvar": 5, "shukravaar": 6, "shukravar": 6,
        "shanivaar": 7, "shanivar": 7,
        "ravi": 1, "som": 2, "mangal": 3, "budh": 4,
        "guru": 5, "shukra": 6, "shani": 7,
        "raviwaar": 1, "somwaar": 2, "mangalwaar": 3,
        "budhwaar": 4, "guruwaar": 5, "shukrawaar": 6,
        "shaniwaar": 7,
        "itvaar": 1, "itvar": 1, "aitvaar": 1, "peer": 2,
        "jumeraat": 5, "juma": 6,
        "biraspati": 5, "brihaspati": 5, "shukkar": 6,
        "sanichar": 7, "aitwaar": 1,
        "somwar": 2, "mangalwar": 3, "budhwar": 4,
        "shukkarvaar": 6,
        "shaniwar": 7, "raviwar": 1, "shukrawar": 6,
        "chandravar": 2, "chandravaar": 2,
        "angarakvar": 3,
        "bhanuvar": 1, "bhaumvar": 3, "saumyavar": 4, "bhriguvar": 6, "sthirvar": 7, "mandvar": 7, "gurubar": 5, "shukrabar": 6, "shanibar": 7, "sombar": 2, "mangalbar": 3, "budhbar": 4, "robibar": 1, "shombar": 2, "mongolbar": 3, "shukrobar": 6, "shonibar": 7, "jumerat": 5, "itwaar": 1,
        "shukrvaar": 6, "jumma": 6, "jummah": 6, "aetwaar": 1, "aetvar": 1,
        "suryavaar": 1, "suryavar": 1, "bhoumavaar": 3,
        "budhavaar": 4, "somavaara": 2, "mangalavaara": 3,
        "ravivaara": 1, "bhanuvaar": 1, "bhanuvara": 1,
        "somvaara": 2, "mangalvaara": 3, "budhvaara": 4,
        "guruvaara": 5, "shukravaara": 6, "shanivaara": 7,
        "chandravaara": 2, "angarakvaara": 3,
        "bhaumavaara": 3, "saumyavaara": 4,
        "bhriguvaara": 6, "sthirvaara": 7,
        "mandvaara": 7, "suryavaara": 1,
        "adityavaara": 1, "adityavaar": 1,
        "bhaumavaar": 3, "saumyavaar": 4,
        "bhriguvaar": 6, "sthirvaar": 7,
        "mandvaar": 7, "angarakvaar": 3,
        "somavaar": 2, "mangalavaar": 3,
        "budhavaara": 4,
        "somabaar": 2, "mangalabaar": 3,
        "budhabaar": 4, "gurubaar": 5,
        "shukrabaar": 6, "shanibaar": 7,
        "rabibaar": 1,
        "sombaara": 2, "mangalbaara": 3,
        "budhbaara": 4, "gurubaara": 5,
        "shukrabaara": 6, "shanibaara": 7,
        "rabibaara": 1, "peerwaar": 2,
        "jummewaara": 6, "itwaara": 1,
        "brihoshpotibar": 5,
        "somwaara": 2, "mangalwaara": 3,
        "budhwaara": 4, "guruwaara": 5,
        "shukrawaara": 6, "shaniwaara": 7,
        "raviwaara": 1, "jummewaar": 6,
        "peerwaara": 2,
        "somwaaraa": 2, "mangalwaaraa": 3, "budhwaaraa": 4,
        "guruwaaraa": 5, "shukrawaaraa": 6, "shaniwaaraa": 7,
        "raviwaaraa": 1, "jummawaaraa": 6, "peerwaaraa": 2,
        "somwaaraaa": 2, "mangalwaaraaa": 3, "budhwaaraaa": 4,
        "guruwaaraaa": 5, "shukrawaaraaa": 6, "shaniwaaraaa": 7,
        "raviwaaraaa": 1, "jummawaaraaa": 6, "peerwaaraaa": 2,
        "somwaaraaaa": 2, "mangalwaaraaaa": 3, "budhwaaraaaa": 4,
        "guruwaaraaaa": 5, "shukrawaaraaaa": 6, "shaniwaaraaaa": 7,
        "raviwaaraaaa": 1, "jummawaaraaaa": 6, "peerwaaraaaa": 2]
    private static let months: [String: Int] = ["jan": 1, "january": 1, "feb": 2,
        "february": 2, "mar": 3, "march": 3, "apr": 4, "april": 4,
        "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7, "aug": 8,
        "august": 8, "sep": 9, "sept": 9, "september": 9, "oct": 10,
        "october": 10, "nov": 11, "november": 11, "dec": 12,
        "december": 12,
        // Hindi month names: "har saal 25 disambar subah 9".
        "janvari": 1, "farvari": 2, "maarch": 3,
        "aprail": 4, "mai": 5,
        "joon": 6, "julaai": 7, "agast": 8,
        "sitambar": 9, "aktoobar": 10, "navambar": 11,
        "disambar": 12,
        "janwari": 1, "farwari": 2, "sitamber": 9,
        "janavari": 1, "faravari": 2, "marchh": 3,
        "aprel": 4, "mayi": 5, "juun": 6, "julayi": 7,
        "agust": 8, "oktobar": 10, "navamber": 11,
        "disamber": 12,
        "sephtambar": 9, "novembar": 11, "decembar": 12, "janubari": 1, "farbari": 2, "sitambhar": 9, "aktubhar": 10,
        "febvari": 2, "marach": 3, "mayee": 5, "junee": 6, "julai": 7, "aktubar": 10, "januwari": 1,
        "febwari": 2, "pharvari": 2, "aktobhar": 10,
        "disambhar": 12, "julaee": 7, "agasth": 8,
        "aktobar": 10, "navambhar": 11, "janvarii": 1,
        "farvarii": 2, "pharvarii": 2, "julaaii": 7,
        "janvariii": 1, "farvariii": 2,
        "maarchi": 3, "agasta": 8,
        "maarach": 3, "sitambara": 9,
        "aktobara": 10,
        "januyari": 1, "faruwari": 2,
        "maarachh": 3, "aprila": 4, "junii": 6,
        "navambara": 11, "disambara": 12,
        "janawari": 1, "farawari": 2,
        "maarchh": 3, "maii": 5,
        "janawarii": 1, "farawarii": 2,
        "maarchhi": 3, "maiii": 5,
        "janawariii": 1, "farawariii": 2,
        "maarchhii": 3, "maiiii": 5,
        "janawariiii": 1, "farawariiii": 2,
        "maarchhiii": 3, "maiiiii": 5]
    private static let maxDom = [31, 29, 31, 30, 31, 30, 31, 31, 30,
                                 31, 30, 31]
    private static let nthMap = ["first": 1, "1st": 1, "second": 2,
        "2nd": 2, "third": 3, "3rd": 3, "fourth": 4, "4th": 4,
        "fifth": 5, "5th": 5, "last": -1]
    private static let units: [(String, Int)] = [("months", 2592000),
        ("month", 2592000), ("fortnights", 1209600),
        ("fortnight", 1209600), ("seconds", 1), ("second", 1),
        ("secs", 1), ("sec", 1), ("minutes", 60), ("minute", 60),
        ("mins", 60), ("min", 60), ("hours", 3600), ("hour", 3600),
        ("hrs", 3600), ("hr", 3600), ("days", 86400), ("day", 86400),
        ("weeks", 604800), ("week", 604800),
        ("s", 1), ("m", 60), ("h", 3600), ("d", 86400), ("w", 604800)]

    private static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".skyglide-schedules-mac.json")
    }

    /// due() checks every 30 s; that used to re-read, re-decode and
    /// re-parse every stored spec each time. Cache on mtime+size, so
    /// a hand edit still lands on the next check.
    private static var cache: (mtime: Date, size: Int, entries: [Entry])?

    private static func load() -> [Entry] {
        let attrs = try? FileManager.default.attributesOfItem(
            atPath: file.path)
        let mtime = attrs?[.modificationDate] as? Date
        let size = attrs?[.size] as? Int
        if let cache, let mtime, let size,
           cache.mtime == mtime, cache.size == size {
            return cache.entries
        }
        guard (size ?? 0) <= 1_000_000,
              let data = try? Data(contentsOf: file),
              let store = try? JSONDecoder().decode(Store.self, from: data)
        else {
            cache = nil
            return []
        }
        // Normalise + dedupe: a hand-edited "Morning" row never matched
        // cancel("morning") and duplicates fired twice (JS parity).
        var seen = Set<String>()
        let entries = store.entries.prefix(100).compactMap { entry -> Entry? in
            var e = entry
            e.name = Routines.key(e.name)
            e.spec = e.spec.prefix(200)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ").lowercased()
            // Drop corrupt rows like JS: a bad spec/nextAt sat in list()
            // forever and cancel was the only way out.
            guard !e.name.isEmpty, parse(e.spec) != nil,
                  isoFormatter.date(from: e.nextAt) != nil,
                  seen.insert(e.name).inserted else { return nil }
            return e
        }
        if let mtime, let size { cache = (mtime, size, entries) }
        return entries
    }

    private static func save(_ entries: [Entry]) {
        if let data = try? JSONEncoder().encode(Store(entries: entries)) {
            try? data.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: file.path)
            let attrs = try? FileManager.default.attributesOfItem(
                atPath: file.path)
            if let mtime = attrs?[.modificationDate] as? Date,
               let size = attrs?[.size] as? Int {
                cache = (mtime, size, entries)
            } else { cache = nil }
        }
    }

    enum Spec {
        case daily(hour: Int, minute: Int)
        case weekdays(hour: Int, minute: Int)
        case weekends(hour: Int, minute: Int)
        case weekly(day: Int, hour: Int, minute: Int)
        case days([Int], hour: Int, minute: Int)
        case every(seconds: TimeInterval)
        case once(seconds: TimeInterval)
        case tomorrow(hour: Int, minute: Int)
        case tonight(hour: Int, minute: Int)
        case onceDay(day: Int, hour: Int, minute: Int)
        case monthly(dom: Int, hour: Int, minute: Int)
        case everyDays(n: Int, hour: Int, minute: Int)
        case monthlyDay(nth: Int, day: Int, hour: Int, minute: Int)
        case yearly(month: Int, dom: Int, hour: Int, minute: Int)
        case onceDate(year: Int, month: Int, dom: Int, hour: Int, minute: Int)
        case onceIn(days: Int, months: Int, hour: Int, minute: Int)
        case everyMonths(n: Int, hour: Int, minute: Int)
    }

    private static let domMasculine: [String: String] = ["pehle": "1st",
                                     "pehla": "1st",
                                     "doosre": "2nd",
                                     "dusre": "2nd",
                                     "doosra": "2nd",
                                     "dusra": "2nd",
                                     "teesre": "3rd",
                                     "teesra": "3rd",
                                     "tisre": "3rd",
                                     "tisra": "3rd",
                                     "chauthe": "4th",
                                     "chauthhe": "4th",
                                     "chautha": "4th",
                                     // "mahine ke paanchve
                                     // din" is the 5th.
                                     "paanchve": "5th",
                                     "paanchva": "5th",
                                     "panchve": "5th",
                                     "chhathe": "6th",
                                     "chhatha": "6th",
                                     "saatve": "7th",
                                     "saatva": "7th",
                                     "aathve": "8th",
                                     "aathva": "8th",
                                     "nauve": "9th",
                                     "nauva": "9th",
                                     "dasve": "10th",
                                     "dasva": "10th",
                                     // "mahine ke gyarahve
                                     // din" is the 11th.
                                     "gyarahve": "11th",
                                     "gyarahva": "11th",
                                     "barahve": "12th",
                                     "barahva": "12th",
                                     "terahve": "13th",
                                     "chaudahve": "14th",
                                     "pandrahve": "15th",
                                     "solahve": "16th",
                                     "satrahve": "17th",
                                     "atharahve": "18th",
                                     "unneesve": "19th",
                                     "beesve": "20th",
                                     "ikkeesve": "21st",
                                     "baeesve": "22nd",
                                     "teeesve": "23rd",
                                     "chaubeesve": "24th",
                                     "pachcheesve": "25th",
                                     "chhabbeesve": "26th",
                                     "sattaeesve": "27th",
                                     "atthaeesve": "28th",
                                     "unteesve": "29th",
                                     "teesve": "30th",
                                     "ikteesve": "31st",
                                     // Ven: "mahine ke
                                     // terahven din".
                                     "dasven": "10th", "gyarahven": "11th", "barahven": "12th", "terahven": "13th", "chaudahven": "14th", "pandrahven": "15th", "solahven": "16th", "satrahven": "17th", "atharahven": "18th", "unneesven": "19th", "beesven": "20th", "ikkeesven": "21st", "baeesven": "22nd", "teeesven": "23rd", "chaubeesven": "24th", "pachcheesven": "25th", "chhabbeesven": "26th", "sattaeesven": "27th", "atthaeesven": "28th", "unteesven": "29th", "teesven": "30th", "ikteesven": "31st"]
    private static let domFeminine: [String: String] = ["pehli": "1st", "pehla": "1st",
                                     "doosri": "2nd", "dusri": "2nd",
                                     "teesri": "3rd", "tisri": "3rd",
                                     "chauthi": "4th",
                                     "paanchvi": "5th",
                                     "panchvi": "5th",
                                     "chhathi": "6th",
                                     "chhati": "6th",
                                     "saatvi": "7th",
                                     "aathvi": "8th",
                                     "nauvi": "9th",
                                     "dasvi": "10th",
                                     "gyarahvi": "11th",
                                     "barahvi": "12th",
                                     "terahvi": "13th",
                                     "chaudahvi": "14th",
                                     "pandrahvi": "15th",
                                     "solahvi": "16th",
                                     "satrahvi": "17th",
                                     "atharahvi": "18th",
                                     "unneesvi": "19th",
                                     "beesvi": "20th",
                                     "ikkeesvi": "21st",
                                     "baeesvi": "22nd",
                                     "teeesvi": "23rd",
                                     "chaubeesvi": "24th",
                                     "pachcheesvi": "25th",
                                     "chhabbeesvi": "26th",
                                     "sattaeesvi": "27th",
                                     "atthaeesvi": "28th",
                                     "unteesvi": "29th",
                                     "teesvi": "30th",
                                     "ikteesvi": "31st"]

    static func parse(_ textIn: String) -> Spec? {
        if let spec = parseOnce(textIn) { return spec }
        // Elongated ASR ("har somwaaraaaaa", "roz fajarrrrrr",
        // "9 janawariiiii") retries squeezed, on a miss only.
        for variant in Instant.deduped(textIn.lowercased())
            + Instant.squeezed(textIn.lowercased()) {
            if let spec = parseOnce(variant) { return spec }
        }
        return nil
    }

    private static func parseOnce(_ textIn: String) -> Spec? {
        // No real spec is longer; a huge one was lowercased and
        // split whole on every due() check.
        guard textIn.count <= 200 else { return nil }
        let text = textIn
        // "daily at 9am" / "9:30 pm" / "in 30 minutes" (schedule.js parity):
        // people say am/pm, rejecting it burned a turn teaching 24h.
        var lowered = text.lowercased()
        if lowered.contains("m.") { // most specs have no dotted am/pm
            lowered = lowered.replacingOccurrences(of: "a.m.", with: "am")
                .replacingOccurrences(of: "p.m.", with: "pm")
        }
        var parts = lowered
            .split(whereSeparator: { $0.isWhitespace }).map(String.init)
            .filter { $0 != "at" } // tabs too, like schedule.js \s+
        // "twenty-five minute baad" is twenty five, not a date
        // or a day range (those halves are not number words).
        parts = parts.flatMap { part -> [String] in
            let halves = part.split(separator: "-").map(String.init)
            return halves.count == 2
                && halves.allSatisfy { Self.wordNums[$0] != nil }
                ? halves : [part]
        }
        // Hinglish clock: "kal subah 9 baje" / "har roz shaam 6
        // baje" / "aaj raat 9 baje" is tomorrow/daily/tonight at
        // the daypart hour the parser below already knows.
        do {
            var mapped: [String] = []
            var index = 0
            while index < parts.count {
                let part = parts[index]
                if part == "baje" || part == "bajey" {
                    // the o'clock word, not part of the spec
                } else if index + 3 < parts.count,
                          ["hafte", "hafta", "mahine", "mahina", "saal",
                           "din", "roz", "ghante", "ghanta", "minute"]
                            .contains(part)
                            || (part == "har"
                                && ["hafte", "hafta", "mahine",
                                    "mahina", "saal", "din", "roz",
                                    "ghante", "ghanta", "minute"]
                                    .contains(parts[index + 1])),
                          parts[index + (part == "har" ? 2 : 1)] == "mein",
                          ["ek", "1"].contains(
                            parts[index + (part == "har" ? 3 : 2)]),
                          index + (part == "har" ? 4 : 3) < parts.count,
                          parts[index + (part == "har" ? 4 : 3)] == "baar" {
                    // "hafte mein ek baar somvaar subah 9" is
                    // weekly that day; mahine/saal the same shape,
                    // "din mein ek baar subah 9" daily, and
                    // ghante/minute mein ek baar is every hour/
                    // minute.
                    let unit = part == "har" ? parts[index + 1] : part
                    if unit.hasPrefix("ghant") || unit == "minute" {
                        mapped.append("every")
                        mapped.append(unit == "minute"
                            ? "minute" : "hour")
                    } else {
                        mapped.append(unit.hasPrefix("haft")
                            ? "weekly" : unit == "saal" ? "yearly"
                            : ["din", "roz"].contains(unit)
                            ? "daily" : "monthly")
                    }
                    index += part == "har" ? 4 : 3
                } else if part == "har", index + 1 < parts.count,
                          ["roz", "din"].contains(parts[index + 1]) {
                    mapped.append("daily"); index += 1
                } else if part == "har", index + 1 < parts.count,
                          parts[index + 1] == "rozana" {
                    mapped.append("daily"); index += 1
                } else if part == "har", index + 1 < parts.count,
                          ["weekend", "weekends"]
                            .contains(parts[index + 1]) {
                    // "har weekend subah 10" is weekends at 10.
                    mapped.append("weekends"); index += 1
                } else if part == "har", index + 1 < parts.count,
                          ["weekday", "weekdays"]
                            .contains(parts[index + 1]) {
                    mapped.append("weekdays"); index += 1
                } else if part == "har", index + 2 < parts.count,
                          Int(parts[index + 1]) != nil
                            || Self.wordNums[parts[index + 1]] != nil,
                          ["ghante", "ghanta", "din", "hafte",
                           "hafta", "mahine", "mahina",
                           "minute", "minutes", "second", "seconds"]
                            .contains(parts[index + 2]) {
                    // "har do ghante" / "har do din subah 9":
                    // every N units, the parser knows the rest.
                    mapped.append("every")
                    mapped.append(parts[index + 1])
                    let unit = parts[index + 2]
                    mapped.append(unit.hasPrefix("ghant") ? "hours"
                        : unit == "din" ? "days"
                        : unit.hasPrefix("haft") ? "weeks"
                        : unit.hasPrefix("minute") ? "minutes"
                        : unit.hasPrefix("second") ? "seconds"
                        : "months")
                    index += 2
                } else if part == "har", index + 1 < parts.count,
                          Self.hinglishDayparts[parts[index + 1]] != nil
                            || Self.daypartTime[parts[index + 1]] != nil {
                    // "har subah 9 baje" / "har shaam 6 baje":
                    // daily, and the daypart says am or pm.
                    mapped.append("daily")
                } else if part == "har", index + 1 < parts.count,
                          Self.dayNames.contains(parts[index + 1]) {
                    // "har somvaar subah 9 baje" is every Monday.
                    mapped.append("weekly")
                    mapped.append(parts[index + 1]); index += 1
                } else if part == "ko",
                          let last = mapped.last,
                          Self.dayNames.contains(last)
                            || ["tomorrow", "tonight", "parso",
                                // "kal shaam ko 6 baje": ko after
                                // the daypart is grammar too.
                                "morning", "afternoon", "evening",
                                "night", "midnight",
                                "noon"].contains(last) {
                    // "somvaar ko subah 9 baje": ko is grammar.
                } else if ["saade", "sava", "paune"].contains(part),
                          index + 1 < parts.count,
                          let n = Int(Self.wordNums[parts[index + 1]]
                                      ?? parts[index + 1]),
                          (1...12).contains(n),
                          // "kal subah saade nau" said without
                          // baje is still the clock; "saade nau
                          // ghante baad" is a duration, not 9:30.
                          index + 2 == parts.count
                            || ["baje", "bajey"].contains(
                                parts[index + 2]) {
                    // "saade nau baje" 9:30, "sava nau" 9:15,
                    // "paune das" 9:45: the spoken Hinglish clock.
                    let hour = part == "paune"
                        ? (n == 1 ? 12 : n - 1) : n
                    let minute = part == "saade" ? "30"
                        : part == "sava" ? "15" : "45"
                    mapped.append("\(hour):\(minute)")
                    index += 1
                } else if ["saade", "sava", "paune"].contains(part),
                          index + 2 < parts.count,
                          let n = Int(Self.wordNums[parts[index + 1]]
                                      ?? parts[index + 1]),
                          ["ghante", "ghanta", "minute", "din",
                           "hafte", "hafta", "mahine", "mahina"]
                            .contains(parts[index + 2]) {
                    // "saade nau ghante baad" is 9.5 hours,
                    // not the 9:30 clock.
                    // Paune das is 9.75, a quarter short of ten.
                    mapped.append(part == "paune"
                        ? "\(n - 1).75"
                        : "\(n)." + (part == "saade" ? "5" : "25"))
                    index += 1
                } else if ["dedh", "dhai"].contains(part),
                          index + 1 < parts.count,
                          ["baje", "bajey"].contains(parts[index + 1]) {
                    // "dedh baje" is 1:30, not 1.5 of anything.
                    mapped.append(part == "dedh" ? "1:30" : "2:30")
                } else if ["dedh", "dhai"].contains(part),
                          index + 1 == parts.count,
                          let last = mapped.last,
                          Self.daypartTime[last] != nil {
                    // "kal dopahar dedh" is 1:30, daypart last.
                    mapped.append(part == "dedh" ? "1:30" : "2:30")
                } else if part == "dedh" {
                    mapped.append("1.5") // dedh ghanta = 90 minutes
                } else if part == "dhai" {
                    mapped.append("2.5")
                } else if part == "sava" {
                    mapped.append("1.25")
                } else if part == "paune" {
                    mapped.append("0.75")
                } else if part == "prati", index + 1 < parts.count,
                          ["din", "roz", "hafte", "hafta",
                           "mahine", "mahina", "saal",
                           "ghante", "ghanta", "minute"]
                            .contains(parts[index + 1]) {
                    // "prati din subah 9" / "prati hafte
                    // somvaar" / "prati ghante": har, said
                    // formal. The day/time after it parses
                    // as the cadence it names.
                    let unit = parts[index + 1]
                    if ["din", "roz"].contains(unit) {
                        mapped.append("daily")
                    } else if unit.hasPrefix("haft") {
                        mapped.append("weekly")
                    } else if unit.hasPrefix("mahin") {
                        mapped.append("monthly")
                    } else if unit == "saal" {
                        mapped.append("yearly")
                    } else {
                        mapped.append("every")
                        mapped.append(unit == "minute"
                            ? "minute" : "hour")
                    }
                    index += 1
                } else if part == "ek", index + 2 < parts.count,
                          parts[index + 1] == "din",
                          ["chhod", "chhodkar", "chhodke"]
                            .contains(parts[index + 2]) {
                    // "ek din chhod ke subah 9" is every
                    // other day, said Hinglish.
                    mapped.append("every"); mapped.append("2")
                    mapped.append("days")
                    index += 2
                    if index + 1 < parts.count,
                       parts[index + 1] == "ke" { index += 1 }
                } else if ["aadhi", "aadha"].contains(part),
                          index + 1 < parts.count,
                          parts[index + 1] == "raat" {
                    // "roz aadhi raat" is daily midnight,
                    // not half of a night.
                    mapped.append("midnight"); index += 1
                } else if part == "bhar",
                          let last = mapped.last,
                          ["week", "month", "monthly", "day"]
                            .contains(last) {
                    // "hafte bhar baad" / "mahine bhar
                    // baad" is in a week/month; bhar is
                    // the whole-of-it word, not a unit.
                    if last == "monthly" {
                        mapped[mapped.count - 1] = "month"
                    }
                    // No count said is one of them:
                    // "in week" alone never parsed.
                    let counted = mapped.count >= 2
                        && (Int(mapped[mapped.count - 2]) != nil
                            || Self.wordNums[
                                mapped[mapped.count - 2]] != nil)
                    if !counted {
                        mapped.insert("1", at: mapped.count - 1)
                    }
                } else if part == "kal", index + 2 < parts.count,
                          parts[index + 1] == "ke",
                          parts[index + 2] == "baad" {
                    // "kal ke baad subah 9" is parso, said long.
                    mapped.append("parso"); index += 2
                } else if part == "kal", index + 3 < parts.count,
                          parts[index + 1] == "ke",
                          ["agle", "agli", "agla"]
                            .contains(parts[index + 2]),
                          parts[index + 3] == "din" {
                    mapped.append("parso"); index += 3
                } else if part == "parso", index + 2 < parts.count,
                          parts[index + 1] == "ke",
                          parts[index + 2] == "baad" {
                    mapped.append("narso"); index += 2
                } else if part == "kal" {
                    mapped.append("tomorrow")
                } else if part == "aaj" {
                    mapped.append("tonight")
                } else if part == "roz" || part == "rozana" {
                    mapped.append("daily")
                } else if part == "har", index + 2 < parts.count,
                          ["hafte", "hafta"].contains(parts[index + 1]),
                          Self.dayNames.contains(parts[index + 2]) {
                    // "har hafte somvaar subah 9": weekly that day.
                    mapped.append("weekly")
                    mapped.append(parts[index + 2]); index += 2
                } else if part == "har", index + 1 < parts.count,
                          ["hafte", "hafta"].contains(parts[index + 1]) {
                    mapped.append("weekly"); index += 1
                } else if ["mahine", "mahina"].contains(part) {
                    // "mahine ki 1 tareekh 9am" is monthly on the
                    // 1st, but "ek mahine baad" is in a month.
                    let counted = mapped.last.map {
                        Int($0) != nil || Self.wordNums[$0] != nil
                    } ?? false
                    let after = index + 1 < parts.count
                        && parts[index + 1] == "baad"
                    mapped.append(counted || after
                                  ? "month" : "monthly")
                } else if let dom = Self.domMasculine[part],
                          mapped.last == "monthly",
                          index + 1 < parts.count,
                          parts[index + 1] == "din" {
                    // "mahine ke pehle/doosre din subah 9"
                    // is monthly on the 1st/2nd, Hinglish.
                    mapped.append(dom); index += 1
                } else if part == "ki", mapped.last == "monthly" {
                    // the ki in "mahine ki 1 tareekh" is grammar
                } else if part == "ki",
                          let last = mapped.last,
                          Self.dayNames.contains(last)
                            || ["tomorrow", "tonight", "parso",
                                "narso"].contains(last) {
                    // "kal ki subah 9" / "somvaar ki
                    // subah 9": ki is grammar there.
                } else if part == "ke",
                          let last = mapped.last,
                          ["morning", "afternoon", "evening", "night",
                           "monthly", "week", "weekly", "yearly",
                           "daily", "hour", "minute", "day"]
                            .contains(last) {
                    // "subah ke 9 baje" / "mahine ke aakhri din" /
                    // "har hafte ke somvaar" / "do ghante ke
                    // baad": ke is grammar there.
                } else if part == "har", index + 2 < parts.count,
                          ["pehle", "pehla", "doosre", "dusre",
                           "doosra", "dusra", "teesre", "teesra",
                           "tisre", "tisra", "chauthe", "chauthhe",
                           "chautha", "paanchve", "paanchva",
                           "panchve", "aakhri", "akhri"]
                            .contains(parts[index + 1]),
                          Self.dayNames.contains(parts[index + 2]) {
                    // "har pehle somvaar subah 9" is monthlyDay
                    // without saying mahine ke.
                    mapped.append("monthly")
                } else if let nth = ["pehle": "first",
                                     "pehla": "first",
                                     "doosre": "second",
                                     "dusre": "second",
                                     "doosra": "second",
                                     "dusra": "second",
                                     "teesre": "third",
                                     "teesra": "third",
                                     "tisre": "third",
                                     "tisra": "third",
                                     "chauthe": "fourth",
                                     "chauthhe": "fourth",
                                     "chautha": "fourth",
                                     "paanchve": "fifth",
                                     "paanchva": "fifth",
                                     "panchve": "fifth",
                                     "aakhri": "last",
                                     "akhri": "last"][part],
                          index + 1 < parts.count,
                          Self.dayNames.contains(parts[index + 1]) {
                    // "mahine ke pehle somvaar" / "aakhri
                    // shukravaar" is monthlyDay, said Hinglish.
                    mapped.append(nth)
                } else if ["aakhri", "akhri"].contains(part),
                          index + 1 < parts.count,
                          parts[index + 1] == "din" {
                    // "mahine ke aakhri din subah 9" is the last
                    // day of the month.
                    mapped.append("last"); mapped.append("day")
                    index += 1
                } else if let dom = Self.domFeminine[part],
                          index + 1 < parts.count,
                          ["tareekh", "tarikh"]
                            .contains(parts[index + 1]) {
                    // "har mahine ki pehli tareekh subah 9".
                    mapped.append(dom); index += 1
                } else if part == "har", index + 2 < parts.count,
                          let n = Self.ordinalEvery[parts[index + 1]],
                          ["din", "hafte", "hafta", "mahine", "mahina"]
                            .contains(parts[index + 2]) {
                    // "har doosre din subah 9" is every 2 days,
                    // "har teesre hafte" every 3 weeks, "har
                    // doosre mahine" every 2 months.
                    mapped.append("every"); mapped.append(n)
                    mapped.append(parts[index + 2] == "din"
                        ? "days" : parts[index + 2].hasPrefix("haft")
                        ? "weeks" : "months"); index += 2
                } else if part == "har", index + 1 < parts.count,
                          ["minute", "second"].contains(parts[index + 1]) {
                    // "har minute" is every minute, no count said.
                    mapped.append("every")
                    mapped.append(parts[index + 1]); index += 1
                } else if part == "har", index + 1 < parts.count,
                          parts[index + 1] == "saal" {
                    // "har saal 25 december subah 9" is yearly.
                    mapped.append("yearly"); index += 1
                } else if part == "har", index + 1 < parts.count,
                          ["ghante", "ghanta"].contains(parts[index + 1]) {
                    mapped.append("every"); mapped.append("hour")
                    index += 1
                } else if part == "har", index + 1 < parts.count,
                          ["mahine", "mahina"].contains(parts[index + 1]) {
                    mapped.append("monthly"); index += 1
                } else if ["savere", "savera"].contains(part) {
                    // "subah savere 9" is one morning, said twice.
                    if mapped.last != "morning" {
                        mapped.append("morning")
                    }
                } else if part == "aane", index + 1 < parts.count,
                          ["wale", "wali", "wala"]
                            .contains(parts[index + 1]) {
                    // "aane wale somvaar" is next Monday.
                    mapped.append("next"); index += 1
                } else if ["agle", "agli", "agla"].contains(part),
                          index + 1 < parts.count,
                          parts[index + 1] == "din"
                            || Self.hinglishDayparts[parts[index + 1]]
                                != nil {
                    // "agle din subah 9" / "agli subah 9" is
                    // tomorrow, not a next with no day after it.
                    mapped.append("tomorrow")
                    if parts[index + 1] == "din" { index += 1 }
                } else if ["agle", "agli", "agla"].contains(part) {
                    mapped.append("next")
                } else if ["ghante", "ghanta"].contains(part) {
                    mapped.append("hour")
                } else if part == "din" {
                    // "do din baad" is in 2 days (har din above).
                    mapped.append("day")
                } else if part == "hafte", index + 2 < parts.count,
                          parts[index + 1] == "ke",
                          parts[index + 2] == "din" {
                    // "hafte ke din subah 9" is weekdays at 9.
                    mapped.append("weekdays"); index += 2
                } else if ["hafte", "hafta"].contains(part) {
                    // "ek hafte baad" is in a week (har hafte and
                    // agle hafte are handled around this).
                    mapped.append("week")
                } else if part == "is" || part == "iss" {
                    // "is somvaar subah 9" is this Monday.
                    mapped.append("this")
                } else if ["aadha", "aadhe", "aadhi"].contains(part) {
                    mapped.append("half")
                } else if ["tareekh", "tarikh"].contains(part) {
                    // "1 tareekh" / "mahine ki bees tareekh"
                    // is the 1st/20th of the month.
                    if let last = mapped.last,
                       let n = Int(last)
                           ?? Self.wordNums[last].flatMap(Int.init) {
                        mapped[mapped.count - 1] = "\(n)st"
                    }
                } else {
                    mapped.append(Self.hinglishDayparts[part] ?? part)
                }
                index += 1
            }
            parts = mapped
        }
        // "30 minute baad" / "ek ghante baad": after, said last.
        if parts.count >= 2, parts.last == "baad" {
            parts = ["in"] + Array(parts.dropLast())
        }
        // "pandrah minute mein" / "ek ghante mein": in, said
        // last. "har pandrah minute mein" is every-, mein is
        // grammar there and just drops.
        if parts.count >= 3, parts.last == "mein" {
            parts = ["every", "daily", "weekly", "monthly", "yearly",
                     "weekdays", "weekends"].contains(parts[0])
                ? Array(parts.dropLast())
                : ["in"] + Array(parts.dropLast())
        }
        // "30 minute ke andar" / "do din ke andar": within, last.
        if parts.count >= 3, parts.last == "andar" {
            parts = ["in"] + Array(parts.dropLast())
        }
        // "subah 9 baje roz" is daily said last.
        if parts.count >= 3, parts.last == "daily" {
            parts = ["daily"] + Array(parts.dropLast())
        }
        // "somvaar subah 9 har hafte" / "1 tareekh subah 9 har
        // mahine": the cadence said last is still the cadence.
        if parts.count >= 3, let last = parts.last,
           ["weekly", "monthly", "yearly"].contains(last),
           parts.first != last {
            parts = [last] + Array(parts.dropLast())
        }
        // "at 9pm tomorrow" / "9pm tonight" word order (JS parity).
        if parts.count == 2, ["tomorrow", "tonight"].contains(parts[1]) {
            parts = [parts[1], parts[0]]
        }
        // "agle hafte somvaar subah 9": next week that weekday
        // is the next occurrence the parser below already knows.
        if parts.count >= 3, ["next", "this"].contains(parts[0]),
           parts[1] == "week", Self.dayNames.contains(parts[2]) {
            parts.remove(at: 1)
        }
        // "after 30 minutes" is "in 30m" (JS parity).
        if parts.first == "after" { parts[0] = "in" }
        // "each day 9am" / "each monday" is every- (JS parity).
        if parts.first == "each" { parts[0] = "every" }
        // "every alternate day 9am" / "every second day" = every 2 days.
        if parts.count >= 3, parts[0] == "every",
           ["alternate", "second"].contains(parts[1]), parts[2] == "day" {
            parts = parts.count == 3 ? ["every", "2d"]
                : ["every", "2", "days"] + Array(parts.dropFirst(3))
        }
        if parts.first == "alternate",
           parts.count >= 2, ["day", "days"].contains(parts[1]) {
            parts = ["every", "2", "days"] + Array(parts.dropFirst(2))
        }
        // "end of month" / "start of month" / bare "last day 9am".
        if Array(parts.prefix(3)) == ["end", "of", "month"] {
            parts = ["last", "day", "of", "month"] + Array(parts.dropFirst(3))
        }
        if Array(parts.prefix(4)) == ["end", "of", "the", "month"] {
            parts = ["last", "day", "of", "month"] + Array(parts.dropFirst(4))
        }
        if Array(parts.prefix(3)) == ["start", "of", "month"] {
            parts = ["monthly", "on", "1st"] + Array(parts.dropFirst(3))
        }
        if Array(parts.prefix(4)) == ["start", "of", "the", "month"] {
            parts = ["monthly", "on", "1st"] + Array(parts.dropFirst(4))
        }
        if Array(parts.prefix(2)) == ["last", "day"], parts.count == 3 {
            parts = ["last", "day", "of", "month", parts[2]]
        }
        // "in two hours" / "daily nine am" / "mondays 9am" (JS parity).
        // "on mondays 6pm": plural day is weekly, not a one-shot.
        if parts.count >= 3, parts[0] == "on", Self.pluralDays[parts[1]] != nil {
            parts[0] = "weekly"
        }
        // "twenty five" is 25, not 20 then 5 (which joined into
        // a 205-minute duration once twenty was mapped).
        do {
            let tens = ["twenty", "thirty", "forty", "fifty",
                        "sixty", "seventy", "eighty", "ninety"]
            var joined: [String] = []
            var i = 0
            while i < parts.count {
                if i + 1 < parts.count,
                   ["sau", "hundred"].contains(parts[i + 1]),
                   let one = Self.wordNums[parts[i]],
                   let n = Int(one), (1...9).contains(n) {
                    // "ek sau minute" is 100, not 1 then 100
                    // joined into an 1100-minute duration.
                    joined.append(String(n * 100)); i += 2
                } else if tens.contains(parts[i]), i + 1 < parts.count,
                   let one = Self.wordNums[parts[i + 1]],
                   let ten = Self.wordNums[parts[i]],
                   let o = Int(one), (1...9).contains(o),
                   let t = Int(ten) {
                    joined.append(String(t + o)); i += 2
                } else {
                    joined.append(parts[i]); i += 1
                }
            }
            parts = joined
        }
        parts = parts.map { Self.wordNums[$0] ?? Self.pluralDays[$0] ?? $0 }
        if parts.first == "annually" || parts.first == "annual" {
            parts[0] = "yearly" // "annually dec 25 9am" (JS parity)
        }
        // "daily half past nine am" / "quarter to ten pm": spoken clock.
        // "half past 9am" (attached) is the same spoken clock.
        if let i = parts.firstIndex(where: { $0 == "half" || $0 == "quarter" }),
           i + 2 < parts.count, ["past", "to"].contains(parts[i + 1]),
           parts[i + 2].hasSuffix("am") || parts[i + 2].hasSuffix("pm") {
            parts.insert(String(parts[i + 2].suffix(2)), at: i + 3)
            parts[i + 2] = String(parts[i + 2].dropLast(2))
        }
        if let i = parts.firstIndex(where: { $0 == "half" || $0 == "quarter" }),
           i + 3 < parts.count, ["past", "to"].contains(parts[i + 1]),
           let hour = Int(parts[i + 2]), (1...12).contains(hour),
           ["am", "pm"].contains(parts[i + 3]) {
            let ap = parts[i + 3]
            let spoken: String
            if parts[i] == "half" {
                spoken = "\(hour):30\(ap)"
            } else if parts[i + 1] == "past" {
                spoken = "\(hour):15\(ap)"
            } else {
                let prev = (hour + 11) % 12 == 0 ? 12 : (hour + 11) % 12
                spoken = "\(prev):45" + (hour == 12 ? (ap == "am" ? "pm" : "am") : ap)
            }
            parts.replaceSubrange(i...(i + 3), with: [spoken])
        }
        // "fortnightly 9am" / "every 2 weeks 9am" / "quarterly 9am".
        if parts.first == "fortnightly" {
            parts = parts.count == 1 ? ["every", "14d"]
                : ["every", "14", "days"] + Array(parts.dropFirst())
        }
        if parts.count == 4, parts[0] == "every",
           ["week", "weeks"].contains(parts[2]),
           let n = Int(parts[1]) {
            parts = ["every", "\(n * 7)", "days", parts[3]]
        }
        if parts.first == "quarterly" {
            parts = ["every", "3", "months"] +
                (parts.count == 1 ? ["9:00am"] : Array(parts.dropFirst()))
        }
        // "this evening" is tonight at the evening hour.
        if parts.count == 2, parts[0] == "this",
           let when = ["morning": "9:00am", "afternoon": "2:00pm",
                       "evening": "6:00pm", "night": "9:00pm"][parts[1]] {
            parts = ["tonight", when]
        }
        // "daily 9 in the morning" / "friday 6 in the evening".
        if let i = parts.firstIndex(of: "in"), i > 0, i + 2 < parts.count,
           parts[i + 1] == "the",
           ["morning", "afternoon", "evening", "night"].contains(parts[i + 2]) {
            parts[i - 1] += parts[i + 2] == "morning" ? "am" : "pm"
            parts.removeSubrange(i...(i + 2))
        }
        // "9am every monday" / "weekly on monday" / "every week on
        // monday" / "on weekdays 9am" word order (JS parity).
        if parts.count == 3, ["every", "on"].contains(parts[1]),
           Self.dayNames.contains(parts[2]) {
            parts = ["weekly", parts[2], parts[0]]
        }
        if parts.count == 4, parts[0] == "weekly", parts[1] == "on" {
            parts.remove(at: 1)
        }
        if parts.count == 5, parts[0] == "every", parts[1] == "week",
           parts[2] == "on" {
            parts = ["weekly", parts[3], parts[4]]
        }
        if parts.count >= 3, parts[0] == "on",
           ["weekday", "weekdays", "weekend", "weekends"].contains(parts[1]) {
            parts.removeFirst()
        }
        // "every friday evening" / "monday evening": weekly daypart.
        let daypartTime = Self.daypartTime
        if let when = parts.last.flatMap({ daypartTime[$0] }) {
            if parts.count == 2, Self.dayNames.contains(parts[0]) {
                parts = ["weekly", parts[0], when]
            } else if parts.count == 3, parts[0] == "every",
                      Self.dayNames.contains(parts[1]) {
                parts = ["weekly", parts[1], when]
            }
        }
        // "monday morning 8am" / "every monday morning 8" /
        // "next monday morning": daypart + day (JS parity).
        if parts.count == 3, Self.dayNames.contains(parts[0]),
           daypartTime[parts[1]] != nil {
            var t = parts[2]
            if !t.hasSuffix("am"), !t.hasSuffix("pm"),
               Int(t) != nil || t.contains(":") {
                t += daypartTime[parts[1]]!.hasSuffix("am") ? "am" : "pm"
            }
            parts = ["weekly", parts[0], t]
        }
        if parts.count == 4, parts[0] == "every",
           Self.dayNames.contains(parts[1]), daypartTime[parts[2]] != nil {
            var t = parts[3]
            if !t.hasSuffix("am"), !t.hasSuffix("pm"),
               Int(t) != nil || t.contains(":") {
                t += daypartTime[parts[2]]!.hasSuffix("am") ? "am" : "pm"
            }
            parts = ["weekly", parts[1], t]
        }
        if parts.count == 3, ["next", "this", "on"].contains(parts[0]),
           Self.dayNames.contains(parts[1]),
           let when = daypartTime[parts[2]] {
            parts = [parts[0], parts[1], when]
        }
        // "weekday mornings 8am": daypart named, time given anyway.
        if parts.count == 3,
           ["weekday", "weekdays", "weekend", "weekends"].contains(parts[0]),
           daypartTime[parts[1]] != nil {
            var t = parts[2]
            if !t.hasSuffix("am"), !t.hasSuffix("pm"),
               Int(t) != nil || t.contains(":") {
                t += daypartTime[parts[1]]!.hasSuffix("am")
                    ? "am" : "pm"
            }
            parts = [(parts[0].hasSuffix("s") ? parts[0] : parts[0] + "s"),
                     t]
        }
        // "in an hour and a half" / "every 2 hours and a half".
        if parts.count >= 5, ["every", "in"].contains(parts[0]),
           Array(parts.suffix(3)) == ["and", "a", "half"],
           parts.contains("hour") || parts.contains("hours") {
            let n = parts.first(where: { Int($0) != nil }) ?? "1"
            parts = [parts[0], n + "h30m"]
        }
        // "daily 09:00 hrs": a time with a unit tail, not a duration.
        if parts.count >= 3, ["hrs", "hr", "hours"].contains(parts.last ?? ""),
           ["daily", "weekday", "weekdays", "weekend", "weekends",
            "tomorrow", "tonight"].contains(parts[0]) {
            parts.removeLast()
        }
        // Daypart+hour collapse before the monthly canonical
        // below: it bailed nil on [monthly, 1st, morning, 9]
        // ("har mahine ki pehli tareekh subah 9") before the
        // later collapse ever ran.
        if parts.count >= 3,
           let when = daypartTime[parts[parts.count - 2]],
           let hour = Int(parts[parts.count - 1]
               .split(separator: ":").first ?? ""),
           (1...12).contains(hour),
           !parts[parts.count - 1].hasSuffix("am"),
           !parts[parts.count - 1].hasSuffix("pm") {
            parts[parts.count - 1] += when.hasSuffix("am") ? "am" : "pm"
            parts.remove(at: parts.count - 2)
            if parts == ["every", parts[1]] { parts[0] = "daily" }
        }
        // Monthly said plainly (JS parity): canonicalise to the
        // "monthly on the N time" shape the parser below knows.
        if parts.contains("last"), parts.contains("day"),
           parts.contains("month") || parts.contains("monthly") {
            parts = ["monthly", "on", "the", "31st", parts.last ?? ""]
        } else if let of = parts.firstIndex(of: "of"), of > 0,
                  parts.contains("month") {
            // "on 1st of every month 9am" / "1st of the month 9am"
            let dom = parts[of - 1] == "first" ? "1st" : parts[of - 1]
            parts = ["monthly", "on", "the", dom, parts.last ?? ""]
        } else {
            if let i = parts.firstIndex(of: "first"),
               parts.contains("month") || parts.contains("monthly") {
                parts[i] = "1st" // "every month on the first 9am"
            }
            // "monthly on 1st 9am" (no "the")
            if parts.count == 4, parts[0] == "monthly", parts[1] == "on" {
                parts.insert("the", at: 2)
            }
            if parts.count == 5, parts[0] == "every", parts[1] == "month",
               parts[2] == "on", parts[3] != "the" {
                parts.insert("the", at: 3)
            }
        }
        // "9am daily" / "9am weekdays" / "9am every day" word order.
        if parts.count == 2,
           ["daily", "weekday", "weekdays", "weekend", "weekends"]
               .contains(parts[1]) {
            parts = [parts[1], parts[0]]
        }
        if parts.count == 3, parts[1] == "every", parts[2] == "day" {
            parts = ["daily", parts[0]]
        }
        // "mornings 9am" / "daily morning 9": daypart says am/pm.
        if parts.count == 2 || parts.count == 3,
           let when = daypartTime[parts[parts.count - 2]],
           parts.count == 2 || parts[0] == "daily" {
            var t = parts[parts.count - 1]
            if !t.hasSuffix("am"), !t.hasSuffix("pm") {
                t += when.hasSuffix("am") ? "am" : "pm"
            }
            parts = ["daily", t]
        }
        // "tomorrow morning" / "every evening" / "weekday mornings":
        // morning 9, afternoon 2, evening 6, night 9 (JS parity).
        let daypart = Self.daypartTime
        if parts.count == 2, let when = daypart[parts[1]],
           ["tomorrow", "daily", "weekday", "weekdays",
            "weekend", "weekends", "parso", "narso"].contains(parts[0]) {
            parts = [parts[0], when]
        }
        if parts.count == 2, parts[0] == "every",
           let when = daypart[parts[1]] {
            parts = ["daily", when]
        }
        if parts.count == 3, parts[0] == "every",
           ["day", "weekday", "weekend"].contains(parts[1]),
           let when = daypart[parts[2]] {
            parts = [parts[1] == "day" ? "daily" : parts[1] + "s", when]
        }
        // "every morning at 9" / "tomorrow night 9": the daypart
        // already says am or pm (JS parity).
        if parts.count >= 3,
           let when = daypart[parts[parts.count - 2]],
           let hour = Int(parts[parts.count - 1]
               .split(separator: ":").first ?? ""),
           (1...12).contains(hour),
           !parts[parts.count - 1].hasSuffix("am"),
           !parts[parts.count - 1].hasSuffix("pm") {
            // "tomorrow evening 6:30" (saade chhe) too, not
            // only the bare hour.
            parts[parts.count - 1] += when.hasSuffix("am") ? "am" : "pm"
            parts.remove(at: parts.count - 2)
            if parts == ["every", parts[1]] { parts[0] = "daily" }
        }
        // "tonight 9" is 9pm; tonight 12 stays ambiguous.
        if parts.count == 2, parts[0] == "tonight",
           let hour = Int(parts[1]), (1...11).contains(hour) {
            parts[1] += "pm"
        }
        if parts == ["every", "other", "day"] { parts = ["every", "2d"] }
        // "every 2nd day" is every 2d (JS parity).
        if parts.count == 3, parts[0] == "every", parts[2] == "day",
           let n = Int(parts[1].filter { $0.isNumber }),
           ["st", "nd", "rd", "th"].contains(String(parts[1].suffix(2))) {
            parts = ["every", "\(n)d"]
        }
        if parts.count >= 2, ["every", "in"].contains(parts[0]),
           ["fortnight", "month"].contains(parts.last ?? "") {
            let bare = parts.count == 2
            let a = parts.count == 3 && ["a", "an"].contains(parts[1])
            if bare || a {
                parts = [parts[0], parts.last == "month" ? "30d" : "14d"]
            }
        }
        if parts == ["every", "hour"] || parts == ["hourly"] {
            parts = ["every", "1h"] // "every hour" is how people say it
        }
        // "in an hour" / "every half hour" (schedule.js parity).
        if parts.count == 3, ["every", "in"].contains(parts[0]),
           ["a", "an"].contains(parts[1]), parts[2] == "hour" {
            parts = [parts[0], "1h"]
        }
        // "in a minute" / "in a day" / "every minute" (schedule.js parity).
        if parts.count == 3, ["every", "in"].contains(parts[0]),
           ["a", "an"].contains(parts[1]),
           ["minute", "day", "week"].contains(parts[2]) {
            parts = [parts[0], "1" + String(parts[2].prefix(1))]
        }
        if parts == ["every", "minute"] { parts = ["every", "1m"] }
        if parts.count == 4, ["every", "in"].contains(parts[0]),
           parts[1] == "half", ["a", "an"].contains(parts[2]), parts[3] == "hour" {
            parts = [parts[0], "30m"]
        }
        if parts.count == 3, ["every", "in"].contains(parts[0]),
           parts[1] == "half", parts[2] == "hour" {
            parts = [parts[0], "30m"]
        }
        if let last = parts.last, last == "am" || last == "pm", parts.count > 1 {
            parts[parts.count - 2] += last
            parts.removeLast()
        }
        // "every monday 9am" / "every weekday" (schedule.js parity).
        if parts.count == 3, parts[0] == "every" {
            if ["weekday", "weekdays"].contains(parts[1]) {
                parts = ["weekdays", parts[2]]
            } else if ["weekend", "weekends"].contains(parts[1]) {
                parts = ["weekends", parts[2]]
            } else if Self.dayNames.contains(parts[1]) {
                parts = ["weekly", parts[1], parts[2]]
            }
        }
        func time(_ value: String) -> (Int, Int)? {
            if value == "noon" { return (12, 0) }
            if value == "midnight" { return (0, 0) }
            var value = value, ampm: String? = nil
            if value.hasSuffix("am") || value.hasSuffix("pm") {
                ampm = String(value.suffix(2)); value = String(value.dropLast(2))
            }
            // "daily 2100" / "weekdays 0930": military HHMM (JS parity).
            if ampm == nil, value.count == 4,
               value.allSatisfy({ $0.isNumber }),
               let hour = Int(value.prefix(2)),
               let minute = Int(value.suffix(2)),
               (0...23).contains(hour), (0...59).contains(minute) {
                return (hour, minute)
            }
            // "9.30am" is how people write it too (schedule.js parity).
            let bits = value.split(whereSeparator: { $0 == ":" || $0 == "." })
                .map(String.init)
            guard bits.count == 1 || bits.count == 2, var hour = Int(bits[0]),
                  let minute = bits.count == 2 ? Int(bits[1]) : 0,
                  (0...59).contains(minute) else { return nil }
            if let ampm {
                guard (1...12).contains(hour) else { return nil }
                if ampm == "pm", hour != 12 { hour += 12 }
                if ampm == "am", hour == 12 { hour = 0 }
            } else {
                // Bare "daily 9" is am or pm? Require minutes or am/pm,
                // except 0 and 13-23 which can only be 24h ("daily 21").
                // Dot form needs am/pm too ("9.30" alone is a decimal).
                guard (0...23).contains(hour), !value.contains("."),
                      bits.count == 2 || hour == 0 || hour > 12
                else { return nil }
            }
            return (hour, minute)
        }
        // "next friday 9am" / "this friday" / "on friday": one-shot
        // on that weekday's next occurrence (JS parity).
        if parts.count == 3, ["next", "this", "on"].contains(parts[0]) {
            guard let day = Self.dayMap[parts[1]],
                  let (hour, minute) = time(parts[2]) else { return nil }
            return .onceDay(day: day, hour: hour, minute: minute)
        }
        // "parso subah 9 baje": day after tomorrow, one shot.
        // "narso" is the day after that.
        if parts.count == 2, ["parso", "narso"].contains(parts[0]) {
            guard let (hour, minute) = time(parts[1]) else { return nil }
            return .onceIn(days: parts[0] == "narso" ? 3 : 2,
                           months: 0, hour: hour, minute: minute)
        }
        if parts.count == 2, (parts[0] == "tomorrow" || parts[0] == "tonight") {
            guard let (hour, minute) = time(parts[1]) else { return nil }
            return parts[0] == "tonight"
                ? .tonight(hour: hour, minute: minute)
                : .tomorrow(hour: hour, minute: minute)
        }
        // "monthly on the 1st 9am" / "on the 1st 9am" / "every month
        // 9am": rent/payday routines are monthly (JS parity).
        do {
            var rest = parts
            if rest.first == "monthly" { rest.removeFirst() }
            else if rest.count >= 2, rest[0] == "every", rest[1] == "month" {
                rest.removeFirst(2)
            }
            if rest != parts || (parts.first == "on") {
                var dom = 1
                if rest.count >= 3, rest[0] == "on", rest[1] == "the" {
                    dom = Int(rest[2].filter { $0.isNumber }) ?? 0
                    rest.removeFirst(3)
                } else if rest.count == 2,
                          ["st", "nd", "rd", "th"].contains(
                            String(rest[0].suffix(2))),
                          let n = Int(rest[0].filter { $0.isNumber }) {
                    // "monthly 15th 9am" (JS parity).
                    dom = n
                    rest.removeFirst()
                }
                if rest.count == 1, (1...31).contains(dom),
                   let (hour, minute) = time(rest[0]) {
                    return .monthly(dom: dom, hour: hour, minute: minute)
                }
                // "monthly first monday 9am" is monthlyDay below,
                // not a bad monthly: only bail on other shapes.
                let nthDay = rest.count >= 2
                    && Self.nthMap[rest[0]] != nil
                    && Self.dayMap[rest[1]] != nil
                if !nthDay, (parts.first == "monthly"
                    || (parts.count >= 2 && parts[0] == "every" && parts[1] == "month")) {
                    return nil
                }
            }
        }
        // Bare "15th 9am" / "every 15th 9am" is monthly (JS parity).
        do {
            var rest = parts
            if rest.first == "every" { rest.removeFirst() }
            if rest.count == 2,
               ["st", "nd", "rd", "th"].contains(String(rest[0].suffix(2))),
               let dom = Int(rest[0].filter { $0.isNumber }),
               (1...31).contains(dom), let (hour, minute) = time(rest[1]) {
                return .monthly(dom: dom, hour: hour, minute: minute)
            }
        }
        // "first monday of month 9am" / "last friday 9am" (JS parity).
        do {
            var rest = parts
            if Array(rest.prefix(2)) == ["every", "month"]
                || rest.first == "monthly" {
                rest = Array(rest.dropFirst(rest.first == "monthly" ? 1 : 2))
            }
            // "pehle somvaar har mahine subah 9": cadence last.
            rest = rest.filter { $0 != "monthly" }
            if rest.first == "every" { rest.removeFirst() }
            if rest.count >= 3, let nth = Self.nthMap[rest[0]],
               let day = Self.dayMap[rest[1]],
               let (hour, minute) = time(rest.last ?? ""),
               rest.count == 3
                || Array(rest[2..<(rest.count - 1)]) == ["of", "month"]
                || Array(rest[2..<(rest.count - 1)]) == ["of", "the", "month"] {
                return .monthlyDay(nth: nth, day: day,
                                   hour: hour, minute: minute)
            }
        }
        // "jan 1 9am" / "25 dec 9am" / "yearly dec 25" (JS parity).
        do {
            var rest = parts
            if rest.first == "yearly" { rest.removeFirst() }
            if Array(rest.prefix(2)) == ["every", "year"] {
                rest = Array(rest.dropFirst(2))
            }
            if rest.first == "on" { rest.removeFirst() }
            if rest.count == 3, let (hour, minute) = time(rest[2]) {
                let domOf = { (v: String) in
                    Int(v.filter { $0.isNumber }) }
                if let month = Self.months[rest[0]], let dom = domOf(rest[1]),
                   (1...Self.maxDom[month - 1]).contains(dom) {
                    return .yearly(month: month, dom: dom,
                                   hour: hour, minute: minute)
                }
                if let month = Self.months[rest[1]], let dom = domOf(rest[0]),
                   (1...Self.maxDom[month - 1]).contains(dom) {
                    return .yearly(month: month, dom: dom,
                                   hour: hour, minute: minute)
                }
            }
        }
        // "2026-12-25 9am" dated one-shot; "next week/month 9am".
        if parts.count == 2 {
            let bits = parts[0].split(separator: "-").map(String.init)
            if bits.count == 3, bits[0].count == 4,
               let y = Int(bits[0]), let month = Int(bits[1]),
               let dom = Int(bits[2]), (1...12).contains(month),
               (1...31).contains(dom),
               let (hour, minute) = time(parts[1]) {
                return .onceDate(year: y, month: month, dom: dom,
                                 hour: hour, minute: minute)
            }
        }
        if parts.count == 3, parts[0] == "next",
           ["week", "month"].contains(parts[1]),
           let (hour, minute) = time(parts[2]) {
            return parts[1] == "week"
                ? .onceIn(days: 7, months: 0, hour: hour, minute: minute)
                : .onceIn(days: 0, months: 1, hour: hour, minute: minute)
        }
        // "every 3 months 9am" / "quarterly 9am" (JS parity).
        if parts.count == 4, parts[0] == "every",
           ["month", "months"].contains(parts[2]),
           let n = Int(parts[1]), (1...12).contains(n),
           let (hour, minute) = time(parts[3]) {
            return .everyMonths(n: n, hour: hour, minute: minute)
        }
        // "25/12/2026 9am" / "12/25/2026 9am" / "2026/12/25 9am":
        // ambiguous 05/06/2026 refuses (JS parity).
        if parts.count == 2 {
            let bits = parts[0].split(whereSeparator: { $0 == "/" || $0 == "-" })
                .map(String.init)
            if bits.count == 3, let a = Int(bits[0]), let b = Int(bits[1]),
               let c = Int(bits[2]),
               let (hour, minute) = time(parts[1]) {
                var y = 0, month = 0, dom = 0
                if bits[0].count == 4 { y = a; month = b; dom = c }
                else if a > 12 { dom = a; month = b; y = c }
                else if b > 12 { month = a; dom = b; y = c }
                if y > 0, (1...12).contains(month), (1...31).contains(dom) {
                    return .onceDate(year: y, month: month, dom: dom,
                                     hour: hour, minute: minute)
                }
                if bits[2].count == 4 || bits[0].count == 4 { return nil }
            }
        }
        // "every 2 days 9am" / "every other day 9am": a cadence with a
        // time of day, not every 48h drifting (JS parity).
        if parts.count == 4, parts[0] == "every",
           ["day", "days"].contains(parts[2]),
           let (hour, minute) = time(parts[3]) {
            let n = parts[1] == "other" ? 2 : Int(parts[1]) ?? 0
            guard (1...62).contains(n) else { return nil }
            return n == 1 ? .daily(hour: hour, minute: minute)
                : .everyDays(n: n, hour: hour, minute: minute)
        }
        // "every monday and friday 9am" / "mon, wed, fri 9am" (JS parity).
        // "mon-fri" / "monday to friday" / "tue/thu" are the same set
        // said shorter; a bare "monday 9am" is weekly.
        if parts.count >= 2, let (hour, minute) = time(parts.last ?? "") {
            var toks: [String] = []
            for part in parts.dropLast() {
                toks += part.split(whereSeparator: { $0 == "," || $0 == "/" })
                    .map(String.init)
            }
            // "har somvaar aur budhvaar" / "somvaar se
            // shukravaar": weekly/aur grammar, se is the range.
            toks = toks.filter { $0 != "every" && $0 != "and"
                && $0 != "weekly" && $0 != "aur"
                && $0 != "tak" && $0 != "dono" && !$0.isEmpty }
            var days: [Int] = []
            var ok = !toks.isEmpty
            var i = 0
            while ok && i < toks.count {
                let range = toks[i].split(separator: "-").map(String.init)
                let isRange = range.count == 2
                let to = i + 2 < toks.count
                    && ["to", "se"].contains(toks[i + 1])
                let a = isRange ? range[0] : toks[i]
                let b: String? = isRange ? range[1] : (to ? toks[i + 2] : nil)
                guard let da = Self.dayMap[a],
                      b == nil || Self.dayMap[b ?? ""] != nil else {
                    ok = false; break
                }
                if let b, let db = Self.dayMap[b] {
                    var d = da
                    while true {
                        days.append(d)
                        if d == db { break }
                        d = d % 7 + 1
                    }
                    if to { i += 2 }
                } else {
                    days.append(da)
                }
                i += 1
            }
            if ok && !days.isEmpty {
                let uniq = Array(Set(days))
                return uniq.count == 1
                    ? .weekly(day: uniq[0], hour: hour, minute: minute)
                    : .days(uniq, hour: hour, minute: minute)
            }
        }
        switch parts.count {
        case 2 where parts[0] == "daily" || parts[0] == "weekdays" || parts[0] == "weekday"
            || parts[0] == "weekends" || parts[0] == "weekend":
            guard let (hour, minute) = time(parts[1]) else { return nil }
            if parts[0] == "daily" { return .daily(hour: hour, minute: minute) }
            return parts[0].hasPrefix("weekend")
                ? .weekends(hour: hour, minute: minute)
                : .weekdays(hour: hour, minute: minute)
        case 3 where parts[0] == "every" && parts[1] == "day":
            guard let (hour, minute) = time(parts[2]) else { return nil }
            return .daily(hour: hour, minute: minute)
        case 3 where parts[0] == "weekly":
            guard let day = Self.dayMap[parts[1]],
                  let (hour, minute) = time(parts[2]) else { return nil }
            return .weekly(day: day, hour: hour, minute: minute)
        case 2...7 where parts[0] == "every" || parts[0] == "in":
            // "in 30m", "in 30 minutes" and compound "in 1h30m" /
            // "every 2 hours 30 minutes" all parse (schedule.js parity).
            var rest = parts.dropFirst().joined()
            var seconds = 0.0, chunks = 0
            var lastWasHour = false
            while !rest.isEmpty {
                // "in 1.5h" / "every 0.5 hours" like JS. Cap the digits
                // before multiplying: a huge amount overflowed and
                // trapped the app instead of returning nil.
                let digits = rest.prefix(while: { $0.isNumber || $0 == "." })
                guard !digits.isEmpty, digits.count <= 8,
                      digits.filter({ $0 == "." }).count <= 1,
                      let amount = Double(digits), amount >= 0, // "0h30m" like JS
                      chunks < 3 else { return nil }
                rest = String(rest.dropFirst(digits.count))
                guard let (word, mult) = Self.units.first(where: { rest.hasPrefix($0.0) })
                else { return nil }
                seconds += (amount * Double(mult)).rounded()
                chunks += 1
                lastWasHour = mult == 3600
                rest = String(rest.dropFirst(word.count))
                // "in 1h15": bare trailing number after hours is minutes.
                if lastWasHour, !rest.isEmpty, rest.count <= 2,
                   rest.allSatisfy({ $0.isNumber }), let mins = Double(rest) {
                    seconds += mins * 60
                    rest = ""
                }
            }
            // 31d cap like JS: "in 2 weeks" is a real ask, a year is a
            // typo. "in 45 seconds" is real; every- keeps the 1m floor.
            guard seconds >= (parts[0] == "in" ? 1 : 60),
                  seconds <= 31 * 24 * 3600 else { return nil }
            return parts[0] == "in"
                ? .once(seconds: seconds)
                : .every(seconds: seconds)
        default:
            return nil
        }
    }

    /// Next fire time strictly after `from`, or nil for a bad spec.
    static func nextRun(_ spec: Spec, after from: Date) -> Date? {
        switch spec {
        case .once(let seconds), .every(let seconds):
            return from.addingTimeInterval(seconds)
        case .everyDays(let n, let hour, let minute):
            let calendar = Calendar.current
            guard var day = calendar.date(
                bySettingHour: hour, minute: minute, second: 0, of: from)
            else { return nil }
            if day <= from {
                guard let next = calendar.date(byAdding: .day, value: n, to: day)
                else { return nil }
                day = next
            }
            return day
        case .everyMonths(let n, let hour, let minute):
            let calendar = Calendar.current
            guard var day = calendar.date(
                bySettingHour: hour, minute: minute, second: 0, of: from)
            else { return nil }
            if day <= from {
                guard let next = calendar.date(byAdding: .month, value: n, to: day)
                else { return nil }
                day = next
            }
            return day
        case .monthly(let dom, let hour, let minute):
            // dom 31 in February clamps to the 28th, not skipped (JS).
            let calendar = Calendar.current
            for i in 0..<3 {
                guard let base = calendar.date(
                    byAdding: .month, value: i,
                    to: calendar.date(from: calendar.dateComponents(
                        [.year, .month], from: from)) ?? from),
                      let last = calendar.range(
                        of: .day, in: .month, for: base)?.count,
                      let candidate = calendar.date(
                        bySettingHour: hour, minute: minute, second: 0,
                        of: calendar.date(byAdding: .day,
                                          value: min(dom, last) - 1, to: base) ?? base)
                else { return nil }
                if candidate > from { return candidate }
            }
            return nil
        case .monthlyDay(let nth, let day, let hour, let minute):
            let calendar = Calendar.current
            for i in 0..<4 {
                guard let base = calendar.date(
                    byAdding: .month, value: i,
                    to: calendar.date(from: calendar.dateComponents(
                        [.year, .month], from: from)) ?? from),
                      let last = calendar.range(
                        of: .day, in: .month, for: base)?.count
                else { return nil }
                let dom: Int
                if nth == -1 {
                    guard let lastDate = calendar.date(
                        byAdding: .day, value: last - 1, to: base)
                    else { return nil }
                    let weekday = calendar.component(.weekday, from: lastDate)
                    dom = last - ((weekday - day + 7) % 7)
                } else {
                    let weekday = calendar.component(.weekday, from: base)
                    dom = 1 + ((day - weekday + 7) % 7) + (nth - 1) * 7
                    if dom > last { continue }
                }
                guard let date = calendar.date(
                    byAdding: .day, value: dom - 1, to: base),
                      let candidate = calendar.date(
                        bySettingHour: hour, minute: minute, second: 0,
                        of: date) else { return nil }
                if candidate > from { return candidate }
            }
            return nil
        case .yearly(let month, let dom, let hour, let minute):
            let calendar = Calendar.current
            for i in 0..<3 {
                let year = calendar.component(.year, from: from) + i
                guard let base = calendar.date(from: DateComponents(
                        year: year, month: month, day: 1)),
                      let last = calendar.range(
                        of: .day, in: .month, for: base)?.count,
                      let candidate = calendar.date(from: DateComponents(
                        year: year, month: month, day: min(dom, last),
                        hour: hour, minute: minute))
                else { return nil }
                if candidate > from { return candidate }
            }
            return nil
        case .onceDate(let year, let month, let dom, let hour, let minute):
            let calendar = Calendar.current
            guard let candidate = calendar.date(from: DateComponents(
                    year: year, month: month, day: dom,
                    hour: hour, minute: minute)),
                  calendar.component(.month, from: candidate) == month,
                  calendar.component(.day, from: candidate) == dom,
                  candidate > from else { return nil }
            return candidate
        case .onceIn(let days, let months, let hour, let minute):
            let calendar = Calendar.current
            guard let shifted = calendar.date(
                    byAdding: months > 0 ? .month : .day,
                    value: months > 0 ? months : days, to: from)
            else { return nil }
            return calendar.date(bySettingHour: hour, minute: minute,
                                 second: 0, of: shifted)
        case .tomorrow(let hour, let minute):
            let calendar = Calendar.current
            guard let day = calendar.date(byAdding: .day, value: 1,
                                          to: calendar.startOfDay(for: from))
            else { return nil }
            return calendar.date(bySettingHour: hour, minute: minute,
                                 second: 0, of: day)
        case .daily(let hour, let minute), .tonight(let hour, let minute),
             .weekdays(let hour, let minute),
             .weekends(let hour, let minute),
             .weekly(_, let hour, let minute),
             .onceDay(_, let hour, let minute),
             .days(_, let hour, let minute):
            let calendar = Calendar.current
            var day = calendar.startOfDay(for: from)
            for _ in 0..<8 {
                let weekday = calendar.component(.weekday, from: day)
                let okDay: Bool
                switch spec {
                case .daily, .tonight: okDay = true
                case .weekdays: okDay = weekday >= 2 && weekday <= 6
                case .weekends: okDay = weekday == 1 || weekday == 7
                case .weekly(let wanted, _, _): okDay = weekday == wanted
                case .onceDay(let wanted, _, _): okDay = weekday == wanted
                case .days(let wanted, _, _): okDay = wanted.contains(weekday)
                default: okDay = false
                }
                if okDay,
                   let candidate = calendar.date(
                       bySettingHour: hour, minute: minute, second: 0, of: day),
                   candidate > from {
                    return candidate
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day)
                else { return nil }
                day = next
            }
            return nil
        }
    }

    /// nextAt is stored ISO/UTC; show local time or "daily 09:00" reads
    /// back as 03:30 to a user in IST (shared/schedule.js localStamp).
    static func localStamp(_ iso: String) -> String {
        guard let date = isoFormatter.date(from: iso)
        else { return String(iso.prefix(40)) }
        return stampFormatter.string(from: date)
    }

    static func add(name: String, spec: String, now: Date = Date()) -> String {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "error: schedule needs a routine name"
        }
        guard let parsed = parse(spec), let next = nextRun(parsed, after: now) else {
            return "error: schedule format is \"daily 09:00\", \"weekdays 09:30\", " +
                "\"weekends 10:00\", \"weekly mon 18:00\", \"every 2h\", \"in 30m\", \"in 1h30m\" or \"tomorrow 09:00\""
        }
        let entry = Entry(name: Routines.key(name),
                          // Flattened: an internal newline in the
                          // stored spec forged list() rows.
                          spec: spec.split(
                              whereSeparator: { $0.isWhitespace })
                              .joined(separator: " ").lowercased(),
                          nextAt: isoFormatter.string(from: next))
        var entries = load().filter { $0.name != entry.name }
        guard entries.count < 100 else {
            return "error: too many schedules (max 100)"
        }
        entries.append(entry)
        save(entries)
        return "scheduled \"\(entry.name)\" (\(entry.spec)), next run " +
            localStamp(entry.nextAt)
    }

    static func cancel(name: String) -> String {
        let entries = load()
        let key = Routines.key(name)
        let kept = entries.filter { $0.name != key }
        guard kept.count != entries.count else {
            return "error: no schedule named \(key)"
        }
        save(kept)
        return "cancelled schedule \"\(key)\""
    }

    static func list() -> String {
        let entries = load()
        if entries.isEmpty { return "No routines scheduled" }
        return entries.map { entry in
            "\(entry.name) — \(entry.spec), next " + localStamp(entry.nextAt)
        }.joined(separator: "\n")
    }

    /// Entries due at `now`; reschedules recurring ones, drops one-shots.
    /// A missed run (app closed) fires once on next check, not in a burst.
    static func due(now: Date = Date()) -> [Entry] {
        var fired: [Entry] = []
        var kept: [Entry] = []
        var droppedInvalid = false
        for var entry in load() {
            // Parsed once: due() used to parse every spec twice,
            // once to validate and again to reschedule.
            guard let next = isoFormatter.date(from: entry.nextAt),
                  let parsed = parse(entry.spec) else {
                droppedInvalid = true
                continue
            }
            if next > now {
                kept.append(entry)
                continue
            }
            fired.append(entry)
            do {
                if case .once = parsed { continue }
                if case .tomorrow = parsed { continue }
                if case .tonight = parsed { continue }
                if case .onceDay = parsed { continue }
                if case .onceDate = parsed { continue }
                if case .onceIn = parsed { continue }
                if let next = nextRun(parsed, after: now) {
                    entry.nextAt = isoFormatter.string(from: next)
                    kept.append(entry)
                }
            }
        }
        // Save also when invalid entries were dropped, or due()
        // re-parsed and re-dropped them every 30 s forever.
        if !fired.isEmpty || droppedInvalid { save(kept) }
        return fired
    }
}
