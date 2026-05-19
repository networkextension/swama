import Foundation

// MARK: - ModelPaths

/// Centralized configuration for model storage paths
public enum ModelPaths {
    /// The custom path for storing models (dynamically read from environment)
    public static var customModelsDirectory: URL? {
        if let customPath = ProcessInfo.processInfo.environment["SWAMA_MODELS"],
           !customPath.isEmpty
        {
            return URL(fileURLWithPath: customPath)
        }
        return nil
    }

    /// The preferred path for storing models (new installations)
    public static let preferredModelsDirectory: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".swama/models")
    }()

    /// The legacy path for models (for compatibility)
    public static let legacyModelsDirectory: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Documents/huggingface/models")
    }()

    /// The actual directory used for storing new models (respects SWAMA_MODELS environment variable)
    public static var activeModelsDirectory: URL {
        customModelsDirectory ?? preferredModelsDirectory
    }

    /// Get the local directory path for a specific model, checking both preferred and legacy locations
    /// Returns the first location where the model exists, or the preferred location if neither exists
    public static func getModelDirectory(for modelName: String) -> URL {
        let customPath = customModelsDirectory?.appendingPathComponent(modelName)
        let preferredPath = preferredModelsDirectory.appendingPathComponent(modelName)
        let legacyPath = legacyModelsDirectory.appendingPathComponent(modelName)

        // 1. Honor `.swama-meta.json` paths first (these may rewrite the path via metadata).
        if let customPath,
           FileManager.default.fileExists(atPath: customPath.appendingPathComponent(".swama-meta.json").path)
        {
            return parseModelMetadataPath(from: customPath.appendingPathComponent(".swama-meta.json"))
        }

        if FileManager.default.fileExists(atPath: preferredPath.appendingPathComponent(".swama-meta.json").path) {
            return parseModelMetadataPath(from: preferredPath.appendingPathComponent(".swama-meta.json"))
        }

        if FileManager.default.fileExists(atPath: legacyPath.appendingPathComponent(".swama-meta.json").path) {
            return legacyPath
        }

        // 2. Fall back to any directory that *looks* like a model dir (config.json etc.),
        //    even without the metadata file — covers manually-placed checkouts.
        if let customPath, isModelShapedDirectory(customPath) {
            return customPath
        }
        if isModelShapedDirectory(preferredPath) {
            return preferredPath
        }
        if isModelShapedDirectory(legacyPath) {
            return legacyPath
        }

        // 3. Nothing exists yet — return the active write target for new downloads.
        if let customPath {
            return customPath
        }
        return preferredPath
    }

    private static func parseModelMetadataPath(from metaURL: URL) -> URL {
        guard let data = try? Data(contentsOf: metaURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let path = json["path"] as? String
        else {
            return metaURL.deletingLastPathComponent()
        }

        return URL(fileURLWithPath: path)
    }

    /// Check if a model exists locally by checking for .swama-meta.json file
    /// or for a model-shaped directory (one with config.json/tokenizer files).
    public static func modelExistsLocally(_ modelName: String) -> Bool {
        let modelDir = getModelDirectory(for: modelName)
        let metaPath = modelDir.appendingPathComponent(".swama-meta.json").path
        if FileManager.default.fileExists(atPath: metaPath) {
            return true
        }
        return isModelShapedDirectory(modelDir)
    }

    /// Resolve a possibly-short model name to a full local ID by scanning all model
    /// directories. Returns the canonical "<org>/<name>" or "<name>" form when the
    /// input matches a locally available model.
    ///
    /// Matching priority:
    /// 1. Exact match (already an `<org>/<name>` or flat layout) — returns the input.
    /// 2. Short-name match: `<root>/<org>/<modelName>` whose last path component matches.
    public static func resolveLocalModelID(_ modelName: String) -> String? {
        if modelExistsLocally(modelName) {
            return modelName
        }

        let target = modelName.lowercased()
        for root in allModelsDirectories {
            guard let orgDirs = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for orgDir in orgDirs where orgDir.hasDirectoryPath {
                let candidates = (try? FileManager.default.contentsOfDirectory(
                    at: orgDir,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )) ?? []

                for candidate in candidates where candidate.hasDirectoryPath {
                    if candidate.lastPathComponent.lowercased() == target,
                       hasMetadataOrModelFiles(candidate)
                    {
                        return "\(orgDir.lastPathComponent)/\(candidate.lastPathComponent)"
                    }
                }
            }
        }

        return nil
    }

    private static func isModelShapedDirectory(_ url: URL) -> Bool {
        let signals = ["config.json", "tokenizer.json", "tokenizer_config.json"]
        for name in signals where FileManager.default
            .fileExists(atPath: url.appendingPathComponent(name).path)
        {
            return true
        }
        return false
    }

    private static func hasMetadataOrModelFiles(_ url: URL) -> Bool {
        if FileManager.default.fileExists(atPath: url.appendingPathComponent(".swama-meta.json").path) {
            return true
        }
        return isModelShapedDirectory(url)
    }

    /// Get all directories that should be scanned for models, deduplicated by
    /// resolved (standardized) path so the same physical directory isn't visited twice.
    public static var allModelsDirectories: [URL] {
        var directories = [preferredModelsDirectory, legacyModelsDirectory]
        if let customDirectory = customModelsDirectory {
            directories.insert(customDirectory, at: 0)
        }

        var seen = Set<String>()
        return directories.filter { url in
            seen.insert(url.standardizedFileURL.resolvingSymlinksInPath().path).inserted
        }
    }

    /// Remove a model from disk
    /// Returns true if model was found and deleted, false if model wasn't found
    public static func removeModel(_ modelName: String) throws -> Bool {
        let locations = [
            customModelsDirectory?.appendingPathComponent(modelName),
            preferredModelsDirectory.appendingPathComponent(modelName),
            legacyModelsDirectory.appendingPathComponent(modelName)
        ].compactMap(\.self)

        for location in locations {
            let metadataFile = location.appendingPathComponent(".swama-meta.json")
            if FileManager.default.fileExists(atPath: metadataFile.path) {
                try FileManager.default.removeItem(at: location)
                return true
            }
        }

        return false // Model not found
    }
}

private extension URL {
    var hasDirectoryPath: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}
