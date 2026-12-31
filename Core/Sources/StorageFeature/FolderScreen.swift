import Foundation

/// What the windows say while Tug's folder isn't open, and what the person can do about it.
struct FolderScreen: Equatable {
    enum Button: Hashable {
        case choose, useUsual, useData(URL), startEmpty(URL), useAsItIs, putBack, putBackIn(URL), openSettings, tryAgain

        var title: String {
            switch self {
            case .choose: "Choose Another Folder…"
            case .useUsual: "Use This Folder"
            case .useData: "Use This Data"
            case .startEmpty: "Start Empty"
            case .useAsItIs: "Use It As It Is"
            case .putBack, .putBackIn: "Put It Back"
            case .openSettings: "Open System Settings"
            case .tryAgain: "Try Again"
            }
        }
    }

    let title: String
    let text: String
    var symbol = "externaldrive.badge.exclamationmark"
    /// The last one is what most people want.
    let buttons: [Button]

    /// Nil while Tug opens the folder, and when it is open.
    @MainActor init?(of folder: DataFolder) {
        self.init(
            folder.problem, folder.question, usual: folder.usual, home: folder.home, at: folder.tried?.place ?? folder.place ?? folder.home,
            isNew: folder.tried != nil, canPutBack: folder.canPutBack
        )
    }

    /// `place`: the folder that couldn't be opened. `isNew`: the person has just chosen it.
    init?(_ problem: DataFolder.Problem?, _ question: DataFolder.Question?, usual: URL?, home: URL, at place: URL, isNew: Bool = false, canPutBack: Bool = false) {
        func name(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
        // With `-dataFolder`, the folder is the one from the launch.
        func ifAsking(_ buttons: [Button]) -> [Button] { usual == nil ? buttons.filter { $0 != .choose } : buttons }

        switch (problem, question) {
        case (.inUse, _):
            (title, buttons) = ("Another Tug Is Open", [.tryAgain])
            text = "Only one can use your data at a time. Quit the other one, then try again."
        case (.newer, _):
            (title, buttons) = ("Your Data Needs a Newer Tug", ifAsking([.choose]))
            text = "A newer version of Tug has changed it. This one leaves it as it is."
        case (.notFound, _):
            (title, buttons) = ("Tug Can’t Find Your Data", ifAsking((canPutBack ? [.putBack] : []) + [.choose, .tryAgain]))
            text = "It isn’t in \(name(place)). The folder was moved or deleted, or its disk isn’t connected."
                + (canPutBack ? "\n\nTug can put back the newest version that it kept. Attachments in “Large Files” are only there again when you put that folder back yourself, such as from the Trash." : "")
        case (.noAccess, _):
            (title, buttons) = ("Tug Can’t Use Your Folder", ifAsking([.openSettings, .choose, .tryAgain]))
            text = "macOS doesn’t let Tug use \(name(place))."
        case (.failed(let reason), _):
            (title, buttons) = ("Can’t Open Your Data", ifAsking([.choose, .tryAgain]))
            text = isNew
                ? "\(reason)\nTug tried to use \(name(place)). The data that Tug had stays where it was."
                : "\(reason)\nTug keeps your data in \(name(place))."
        case (nil, .place):
            (title, symbol, buttons) = ("Where Tug Keeps Your Data", "folder", [.choose, .useUsual])
            text = """
                Your notes, reminders, actions and news sources are files in this folder. With git on your Mac, Tug keeps older versions of them.

                \(name(usual ?? home))

                macOS may ask whether Tug can use your Documents folder.
                """
        case (nil, .hasData(let url, let changed, let oldStays)):
            (title, symbol, buttons) = ("This Folder Has Data of Tug", "folder", [.choose, .useData(url)])
            text = "It was last changed on \(changed.formatted(date: .long, time: .shortened)). Tug uses the data in \(name(url)) as it is."
                + (oldStays ? "\nThe data that Tug used on this Mac until now stays in \(name(home))." : "")
        case (nil, .startsEmpty(let url, let canPutBack)):
            (title, buttons) = ("Start Without Your Data?", [.choose, .startEmpty(url)] + (canPutBack ? [.putBackIn(url)] : []))
            text = "Tug can’t use the data that it had. In \(name(url)), it starts empty. Your data stays where it is."
                + (canPutBack ? "\n\nIf its disk still exists, connect it and open Tug again. If the data is lost, Tug can put the newest version that it kept in this folder. Attachments in “Large Files” aren’t in there." : "")
        case (nil, .incomplete(let url)):
            (title, buttons) = ("Your Data May Not Be Complete", (canPutBack ? [.putBack] : []) + [.choose, .useAsItIs])
            text = "In \(name(url)), Tug’s file “tug.json” is missing. Someone may have deleted more."
                + (canPutBack ? " Tug can put back the newest version that it kept. What is there now stays in a folder next to it." : "")
        case (nil, .taken(let url)):
            (title, buttons) = ("Tug Can’t Use This Folder", [.choose])
            text = "\(name(url)) has a folder named “Data” or “Large Files” that isn’t Tug’s."
        case (nil, nil): return nil
        }
    }
}
