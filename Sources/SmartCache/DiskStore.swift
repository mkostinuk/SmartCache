import Foundation

struct DiskStore{
    let directory: URL

    private var manager: FileManager{
        .default
    }

    static func defaultDirectory(name: String) -> URL?{
        FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("SmartCache", isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    func prepare(clearing: Bool){
        if clearing{
            try? manager.removeItem(at: directory)
        }
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func write(_ data: Data) throws -> URL{
        let url = directory.appendingPathComponent(UUID().uuidString)
        try data.write(to: url, options: .atomic)
        return url
    }

    func read(_ url: URL) throws -> Data{
        try Data(contentsOf: url)
    }

    func remove(_ url: URL){
        try? manager.removeItem(at: url)
    }

    func clear(){
        try? manager.removeItem(at: directory)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}
