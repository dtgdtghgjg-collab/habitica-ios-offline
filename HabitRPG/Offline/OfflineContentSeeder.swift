//
//  OfflineContentSeeder.swift
//  Habitica
//
//  Seeds the bundled content catalogue into Realm on a clean standalone
//  launch, so shops, gear, quests, pets and drops exist without any
//  network request. The catalogue is a bundled JSON file that mirrors
//  the API content payload; it is decoded with the local content model
//  and saved through ContentLocalRepository.
//  The bundle file must be added to the Habitica target (see content.json
//  next to this file); if it is missing the seed is a no-op and the log
//  says so instead of crashing.
//

import Foundation
import Habitica_Database
import Habitica_Models

final class OfflineContentSeeder {

    static let shared = OfflineContentSeeder()

    private let contentRepository = ContentLocalRepository()
    private let gameRepository = OfflineGameContentRepository()

    private init() {}

    func seedIfNeeded(force: Bool = false) {
        guard OfflineState.shared.isStandalone else {
            return
        }
        if !force {
            guard gameRepository.dropTables().isEmpty else {
                return
            }
        }
        guard let url = Bundle.main.url(forResource: "content", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            logger.log("Offline content seed: bundled content.json not found or invalid")
            return
        }
        // Fully offline: decode the bundled content catalogue locally and
        // save it through the local repository. No API client is needed.
        let content: BundledContent
        do {
            content = try bundledContentDecoder().decode(BundledContent.self, from: data)
        } catch {
            logger.log("Offline content seed: failed to decode bundled content.json: \(error)")
            return
        }
        contentRepository.save(content)
        let defaults = UserDefaults.standard
        defaults.set(Date(), forKey: "lastContentFetch")
        defaults.set(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, forKey: "lastContentFetchVersion")
        defaults.set(LanguageHandler.getAppLanguage().code, forKey: "lastContentAppLanguageCode")
        logger.log("Offline content seed: saved bundled catalogue")
    }
}

private func bundledContentDecoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { dateDecoder in
        let container = try dateDecoder.singleValueContainer()
        if let timestamp = try? container.decode(Double.self) {
            return Date(timeIntervalSince1970: timestamp)
        }
        let value = try container.decode(String.self)
        if let date = ISO8601DateFormatter().date(from: value) {
            return date
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        let formats = [
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mmXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd",
            "MM/dd/yyyy",
            "dd/MM/yyyy"
        ]
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) {
                return date
            }
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported date format: \(value)")
    }
    return decoder
}

private struct BundledGearWrapper: Decodable {
    var flat: [String: BundledGear]?
}

private struct BundledFAQWrapper: Decodable {
    var questions: [BundledFAQEntry]?
}

private struct BundledHairCustomizationWrapper: Decodable {
    var beard: [String: BundledCustomization]?
    var bangs: [String: BundledCustomization]?
    var mustache: [String: BundledCustomization]?
    var base: [String: BundledCustomization]?
    var color: [String: BundledCustomization]?
    var flower: [String: BundledCustomization]?

    func asList() -> [CustomizationProtocol] {
        var customizations = [CustomizationProtocol]()
        let groups: [(String, [String: BundledCustomization]?)] = [
            ("beard", beard),
            ("bangs", bangs),
            ("mustache", mustache),
            ("base", base),
            ("color", color),
            ("flower", flower)
        ]
        for (group, values) in groups {
            for (_, value) in (values ?? [:]).sorted(by: { $0.key < $1.key }) {
                value.type = "hair"
                value.group = group
                customizations.append(value)
            }
        }
        return customizations
    }
}

private struct BundledCustomizationsWrapper: Decodable {
    var hair: BundledHairCustomizationWrapper?
    var shirt: [String: BundledCustomization]?
    var chair: [String: BundledCustomization]?
    var background: [String: BundledCustomization]?
    var skin: [String: BundledCustomization]?

    func asList() -> [CustomizationProtocol] {
        var customizations = hair?.asList() ?? []
        let groups: [(String, [String: BundledCustomization]?)] = [
            ("shirt", shirt),
            ("chair", chair),
            ("background", background),
            ("skin", skin)
        ]
        for (type, values) in groups {
            for (_, value) in (values ?? [:]).sorted(by: { $0.key < $1.key }) {
                value.type = type
                customizations.append(value)
            }
        }
        return customizations
    }
}

private final class BundledContent: ContentProtocol, Decodable {
    var food: [FoodProtocol]?
    var eggs: [EggProtocol]?
    var hatchingPotions: [HatchingPotionProtocol]?
    var special: [SpecialItemProtocol]?
    var gear: [GearProtocol]?
    var skills: [SkillProtocol]?
    var quests: [QuestProtocol]?
    var faq: [FAQEntryProtocol]?
    var pets: [PetProtocol]?
    var mounts: [MountProtocol]?
    var customizations: [CustomizationProtocol]
    var mystery: [GearSetProtocol]

    enum CodingKeys: String, CodingKey {
        case food
        case eggs
        case hatchingPotions
        case special
        case gear
        case skills = "spells"
        case quests
        case faq
        case pets = "petInfo"
        case mounts = "mountInfo"
        case customizations = "appearances"
        case mystery
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        food = try values.decode([String: BundledFood].self, forKey: .food)
            .sorted { $0.key < $1.key }.map { $0.value }
        eggs = try values.decode([String: BundledEgg].self, forKey: .eggs)
            .sorted { $0.key < $1.key }.map { $0.value }
        hatchingPotions = try values.decode([String: BundledHatchingPotion].self, forKey: .hatchingPotions)
            .sorted { $0.key < $1.key }.map { $0.value }
        special = try values.decode([String: BundledSpecialItem].self, forKey: .special)
            .sorted { $0.key < $1.key }.map { $0.value }
        let gearWrapper = try values.decode(BundledGearWrapper.self, forKey: .gear)
        gear = (gearWrapper.flat ?? [:]).sorted { $0.key < $1.key }.map { $0.value }
        quests = try values.decode([String: BundledQuest].self, forKey: .quests)
            .sorted { $0.key < $1.key }.map { $0.value }
        faq = try values.decode(BundledFAQWrapper.self, forKey: .faq).questions?.enumerated().map { index, entry in
            entry.index = index
            return entry
        } ?? []
        let parsedSkills = try values.decode([String: [String: BundledSkill]].self, forKey: .skills)
        skills = parsedSkills.sorted { $0.key < $1.key }.flatMap { section in
            section.value.sorted { $0.key < $1.key }.map { skill in
                skill.value.habitClass = section.key
                return skill.value
            }
        }
        pets = try values.decode([String: BundledPet].self, forKey: .pets)
            .sorted { $0.key < $1.key }.map { $0.value }
        mounts = try values.decode([String: BundledMount].self, forKey: .mounts)
            .sorted { $0.key < $1.key }.map { $0.value }
        let customizationsWrapper = try values.decode(BundledCustomizationsWrapper.self, forKey: .customizations)
        customizations = customizationsWrapper.asList()
        let noBackground = BundledCustomization()
        noBackground.set = BundledCustomizationSet()
        noBackground.set?.key = "incentiveBackgrounds"
        noBackground.key = ""
        noBackground.type = "background"
        customizations.append(noBackground)
        mystery = try values.decode([String: BundledGearSet].self, forKey: .mystery)
            .sorted { $0.key < $1.key }.map { $0.value }
    }
}

private final class BundledEvent: Decodable {
    var start: Date?
    var end: Date?
}

private final class BundledFood: FoodProtocol, Decodable {
    var isSubscriberItem: Bool = false
    var key: String?
    var text: String?
    var notes: String?
    var value: Float = 0
    var target: String?
    var canDrop: Bool = false
    var itemType: String?
    var eventStart: Date?
    var eventEnd: Date?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, notes, value, target, canDrop, itemType, event, isSubscriberItem, subscriberItem
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        target = try values.decodeIfPresent(String.self, forKey: .target)
        canDrop = try values.decodeIfPresent(Bool.self, forKey: .canDrop) ?? false
        itemType = try values.decodeIfPresent(String.self, forKey: .itemType) ?? ItemType.food.rawValue
        isSubscriberItem = try values.decodeIfPresent(Bool.self, forKey: .isSubscriberItem)
            ?? values.decodeIfPresent(Bool.self, forKey: .subscriberItem) ?? false
        let event = try values.decodeIfPresent(BundledEvent.self, forKey: .event)
        eventStart = event?.start
        eventEnd = event?.end
    }
}

private final class BundledEgg: EggProtocol, Decodable {
    var isSubscriberItem: Bool = false
    var key: String?
    var text: String?
    var mountText: String?
    var notes: String?
    var value: Float = 0
    var adjective: String?
    var itemType: String?
    var eventStart: Date?
    var eventEnd: Date?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, mountText, notes, value, adjective, itemType, event, isSubscriberItem, subscriberItem
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        mountText = try values.decodeIfPresent(String.self, forKey: .mountText)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        adjective = try values.decodeIfPresent(String.self, forKey: .adjective)
        itemType = try values.decodeIfPresent(String.self, forKey: .itemType) ?? ItemType.eggs.rawValue
        isSubscriberItem = try values.decodeIfPresent(Bool.self, forKey: .isSubscriberItem)
            ?? values.decodeIfPresent(Bool.self, forKey: .subscriberItem) ?? false
        let event = try values.decodeIfPresent(BundledEvent.self, forKey: .event)
        eventStart = event?.start
        eventEnd = event?.end
    }
}

private final class BundledHatchingPotion: HatchingPotionProtocol, Decodable {
    var isSubscriberItem: Bool = false
    var key: String?
    var text: String?
    var notes: String?
    var value: Float = 0
    var premium: Bool = false
    var limited: Bool = false
    var itemType: String?
    var eventStart: Date?
    var eventEnd: Date?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, notes, value, premium, limited, itemType, event, isSubscriberItem, subscriberItem
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        premium = try values.decodeIfPresent(Bool.self, forKey: .premium) ?? false
        limited = try values.decodeIfPresent(Bool.self, forKey: .limited) ?? false
        itemType = try values.decodeIfPresent(String.self, forKey: .itemType) ?? ItemType.hatchingPotions.rawValue
        isSubscriberItem = try values.decodeIfPresent(Bool.self, forKey: .isSubscriberItem)
            ?? values.decodeIfPresent(Bool.self, forKey: .subscriberItem) ?? false
        let event = try values.decodeIfPresent(BundledEvent.self, forKey: .event)
        eventStart = event?.start
        eventEnd = event?.end
    }
}

private final class BundledSpecialItem: SpecialItemProtocol, Decodable {
    var isSubscriberItem: Bool = false
    var key: String?
    var text: String?
    var notes: String?
    var value: Float = 0
    var itemType: String?
    var target: String?
    var immediateUse: Bool = false
    var silent: Bool = false
    var eventStart: Date?
    var eventEnd: Date?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, notes, value, target, immediateUse, silent, event, isSubscriberItem, subscriberItem
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        target = try values.decodeIfPresent(String.self, forKey: .target)
        immediateUse = try values.decodeIfPresent(Bool.self, forKey: .immediateUse) ?? false
        silent = try values.decodeIfPresent(Bool.self, forKey: .silent) ?? false
        itemType = ItemType.special.rawValue
        isSubscriberItem = try values.decodeIfPresent(Bool.self, forKey: .isSubscriberItem)
            ?? values.decodeIfPresent(Bool.self, forKey: .subscriberItem) ?? false
        let event = try values.decodeIfPresent(BundledEvent.self, forKey: .event)
        eventStart = event?.start
        eventEnd = event?.end
    }
}

private final class BundledGear: GearProtocol, Decodable {
    var key: String?
    var text: String?
    var notes: String?
    var value: Float = 0
    var type: String?
    var set: String?
    var gearSet: String?
    var habitClass: String?
    var specialClass: String?
    var index: String?
    var twoHanded: Bool = false
    var strength: Int = 0
    var intelligence: Int = 0
    var perception: Int = 0
    var constitution: Int = 0
    var released: Bool = true

    enum CodingKeys: String, CodingKey {
        case key, text, notes, value, type, set, gearSet, specialClass, index, twoHanded, released
        case habitClass = "klass"
        case strength = "str"
        case intelligence = "int"
        case perception = "per"
        case constitution = "con"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        type = try values.decodeIfPresent(String.self, forKey: .type)
        set = try values.decodeIfPresent(String.self, forKey: .set)
        gearSet = try values.decodeIfPresent(String.self, forKey: .gearSet)
        habitClass = try values.decodeIfPresent(String.self, forKey: .habitClass)
        specialClass = try values.decodeIfPresent(String.self, forKey: .specialClass)
        index = try values.decodeIfPresent(String.self, forKey: .index)
        twoHanded = try values.decodeIfPresent(Bool.self, forKey: .twoHanded) ?? false
        strength = try values.decodeIfPresent(Int.self, forKey: .strength) ?? 0
        intelligence = try values.decodeIfPresent(Int.self, forKey: .intelligence) ?? 0
        perception = try values.decodeIfPresent(Int.self, forKey: .perception) ?? 0
        constitution = try values.decodeIfPresent(Int.self, forKey: .constitution) ?? 0
        released = try values.decodeIfPresent(Bool.self, forKey: .released) ?? true
    }
}

private final class BundledSkill: SkillProtocol, Decodable {
    var key: String?
    var text: String?
    var notes: String?
    var mana: Int = 0
    var level: Int = 0
    var target: String?
    var habitClass: String?
    var value: Float = 0
    var immediateUse: Bool = false
    var silent: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, notes, mana, target, value, immediateUse, silent
        case level = "lvl"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        mana = try values.decodeIfPresent(Int.self, forKey: .mana) ?? 0
        level = try values.decodeIfPresent(Int.self, forKey: .level) ?? 0
        target = try values.decodeIfPresent(String.self, forKey: .target)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        immediateUse = try values.decodeIfPresent(Bool.self, forKey: .immediateUse) ?? false
        silent = try values.decodeIfPresent(Bool.self, forKey: .silent) ?? false
    }
}

private final class BundledQuest: QuestProtocol, Decodable {
    var isSubscriberItem: Bool = false
    var completion: String?
    var category: String?
    var boss: QuestBossProtocol?
    var collect: [QuestCollectProtocol]?
    var key: String?
    var text: String?
    var notes: String?
    var value: Float = 0
    var itemType: String?
    var drop: QuestDropProtocol?
    var colors: QuestColorsProtocol?
    var eventStart: Date?
    var eventEnd: Date?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, text, notes, boss, collect, value, completion, category, drop, colors, event, isSubscriberItem, subscriberItem
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        value = try values.decodeIfPresent(Float.self, forKey: .value) ?? 0
        boss = try values.decodeIfPresent(BundledQuestBoss.self, forKey: .boss)
        collect = try values.decodeIfPresent([String: BundledQuestCollect].self, forKey: .collect)?
            .sorted { $0.key < $1.key }.map { entry in
                entry.value.key = entry.key
                return entry.value
            }
        completion = try values.decodeIfPresent(String.self, forKey: .completion)
        category = try values.decodeIfPresent(String.self, forKey: .category)
        drop = try values.decodeIfPresent(BundledQuestDrop.self, forKey: .drop)
        colors = try values.decodeIfPresent(BundledQuestColors.self, forKey: .colors)
        itemType = ItemType.quests.rawValue
        isSubscriberItem = try values.decodeIfPresent(Bool.self, forKey: .isSubscriberItem)
            ?? values.decodeIfPresent(Bool.self, forKey: .subscriberItem) ?? false
        let event = try values.decodeIfPresent(BundledEvent.self, forKey: .event)
        eventStart = event?.start
        eventEnd = event?.end
    }
}

private final class BundledQuestBoss: QuestBossProtocol, Decodable {
    var name: String?
    var health: Int = 0
    var strength: Float = 0
    var defense: Float = 0
    var rage: QuestBossRageProtocol?

    enum CodingKeys: String, CodingKey {
        case name, rage
        case health = "hp"
        case strength = "str"
        case defense = "def"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decodeIfPresent(String.self, forKey: .name)
        health = try values.decodeIfPresent(Int.self, forKey: .health) ?? 0
        strength = try values.decodeIfPresent(Float.self, forKey: .strength) ?? 0
        defense = try values.decodeIfPresent(Float.self, forKey: .defense) ?? 0
        rage = try values.decodeIfPresent(BundledQuestBossRage.self, forKey: .rage)
    }
}

private final class BundledQuestBossRage: QuestBossRageProtocol, Decodable {
    var title: String?
    var rageDescription: String?
    var value: Int = 0

    enum CodingKeys: String, CodingKey {
        case title, value
        case rageDescription = "description"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        rageDescription = try values.decodeIfPresent(String.self, forKey: .rageDescription)
        value = try values.decodeIfPresent(Int.self, forKey: .value) ?? 0
    }
}

private final class BundledQuestCollect: QuestCollectProtocol, Decodable {
    var key: String?
    var text: String?
    var count: Int = 0

    enum CodingKeys: String, CodingKey {
        case key, text, count
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        count = try values.decodeIfPresent(Int.self, forKey: .count) ?? 0
    }
}

private final class BundledQuestDrop: QuestDropProtocol, Decodable {
    var gold: Int = 0
    var experience: Int = 0
    var unlock: String?
    var items: [QuestDropItemProtocol] = []

    enum CodingKeys: String, CodingKey {
        case unlock, items
        case gold = "gp"
        case experience = "exp"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        gold = try values.decodeIfPresent(Int.self, forKey: .gold) ?? 0
        experience = try values.decodeIfPresent(Int.self, forKey: .experience) ?? 0
        unlock = try values.decodeIfPresent(String.self, forKey: .unlock)
        items = try values.decodeIfPresent([BundledQuestDropItem].self, forKey: .items) ?? []
    }
}

private final class BundledQuestDropItem: QuestDropItemProtocol, Decodable {
    var type: String?
    var key: String?
    var text: String?
    var onlyOwner: Bool = false
    var count: Int = 0

    enum CodingKeys: String, CodingKey {
        case type, key, text, onlyOwner, count
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        type = try values.decodeIfPresent(String.self, forKey: .type)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        onlyOwner = try values.decodeIfPresent(Bool.self, forKey: .onlyOwner) ?? false
        count = try values.decodeIfPresent(Int.self, forKey: .count) ?? 0
    }
}

private final class BundledQuestColors: QuestColorsProtocol, Decodable {
    var dark: String?
    var medium: String?
    var light: String?
    var extralight: String?
}

private final class BundledFAQEntry: FAQEntryProtocol, Decodable {
    var index: Int = 0
    var question: String?
    var ios: String?
    var web: String?

    enum CodingKeys: String, CodingKey {
        case question, ios, web
    }
}

private final class BundledPet: PetProtocol, Decodable {
    var key: String?
    var egg: String?
    var potion: String?
    var type: String?
    var text: String?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, egg, potion, type, text
    }
}

private final class BundledMount: MountProtocol, Decodable {
    var key: String?
    var egg: String?
    var potion: String?
    var type: String?
    var text: String?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, egg, potion, type, text
    }
}

private final class BundledCustomization: CustomizationProtocol, Decodable {
    var key: String?
    var type: String?
    var text: String?
    var notes: String?
    var group: String?
    var price: Float = 0
    var set: CustomizationSetProtocol?
    var isValid: Bool = true
    var isManaged: Bool = false

    enum CodingKeys: String, CodingKey {
        case key, price, text, notes, set
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        price = try values.decodeIfPresent(Float.self, forKey: .price) ?? 0
        text = try values.decodeIfPresent(String.self, forKey: .text)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        set = try values.decodeIfPresent(BundledCustomizationSet.self, forKey: .set)
    }
}

private final class BundledCustomizationSet: CustomizationSetProtocol, Decodable {
    var setItems: [CustomizationProtocol]? {
        return nil
    }
    var key: String?
    var text: String?
    var availableFrom: Date?
    var availableUntil: Date?
    var setPrice: Float = 0

    enum CodingKeys: String, CodingKey {
        case key, text, availableFrom, availableUntil, setPrice
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        key = try values.decodeIfPresent(String.self, forKey: .key)
        text = try values.decodeIfPresent(String.self, forKey: .text)
        availableFrom = try values.decodeIfPresent(Date.self, forKey: .availableFrom)
        availableUntil = try values.decodeIfPresent(Date.self, forKey: .availableUntil)
        setPrice = try values.decodeIfPresent(Float.self, forKey: .setPrice) ?? 0
    }
}

private final class BundledGearSet: GearSetProtocol, Decodable {
    var key: String?
    var text: String?
    var start: Date?
    var end: Date?
}