import Foundation

/// A container that runs, as Docker says.
struct Container: Equatable, Identifiable, Sendable {
    /// As Docker prints it: 12 characters.
    let id: String
    let name: String
    /// "node:22". Nil when `docker ps` didn't list the container.
    let image: String?
    /// In bytes. Nil when `docker stats` didn't say.
    let memory: UInt64?
    /// As Docker counts it: 100 is one whole core. Nil when `docker stats` didn't say.
    let processor: Double?
}

/// What Tug knows about Docker after it asked.
enum DockerAnswer: Equatable, Sendable {
    /// The program `docker` is in none of its places.
    case missing
    /// Its commands go to another machine.
    case elsewhere
    /// It gave no answer. With what it said, for the help of the line.
    case stopped(String)
    case running([Container])
}

/// What Tug gives `docker`, one command after the other. The first one asks where Docker's commands go, and needs no Docker that runs.
let dockerHostArguments = ["context", "inspect", "--format", "{{.Endpoints.docker.Host}}"]
let dockerStatsArguments = ["stats", "--no-stream", "--format", "{{json .}}"]
let dockerListArguments = ["ps", "--format", "{{json .}}"]

/// Where `docker` can be, the first place first: where Docker Desktop and Homebrew link it, the folders of Docker Desktop, OrbStack and
/// Rancher Desktop in the home folder, and the app of Docker Desktop. An app doesn't get the PATH of a shell, so Tug looks itself.
func dockerPlaces(home: String) -> [String] {
    [
        "/usr/local/bin", "/opt/homebrew/bin", "\(home)/.docker/bin", "\(home)/.orbstack/bin", "\(home)/.rd/bin",
        "/Applications/Docker.app/Contents/Resources/bin",
    ].map { "\($0)/docker" }
}

/// "2.352MiB" in bytes. Docker counts in steps of 1,024 for memory, and other tools behind the command may count in steps of 1,000. Nil
/// for what isn't a number with a unit: Tug shows a dash then, and never a number that may be wrong.
func bytes(ofDockerSize text: some StringProtocol) -> UInt64? {
    let digits = text.prefix { $0 == "." || isDigit($0) }
    guard let number = plainNumber(digits), let unit = sizeUnits[String(text[digits.endIndex...])] else { return nil }
    // Nil for a number that is too large for a count of bytes.
    return UInt64(exactly: (number * unit).rounded())
}

/// "0.03%" as 0.03. Nil for what isn't a number with a percent sign.
func share(ofDockerPercent text: some StringProtocol) -> Double? {
    text.hasSuffix("%") ? plainNumber(text.dropLast()) : nil
}

/// What one of each unit counts in bytes.
private let sizeUnits: [String: Double] = [
    "B": 1, "KiB": 1024, "MiB": 1_048_576, "GiB": 1_073_741_824, "TiB": 1_099_511_627_776,
    "kB": 1000, "KB": 1000, "MB": 1_000_000, "GB": 1_000_000_000, "TB": 1_000_000_000_000,
]

private func isDigit(_ character: Character) -> Bool { ("0"..."9").contains(character) }

/// Digits, or digits, one point and digits. `Double` alone also reads "nan", "inf" and "1e3", which are no numbers of Docker.
private func plainNumber(_ text: some StringProtocol) -> Double? {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(isDigit) }) else { return nil }
    return Double(String(text))
}

/// A line of `docker stats`. Tug needs only these keys, and each of them may be missing.
private struct StatsLine: Decodable {
    let id: String?
    let name: String?
    let memory: String?
    let processor: String?

    enum CodingKeys: String, CodingKey {
        case id = "ID", name = "Name", memory = "MemUsage", processor = "CPUPerc"
    }
}

/// A line of `docker ps`.
private struct ListLine: Decodable {
    let id: String?
    let names: String?
    let image: String?

    enum CodingKeys: String, CodingKey {
        case id = "ID", names = "Names", image = "Image"
    }
}

/// Nil for "", and for "--", which Docker writes for what it doesn't know.
private func known(_ text: String?) -> String? {
    text.flatMap { $0.isEmpty || $0 == "--" ? nil : $0 }
}

/// The lines of an answer of Docker, by the ID of their container. A line that can't be read is left out, and so is one without an ID.
private func lines<Line: Decodable>(of text: String, id: (Line) -> String?) -> [String: Line] {
    var lines: [String: Line] = [:]
    for text in text.split(whereSeparator: \.isNewline) {
        guard let line = try? JSONDecoder().decode(Line.self, from: Data(text.utf8)), let id = known(id(line)), lines[id] == nil else { continue }
        lines[id] = line
    }
    return lines
}

/// The containers of the two answers of Docker, by name. `docker stats` has their memory and their processor, and `docker ps` their
/// image. A container that only one of the two knows still counts: it may have started or stopped between them.
func containers(stats: String, list: String) -> [Container] {
    let measured: [String: StatsLine] = lines(of: stats, id: \.id)
    let listed: [String: ListLine] = lines(of: list, id: \.id)
    let found = Set(measured.keys).union(listed.keys).map { id in
        let (stats, line) = (measured[id], listed[id])
        return Container(
            // A container can have several names, with commas between them.
            id: id, name: known(stats?.name) ?? known(line?.names?.split(separator: ",").first.map(String.init)) ?? id, image: known(line?.image),
            // "2.352MiB / 982.5MiB" is what it uses, and what it may use.
            memory: stats?.memory.flatMap { $0.components(separatedBy: " / ").first }.flatMap { bytes(ofDockerSize: $0) },
            processor: stats?.processor.flatMap { share(ofDockerPercent: $0) }
        )
    }
    return found.sorted { $0.name != $1.name ? $0.name < $1.name : $0.id < $1.id }
}

/// Asks Docker with `run`, which gives what one command wrote, or what it complained about. It never says `.missing`: only who has the
/// program knows whether it is there.
func dockerAnswer(run: @Sendable ([String]) async -> Result<String, ComputerError>) async -> DockerAnswer {
    // Docker itself says where its commands go, because that depends on its context and on DOCKER_HOST.
    switch await run(dockerHostArguments) {
    case .failure(.failed(let words)): return .stopped(words)
    case .success(let host): guard host.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("unix://") else { return .elsewhere }
    }
    switch await run(dockerStatsArguments) {
    case .failure(.failed(let words)): return .stopped(words)
    case .success(let stats):
        // `docker stats` answered, so Docker runs. Without the list, a container only has no image.
        let list = (try? await run(dockerListArguments).get()) ?? ""
        return .running(containers(stats: stats, list: list))
    }
}
