import Darwin
import Foundation

/// Descriptor-relative filesystem primitives shared by the remote command
/// inbox and result exchange. Every path is opened no-follow so a user-owned
/// entry cannot redirect privileged reads or writes.
enum RemoteCommandExchangeFilesystem {
    static func openDirectory(
        _ url: URL,
        requiredOwnerUserID: UInt32?,
        forEnumeration: Bool = false
    ) throws -> Int32 {
        let access = forEnumeration ? O_RDONLY : O_SEARCH
        let descriptor = Darwin.open(url.path, access | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFDIR,
              requiredOwnerUserID == nil || metadata.st_uid == requiredOwnerUserID
        else {
            close(descriptor)
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        return descriptor
    }

    static func openDirectoryIfPresent(
        _ url: URL,
        requiredOwnerUserID: UInt32?,
        forEnumeration: Bool = false
    ) throws -> Int32? {
        var metadata = stat()
        if lstat(url.path, &metadata) != 0 {
            if errno == ENOENT {
                return nil
            }
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        guard metadata.st_mode & S_IFMT == S_IFDIR else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        return try openDirectory(
            url,
            requiredOwnerUserID: requiredOwnerUserID,
            forEnumeration: forEnumeration
        )
    }

    static func entryNames(in directory: Int32, maximumCount: Int) throws -> [String] {
        guard maximumCount > 0 else { return [] }
        let duplicate = dup(directory)
        guard duplicate >= 0, let stream = fdopendir(duplicate) else {
            if duplicate >= 0 {
                close(duplicate)
            }
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }
            if name != ".", name != ".." {
                names.append(name)
                if names.count == maximumCount {
                    break
                }
            }
        }
        return names
    }

    static func quarantine(names: [String], from directory: Int32, beside url: URL) throws {
        guard !names.isEmpty else { return }
        let parentURL = url.deletingLastPathComponent()
        let parent = try openDirectory(parentURL, requiredOwnerUserID: nil)
        defer { close(parent) }

        var quarantineName: String?
        for _ in 0 ..< 8 {
            let candidate = ".remote-command-quarantine-\(UUID().uuidString.lowercased())"
            let status = candidate.withCString { mkdirat(parent, $0, 0o700) }
            if status == 0 {
                quarantineName = candidate
                break
            }
            guard errno == EEXIST else {
                throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
            }
        }
        guard let quarantineName else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        let quarantine = quarantineName.withCString {
            openat(parent, $0, O_SEARCH | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        }
        guard quarantine >= 0 else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        defer { close(quarantine) }

        for name in names {
            let destination = UUID().uuidString.lowercased()
            let status = name.withCString { sourceName in
                destination.withCString { destinationName in
                    renameat(directory, sourceName, quarantine, destinationName)
                }
            }
            guard status == 0 || errno == ENOENT else {
                throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
            }
        }
    }

    static func readRegularFileIfPresent(
        named name: String,
        in directory: Int32,
        maximumBytes: Int
    ) throws -> Data? {
        let descriptor = name.withCString {
            openat(directory, $0, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        }
        guard descriptor >= 0 else {
            if errno == ENOENT {
                return nil
            }
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_nlink == 1
        else {
            close(descriptor)
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        defer { close(descriptor) }
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = buffer.withUnsafeMutableBytes { bytes in
                Darwin.read(descriptor, bytes.baseAddress, bytes.count)
            }
            if count == 0 {
                return result
            }
            if count < 0 {
                if errno == EINTR {
                    continue
                }
                throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
            }
            guard result.count + count <= maximumBytes else {
                throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
            }
            result.append(buffer, count: count)
        }
    }

    static func writeAtomically(
        _ data: Data,
        named name: String,
        in directory: Int32,
        permissions: mode_t,
        replaceExisting: Bool = true
    ) throws {
        if !replaceExisting {
            var metadata = stat()
            let status = name.withCString { fstatat(directory, $0, &metadata, AT_SYMLINK_NOFOLLOW) }
            if status == 0 {
                return
            }
            guard errno == ENOENT else {
                throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
            }
        }
        let temporary = ".curfew-\(UUID().uuidString.lowercased()).tmp"
        let descriptor = temporary.withCString {
            openat(
                directory,
                $0,
                O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
                permissions
            )
        }
        guard descriptor >= 0 else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        var completed = false
        defer {
            close(descriptor)
            if !completed {
                temporary.withCString { _ = unlinkat(directory, $0, 0) }
            }
        }
        try writeFully(data, to: descriptor)
        guard fsync(descriptor) == 0 else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        let renamed = temporary.withCString { temporaryName in
            name.withCString { destinationName in
                renameat(directory, temporaryName, directory, destinationName)
            }
        }
        guard renamed == 0 else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
        completed = true
    }

    private static func writeFully(_ data: Data, to descriptor: Int32) throws {
        try data.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(
                    descriptor,
                    base.advanced(by: offset),
                    bytes.count - offset
                )
                guard count > 0 else {
                    throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
                }
                offset += count
            }
        }
    }

    static func remove(named name: String, in directory: Int32) throws {
        let status = name.withCString { unlinkat(directory, $0, 0) }
        guard status == 0 || errno == ENOENT else {
            throw RemoteCommandResultExchangeError.unsafeFilesystemEntry
        }
    }
}
