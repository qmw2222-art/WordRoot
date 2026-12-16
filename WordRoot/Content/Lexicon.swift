import Foundation

enum WordSense {
    // These pairs describe the same use. Homographs such as cook (chef / prepare food) stay separate.
    static let aliases = ["basic.wash": "wash.wash", "basic.form": "form.form.0", "basic.help": "help.help",
                          "basic.work": "work.work", "basic.respect": "spect.respect"].merging(americanStage2) { first, _ in first }
    /// Build 55 taught these second-stage words under their British names. Records made then follow the American word.
    /// lorry, petrol and pub join the word that was already taught beside them.
    static let americanStage2 = [
        "stage2.biscuit": "stage2.cookie", "stage2.cinema": "stage2.movie-theater", "stage2.rubbish": "stage2.garbage",
        "stage2.bin": "stage2.trash", "stage2.trainer": "stage2.sneaker", "stage2.mobile": "stage2.cell-phone",
        "stage2.term": "stage2.semester", "stage2.railway": "stage2.railroad", "stage2.underground": "stage2.subway",
        "stage2.towards": "stage2.toward", "stage2.any-more": "stage2.anymore", "stage2.washing": "stage2.laundry",
        "stage2.lorry": "stage2.truck", "stage2.petrol": "stage2.gas", "stage2.pub": "stage2.bar",
    ]
    static func canonical(_ id: String) -> String { aliases[id] ?? id }

    static func distinct(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.map(canonical).filter { seen.insert($0).inserted }
    }
}

struct Lexicon {
    let families: [WordFamily]
    let unavailableFamilyCount: Int
    let basicWords: [String: Word]
    /// Common words of the second stage. They stay out of basicWords: the 100-day course must teach every basic word.
    let stage2Words: [String: Word]
    var familySenseIDs: Set<String> { Set(entriesByID.keys) }
    func word(id: String) -> Word? {
        let key = WordSense.canonical(id)
        return entriesByID[key]?.word ?? basicWords[key] ?? stage2Words[key]
    }
    private let familiesByID: [String: WordFamily]
    private let entriesByID: [String: Entry]

    struct Entry: Identifiable {
        let word: Word
        let family: WordFamily

        var id: String { word.id }
    }

    func needsMeaningContext(_ word: Word) -> Bool {
        (word.otherMeanings?.isEmpty == false) || (word.pronunciation.flatMap { soundGroups[$0] }?.count ?? 0) > 1
    }
    func recognizesOtherSense(_ answer: String, of word: Word) -> Bool {
        word.hasAlternateMeaning(answer) || word.pronunciation.flatMap { soundGroups[$0] }?.contains {
            $0.id != word.id && ($0.acceptsMeaning(answer) || $0.hasAlternateMeaning(answer))
        } == true
    }
    private let soundGroups: [String: [Word]]
    func family(id: String) -> WordFamily? { familiesByID[id] }
    func entry(id: String) -> Entry? { entriesByID[WordSense.canonical(id)] }

    func matchingFamilies(_ query: String) -> [WordFamily] {
        families.filter {
            $0.root.localizedStandardContains(query) || $0.meaning.localizedStandardContains(query)
        }
    }

    func matchingWords(_ query: String) -> [Entry] {
        let matching = families.flatMap { family in
            family.words.compactMap { word -> Entry? in
                guard [word.word, word.meaning].contains(where: { $0.localizedStandardContains(query) }) else {
                    return nil
                }
                return Entry(word: word, family: family)
            }
        }
        return matching.sorted { left, right in
            let leftRank = left.word.matchRank(query)
            let rightRank = right.word.matchRank(query)
            guard leftRank == rightRank else { return leftRank < rightRank }
            return left.word.word.localizedStandardCompare(right.word.word) == .orderedAscending
        }
    }

    func matchingStandaloneBasic(_ query: String) -> [Word] {
        basicWords.values.filter { word in
            entriesByID[word.id] == nil &&
            (word.word.localizedStandardContains(query) || word.meaning.localizedStandardContains(query))
        }.sorted { left, right in
            let a = left.matchRank(query), b = right.matchRank(query)
            return a == b ? left.word.localizedStandardCompare(right.word) == .orderedAscending : a < b
        }
    }

    static let bundled: Result<Self, Error> = Result { try load() }

    static func load(from bundle: Bundle = .main) throws -> Self {
        let resources = bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let familyFiles = resources.filter { $0.lastPathComponent.hasPrefix("family-") }
        let decoder = JSONDecoder()
        var families: [WordFamily] = []
        var familiesByID: [String: WordFamily] = [:]
        var entriesByID: [String: Entry] = [:]
        var unavailableFamilyCount = 0

        for file in familyFiles.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let family = try? decoder.decode(WordFamily.self, from: Data(contentsOf: file)),
                  family.isValid,
                  familiesByID[family.id] == nil,
                  family.words.allSatisfy({ entriesByID[$0.id] == nil }) else {
                unavailableFamilyCount += 1
                continue
            }
            families.append(family)
            familiesByID[family.id] = family
            for word in family.words { entriesByID[word.id] = Entry(word: word, family: family) }
        }
        guard !families.isEmpty else { throw CocoaError(.fileReadCorruptFile) }

        guard let basicURL = bundle.url(forResource: "basic-850", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let basic = try decoder.decode([Word].self, from: Data(contentsOf: basicURL))
        guard basic.count >= 850, basic.allSatisfy(\.isValid),
              Set(basic.map(\.id)).count == basic.count,
              Set(basic.map { $0.word.lowercased() }).count == basic.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let bySound = Dictionary(grouping: Array(entriesByID.values.map(\.word)) + basic.filter { entriesByID[WordSense.canonical($0.id)] == nil },
                                 by: { $0.pronunciation ?? $0.word })
        return Self(
            families: families, unavailableFamilyCount: unavailableFamilyCount,
            basicWords: Dictionary(uniqueKeysWithValues: basic.map { (WordSense.canonical($0.id), entriesByID[WordSense.canonical($0.id)]?.word ?? $0) }),
            stage2Words: Self.stage2Words(in: bundle, decoder: decoder, taken: Set(entriesByID.keys).union(basic.map(\.id)),
                                     spellings: Set(basic.map { $0.word.lowercased() }).union(entriesByID.values.map { $0.word.word.lowercased() })),
            familiesByID: familiesByID, entriesByID: entriesByID, soundGroups: bySound
        )
    }
}

extension Lexicon {
    static let stage2Prefix = "stage2."

    /// A missing or damaged file leaves the second stage out. The 100-day course still loads.
    fileprivate static func stage2Words(in bundle: Bundle, decoder: JSONDecoder, taken: Set<String>,
                                        spellings: Set<String>) -> [String: Word] {
        guard let url = bundle.url(forResource: "stage2-words", withExtension: "json"),
              let words = try? decoder.decode([Word].self, from: Data(contentsOf: url)),
              words.allSatisfy({ $0.isValid && $0.id.hasPrefix(stage2Prefix) && !taken.contains($0.id)
                  && !spellings.contains($0.word.lowercased()) }),
              Set(words.map(\.id)).count == words.count,
              Set(words.map { $0.word.lowercased() }).count == words.count else { return [:] }
        return Dictionary(uniqueKeysWithValues: words.map { ($0.id, $0) })
    }
}

struct WordFamily: Decodable, Identifiable {
    let id: String
    let root: String
    let rootIPA: String
    let rootSpoken: String
    let rootContext: String
    let rootIntro: String
    let rootKind: String
    let meaning: String
    let explanation: String
    let words: [Word]
    let links: [WordLink]

    var mapWords: [Word] { Array(words.filter { $0.rootRelation?.isEmpty == false }.prefix(4)) }

    struct Neighbor: Identifiable {
        let word: Word
        let link: WordLink

        var id: String { word.id }
    }

    func neighbors(of word: Word) -> [Neighbor] {
        links.compactMap { link in
            guard let opposite = link.otherEnd(from: word.id),
                  let related = words.first(where: { $0.id == opposite }) else { return nil }
            return Neighbor(word: related, link: link)
        }
    }

    fileprivate var isValid: Bool {
        guard ![id, root, rootSpoken, rootIPA, rootIntro, rootKind, meaning, explanation].contains(where: \.isBlank),
              !mapWords.isEmpty else { return false }
        let wordIDs = Set(words.map(\.id))
        guard wordIDs.count == words.count,
              words.allSatisfy(\.isValid),
              links.allSatisfy({ wordIDs.contains($0.from) && wordIDs.contains($0.to) && $0.isValid }),
              Set(links.map(\.endpointPair)).count == links.count,
              words.allSatisfy({ !neighbors(of: $0).isEmpty }) else { return false }

        var reached = Set(mapWords.map(\.id))
        var frontier = Array(reached)
        while let wordID = frontier.popLast() {
            for link in links {
                if let neighbor = link.otherEnd(from: wordID), reached.insert(neighbor).inserted {
                    frontier.append(neighbor)
                }
            }
        }
        return reached == wordIDs
    }
}

struct Word: Decodable, Identifiable {
    let id: String
    let word: String
    let partOfSpeech: String
    let meaning: String
    let memoryCue: String
    let plainCue: String?
    let parts: [WordPart]?
    let combined: String?
    let relatedIDs: [String]?
    let formation: String
    let explanation: String
    let example: String
    let translation: String
    let rootRelation: String?
    let pronunciation: String?
    let exampleForm: String?
    let acceptedAnswers: [String]
    let otherMeanings: [String]?

    var isStage2: Bool { id.hasPrefix(Lexicon.stage2Prefix) }

    // Shared by listening, contextual explanations and delayed recall.
    var meaningAliases: [String] {
        let phrases = [meaning] + acceptedAnswers + (Self.commonParaphrases[id] ?? [])
        return phrases.flatMap { $0.components(separatedBy: CharacterSet(charactersIn: "；，、/;,")) }
    }
    static func normalizeMeaning(_ answer: String) -> String {
        answer.lowercased().filter { $0.isLetter || $0.isNumber }
    }
    func hasAlternateMeaning(_ answer: String) -> Bool {
        let key = Self.normalizeMeaning(answer)
        return !key.isEmpty && (otherMeanings ?? []).contains { Self.normalizeMeaning($0) == key }
    }
    func acceptsMeaning(_ answer: String) -> Bool {
        let candidate = Self.looseMeaning(answer)
        return !candidate.isEmpty && meaningAliases.contains { Self.looseMeaning($0) == candidate }
    }
    // 「便携的」 and 「便携」, 「喝水」 and 「喝水了」 count as the same answer.
    private static func looseMeaning(_ answer: String) -> String {
        let key = normalizeMeaning(answer)
        // One particle, and never down to a single character: 「目的」 is not 「目」.
        guard key.count > 2, let last = key.last, "的地了".contains(last) else { return key }
        return String(key.dropLast())
    }
    private static let commonParaphrases: [String: [String]] = [
        "drink.drinkable": ["能喝的", "可以喝的", "能喝", "可以喝", "可以饮用的", "可饮用"],
        "help.helpful": ["有帮助", "帮得上忙的", "有用的"], "help.help-desk": ["服务柜台", "咨询台"],
        "drink.drinking-water": ["喝的水", "供饮用的水"], "sense.portable.easy-carry": ["便携", "便携的", "方便携带的"],
        "book.book": ["订", "预定"], "basic.book": ["书本", "书籍"], "cook.cook": ["烹饪", "做菜"], "basic.cook": ["厨子"],
        "basic.bottle": ["瓶", "瓶子"], "pay.prepay": ["提前付款", "预先支付"], "shop.shop": ["买东西"],
        "vis.visible.2": ["能看见的", "看得见"], "help.helpless": ["无能为力的"]
    ]
    fileprivate var isValid: Bool {
        ![id, word, partOfSpeech, meaning, formation, explanation, example, translation].contains(where: \.isBlank)
            && !memoryCue.isBlank && pronunciation?.isBlank == false
            && !acceptedAnswers.isEmpty && !acceptedAnswers.contains(where: \.isBlank)
    }

    fileprivate func matchRank(_ query: String) -> Int {
        if word.localizedStandardCompare(query) == .orderedSame { return 0 }
        if word.range(of: query, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil {
            return 1
        }
        return 2
    }

    // Only use an example as a fill-in exercise when its target can be identified unambiguously.
    var targetRange: Range<String.Index>? {
        let lemma = NSRegularExpression.escapedPattern(for: word)
        let variants = [lemma, lemma + "(?:s|es|ed|ing)"]
        var forms = variants
        if word.hasSuffix("e") {
            forms.append(NSRegularExpression.escapedPattern(for: String(word.dropLast())) + "(?:ed|ing)")
        }
        if word.hasSuffix("y") {
            forms.append(NSRegularExpression.escapedPattern(for: String(word.dropLast())) + "(?:ies|ied)")
        }
        if let exampleForm {
            forms = [NSRegularExpression.escapedPattern(for: exampleForm)]
        }
        let pattern = "\\b(?:" + forms.joined(separator: "|") + ")\\b"
        guard let expression = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return nil
        }
        let matches = expression.matches(in: example, range: NSRange(example.startIndex..., in: example))
        guard matches.count == 1, let match = matches.first else { return nil }
        return Range(match.range, in: example)
    }
}

struct WordPart: Decodable {
    let text: String
    let meaning: String
    let ipa: String
}

struct WordLink: Decodable {
    let from: String
    let to: String
    let kind: String
    let note: String

    fileprivate var endpointPair: Set<String> { [from, to] }
    fileprivate var isValid: Bool { from != to && !kind.isBlank && !note.isBlank }

    fileprivate func otherEnd(from wordID: String) -> String? {
        if from == wordID { return to }
        if to == wordID { return from }
        return nil
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
