//
//  ContentView.swift
//  VisualIntelligenceDemo
//
//  Created by Itsuki on 2026/06/09.
//

// Create an open intent to land users on the right screen
import AppIntents
import SwiftUI
import Vision

// MARK: - View
struct ContentView: View {
    @Environment(FoodsManager.self) private var manager

    private var filteredFood: [FoodEntity] {
        let query = manager.searchQuery.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if query.isEmpty {
            return self.manager.foods
        }
        return self.manager.foods.filter({
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.type.rawValue.localizedCaseInsensitiveContains(query)
        })
    }

    var body: some View {
        @Bindable var manager = manager
        ScrollView {
            LazyVGrid(
                columns: [
                    .init(.adaptive(minimum: 80, maximum: 80), spacing: 32)
                ],
                spacing: 32
            ) {
                ForEach(filteredFood) { food in
                    let selected = food.id == manager.selectedFood?.id
                    VStack {
                        Image(food.name)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 80, height: 80)
                            .background(.gray.opacity(0.2))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                            .overlay {
                                if selected {
                                    RoundedRectangle(cornerRadius: 16).fill(
                                        .clear
                                    ).stroke(.red, style: .init(lineWidth: 4))
                                }
                            }
                            .onTapGesture {
                                manager.openFood(food)
                            }

                        Text(food.name)
                        Text(food.type.rawValue.capitalized)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                    }
                    .scaleEffect(selected ? 1.2 : 1.0)

                }
            }
            .searchable(text: $manager.searchQuery)
            .animation(.linear, value: manager.selectedFood?.id)
            .padding()
            .scrollTargetLayout()
        }
    }
}

// MARK: - App Entity
struct FoodEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = FoodEntityQuery()

    let id: String
    let name: String
    let imageData: Data
    let type: FoodType

    // tells visual intelligence how to represent the entity
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: type.localizedStringResource,
            image: .init(data: imageData)
        )
    }

    // MARK: Query
    struct FoodEntityQuery: EntityQuery {
        @Dependency
        var manager: FoodsManager

        func entities(for identifiers: [FoodEntity.ID]) async throws
            -> [FoodEntity]
        {
            return await manager.foods(for: identifiers)
        }
    }
}

extension FoodEntity {
    static var all: [FoodEntity] {
        let foodNameType: [(String, FoodType)] = [
            ("apple", .fruit),
            ("asparagus", .vegetable),
            ("banana", .fruit),
            ("cabbage", .vegetable),
            ("carrot", .vegetable),
            ("grape", .fruit),
            ("kiwi", .fruit),
            ("onion", .vegetable),
            ("peach", .fruit),
            ("potato", .vegetable),
            ("pumpkin", .vegetable),
            ("spinach", .vegetable),
            ("watermelon", .fruit),
        ]

        #if os(macOS)

            let foods: [FoodEntity] = foodNameType.map({
                .init(
                    id: $0.0,
                    name: $0.0,
                    imageData: NSImage(named: $0.0)?.data ?? Data(),
                    type: $0.1
                )
            })
        #else
            let foods: [FoodEntity] = foodNameType.map({
                .init(
                    id: $0.0,
                    name: $0.0,
                    imageData: UIImage(named: $0.0)?.pngData() ?? Data(),
                    type: $0.1
                )
            })

        #endif

        return foods.filter({ $0.imageData.count > 0 })
    }
}

#if os(macOS)
    extension NSImage {
        var data: Data? {
            guard
                let cgImage = self.cgImage(
                    forProposedRect: nil,
                    context: nil,
                    hints: nil
                )
            else { return nil }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            rep.size = self.size
            return rep.representation(using: .png, properties: [:])
        }
    }
#endif

enum FoodType: String, AppEnum {
    case vegetable
    case fruit
    static let typeDisplayRepresentation: TypeDisplayRepresentation =
        "Food Type"

    static let caseDisplayRepresentations: [FoodType: DisplayRepresentation] = [
        .fruit: "Fruit", .vegetable: "Vegetable",
    ]

}

// MARK: - Manager
@Observable
class FoodsManager {
    private(set) var selectedFood: FoodEntity?

    var searchQuery: String = ""

    private(set) var foods: [FoodEntity] = FoodEntity.all

    private var featurePrints: [FoodEntity.ID: FeaturePrintObservation] = [:]
    private var task: Task<Void, Error>?
    init() {
        let savedPrints = loadFeaturePrints()
        if let savedPrints, !savedPrints.isEmpty {
            featurePrints = savedPrints
            return
        }

        self.task = Task {
            do {
                self.featurePrints = try await generateFeaturePrints()
                self.saveFeaturePrints(self.featurePrints)
            } catch (let error) {
                print(
                    "Error generating feature prints: \(error.localizedDescription)"
                )
            }
        }
    }

    func openFood(_ food: FoodEntity) {
        self.selectedFood = food
    }

    func setSearch(_ query: String) {
        self.searchQuery = query
    }

    private func generateFeaturePrints() async throws -> [FoodEntity.ID:
        FeaturePrintObservation]
    {
        return try await withThrowingTaskGroup(
            of: [FoodEntity.ID: FeaturePrintObservation].self
        ) { group in
            var featurePrints: [FoodEntity.ID: FeaturePrintObservation] = [:]
            for food in foods {
                group.addTask {
                    let print = try await self.generateFeaturePrint(
                        for: food.imageData
                    )
                    return [food.id: print]
                }
            }
            for try await result in group {
                featurePrints.merge(result, uniquingKeysWith: { $1 })
            }

            return featurePrints
        }
    }

    // save in user defaults to avoid computing every time.
    private func saveFeaturePrints(
        _ featurePrints: [FoodEntity.ID: FeaturePrintObservation]
    ) {
        let encoder = JSONEncoder()
        if let encodedData = try? encoder.encode(featurePrints) {
            UserDefaults.standard.set(encodedData, forKey: "featurePrints")
        }
    }

    private func loadFeaturePrints() -> [FoodEntity.ID:
        FeaturePrintObservation]?
    {
        let decoder = JSONDecoder()
        if let data = UserDefaults.standard.data(forKey: "featurePrints"),
            let loadedFeaturePrints = try? decoder.decode(
                [FoodEntity.ID: FeaturePrintObservation].self,
                from: data
            )
        {
            return loadedFeaturePrints
        }
        return nil
    }

    func foods(for identifiers: [FoodEntity.ID]) -> [FoodEntity] {
        return self.foods.filter({ note in identifiers.contains(note.id) })
    }

    private func generateFeaturePrint(
        for imageData: Data
    ) async throws -> FeaturePrintObservation {
        let request = GenerateImageFeaturePrintRequest()
        let result = try await request.perform(on: imageData)
        return result
    }

    private func generateFeaturePrint(
        for pixelBuffer: CVReadOnlyPixelBuffer
    ) async throws -> FeaturePrintObservation {
        let request = GenerateImageFeaturePrintRequest()
        let result = try await request.perform(
            on: pixelBuffer.withUnsafeBuffer { $0 }
        )
        return result
    }

    // Other possible ways to extract information and matches the app content using Vision Framework
    // 1. Text extraction with RecognizeTextRequest
    // 2. Barcode/QR code
    // etc.
    func search(
        matching pixelBuffer: CVReadOnlyPixelBuffer,
        limit: Int = 10,
        maxDistance: Double = 1.0
    ) async throws -> [FoodEntity] {
        print(#function)
        let queryPrint = try await generateFeaturePrint(for: pixelBuffer)
        print(queryPrint)
        if self.featurePrints.isEmpty {
            self.task?.cancel()
            self.featurePrints = try await generateFeaturePrints()
            self.saveFeaturePrints(self.featurePrints)
        }
        let ids = try self.featurePrints.map({ key, value in
            // distance: similarity between two images
            let distance = try queryPrint.distance(to: value)
            return (key, distance)
        })
        .sorted { $0.1 < $1.1 }
        .filter({ $0.1 < maxDistance })
        .prefix(limit)
        .map(\.0)

        let foods = self.foods.filter { ids.contains($0.id) }
        return foods
    }
}

// MARK: - App Intents
// open up whatever user select within the Siri UI.
struct OpenFoodIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Food"

    @Parameter(title: "Food")
    var target: FoodEntity

    @Dependency var manager: FoodsManager

    func perform() async throws -> some IntentResult {
        await manager.openFood(target)
        return .result()
    }
}

#if canImport(VisualIntelligence)
    import VisualIntelligence

    // Adopt IntentValueQuery to return visual search results
    // VisualIntelligence only available on real device
    // iPhone models with Camera Control: https://support.apple.com/guide/iphone/aside/iph345af6a5d/26/ios/26
    struct SearchHandler: IntentValueQuery {
        @Dependency
        var manager: FoodsManager

        func values(for input: SemanticContentDescriptor) async throws
            -> [FoodEntity]
        {
            guard let pixelBuffer = input.pixelBuffer else {
                return []
            }

            return try await manager.search(matching: pixelBuffer)
        }
    }

    // Provide a link to in-app search
    @AppIntent(schema: .visualIntelligence.semanticContentSearch)
    struct SemanticContentSearchIntent: AppIntent {
        static let title: LocalizedStringResource = "Search in app"
        static let openAppWhenRun: Bool = true

        var semanticContent: SemanticContentDescriptor
        @Dependency var manager: FoodsManager

        func perform() async throws -> some IntentResult {
            guard let pixelBuffer = semanticContent.pixelBuffer else {
                return .result()
            }
            let matches = try await manager.search(matching: pixelBuffer)
            guard let first = matches.first else { return .result() }
            await manager.setSearch(first.type.rawValue)
            return .result()
        }
    }
#endif
