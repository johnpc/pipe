import Foundation

/// Fetches a YouTube HLS master playlist and picks the audio-only playlist to
/// play in audio mode, so the player never downloads video frames just to
/// listen. (A media playlist is playable by AVPlayer on its own.)
enum HLSMasterLoader {
    /// The server answered the master URL with an error status.
    struct HTTPStatusError: Error, Equatable { let status: Int }

    static func load(_ master: URL, session: URLSession = .shared) async throws -> HLSMaster {
        let (data, response) = try await session.data(from: master)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HTTPStatusError(status: http.statusCode)
        }
        return HLSMaster.parse(String(decoding: data, as: UTF8.self), relativeTo: master)
    }

    enum AudioPlaylist: Equatable {
        /// Play this rendition playlist.
        case rendition(URL)
        /// The master could not be read or offers no audio renditions; play
        /// the master and let AVPlayer sort it out.
        case useMaster
        /// The server refused the master URL (expired, culled): building a
        /// player on it would only fail more slowly. Re-resolve instead.
        case dead(status: Int)
    }

    /// The audio rendition playlist for `preferred`, or what to do instead.
    static func audioPlaylist(master: URL, preferred: String, session: URLSession = .shared) async -> AudioPlaylist {
        do {
            guard let uri = try await load(master, session: session).audioRendition(preferred: preferred)?.uri else { return .useMaster }
            return .rendition(uri)
        } catch let error as HTTPStatusError where StreamProbe.verdict(status: error.status) == false {
            return .dead(status: error.status)
        } catch {
            return .useMaster
        }
    }
}
