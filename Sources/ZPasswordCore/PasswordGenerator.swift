import Foundation
import Security

// MARK: - Generator Options

public enum PasswordGeneratorMode: String, CaseIterable, Identifiable, Sendable {
    case random
    case passphrase

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .random: return "随机强密码"
        case .passphrase: return "易记短语密码"
        }
    }
}

public struct RandomPasswordOptions: Equatable, Sendable {
    public var length: Int
    public var includeUppercase: Bool
    public var includeLowercase: Bool
    public var includeDigits: Bool
    public var includeSymbols: Bool
    public var excludeAmbiguous: Bool
    public var customSymbols: String

    public static let defaultSymbols = "!@#$%^&*()-_=+[]{}:;,.?"

    public init(
        length: Int = 20,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true,
        excludeAmbiguous: Bool = true,
        customSymbols: String = RandomPasswordOptions.defaultSymbols
    ) {
        self.length = min(max(length, 6), 128)
        self.includeUppercase = includeUppercase
        self.includeLowercase = includeLowercase
        self.includeDigits = includeDigits
        self.includeSymbols = includeSymbols
        self.excludeAmbiguous = excludeAmbiguous
        self.customSymbols = customSymbols
    }
}

public struct PassphraseOptions: Equatable, Sendable {
    public var wordCount: Int
    public var separator: String
    public var capitalizeWords: Bool
    public var includeNumber: Bool

    public init(
        wordCount: Int = 5,
        separator: String = "-",
        capitalizeWords: Bool = true,
        includeNumber: Bool = true
    ) {
        self.wordCount = min(max(wordCount, 3), 12)
        self.separator = separator
        self.capitalizeWords = capitalizeWords
        self.includeNumber = includeNumber
    }
}

// MARK: - Password Strength Assessment

public enum PasswordStrengthLevel: Int, Comparable, Sendable {
    case veryWeak = 0
    case weak = 1
    case fair = 2
    case strong = 3
    case veryStrong = 4

    public static func < (lhs: PasswordStrengthLevel, rhs: PasswordStrengthLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var displayName: String {
        switch self {
        case .veryWeak: return "极弱"
        case .weak: return "较弱"
        case .fair: return "中等"
        case .strong: return "强"
        case .veryStrong: return "极强"
        }
    }

    public var scoreFraction: Double {
        switch self {
        case .veryWeak: return 0.15
        case .weak: return 0.35
        case .fair: return 0.60
        case .strong: return 0.82
        case .veryStrong: return 1.0
        }
    }
}

public struct PasswordStrengthReport: Equatable, Sendable {
    public let level: PasswordStrengthLevel
    public let entropyBits: Double
    public let crackTimeDescription: String
    public let warnings: [String]
}

// MARK: - Cryptographically Secure Random Helper

private enum SecureRandom {
    /// Unbiased uniform integer in `[0, upperBound)` using rejection sampling over `SecRandomCopyBytes`.
    static func uniformInt(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        let bound = UInt64(upperBound)
        let limit = UInt64.max - (UInt64.max % bound)
        while true {
            var value: UInt64 = 0
            let status = withUnsafeMutableBytes(of: &value) { ptr in
                SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt64>.size, ptr.baseAddress!)
            }
            if status == errSecSuccess && value < limit {
                return Int(value % bound)
            }
        }
    }

    static func shuffle<T>(_ array: inout [T]) {
        guard array.count > 1 else { return }
        for i in stride(from: array.count - 1, through: 1, by: -1) {
            let j = uniformInt(upperBound: i + 1)
            if i != j {
                array.swapAt(i, j)
            }
        }
    }
}

// MARK: - Password Generator

public enum PasswordGenerator {
    private static let uppercaseAll = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    private static let lowercaseAll = Array("abcdefghijklmnopqrstuvwxyz")
    private static let digitsAll = Array("0123456789")
    private static let ambiguousChars: Set<Character> = Set("0O1lI|`'\"")

    /// Generates a cryptographically strong random password guaranteeing at least one character
    /// from every enabled character pool, then shuffling with CSPRNG Fisher-Yates.
    public static func generateRandom(options: RandomPasswordOptions = RandomPasswordOptions()) -> String {
        let length = min(max(options.length, 6), 128)
        let filter: ([Character]) -> [Character] = { chars in
            options.excludeAmbiguous ? chars.filter { !ambiguousChars.contains($0) } : chars
        }

        var pools: [[Character]] = []
        if options.includeUppercase {
            let p = filter(uppercaseAll)
            if !p.isEmpty { pools.append(p) }
        }
        if options.includeLowercase {
            let p = filter(lowercaseAll)
            if !p.isEmpty { pools.append(p) }
        }
        if options.includeDigits {
            let p = filter(digitsAll)
            if !p.isEmpty { pools.append(p) }
        }
        if options.includeSymbols {
            let rawSymbols = options.customSymbols.isEmpty ? RandomPasswordOptions.defaultSymbols : options.customSymbols
            let uniqueSymbols = Array(Set(rawSymbols)).sorted()
            let p = filter(uniqueSymbols)
            if !p.isEmpty { pools.append(p) }
        }

        // Fallback to lowercase + digits if user unchecked everything
        if pools.isEmpty {
            pools = [filter(lowercaseAll), filter(digitsAll)]
        }

        let combinedPool = pools.flatMap { $0 }
        var result: [Character] = []
        result.reserveCapacity(length)

        // Guarantee at least one character from each active pool (up to requested length)
        for pool in pools.prefix(length) {
            let idx = SecureRandom.uniformInt(upperBound: pool.count)
            result.append(pool[idx])
        }

        while result.count < length {
            let idx = SecureRandom.uniformInt(upperBound: combinedPool.count)
            result.append(combinedPool[idx])
        }

        SecureRandom.shuffle(&result)
        return String(result)
    }

    /// Generates a memorable high-entropy Diceware/EFF-style passphrase.
    public static func generatePassphrase(options: PassphraseOptions = PassphraseOptions()) -> String {
        let count = min(max(options.wordCount, 3), 12)
        var words: [String] = []
        words.reserveCapacity(count)

        for _ in 0..<count {
            let idx = SecureRandom.uniformInt(upperBound: curatedWordList.count)
            var word = curatedWordList[idx]
            if options.capitalizeWords {
                word = word.prefix(1).uppercased() + word.dropFirst()
            }
            words.append(word)
        }

        if options.includeNumber {
            let digitSlot = SecureRandom.uniformInt(upperBound: words.count)
            let number = SecureRandom.uniformInt(upperBound: 90) + 10 // 10..99
            words[digitSlot] += "\(number)"
        }

        return words.joined(separator: options.separator)
    }

    /// Evaluates password entropy, patterns, and estimated offline cracking time (assuming 10^10 guesses/sec).
    public static func evaluateStrength(of password: String) -> PasswordStrengthReport {
        if password.isEmpty {
            return PasswordStrengthReport(
                level: .veryWeak,
                entropyBits: 0,
                crackTimeDescription: "瞬间破解",
                warnings: ["密码为空"]
            )
        }

        var warnings: [String] = []
        let chars = Array(password)
        let hasLower = chars.contains { $0.isLowercase && $0.isASCII }
        let hasUpper = chars.contains { $0.isUppercase && $0.isASCII }
        let hasDigit = chars.contains { $0.isNumber && $0.isASCII }
        let hasSymbol = chars.contains { !$0.isLetter && !$0.isNumber }
        let hasNonASCII = chars.contains { !$0.isASCII }

        var poolSize = 0
        if hasLower { poolSize += 26 }
        if hasUpper { poolSize += 26 }
        if hasDigit { poolSize += 10 }
        if hasSymbol { poolSize += 32 }
        if hasNonASCII { poolSize += 64 }
        poolSize = max(poolSize, 10)

        var rawEntropy = Double(chars.count) * log2(Double(poolSize))

        // Penalize common passwords
        let lower = password.lowercased()
        if commonWeakPasswords.contains(lower) {
            rawEntropy = min(rawEntropy, 12)
            warnings.append("属于常见泄露弱密码")
        }

        // Penalize low unique character ratio
        let uniqueRatio = Double(Set(chars).count) / Double(chars.count)
        if chars.count >= 6 && uniqueRatio < 0.45 {
            rawEntropy *= 0.65
            warnings.append("包含大量重复字符")
        }

        // Penalize sequential patterns (abc, 123, qwerty)
        if hasSequentialPattern(lower) {
            rawEntropy *= 0.8
            warnings.append("包含连续字符或键盘序列")
        }

        if chars.count < 10 {
            warnings.append("长度少于 10 位，建议至少 14 位以上")
        }

        let effectiveEntropy = max(0, rawEntropy)
        let level: PasswordStrengthLevel
        switch effectiveEntropy {
        case ..<28: level = .veryWeak
        case 28..<45: level = .weak
        case 45..<65: level = .fair
        case 65..<90: level = .strong
        default: level = .veryStrong
        }

        let crackTime = estimateCrackTime(entropyBits: effectiveEntropy)
        return PasswordStrengthReport(
            level: level,
            entropyBits: effectiveEntropy,
            crackTimeDescription: crackTime,
            warnings: warnings
        )
    }

    private static func estimateCrackTime(entropyBits: Double) -> String {
        // Offline fast-hash attacker at 10^10 guesses/sec, average half keyspace = 2^(H-1)
        let log10Seconds = (entropyBits - 1.0) * log10(2.0) - 10.0
        if log10Seconds < 0 { return "不到 1 秒" }
        let seconds = pow(10.0, min(log10Seconds, 30.0))
        if seconds < 60 { return "约 \(Int(max(1, seconds))) 秒" }
        if seconds < 3600 { return "约 \(Int(seconds / 60)) 分钟" }
        if seconds < 86400 { return "约 \(Int(seconds / 3600)) 小时" }
        if seconds < 86400 * 30 { return "约 \(Int(seconds / 86400)) 天" }
        if seconds < 86400 * 365 { return "约 \(Int(seconds / (86400 * 30))) 个月" }
        let years = seconds / (86400 * 365)
        if years < 1_000 { return "约 \(Int(years)) 年" }
        if years < 1_000_000 { return "约 \(Int(years / 1_000)) 千年" }
        if years < 1_000_000_000 { return "约 \(Int(years / 1_000_000)) 百万年" }
        return "数亿年以上"
    }

    private static func hasSequentialPattern(_ s: String) -> Bool {
        let sequences = ["0123456789", "abcdefghijklmnopqrstuvwxyz", "qwertyuiop", "asdfghjkl", "zxcvbnm"]
        guard s.count >= 4 else { return false }
        let chars = Array(s)
        for i in 0...(chars.count - 4) {
            let sub = String(chars[i..<(i + 4)])
            let rev = String(sub.reversed())
            for seq in sequences {
                if seq.contains(sub) || seq.contains(rev) {
                    return true
                }
            }
        }
        return false
    }

    private static let commonWeakPasswords: Set<String> = [
        "123456", "12345678", "123456789", "1234567890", "password", "password123",
        "qwerty", "qwerty123", "abc123", "111111", "000000", "admin", "admin123",
        "root", "letmein", "welcome", "iloveyou", "monkey", "dragon", "football",
        "baseball", "sunshine", "princess", "master", "hello123", "passw0rd",
        "p@ssw0rd", "zxcvbnm", "654321", "888888", "666666", "5201314"
    ]

    /// Curated 512-word clear, memorable, unambiguous English wordlist for high-entropy passphrases (9 bits/word + numbers).
    public static let curatedWordList: [String] = [
        "acorn", "admiral", "agate", "albatross", "alchemy", "alder", "almond", "alpaca",
        "alpine", "amber", "anchor", "anemone", "antler", "anvil", "apollo", "apricot",
        "arcade", "archer", "arctic", "argon", "armada", "arrow", "aspen", "aster",
        "atlas", "atoll", "atom", "aurora", "autumn", "avalanche", "avocado", "azalea",
        "badger", "bamboo", "banjo", "banyan", "barley", "baron", "basalt", "basil",
        "beacon", "beaver", "belfry", "bellow", "beryl", "bison", "blizzard", "blossom",
        "bobcat", "bonfire", "bonsai", "boulder", "bramble", "breeze", "bridge", "brigade",
        "brindle", "bronze", "brook", "buckeye", "buffalo", "bulwark", "buoy", "burrow",
        "cactus", "cadence", "cairn", "calico", "camel", "camellia", "canyon", "capstan",
        "caravan", "carbon", "cardinal", "caribou", "cascade", "cashew", "castle", "cedar",
        "celesta", "chalet", "chamomile", "chariot", "cheetah", "cherry", "chestnut", "chimney",
        "chinook", "cinder", "cinnamon", "citadel", "citron", "citrus", "clarinet", "cliff",
        "clover", "cobalt", "cobble", "cocoa", "comet", "compass", "condor", "conifer",
        "copper", "coral", "cornet", "corona", "corsair", "cosmos", "cottage", "cougar",
        "courtyard", "covey", "coyote", "cradle", "crane", "crater", "creek", "crescent",
        "cricket", "crimson", "crocus", "crown", "cruiser", "crystal", "cuckoo", "curlew",
        "current", "cypress", "dahlia", "daisy", "dancer", "dandelion", "dapple", "daybreak",
        "delta", "denim", "desert", "dewdrop", "diamond", "diatom", "dolphin", "domino",
        "dorado", "dragon", "drifter", "drizzle", "drumlin", "dune", "dusk", "dynamo",
        "eagle", "earl", "earth", "ebony", "echo", "eclipse", "eddy", "edelweiss",
        "egret", "elder", "ember", "emerald", "empire", "encore", "enigma", "equinox",
        "ermine", "estuary", "ether", "everest", "fable", "falcon", "fathom", "feather",
        "feldspar", "fennel", "ferret", "ferry", "festival", "fiddle", "field", "figment",
        "filbert", "finch", "firefly", "fjord", "flannel", "flint", "flora", "flurry",
        "flute", "foothill", "forest", "forge", "fortress", "fossil", "fountain", "foxglove",
        "fresco", "frigate", "frost", "furlong", "fusion", "galaxy", "gale", "galleon",
        "galley", "gambit", "gannet", "garden", "garnet", "gazelle", "gecko", "gemini",
        "gentian", "geyser", "gibbon", "ginger", "ginkgo", "glacier", "glade", "glider",
        "glimmer", "glint", "gopher", "gorge", "gossamer", "granite", "gravel", "griffin",
        "grotto", "grouse", "grove", "gryphon", "guitar", "gully", "halcyon", "hammock",
        "harbor", "harmony", "harrier", "harvest", "haven", "hawthorn", "hazel", "heather",
        "helium", "hemlock", "herald", "heron", "hickory", "highland", "hilltop", "hollow",
        "holly", "horizon", "hornet", "husk", "hyacinth", "hydra", "ibex", "iceberg",
        "icicle", "iguana", "impala", "indigo", "ingot", "inlet", "iris", "ironwood",
        "island", "isthmus", "ivory", "jacaranda", "jackal", "jade", "jaguar", "jasmine",
        "jasper", "javelin", "jaybird", "jester", "jetstream", "jigsaw", "jubilant", "juniper",
        "kale", "kayak", "kestrel", "kettle", "keyhole", "keystone", "kiln", "kindling",
        "kingfisher", "kiosk", "kite", "kiwi", "knoll", "koala", "krypton", "kumquat",
        "labyrinth", "lacquer", "lagoon", "lancer", "lantern", "lapwing", "larch", "larkspur",
        "laser", "lattice", "laurel", "lavender", "ledge", "legend", "lemur", "leopard",
        "lichen", "lighthouse", "lilac", "linden", "linnet", "lizard", "llama", "locket",
        "locust", "lodge", "lotus", "lullaby", "lumen", "lunar", "lupine", "lynx",
        "macaw", "mackerel", "madrigal", "magenta", "magnet", "magnolia", "magpie", "mahogany",
        "mallard", "mallet", "mammoth", "mandolin", "mango", "mangrove", "mantis", "maple",
        "marble", "marigold", "marina", "mariner", "marlin", "marmot", "marquis", "marsh",
        "marten", "mascot", "matrix", "meadow", "meerkat", "melody", "mercury", "meridian",
        "merlin", "mesa", "meteor", "mica", "midsummer", "millpond", "mimosa", "minnow",
        "mirage", "mistletoe", "mistral", "monarch", "monolith", "monsoon", "moonbeam", "moorland",
        "moraine", "morning", "mosaic", "moss", "moth", "mountain", "mulberry", "mustang",
        "myrtle", "narwhal", "nautilus", "nebula", "nectar", "needle", "neon", "neptune",
        "nettle", "newt", "nimbus", "nomad", "north", "nova", "nutmeg", "oak",
        "oasis", "obelisk", "obsidian", "ocelot", "ochre", "octave", "octopus", "odyssey",
        "oleander", "olive", "olympus", "onyx", "opal", "opossum", "oracle", "orange",
        "orbit", "orchard", "orchid", "oriole", "orion", "osprey", "ostrich", "otter",
        "outpost", "overture", "owlet", "oxbow", "oxford", "oyster", "ozone", "paddock",
        "pagoda", "paladin", "palmetto", "pampas", "panda", "panther", "papaya", "papyrus",
        "parable", "paradox", "paragon", "parapet", "parasol", "parchment", "parrot", "parsley",
        "partridge", "passage", "pasture", "patina", "pavilion", "peacock", "pebble", "pecan",
        "pegasus", "pelican", "pendulum", "penguin", "peninsula", "peony", "pepper", "peregrine",
        "peridot", "petal", "petrel", "pewter", "phantom", "pheasant", "phoenix", "piccolo",
        "pilgrim", "pillar", "pinecone", "pinnacle", "pioneer", "pipit", "pistachio", "planet",
        "plateau", "platinum", "platypus", "plover", "plumage", "plumeria", "polar", "polaris",
        "pomegranate", "ponderosa", "poplar", "porpoise", "portal", "portico", "possum", "prairie",
        "prelude", "primrose", "prism", "prodigy", "promenade", "prophet", "proton", "puffin",
        "pulsar", "puma", "pumice", "pyramid", "python", "quail", "quantum", "quarry",
        "quartz", "quasar", "quetzal", "quiver", "quokka", "raccoon", "radiant", "radish",
        "rafter", "rainbow", "raindrop", "ramble", "rampart", "rancher", "raptor", "rascal",
        "raven", "ravine", "redbud", "redwing", "redwood", "reef", "regatta", "reindeer",
        "relic", "rhapsody", "rhino", "ribbon", "ridge", "ripple", "river", "rivulet",
        "robin", "rocket", "rosemary", "rowan", "ruby", "rudder", "runway", "russet",
        "sable", "saffron", "saguaro", "sailor", "salmon", "sambar", "sandal", "sandpiper",
        "sapphire", "sardine", "saturn", "savanna", "sawmill", "saxhorn", "scarab", "scarlet",
        "scepter", "schooner", "scimitar", "scorpion", "screech", "sculptor", "seabird", "seagull",
        "seahorse", "sentinel", "sequoia", "serenade", "serpent", "serval", "sesame", "sextant",
        "shadow", "shamrock", "sherbet", "shield", "shimmer", "shingle", "shoal", "shoreline",
        "shrike", "sierra", "signal", "silkworm", "silver", "siskin", "skiff", "skylark",
        "skyline", "slate", "snowdrop", "snowfall", "solstice", "sonata", "songbird", "sonnet",
        "sorrel", "sparrow", "specter", "sphinx", "spice", "spindle", "spirea", "spruce",
        "spyglass", "squire", "squirrel", "stallion", "starfish", "starling", "steeple", "stellar",
        "steppe", "sterling", "stilt", "stirrup", "stone", "stork", "storm", "stratus",
        "stream", "stucco", "sturgeon", "sumac", "summer", "summit", "sunbeam", "sunbird",
        "sundial", "sunfish", "sunrise", "sunset", "surf", "swallow", "swan", "sycamore",
        "sylvan", "symphony", "talisman", "talon", "tamarack", "tamarind", "tanager", "tangelo",
        "tangent", "tangerine", "tapestry", "tapir", "tarmac", "tarn", "tarragon", "tartan",
        "tawny", "teacup", "teak", "teal", "tempest", "temple", "tenet", "terrace",
        "terrier", "thicket", "thistle", "thrush", "thunder", "thyme", "tidepool", "tiger",
        "timber", "tinder", "tinsel", "titan", "toadflax", "topaz", "torch", "tornado",
        "torpedo", "torrent", "tortoise", "totem", "toucan", "tower", "tradewind", "trail",
        "trapeze", "travertine", "treasure", "trefoil", "trellis", "tremolo", "trestle", "trident",
        "trillium", "trinket", "triton", "trophy", "tropic", "trout", "truffle", "trumpet",
        "tsunami", "tulip", "tundra", "tungsten", "turbine", "turbot", "turmeric", "turnip",
        "turquoise", "turret", "turtle", "twilight", "typhoon", "ukulele", "umber", "umbrella",
        "unicorn", "unison", "upland", "urchin", "utopia", "valerian", "valiant", "valley",
        "vanguard", "vanilla", "vapor", "varnish", "vault", "vector", "velvet", "venison",
        "venturi", "veranda", "verbena", "verdant", "verdict", "vermilion", "vernal", "vertex",
        "vesper", "vessel", "vestige", "vetiver", "viaduct", "vibrato", "viceroy", "victory",
        "vigil", "viking", "villa", "village", "vineyard", "vintage", "viola", "violet",
        "violin", "viper", "vireo", "virgo", "virtue", "viscount", "vision", "vista",
        "vixen", "volcano", "volley", "voltage", "vortex", "voyager", "vulture", "wader",
        "waffle", "wagtail", "walnut", "walrus", "wampum", "wander", "warbler", "warden",
        "warlock", "warren", "wasabi", "waterfall", "waterlily", "watershed", "watt", "wavelet",
        "waxwing", "wayfarer", "weasel", "weather", "weaver", "wedge", "weir", "westwind",
        "whale", "wheat", "wheel", "whimbrel", "whirlpool", "whisper", "whistle", "whitecap",
        "whitethorn", "wicker", "widgeon", "wildcat", "wildfire", "wildflower", "willow", "windmill",
        "windrow", "windward", "wingtip", "winter", "wisteria", "wizard", "wolf", "wolverine",
        "wombat", "woodbine", "woodcock", "woodland", "woodlark", "woodruff", "wormwood", "wrangler",
        "wren", "yarrow", "yawl", "yellowfin", "yeoman", "yew", "yonder", "yucca",
        "zenith", "zephyr", "zinc", "zinnia", "zircon", "zodiac"
    ]
}
