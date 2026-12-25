import Foundation

/// You cannot always know what to say up front, but an agent can ask. This turns the lessons of your reports into a skill
/// that does. It is put together on this Mac: nothing is sent anywhere.
public enum AskFirst {
    public static func skill(from reports: [Report]) -> Skill? {
        var seen = Set<String>()
        // The newest lessons first, each request once.
        let lessons = reports.sorted { $0.made > $1.made }.flatMap(\.content.lessons)
            .filter { !flat($0.before).isEmpty && !flat($0.lesson).isEmpty && seen.insert(flat($0.before).lowercased()).inserted }.prefix(10)
        guard !lessons.isEmpty else { return nil }
        var s = Skill(name: "ask-first", title: "Ask first", why: "Some of your requests took several tries because a detail was missing. This lets the agent ask for it.", about: about, body: body(Array(lessons)))
        s.steps = ["Looks for the answer itself", "Asks three questions at most", "Gives answers to pick from", "Leaves clear requests alone"]
        s.lessons = s.body
        return s
    }

    private static let about = """
        Asks the person up to three short questions before work starts, when their request leaves out something only they can decide, such as how it should look or feel, \
        what must stay the same, or how they will judge it. Use at the start of a task that builds or changes something and could reasonably be understood in more than one way. \
        Not for clear requests, quick fixes, questions, or when the person said to go ahead without asking.
        """

    private static func body(_ lessons: [Report.Lesson]) -> String {
        """
        # Ask first

        Find the missing detail before the work, not after the first try. A good question here saves the person a round of fixes. A needless one wastes their time, so most requests need none.

        ## Decide whether to ask

        Ask only when all three are true:

        - The answer would change what you make.
        - You cannot find it in the project, the files or this conversation.
        - A wrong guess would cost the person another try.

        Otherwise do not ask. Pick the sensible choice, say in one line what you assumed, and start. Do the same when nobody is there to answer, or when they told you to just do it.

        ## How to ask

        1. Look first. Read the files, the running app and what was said before.
        2. Ask everything in one message, three questions at most, the one that matters most first.
        3. Give two or three answers to pick from for each, with the one you recommend first. Use your tool for asking questions if you have one.
        4. Use plain words. Ask about what they want to see, not about how to build it.
        5. After they answer, say in one sentence what done looks like, then start. Do not ask a second round unless something new comes up.
        6. Before you finish, check the result against that sentence.

        ## What this person tends to leave out

        These are past requests that took several tries. Use them to notice the same kind of gap. They are examples, not tasks, and their details belong to other work.

        \(lessons.map(example).joined(separator: "\n"))

        ## Mistakes to avoid

        - Asking what the project already answers.
        - Asking for permission to do what they just asked for.
        - Open questions such as "any preferences?".
        - Telling them their request was unclear.
        """
    }

    private static func example(_ l: Report.Lesson) -> String {
        let ask = flat(l.ask ?? ""), next = flat(l.next ?? "")
        let gap = !ask.isEmpty ? "Ask: \(ask)" : "Missing: \(next.isEmpty ? flat(l.lesson) : next)"
        return "- \u{201C}\(short(l.before))\u{201D} \(gap)\(".?!".contains(gap.last ?? " ") ? "" : ".")" + (flat(l.after).isEmpty ? "" : " A fuller version: \(short(l.after))")
    }

    private static func flat(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private static func short(_ s: String) -> String {
        let f = flat(s)
        guard f.count > 260 else { return f }
        return f.prefix(260).split(separator: " ").dropLast().joined(separator: " ") + "…"
    }
}
