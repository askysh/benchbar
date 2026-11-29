import Foundation
import Testing
@testable import BenchBar

@Suite("benchbar:// links")
struct URLRouterTests {
    let main = URLRouter.Bench(path: "/Users/me/frappe-bench", name: "frappe-bench", sites: ["macdev", "second"])
    let v16 = URLRouter.Bench(path: "/Users/me/v16-bench", name: "v16-bench", sites: ["v16dev"])

    func route(_ text: String, benches: [URLRouter.Bench]? = nil, selected: String? = nil) -> URLRouter.Outcome {
        URLRouter.route(URL(string: text)!, benches: benches ?? [main, v16], selected: selected)
    }

    @Test func everyRouteOnANamedBench() {
        for name in ["up", "down", "restart", "open", "logs", "window", "doctor", "console", "db", "editor"] {
            let expected = URLRouter.Route(rawValue: name)!
            #expect(route("benchbar://\(name)?bench=v16-bench") == .run(expected, bench: v16.path, site: nil))
        }
    }

    @Test func routeSpellings() {
        #expect(route("benchbar://UP?bench=v16-bench") == .run(.up, bench: v16.path, site: nil))
        #expect(route("benchbar://up/?bench=v16-bench") == .run(.up, bench: v16.path, site: nil))
        #expect(route("benchbar:up?bench=v16-bench") == .run(.up, bench: v16.path, site: nil))
        #expect(route("benchbar:///up?bench=v16-bench") == .run(.up, bench: v16.path, site: nil))
        #expect(route("BenchBar://up?bench=v16-bench") == .run(.up, bench: v16.path, site: nil))
    }

    /// Links can come from any web page: nothing destructive is a route.
    @Test func destructiveAndUnknownRoutesAreIgnored() {
        for word in ["repair", "drop", "restore", "pull", "install", "update", "delete", "wipe", "rm", "service", "site",
                     "mariadb-password", "backup", "migrate", "exec", "shell", ""] {
            if case .ignore = route("benchbar://\(word)?bench=v16-bench") {} else {
                Issue.record("\(word) was not ignored")
            }
        }
        #expect(route("https://up?bench=v16-bench") == .ignore("not a benchbar:// link"))
        #expect(route("benchbar://drop?bench=v16-bench") == .ignore("unknown route"))
    }

    @Test func benchByPath() {
        #expect(route("benchbar://up?bench=/Users/me/v16-bench") == .run(.up, bench: v16.path, site: nil))
        #expect(route("benchbar://up?bench=/Users/me/v16-bench/") == .run(.up, bench: v16.path, site: nil))
        #expect(route("benchbar://up?bench=%2FUsers%2Fme%2Fv16-bench") == .run(.up, bench: v16.path, site: nil))
        if case .explain = route("benchbar://up?bench=/Users/me/nothing") {} else { Issue.record("unknown path ran") }
    }

    @Test func benchByNameIgnoresCase() {
        #expect(route("benchbar://down?bench=Frappe-Bench") == .run(.down, bench: main.path, site: nil))
    }

    @Test func twoBenchesWithOneNameNeedAPath() {
        let other = URLRouter.Bench(path: "/Users/me/work/frappe-bench", name: "frappe-bench", sites: [])
        guard case .explain(let text, _) = route("benchbar://up?bench=frappe-bench", benches: [main, other]) else {
            Issue.record("an ambiguous name ran"); return
        }
        #expect(text.contains("full path"))
        #expect(route("benchbar://up?bench=/Users/me/work/frappe-bench", benches: [main, other])
                == .run(.up, bench: other.path, site: nil))
    }

    @Test func withoutBenchUsesTheSelectedOrOnlyBench() {
        #expect(route("benchbar://restart", selected: v16.path) == .run(.restart, bench: v16.path, site: nil))
        #expect(route("benchbar://restart", benches: [main]) == .run(.restart, bench: main.path, site: nil))
        // a stale selection is not a choice
        #expect(route("benchbar://restart", benches: [main], selected: "/gone") == .run(.restart, bench: main.path, site: nil))
    }

    @Test func withoutBenchAndNoChoiceExplains() {
        guard case .explain(let text, _) = route("benchbar://up") else { Issue.record("ran without a bench"); return }
        #expect(text.contains("?bench="))
        guard case .explain = route("benchbar://up", benches: []) else { Issue.record("ran without benches"); return }
        // the window needs no bench
        #expect(route("benchbar://window") == .window)
        #expect(route("benchbar://window", benches: []) == .window)
    }

    @Test func siteOnlyForOpen() {
        #expect(route("benchbar://open?bench=frappe-bench&site=second") == .run(.open, bench: main.path, site: "second"))
        #expect(route("benchbar://open?bench=frappe-bench&site=SECOND") == .run(.open, bench: main.path, site: "second"))
        #expect(route("benchbar://up?bench=frappe-bench&site=second") == .run(.up, bench: main.path, site: nil))
        #expect(route("benchbar://console?bench=frappe-bench&site=second") == .run(.console, bench: main.path, site: "second"))
        #expect(route("benchbar://db?bench=frappe-bench&site=second") == .run(.db, bench: main.path, site: "second"))
        #expect(route("benchbar://editor?bench=frappe-bench&site=second") == .run(.editor, bench: main.path, site: nil))
        if case .explain = route("benchbar://db?bench=frappe-bench&site=nope") {} else { Issue.record("db on an unknown site ran") }
        guard case .explain(let text, _) = route("benchbar://open?bench=frappe-bench&site=nope") else {
            Issue.record("an unknown site opened"); return
        }
        #expect(text.contains("nope"))
    }

    /// A message repeats at most 60 characters of a name the link gave: any page can open a
    /// link, and the message is a banner of the window, which grows with its text.
    @Test func aMessageCutsALongNameFromTheLink() {
        let long = String(repeating: "x", count: 5000)
        guard case .explain(let noBench, _) = route("benchbar://up?bench=\(long)") else { Issue.record("a bench of 5000 letters ran"); return }
        #expect(noBench.contains(String(repeating: "x", count: 60) + "…"))
        #expect(!noBench.contains(String(repeating: "x", count: 61)))
        #expect(noBench.count < 160, "the message is \(noBench.count) characters long")
        guard case .explain(let noSite, _) = route("benchbar://open?bench=frappe-bench&site=\(long)") else { Issue.record("a site of 5000 letters opened"); return }
        #expect(noSite.contains(String(repeating: "x", count: 60) + "…"))
        #expect(noSite.count < 160, "the message is \(noSite.count) characters long")
        // a name of 60 characters or less is shown whole
        let sixty = String(repeating: "y", count: 60)
        guard case .explain(let whole, _) = route("benchbar://up?bench=\(sixty)") else { Issue.record("a bench that is not there ran"); return }
        #expect(whole.contains("\"\(sixty)\""))
    }

    /// The name is on one line and counted in scalars: line ends, control and format characters
    /// become spaces, and one character that is a long emoji sequence does not pass whole.
    @Test func aMessageKeepsANameFromTheLinkOnOneShortLine() {
        let lines = URLRouter.quoted("a\nb\r\nc\u{2028}d\u{2029}e\u{0B}f\u{85}g\u{200D}h\u{202E}i\tj")
        #expect(lines == "a b  c d e f g h i j")
        let family = Array(repeating: "\u{1F468}", count: 40).joined(separator: "\u{200D}")
        #expect(family.count == 1, "the sequence is one character")
        let joined = URLRouter.quoted(String(repeating: family, count: 60))
        #expect(joined.unicodeScalars.count == URLRouter.quotedLimit + 1)
        #expect(!joined.unicodeScalars.contains("\u{200D}"))
        guard case .explain(let text, _) = route("benchbar://up?bench=x%0A%0A%0Ax") else { Issue.record("a bench of line ends ran"); return }
        #expect(text.contains("\"x   x\""))
        #expect(!text.contains("\n"))
    }

    @Test func emptyQueryValuesCountAsMissing() {
        #expect(route("benchbar://open?bench=&site=", selected: main.path) == .run(.open, bench: main.path, site: nil))
    }

    // MARK: profile links

    @Test func profileImportLinkPrefillsTheSheet() {
        let file = "https://raw.githubusercontent.com/acme/p/main/acme.toml"
        #expect(route("benchbar://profile/import?url=https%3A%2F%2Fraw.githubusercontent.com%2Facme%2Fp%2Fmain%2Facme.toml")
                == .profile(.importProfile(file)))
        #expect(route("benchbar://profile/import?url=\(file)") == .profile(.importProfile(file)))
        #expect(route("BENCHBAR://Profile/Import?URL=\(file)") == .profile(.importProfile(file)))
        #expect(route("benchbar:profile/import?url=\(file)") == .profile(.importProfile(file)))
        #expect(route("benchbar://profile/import?url=\(file)", benches: []) == .profile(.importProfile(file)), "no bench needed")
    }

    @Test func profileSubscribeLinkPrefillsTheSheet() {
        #expect(route("benchbar://profile/subscribe?url=git%40github.com%3Aacme%2Fbenchbar-profiles.git")
                == .profile(.subscribe("git@github.com:acme/benchbar-profiles.git")))
        #expect(route("benchbar://profile/subscribe?url=https://github.com/acme/profiles")
                == .profile(.subscribe("https://github.com/acme/profiles")))
    }

    /// A web page can open these: only an https file or a git remote opens a sheet.
    @Test func profileLinksWithABadAddressOpenNothing() {
        for link in ["benchbar://profile/import", "benchbar://profile/import?url=",
                     "benchbar://profile/import?url=http%3A%2F%2Fexample.com%2Fa.toml",
                     "benchbar://profile/import?url=file%3A%2F%2F%2Fetc%2Fpasswd",
                     "benchbar://profile/import?url=%2FUsers%2Fyou%2Facme.toml",
                     "benchbar://profile/import?url=--yes",
                     "benchbar://profile/subscribe?url=file%3A%2F%2F%2Ftmp%2Frepo",
                     "benchbar://profile/subscribe?url=ext%3A%3Ash%20-c%20x",
                     "benchbar://profile/subscribe?url=--upload-pack%3Dx",
                     "benchbar://profile/subscribe"] {
            if case .explain = route(link) {} else { Issue.record("\(link) was not refused") }
        }
        for link in ["benchbar://profile", "benchbar://profile/remove?url=https://x.com/a.toml",
                     "benchbar://profile/update?url=https://x.com/a.toml", "benchbar://profile/import/now?url=https://x.com/a.toml"] {
            if case .ignore = route(link) {} else { Issue.record("\(link) was not ignored") }
        }
    }
}
