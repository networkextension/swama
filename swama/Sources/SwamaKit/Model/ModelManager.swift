import Foundation

// MARK: - ModelManager

/// Manages available MLX models, providing functionalities to list and load them.
public enum ModelManager {
    /// Lists all locally available models.
    /// It scans both preferred and legacy directories for models and their metadata.
    public static func models() -> [ModelInfo] {
        var modelInfos: [ModelInfo] = []

        // Scan all model directories (both preferred and legacy)
        for modelsRootDirectory in ModelPaths.allModelsDirectories {
            let directoryModels = scanModelsDirectory(at: modelsRootDirectory)
            modelInfos.append(contentsOf: directoryModels)
        }

        return modelInfos
    }

    /// Scans a specific models directory and returns ModelInfo array
    private static func scanModelsDirectory(at modelsRootDirectory: URL) -> [ModelInfo] {
        var modelInfos: [ModelInfo] = []

        let orgDirs: [URL]
        do {
            orgDirs = try FileManager.default.contentsOfDirectory(
                at: modelsRootDirectory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        }
        catch {
            // Only log error if the directory should exist (not for optional paths)
            if FileManager.default.fileExists(atPath: modelsRootDirectory.path) {
                fputs(
                    "SwamaKit.ModelManager: Error reading models root directory \(modelsRootDirectory.path): \(error.localizedDescription)\n",
                    stderr
                )
            }
            return [] // Return empty if the root directory is inaccessible
        }

        // Iterate through organization directories (e.g., mlx-community)
        for orgDir in orgDirs {
            guard orgDir.hasDirectoryPath else {
                continue
            }

            let modelNameDirs: [URL]
            do {
                modelNameDirs = try FileManager.default.contentsOfDirectory(
                    at: orgDir,
                    includingPropertiesForKeys: [.isDirectoryKey, .creationDateKey],
                    options: [.skipsHiddenFiles]
                )
            }
            catch {
                fputs(
                    "SwamaKit.ModelManager: Error reading contents of org directory \(orgDir.path): \(error.localizedDescription)\n",
                    stderr
                )
                continue
            }

            for modelDir in modelNameDirs {
                guard modelDir.hasDirectoryPath else {
                    continue
                }

                let modelID = "\(orgDir.lastPathComponent)/\(modelDir.lastPathComponent)"
                let metaURL = modelDir.appendingPathComponent(".swama-meta.json")

                if FileManager.default.fileExists(atPath: metaURL.path) {
                    if let info = parseModelMetadata(metaURL: metaURL, modelID: modelID) {
                        modelInfos.append(info)
                    }
                }
                else if looksLikeModelDirectory(modelDir) {
                    if let info = scanDirectoryAsModel(modelDir: modelDir, modelID: modelID) {
                        modelInfos.append(info)
                    }
                }
            }
        }

        // Additional: support flat model directories (e.g., ~/.swama/models/llama2/)
        for modelDir in orgDirs {
            guard modelDir.hasDirectoryPath else {
                continue
            }

            let modelID = modelDir.lastPathComponent
            let metaURL = modelDir.appendingPathComponent(".swama-meta.json")

            if FileManager.default.fileExists(atPath: metaURL.path) {
                if let info = parseModelMetadata(metaURL: metaURL, modelID: modelID) {
                    modelInfos.append(info)
                }
            }
            else if looksLikeModelDirectory(modelDir) {
                if let info = scanDirectoryAsModel(modelDir: modelDir, modelID: modelID) {
                    modelInfos.append(info)
                }
            }
        }

        return modelInfos
    }

    /// A directory is treated as a model when it contains a `config.json` file
    /// (or other tell-tale model files), even without a `.swama-meta.json`.
    private static func looksLikeModelDirectory(_ url: URL) -> Bool {
        let signals = ["config.json", "tokenizer.json", "tokenizer_config.json"]
        for name in signals where FileManager.default
            .fileExists(atPath: url.appendingPathComponent(name).path)
        {
            return true
        }
        return false
    }

    private static func scanDirectoryAsModel(modelDir: URL, modelID: String) -> ModelInfo? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: modelDir.path)
        let creationDate = (attrs?[.creationDate] as? Date) ?? Date()
        let size = directorySize(at: modelDir)

        return ModelInfo(
            id: modelID,
            created: Int(creationDate.timeIntervalSince1970),
            sizeInBytes: size,
            source: .directoryScan,
            rawMetadata: nil
        )
    }

    /// Calculate total size of a directory recursively
    private static func directorySize(at url: URL) -> Int64 {
        var totalSize: Int64 = 0
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        )
        else {
            return 0
        }

        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let fileSize = values.fileSize
            else {
                continue
            }
            totalSize += Int64(fileSize)
        }

        return totalSize
    }

    private static func parseModelMetadata(metaURL: URL, modelID: String) -> ModelInfo? {
        do {
            let data = try Data(contentsOf: metaURL)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let created = json["created"] as? Int,
                  let size = (json["size_in_bytes"] as? NSNumber)?.int64Value
            else {
                fputs("SwamaKit.ModelManager: Invalid .swama-meta.json for \(modelID)\n", stderr)
                return nil
            }

            return ModelInfo(
                id: modelID,
                created: created,
                sizeInBytes: size,
                source: .metaFile,
                rawMetadata: json
            )
        }
        catch {
            fputs(
                "SwamaKit.ModelManager: Error reading .swama-meta.json for \(modelID): \(error.localizedDescription)\n",
                stderr
            )
            return nil
        }
    }
}

// MARK: - MetadataSource

/// Describes the source of the model's metadata.
public enum MetadataSource {
    case metaFile
    case directoryScan
}

// MARK: - ModelInfo

/// Basic information about a model.
public struct ModelInfo: Identifiable { // Added Identifiable for potential UI usage
    public let id: String
    public let created: Int // Unix timestamp of creation
    public let sizeInBytes: Int64
    public let source: MetadataSource
    public let rawMetadata: [String: Any]? // Full metadata from .swama-meta.json, if available

    public init(
        id: String,
        created: Int,
        sizeInBytes: Int64,
        source: MetadataSource,
        rawMetadata: [String: Any]? = nil
    ) {
        self.id = id
        self.created = created
        self.sizeInBytes = sizeInBytes
        self.source = source
        self.rawMetadata = rawMetadata
    }
}

/// Utility extension to check if a URL points to a directory.
private extension URL {
    var hasDirectoryPath: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }
}

/// Extension for URLSession to provide modern async data fetching.
@available(macOS 10.15, iOS 13.0, watchOS 6.0, tvOS 13.0, *)
extension URLSession {
    /// Asynchronously fetches data from a URL.
    /// This is a convenience wrapper around the instance method.
    func data(from url: URL) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = self.dataTask(with: url) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                }
                else if let data, let response {
                    continuation.resume(returning: (data, response))
                }
                else {
                    continuation.resume(throwing: URLError(.unknown))
                }
            }
            task.resume()
        }
    }
}
