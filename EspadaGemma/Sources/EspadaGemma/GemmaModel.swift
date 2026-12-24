import Foundation

/// Gemma 4 E4B, Google's, under the Apache 2.0 licence: one file, brought once when the reader asks.
public enum GemmaModel {
    /// A fixed revision, so the file can never change under the app. (The first with the numbers right
    /// on iPhone: before it «Juan 3:16» could come out as «Juan 33:16».)
    public static let source = URL(string: "https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/80a37bb066c198b9464c839124b8541c33d5463f/")!
    public static let file = "gemma-4-E4B-it.litertlm"
    public static let bytes: Int64 = 3_486_040_064
    public static let sha256 = "5fe10535721076d52470ace26f54952b1648fbbaf5e56f707e5432a74dc5bd1d"
    /// What its first opening adds: the weights as this device's GPU wants them, and small files that
    /// differ from one device to another.
    public static let prepared: Int64 = 2_260_000_000

    /// Left with what was prepared once that has served: the name of an empty file.
    public static let proof = "probado"

    /// It was opened before. (By its size alone it could be asked for again and again on a device
    /// whose GPU wants a little less.)
    public static func isPrepared(in cache: URL) -> Bool {
        if FileManager.default.fileExists(atPath: cache.appending(path: proof).path) { return true }
        let files = try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: [.fileSizeKey])
        let size = (files ?? []).reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return size > prepared * 9 / 10
    }
}

/// The licences that come with it.
public enum GemmaLicences {
    public static let all: [(title: String, file: String)] = [
        ("Gemma 4 E4B (modelo), © Google", "gemma-4"),
        ("LiteRT-LM, © Google", "litert-lm"),
        ("Código de otros en LiteRT-LM", "litert-lm-terceros")
    ]
    public static func text(_ file: String) -> String {
        guard let url = Bundle.module.url(forResource: file, withExtension: "txt", subdirectory: "Licencias") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }
}
