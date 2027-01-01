import Foundation

/// Simulator-only sample recipe.
public func sampleRecipeData() -> Data? {
    Bundle.module.url(forResource: "sample-recipe", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
}
