import Foundation
import Testing
@testable import ComputerFeature

/// The examples of Docker's documentation for `docker stats` and for `docker ps`, with the label left out. They are of two containers.
private let statsOfTheDocs = #"{"BlockIO":"0B / 13.3kB","CPUPerc":"0.03%","Container":"nginx","ID":"ed37317fbf42","MemPerc":"0.24%","MemUsage":"2.352MiB / 982.5MiB","Name":"nginx","NetIO":"539kB / 606kB","PIDs":"2"}"#
private let listOfTheDocs = #"{"Command":"\"/docker-entrypoint.…\"","CreatedAt":"2021-03-10 00:15:05 +0100 CET","ID":"a762a2b37a1d","Image":"nginx","Labels":"","LocalVolumes":"0","Mounts":"","Names":"boring_keldysh","Networks":"bridge","Ports":"80/tcp","RunningFor":"4 seconds ago","Size":"0B","State":"running","Status":"Up 3 seconds"}"#
private let onThisMac = "unix:///Users/me/.docker/run/docker.sock\n"

private func stats(_ id: String, _ name: String, memory: String, processor: String) -> String {
    #"{"BlockIO":"0B / 0B","CPUPerc":"\#(processor)","Container":"\#(id)","ID":"\#(id)","MemPerc":"1.00%","MemUsage":"\#(memory)","Name":"\#(name)","NetIO":"0B / 0B","PIDs":"3"}"#
}

private func listed(_ id: String, _ name: String, image: String) -> String {
    #"{"Command":"\"run\"","CreatedAt":"2026-12-31 10:00:00 +0000 UTC","ID":"\#(id)","Image":"\#(image)","Labels":"","LocalVolumes":"0","Mounts":"","Names":"\#(name)","Networks":"bridge","Ports":"","RunningFor":"2 hours ago","Size":"0B","State":"running","Status":"Up 2 hours"}"#
}

/// A made-up `docker`: what each command writes, by its first word. It keeps the commands that it got.
private final class FakeDocker: @unchecked Sendable {
    private let lock = NSLock()
    private let answers: [String: Result<String, ComputerError>]
    private var asked: [String] = []

    init(_ answers: [String: Result<String, ComputerError>]) { self.answers = answers }

    var commands: [String] { lock.withLock { asked } }

    func run(_ arguments: [String]) -> Result<String, ComputerError> {
        lock.withLock { asked.append(arguments.first ?? "") }
        return answers[arguments.first ?? ""] ?? .failure(.failed("no answer"))
    }

    /// What Tug makes of it.
    func answer() async -> DockerAnswer { await dockerAnswer { self.run($0) } }
}

@Suite struct ContainersTests {
    @Test func dockerIsLookedForWhereTheToolsPutIt() {
        #expect(dockerPlaces(home: "/Users/me") == [
            "/usr/local/bin/docker", "/opt/homebrew/bin/docker", "/Users/me/.docker/bin/docker", "/Users/me/.orbstack/bin/docker",
            "/Users/me/.rd/bin/docker", "/Applications/Docker.app/Contents/Resources/bin/docker",
        ])
    }

    /// Review Focus 2.
    @Test func aSizeOfDockerIsReadInBytes() {
        #expect(bytes(ofDockerSize: "2.352MiB") == 2_466_251)
        #expect(bytes(ofDockerSize: "196KiB") == 200_704)
        #expect(bytes(ofDockerSize: "1.5GiB") == 1_610_612_736)
        #expect(bytes(ofDockerSize: "0B") == 0)
        // Units of 1,000, as another tool behind the command may write them.
        #expect(bytes(ofDockerSize: "13.3kB") == 13_300)
        #expect(bytes(ofDockerSize: "539MB") == 539_000_000)
        // What Tug can't read is no number: never 0, never a guess, and never the end of Tug.
        for text in ["--", "", "MiB", "12", "12XB", "1,5GiB", "-3MiB", "nanMiB", "infGiB", "1e3MiB", "1.MiB", ".5MiB", "999999999999999999999999999999GiB"] {
            #expect(bytes(ofDockerSize: text) == nil, "\(text)")
        }
    }

    /// Review Focus 2.
    @Test func aShareOfDockerIsReadAsItsNumber() {
        #expect(share(ofDockerPercent: "0.03%") == 0.03)
        #expect(share(ofDockerPercent: "150.25%") == 150.25)
        #expect(share(ofDockerPercent: "0.00%") == 0)
        for text in ["--", "", "%", "12", "nan%", "inf%", "-1.00%", "1,5%", "1e3%"] { #expect(share(ofDockerPercent: text) == nil, "\(text)") }
    }

    @Test func theTwoAnswersOfDockerAreOneListByName() {
        let found = containers(
            stats: [
                stats("3c4d5e6f7a8b", "redis", memory: "18MiB / 7.667GiB", processor: "0.10%"),
                stats("1a2b3c4d5e6f", "api", memory: "640MiB / 7.667GiB", processor: "70.00%"),
            ].joined(separator: "\n"),
            list: [listed("1a2b3c4d5e6f", "api", image: "node:22"), listed("3c4d5e6f7a8b", "redis", image: "redis:8")].joined(separator: "\n") + "\n"
        )
        #expect(found == [
            Container(id: "1a2b3c4d5e6f", name: "api", image: "node:22", memory: 640 * MB, processor: 70),
            Container(id: "3c4d5e6f7a8b", name: "redis", image: "redis:8", memory: 18 * MB, processor: 0.1),
        ])
    }

    /// The two examples of Docker's documentation are of two containers, so each command knows one that the other doesn't.
    @Test func aContainerThatOneCommandKnowsStillShows() {
        #expect(containers(stats: statsOfTheDocs, list: listOfTheDocs) == [
            Container(id: "a762a2b37a1d", name: "boring_keldysh", image: "nginx", memory: nil, processor: nil),
            Container(id: "ed37317fbf42", name: "nginx", image: nil, memory: 2_466_251, processor: 0.03),
        ])
    }

    /// Review Focus 2.
    @Test func whatTugCannotReadOfDockerIsLeftOutOrADash() {
        // Docker writes "--" for a container that it couldn't measure.
        let unmeasured = #"{"BlockIO":"--","CPUPerc":"--","Container":"1a2b3c4d5e6f","ID":"1a2b3c4d5e6f","MemPerc":"--","MemUsage":"-- / --","Name":"api","NetIO":"--","PIDs":"--"}"#
        #expect(containers(stats: unmeasured, list: "") == [Container(id: "1a2b3c4d5e6f", name: "api", image: nil, memory: nil, processor: nil)])
        // A line that is cut, a line that is no JSON, and two lines without an ID.
        let lines = [String(statsOfTheDocs.dropLast(20)), "WARNING: something", #"{"Name":"lost","ID":""}"#, #"{"Name":"lost","ID":"--"}"#]
        #expect(containers(stats: lines.joined(separator: "\n"), list: lines.joined(separator: "\n")).isEmpty)
        #expect(containers(stats: "", list: "").isEmpty)
        #expect(containers(stats: "\n\n", list: "\n").isEmpty)
    }

    @Test func aContainerHasTheFirstNameThatDockerGives() {
        // Tug needs only these keys of `docker stats`. Docker writes "--" for a name that it doesn't know.
        let noName = #"{"CPUPerc":"1.00%","ID":"1a2b3c4d5e6f","MemUsage":"1MiB / 1GiB","Name":"--"}"#
        #expect(containers(stats: noName, list: listed("1a2b3c4d5e6f", "api,web/api", image: "node:22")).map(\.name) == ["api"])
        // Without any name, the ID is the name.
        #expect(containers(stats: noName, list: "").map(\.name) == ["1a2b3c4d5e6f"])
        // An image without a name is no image.
        #expect(containers(stats: "", list: listed("1a2b3c4d5e6f", "api", image: "")).first?.image == nil)
    }

    @Test func dockerOnThisMacGivesItsContainers() async {
        let docker = FakeDocker([
            "context": .success(onThisMac), "stats": .success(stats("1a2b3c4d5e6f", "api", memory: "640MiB / 7.667GiB", processor: "70.00%")),
            "ps": .success(listed("1a2b3c4d5e6f", "api", image: "node:22")),
        ])
        #expect(await docker.answer() == .running([Container(id: "1a2b3c4d5e6f", name: "api", image: "node:22", memory: 640 * MB, processor: 70)]))
        #expect(docker.commands == ["context", "stats", "ps"])
    }

    @Test func dockerOfAnotherMachineIsNotAsked() async {
        // An answer that names no place is not this Mac either.
        for host in ["ssh://me@build.example.com", "tcp://192.0.2.10:2376", "npipe:////./pipe/docker_engine", ""] {
            let docker = FakeDocker(["context": .success(host + "\n"), "stats": .success(""), "ps": .success("")])
            #expect(await docker.answer() == .elsewhere, "\(host)")
            #expect(docker.commands == ["context"], "\(host)")
        }
    }

    @Test func dockerThatDoesNotAnswerIsStoppedWithItsWords() async {
        let words = "Cannot connect to the Docker daemon at unix:///Users/me/.docker/run/docker.sock. Is the docker daemon running?"
        let silent = FakeDocker(["context": .failure(.failed("docker gave no answer"))])
        #expect(await silent.answer() == .stopped("docker gave no answer"))
        #expect(silent.commands == ["context"])
        // Docker says where it is, and then doesn't answer.
        let down = FakeDocker(["context": .success(onThisMac), "stats": .failure(.failed(words)), "ps": .success("")])
        #expect(await down.answer() == .stopped(words))
        #expect(down.commands == ["context", "stats"])
    }

    @Test func dockerRunsWithoutItsListAndWithoutAContainer() async {
        // `docker stats` answered, so Docker runs. Without `docker ps`, a container has no image.
        let noList = FakeDocker([
            "context": .success(onThisMac), "stats": .success(stats("1a2b3c4d5e6f", "api", memory: "640MiB / 7.667GiB", processor: "70.00%")),
            "ps": .failure(.failed("no answer")),
        ])
        #expect(await noList.answer() == .running([Container(id: "1a2b3c4d5e6f", name: "api", image: nil, memory: 640 * MB, processor: 70)]))
        let empty = FakeDocker(["context": .success(onThisMac), "stats": .success(""), "ps": .success("")])
        #expect(await empty.answer() == .running([]))
    }
}
