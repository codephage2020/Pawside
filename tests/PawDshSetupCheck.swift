import Foundation

@main
enum PawDshSetupCheck {
    static func main() throws {
        let env = ProcessInfo.processInfo.environment
        guard let rootPath = env["PAW_DSH_TEST_ROOT"], rootPath.hasSuffix("/isolated"),
              rootPath.contains("/.desktop-build/paw-dsh-setup."),
              env["HOME"] == rootPath + "/home",
              env["DSH_HOME"] == rootPath + "/dsh-default",
              env["PAW_DSH_FAKE_LOG"] != nil,
              CommandLine.arguments.count == 3 else {
            fatalError("Run through tests/paw-dsh-setup.sh with an isolated HOME and DSH_HOME")
        }

        let fm = FileManager.default
        let root = URL(fileURLWithPath: rootPath, isDirectory: true)
        let home = root.appendingPathComponent("home", isDirectory: true)
        let plugin = root.appendingPathComponent("插件 目录/pawside-dsh", isDirectory: true)
        let otherPlugin = root.appendingPathComponent("插件 目录/other-plugin", isDirectory: true)
        try makePlugin(plugin)
        try makePlugin(otherPlugin)

        let defaultHome = PawDshSetup.defaultHome(environment: ["DSH_HOME": "/tmp/fixture-dsh"], home: home)
        precondition(defaultHome.path == "/tmp/fixture-dsh")
        let fallbackHome = PawDshSetup.defaultHome(environment: ["DSH_HOME": "relative"], home: home)
        precondition(fallbackHome.path == home.appendingPathComponent(".dsh").path)

        let fixtureHome = root.appendingPathComponent("fixture-dsh", isDirectory: true)
        let fixtures = PawDshSetup(pluginDir: plugin, dshHome: fixtureHome)
        let profiles = fixtureHome.appendingPathComponent("profiles", isDirectory: true)
        try makeProfile("enabled", in: profiles, dependency: "link:\(plugin.path)", bundles: ["base", "pawside-dsh"])
        try makeProfile("other-link", in: profiles, dependency: "link:\(otherPlugin.path)", bundles: ["pawside-dsh"])
        try makeProfile("disabled", in: profiles, dependency: "link:\(plugin.path)", bundles: ["base"])
        try makeProfile("missing-dependency", in: profiles, dependency: nil, bundles: ["pawside-dsh"])
        try makeProfile("broken-link", in: profiles,
                        dependency: "link:\(root.appendingPathComponent("missing-plugin").path)",
                        bundles: ["pawside-dsh"])
        try makeProfile("invalid", in: profiles, dependency: nil, bundles: nil, invalid: true)
        try fm.createDirectory(at: profiles.appendingPathComponent("empty"), withIntermediateDirectories: true)
        try fm.createDirectory(at: profiles.appendingPathComponent("desktop"), withIntermediateDirectories: true)
        try fm.createDirectory(at: profiles.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try fm.createDirectory(at: profiles.appendingPathComponent("bad\\name"), withIntermediateDirectories: true)

        let listed = Dictionary(uniqueKeysWithValues: fixtures.profiles().map { ($0.name, $0) })
        precondition(listed["enabled"]?.state == .enabled("link:\(plugin.path)"))
        precondition(listed["other-link"]?.state == .enabled("link:\(otherPlugin.path)"))
        precondition(listed["disabled"]?.state == .disabled)
        precondition(listed["missing-dependency"]?.state == .broken(.missingDependency))
        precondition(listed["broken-link"]?.state == .broken(.brokenLink))
        precondition(listed["invalid"]?.state == .invalid)
        precondition(listed["empty"]?.state == .absent)
        precondition(listed["desktop"]?.state == .absent)
        precondition(listed["node_modules"] == nil)
        precondition(listed["bad\\name"] == nil)
        precondition(fixtures.linksToBundledPlugin(listed["enabled"]!))
        precondition(!fixtures.linksToBundledPlugin(listed["other-link"]!))
        precondition(fixtures.profiles().last?.name == "desktop")

        for bad in ["", ".", "..", "-web", "a/b", "bad\\name", "node_modules", "bad\nname", " leading", "trailing ", "nul\0name"] {
            precondition(!PawDshSetup.isValidProfileName(bad), "Accepted invalid profile: \(bad.debugDescription)")
        }
        for good in ["web", "acp", "team-2", "自建 profile"] {
            precondition(PawDshSetup.isValidProfileName(good), "Rejected profile: \(good)")
        }

        let fake = try makeFakeDsh(root: root, python: CommandLine.arguments[1])
        let fakeLog = URL(fileURLWithPath: env["PAW_DSH_FAKE_LOG"]!)
        let fakeMode = root.appendingPathComponent("fake-mode")
        try write("success", to: fakeMode)
        let fakeHome = root.appendingPathComponent("fake-dsh", isDirectory: true)
        let fakeSetup = PawDshSetup(pluginDir: plugin, dshHome: fakeHome, commandTimeout: 4)

        precondition(PawDshSetup(pluginDir: nil, dshHome: fakeHome).install(profile: "web", using: fake)
                     == .failure(.missingPlugin))
        precondition(fakeSetup.install(profile: "../web", using: fake) == .failure(.invalidProfile))
        precondition(fakeSetup.install(profile: "desktop", using: fake) == .failure(.desktopManaged))
        precondition(fakeSetup.remove(profile: "desktop", using: fake) == .failure(.desktopManaged))
        precondition(fakeSetup.repair(profile: "desktop", using: fake) == .failure(.desktopManaged))
        precondition(fakeSetup.install(profile: "web", using: root.appendingPathComponent("missing/dsh"))
                     == .failure(.missingTool))
        let wrongName = root.appendingPathComponent("wrong-tool")
        try fm.copyItem(at: fake, to: wrongName)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wrongName.path)
        precondition(fakeSetup.install(profile: "web", using: wrongName) == .failure(.missingTool))

        let fakeInstall = fakeSetup.install(profile: "web", using: fake)
        precondition(fakeInstall == .success, "Fake install returned \(fakeInstall)")
        precondition(lastArguments(fakeLog) == ["plugin", "--profile", "web", "add", "link:\(plugin.path)"])
        precondition(fakeSetup.profiles().first { $0.name == "web" }?.state == .enabled("link:\(plugin.path)"))
        precondition(fakeSetup.remove(profile: "web", using: fake) == .success)
        precondition(lastArguments(fakeLog) == ["plugin", "--profile", "web", "remove", "pawside-dsh"])
        precondition(fakeSetup.profiles().first { $0.name == "web" }?.state == .absent)

        let repairProfile = fakeHome.appendingPathComponent("profiles/repair", isDirectory: true)
        try makeProfile("repair", in: fakeHome.appendingPathComponent("profiles", isDirectory: true),
                        dependency: "link:\(plugin.path)", bundles: ["base"])
        let beforeRepair = try logLines(fakeLog).count
        precondition(fakeSetup.repair(profile: "repair", using: fake) == .success)
        let repairCommands = Array(try logLines(fakeLog).dropFirst(beforeRepair).map { $0["args"] as! [String] })
        precondition(repairCommands == [
            ["plugin", "--profile", "repair", "remove", "pawside-dsh"],
            ["plugin", "--profile", "repair", "add", "link:\(plugin.path)"],
        ])
        precondition(fakeSetup.profiles().first { $0.name == "repair" }?.isEnabled == true)
        let repairedBundles = try bundleList(repairProfile)
        precondition(repairedBundles.contains("base"))

        try makeProfile("missing-dependency", in: fakeHome.appendingPathComponent("profiles", isDirectory: true),
                        dependency: nil, bundles: ["base", "pawside-dsh"])
        let beforeMissingRepair = try logLines(fakeLog).count
        precondition(fakeSetup.repair(profile: "missing-dependency", using: fake) == .success)
        let missingCommands = Array(try logLines(fakeLog).dropFirst(beforeMissingRepair).map { $0["args"] as! [String] })
        precondition(missingCommands == [
            ["plugin", "--profile", "missing-dependency", "add", "link:\(plugin.path)"],
        ])
        precondition(fakeSetup.profiles().first { $0.name == "missing-dependency" }?.isEnabled == true)

        try write("noop-add", to: fakeMode)
        precondition(fakeSetup.install(profile: "noop-add", using: fake) == .failure(.verificationFailed))
        try write("wrong-target", to: fakeMode)
        precondition(fakeSetup.install(profile: "wrong-target", using: fake) == .failure(.verificationFailed))
        try write("noop-remove", to: fakeMode)
        try write("success", to: fakeMode)
        precondition(fakeSetup.install(profile: "noop-remove", using: fake) == .success)
        try write("noop-remove", to: fakeMode)
        precondition(fakeSetup.remove(profile: "noop-remove", using: fake) == .failure(.verificationFailed))
        try write("fail", to: fakeMode)
        precondition(fakeSetup.install(profile: "failure", using: fake)
                     == .failure(.command("fixture failure")))
        try write("timeout", to: fakeMode)
        let started = ProcessInfo.processInfo.systemUptime
        let timeoutSetup = PawDshSetup(pluginDir: plugin, dshHome: fakeHome, commandTimeout: 0.18)
        precondition(timeoutSetup.install(profile: "timeout", using: fake) == .failure(.timedOut))
        precondition(ProcessInfo.processInfo.systemUptime - started < 2)
        print("PawDshSetup · profile states, exact commands, verification, repair, errors and timeout OK")

        let realDsh = CommandLine.arguments[2]
        if realDsh.isEmpty {
            print("Skipped real dsh commands (unavailable)")
            return
        }
        let realHome = root.appendingPathComponent("real-dsh", isDirectory: true)
        let real = PawDshSetup(pluginDir: plugin, dshHome: realHome, commandTimeout: 60)
        let dsh = URL(fileURLWithPath: realDsh)
        let realInstall = real.install(profile: "web", using: dsh)
        precondition(realInstall == .success, "Real dsh initial install returned \(realInstall)")
        let realProfile = realHome.appendingPathComponent("profiles/web", isDirectory: true)
        let installed = real.profiles().first { $0.name == "web" }
        precondition(installed?.isEnabled == true && real.linksToBundledPlugin(installed!), "Real dsh enabled state")

        let bundles = try bundleList(realProfile)
        precondition(bundles.contains("pawside-dsh"))
        let inherited = bundles.filter { $0 != "pawside-dsh" }
        try rewriteBundles(realProfile, bundles: inherited)
        let disabled = real.profiles().first { $0.name == "web" }
        precondition(disabled?.state == .disabled, "Removing only the bundle should produce disabled")
        precondition(real.install(profile: "web", using: dsh) == .failure(.verificationFailed),
                     "dsh add can report Already up to date without restoring the bundle")
        precondition(real.profiles().first { $0.name == "web" }?.state == .disabled)
        precondition(real.repair(profile: "web", using: dsh) == .success, "Real dsh repair")
        let repaired = real.profiles().first { $0.name == "web" }
        precondition(repaired?.isEnabled == true && real.linksToBundledPlugin(repaired!))

        try removeDependency(realProfile)
        precondition(real.profiles().first { $0.name == "web" }?.state == .broken(.missingDependency))
        precondition(real.repair(profile: "web", using: dsh) == .success, "Real dsh missing-dependency repair")
        let restored = real.profiles().first { $0.name == "web" }
        precondition(restored?.isEnabled == true && real.linksToBundledPlugin(restored!))

        let beforeRemove = try bundleList(realProfile)
        precondition(Set(beforeRemove).subtracting(["pawside-dsh"]) == Set(inherited))
        precondition(real.remove(profile: "web", using: dsh) == .success)
        let afterRemove = try bundleList(realProfile)
        precondition(!afterRemove.contains("pawside-dsh") && Set(inherited).isSubset(of: Set(afterRemove)))
        precondition(real.profiles().first { $0.name == "web" }?.state == .absent)

        let old = PawDshSetup(pluginDir: otherPlugin, dshHome: realHome, commandTimeout: 60)
        precondition(old.install(profile: "web", using: dsh) == .success)
        let linkedElsewhere = real.profiles().first { $0.name == "web" }
        precondition(linkedElsewhere?.isEnabled == true && !real.linksToBundledPlugin(linkedElsewhere!))
        precondition(real.repair(profile: "web", using: dsh) == .success)
        let migrated = real.profiles().first { $0.name == "web" }
        precondition(migrated?.isEnabled == true && real.linksToBundledPlugin(migrated!))
        precondition(real.remove(profile: "web", using: dsh) == .success)
        print("Real dsh · install, missing-dependency and missing-bundle repair, preserved bundles and link migration OK")
    }

    private static func makePlugin(_ directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        try write("{\"name\":\"pawside-dsh\",\"version\":\"1.0.0\",\"dsh\":{\"bundle\":{\"patch\":\"./cordis.patch.yml\"}}}\n",
                  to: directory.appendingPathComponent("package.json"))
        try write("export const name = 'pawside-dsh'\n", to: directory.appendingPathComponent("index.js"))
        try write("- insert: []\n", to: directory.appendingPathComponent("cordis.patch.yml"))
    }

    private static func makeProfile(_ name: String, in profiles: URL, dependency: String?,
                                    bundles: [String]?, invalid: Bool = false) throws {
        let directory = profiles.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("package.json")
        if invalid {
            try write("{invalid", to: file)
            return
        }
        var root: [String: Any] = [:]
        if let dependency {
            root["dependencies"] = ["pawside-dsh": dependency]
        }
        if let bundles {
            root["dsh"] = ["profile": ["bundles": bundles]]
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: file, options: .atomic)
    }

    private static func makeFakeDsh(root: URL, python: String) throws -> URL {
        let bin = root.appendingPathComponent("fake-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let tool = bin.appendingPathComponent("dsh")
        let modePath = root.appendingPathComponent("fake-mode").path
        let logPath = ProcessInfo.processInfo.environment["PAW_DSH_FAKE_LOG"]!
        let script = """
        #!\(python)
        import json
        import os
        import sys
        import time
        from pathlib import Path

        args = sys.argv[1:]
        mode = Path(\(pythonString(modePath))).read_text(encoding="utf-8").strip()
        with open(\(pythonString(logPath)), "a", encoding="utf-8") as handle:
            handle.write(json.dumps({"args": args, "dsh_home": os.environ.get("DSH_HOME")}) + "\\n")
        if mode == "fail":
            print("first line", file=sys.stderr)
            print("fixture failure", file=sys.stderr)
            raise SystemExit(2)
        if mode == "timeout":
            time.sleep(5)
            raise SystemExit(0)
        if len(args) < 4 or args[0:2] != ["plugin", "--profile"]:
            raise SystemExit(3)
        profile = args[2]
        action = args[3]
        package = Path(os.environ["DSH_HOME"]) / "profiles" / profile / "package.json"
        if action == "add":
            if mode == "noop-add":
                raise SystemExit(0)
            target = args[4][5:]
            if mode == "wrong-target":
                target = str(Path(target).parent / "other-plugin")
            package.parent.mkdir(parents=True, exist_ok=True)
            data = json.loads(package.read_text()) if package.exists() else {}
            dependencies = data.setdefault("dependencies", {})
            dependencies["pawside-dsh"] = "link:" + target
            profile_config = data.setdefault("dsh", {}).setdefault("profile", {})
            bundles = profile_config.setdefault("bundles", [])
            if "pawside-dsh" not in bundles:
                bundles.append("pawside-dsh")
            package.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        elif action == "remove":
            if mode == "noop-remove" or not package.exists():
                raise SystemExit(0)
            data = json.loads(package.read_text())
            dependencies = data.get("dependencies", {})
            dependencies.pop("pawside-dsh", None)
            bundles = data.get("dsh", {}).get("profile", {}).get("bundles", [])
            bundles = [item for item in bundles if item != "pawside-dsh"]
            data.setdefault("dsh", {}).setdefault("profile", {})["bundles"] = bundles
            package.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        else:
            raise SystemExit(4)
        """
        try write(script, to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return tool
    }

    private static func write(_ text: String, to file: URL) throws {
        try Data(text.utf8).write(to: file, options: .atomic)
    }

    private static func pythonString(_ value: String) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
               encoding: .utf8)!
            .dropFirst().dropLast().description
    }

    private static func logLines(_ file: URL) throws -> [[String: Any]] {
        let text = try String(contentsOf: file, encoding: .utf8)
        return try text.split(separator: "\n").map {
            try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any]
        }
    }

    private static func lastArguments(_ file: URL) -> [String] {
        try! logLines(file).last?["args"] as? [String] ?? []
    }

    private static func bundleList(_ profile: URL) throws -> [String] {
        let data = try Data(contentsOf: profile.appendingPathComponent("package.json"))
        let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        return ((root["dsh"] as? [String: Any])?["profile"] as? [String: Any])?["bundles"] as? [String] ?? []
    }

    private static func rewriteBundles(_ profile: URL, bundles: [String]) throws {
        let file = profile.appendingPathComponent("package.json")
        let data = try Data(contentsOf: file)
        var root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var dsh = root["dsh"] as? [String: Any] ?? [:]
        var profileConfig = dsh["profile"] as? [String: Any] ?? [:]
        profileConfig["bundles"] = bundles
        dsh["profile"] = profileConfig
        root["dsh"] = dsh
        let updated = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try updated.write(to: file, options: .atomic)
    }

    private static func removeDependency(_ profile: URL) throws {
        let file = profile.appendingPathComponent("package.json")
        let data = try Data(contentsOf: file)
        var root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        var dependencies = root["dependencies"] as? [String: Any] ?? [:]
        let packageName = ["pawside", "dsh"].joined(separator: "-")
        dependencies.removeValue(forKey: packageName)
        root["dependencies"] = dependencies
        let updated = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try updated.write(to: file, options: .atomic)
    }
}
