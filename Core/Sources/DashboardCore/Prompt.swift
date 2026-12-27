import Foundation

/// Something in a prompt that the app will not fill in.
public enum PromptWarning: Hashable, Sendable {
    /// A word in braces that is no variable: `{reop}`.
    case unknown(String)
    /// A variable that actions of this kind don't have: `{comment}` in a branch action.
    case otherKind(Variable, Action.Kind)

    public var message: String {
        switch self {
        case .unknown(let name): "{\(name)} is not a variable."
        // Jira is a name.
        case .otherKind(let variable, let kind): "\(variable.token) is not available in \(kind == .jira ? kind.title : kind.title.lowercased()) actions."
        }
    }
}

/// Fills the variables of a prompt in.
public enum Prompt {
    /// Puts each variable of the kind in place, once: a value is never read for variables again,
    /// so text from GitHub, Jira or a website, such as `{repo}` in a comment, stays as written. A variable without a
    /// value becomes empty; all other text in braces stays.
    public static func fill(_ prompt: String, kind: Action.Kind, values: [Variable: String]) -> String {
        let available = Set(Variable.available(for: kind))

        return prompt.replacing(placeholder) { match in
            guard let variable = Variable(rawValue: String(match.output.1)), available.contains(variable) else {
                return String(match.output.0)
            }
            return values[variable] ?? ""
        }
    }

    /// Each problem once, in the order of its first use.
    public static func warnings(in prompt: String, kind: Action.Kind) -> [PromptWarning] {
        var warnings: [PromptWarning] = []

        for match in prompt.matches(of: placeholder) {
            let name = String(match.output.1)
            let warning: PromptWarning? =
                if let variable = Variable(rawValue: name) {
                    Variable.available(for: kind).contains(variable) ? nil : .otherKind(variable, kind)
                } else {
                    .unknown(name)
                }
            if let warning, !warnings.contains(warning) { warnings.append(warning) }
        }

        return warnings
    }

    /// The variables that the prompt has, also those that its kind of action doesn't.
    public static func variables(in prompt: String) -> Set<Variable> {
        Set(prompt.matches(of: placeholder).compactMap { Variable(rawValue: String($0.output.1)) })
    }

    private static var placeholder: Regex<(Substring, Substring)> { /\{([A-Za-z_][A-Za-z0-9_]*)\}/ }
}
