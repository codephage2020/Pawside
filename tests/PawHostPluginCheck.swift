import Foundation
import Darwin

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if !condition() {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
}

private func runPython(_ python: String, _ args: [String], cwd: URL) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: python)
    p.arguments = args
    p.currentDirectoryURL = cwd
    let out = Pipe()
    let err = Pipe()
    p.standardOutput = out
    p.standardError = err
    try! p.run()
    p.waitUntilExit()
    let o = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    expect(p.terminationStatus == 0, "python \(args.joined(separator: " ")) failed: \(e)\n\(o)")
    return o
}

// MARK: - Golden Vectors Check

private func checkGoldenVectors(repoRoot: URL) throws {
    let url = repoRoot.appendingPathComponent("plugin/vectors/host-contract.json")
    let data = try Data(contentsOf: url)
    let root = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    expect(root["schema"] as? Int == 1, "vector schema must be 1")

    // 1. Ed25519
    let edCases = root["ed25519"] as! [[String: Any]]
    for tc in edCases {
        let name = tc["name"] as! String
        let pub = tc["publicKey"] as! String
        let msg = Data((tc["message"] as! String).utf8)
        let sig = tc["signature"] as! String
        let want = tc["expectValid"] as! Bool
        expect(PawHostCrypto.verifyEd25519(publicKeyBase64: pub, message: msg, signatureBase64: sig) == want,
               "ed25519 vector \(name)")
        if let expectedKeyId = tc["expectedKeyId"] as? String {
            expect(PawHostCrypto.keyID(forPublicKeyBase64: pub) == expectedKeyId, "keyId vector \(name)")
        }
    }

    // 2. Manifests
    let manifestCases = root["manifests"] as! [[String: Any]]
    for tc in manifestCases {
        let name = tc["name"] as! String
        let want = tc["expectValid"] as! Bool
        let mData = try JSONSerialization.data(withJSONObject: tc["manifest"]!)
        let actual: Bool
        do {
            let m = try JSONDecoder().decode(PawHostManifest.self, from: mData)
            try PawHostValidator.validateManifest(m)
            actual = true
        } catch {
            actual = false
        }
        expect(actual == want, "manifest vector \(name): got \(actual), want \(want)")
    }

    // 3. Permission Diffs
    let diffCases = root["permissionDiffs"] as! [[String: Any]]
    struct PermSnap: Decodable {
        let minAdapterVersion: Int?
        let bridgeCapabilities: [String]
        let bridgePermissions: PawHostBridgePermissions
    }
    for tc in diffCases {
        let name = tc["name"] as! String
        let oldSnap = try JSONDecoder().decode(PermSnap.self, from: JSONSerialization.data(withJSONObject: tc["old"]!))
        let newSnap = try JSONDecoder().decode(PermSnap.self, from: JSONSerialization.data(withJSONObject: tc["new"]!))
        let diff = PawHostValidator.diffPermissions(
            old: (oldSnap.minAdapterVersion ?? 1, oldSnap.bridgeCapabilities, oldSnap.bridgePermissions),
            new: (newSnap.minAdapterVersion ?? 1, newSnap.bridgeCapabilities, newSnap.bridgePermissions)
        )
        expect(diff.requiresReapproval == (tc["expectRequiresReapproval"] as! Bool), "diff reapproval \(name)")
        expect(diff.autoUpdateAllowed == (tc["expectAutoUpdateAllowed"] as! Bool), "diff autoUpdate \(name)")
    }

    // 4. Stage 1 Compat
    struct CompatEntry: Decodable {
        let host: String
        let platforms: [String]
        let minAdapterVersion: Int?
        let bridgeCapabilities: [String]
        let hostConstraints: PawHostCatalogConstraints?
    }
    let compatCases = root["compatStage1"] as! [[String: Any]]
    for tc in compatCases {
        let name = tc["name"] as! String
        let entry = try JSONDecoder().decode(CompatEntry.self, from: JSONSerialization.data(withJSONObject: tc["entry"]!))
        let env = try JSONDecoder().decode(PawHostCompatEnvironment.self, from: JSONSerialization.data(withJSONObject: tc["env"]!))
        let res = PawHostValidator.evaluateStage1Compat(
            platforms: entry.platforms, host: entry.host, minAdapterVersion: entry.minAdapterVersion ?? 1,
            bridgeCapabilities: entry.bridgeCapabilities, hostConstraints: entry.hostConstraints, env: env
        )
        expect(res.compatible == (tc["expectCompatible"] as! Bool), "compat \(name)")
        let wantProvider = tc["expectMissingProvider"] as? String
        expect(res.missingProvider?.rawValue == wantProvider, "compat provider \(name)")
    }

    // 5. Catalogs
    let catCases = root["catalogs"] as! [[String: Any]]
    for tc in catCases {
        let name = tc["name"] as! String
        let want = tc["expectValid"] as! Bool
        let catData = try JSONSerialization.data(withJSONObject: tc["catalog"]!)
        let pinned = tc["pinnedPublicKey"] as? String
        let minRev = tc["minRevision"] as? Int ?? 0
        let now = (tc["now"] as? String).flatMap(PawHostValidator.parseISO8601UTC)
        do {
            let cat = try PawHostValidator.validateCatalog(catData, pinnedPublicKey: pinned, minRevision: minRev, now: now)
            expect(want, "catalog \(name) unexpectedly passed")
            if let chk = tc["checkRevoked"] as? [String: Any] {
                let reason = PawHostValidator.revocationReason(
                    in: cat,
                    pluginId: chk["pluginId"] as! String,
                    host: chk["host"] as! String,
                    version: chk["version"] as! String,
                    publisherKeyId: chk["publisherKeyId"] as! String
                )
                expect((reason != nil) == (chk["expectRevoked"] as! Bool), "revoked check \(name)")
            }
        } catch {
            expect(!want, "catalog \(name) unexpectedly failed: \(error)")
        }
    }
    print("✓ Swift golden vectors passed (\(edCases.count + manifestCases.count + diffCases.count + compatCases.count + catCases.count) cases)")
}

// MARK: - Thin Client & Instance Credentials Check

private func checkThinClientAndCredentials(root: URL) throws {
    let support = root.appendingPathComponent("support-thin", isDirectory: true)
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

    let fakeCLI = root.appendingPathComponent("fake-paw-cli")
    try "#!/bin/sh\necho \"CLI:$*\"\n".write(to: fakeCLI, atomically: true, encoding: .utf8)
    _ = chmod(fakeCLI.path, 0o755)

    let runtimeCLI = root.appendingPathComponent("live-paw-cli")
    try "#!/bin/sh\necho \"LIVE:$*\"\n".write(to: runtimeCLI, atomically: true, encoding: .utf8)
    _ = chmod(runtimeCLI.path, 0o755)

    let thin = try PawBridgeThinClient.ensureInstalled(cliPath: fakeCLI.path, supportDir: support)
    expect(FileManager.default.isExecutableFile(atPath: thin.path), "thin client must be executable")

    // Without runtime.json, thin client uses fallback CLI.
    func invokeThin(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = thin
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PAW_BRIDGE_DIR"] = support.path
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        try! p.run()
        p.waitUntilExit()
        expect(p.terminationStatus == 0, "thin client exit 0")
        return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    expect(invokeThin(["ping", "--ok"]) == "CLI:ping --ok", "thin client fallback exec")

    // With runtime.json, thin client dynamically targets live app CLI without rewriting any plugin files!
    let runtimeObj: [String: Any] = ["pid": getpid(), "cliPath": runtimeCLI.path]
    let runtimeURL = support.appendingPathComponent("runtime.json")
    try JSONSerialization.data(withJSONObject: runtimeObj).write(to: runtimeURL, options: .atomic)
    _ = chmod(runtimeURL.path, 0o600)
    expect(invokeThin(["ping", "--live"]) == "LIVE:ping --live", "thin client dynamic runtime.json resolution")

    // Per-instance credential checks
    let store = PawInstanceCredentialStore(supportDir: support)
    let cred = try store.issue(
        pluginId: "demo.dsh", host: "dsh", profile: "web",
        capabilities: [PawBridgeCapabilities.eventsV1],
        allowedEvents: ["progress", "done"],
        allowAsk: false, allowSession: false, allowMcp: false,
        rateLimitPerMinute: 2
    )
    let attrs = try FileManager.default.attributesOfItem(atPath: store.credentialURL(for: cred.instanceId).path)
    let perms = (attrs[.posixPermissions] as! NSNumber).intValue & 0o777
    expect(perms == 0o600, "credential file must be 0600, got \(String(perms, radix: 8))")

    _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                            requiredCapability: PawBridgeCapabilities.eventsV1, event: "progress", now: 100)
    _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                            requiredCapability: PawBridgeCapabilities.eventsV1, event: "done", now: 101)
    // 3rd call in 60s window hits rateLimitPerMinute = 2
    do {
        _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                                requiredCapability: PawBridgeCapabilities.eventsV1, event: "done", now: 102)
        expect(false, "expected rateLimited")
    } catch let err as PawInstanceAuthError {
        expect(err == .rateLimited, "expected rateLimited, got \(err)")
    }
    // Undeclared event rejected
    do {
        _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                                requiredCapability: PawBridgeCapabilities.eventsV1, event: "secret.event", now: 200)
        expect(false, "expected eventDenied")
    } catch let err as PawInstanceAuthError {
        expect(err == .eventDenied("secret.event"), "expected eventDenied")
    }
    // Un-granted ask capability rejected
    do {
        _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                                requiredCapability: PawBridgeCapabilities.askV1, now: 201)
        expect(false, "expected capabilityDenied")
    } catch let err as PawInstanceAuthError {
        expect(err == .capabilityDenied(PawBridgeCapabilities.askV1), "expected capabilityDenied")
    }
    // Revocation invalidates credential
    store.revoke(instanceId: cred.instanceId)
    do {
        _ = try store.authorize(instanceId: cred.instanceId, token: cred.token,
                                requiredCapability: PawBridgeCapabilities.eventsV1, event: "progress", now: 202)
        expect(false, "expected unknownInstance after revoke")
    } catch let err as PawInstanceAuthError {
        expect(err == .unknownInstance, "expected unknownInstance")
    }
    print("✓ Thin client & per-instance credentials passed")
}

// MARK: - End-to-End DSH Adapter + Second Adapter Conformance Check

private final class MockSecondHostAdapter: PawHostAdapter, @unchecked Sendable {
    let hostId = "vscode"
    let adapterVersion = 1
    let displayName = "VS Code (Mock)"
    private let lock = NSLock()
    private var installed: [String: PawHostInstalledPlugin] = [:]

    func inspectProfiles() -> [PawHostProfile] {
        lock.lock()
        defer { lock.unlock() }
        return [PawHostProfile(host: hostId, name: "default", mode: .managed, plugins: Array(installed.values))]
    }

    func validateNativeCompatibility(for verified: PawVerifiedHostPackage, profile: String) -> (ok: Bool, reason: String?) {
        (verified.manifest.host == hostId, nil)
    }

    func applyVersionDirectory(_ payloadDir: URL, manifest: PawHostManifest, profile: String) throws {
        lock.lock()
        defer { lock.unlock() }
        installed[manifest.hostEntry.packageName] = PawHostInstalledPlugin(
            host: hostId, profile: profile, pluginId: manifest.id,
            hostPackageName: manifest.hostEntry.packageName, version: manifest.version,
            versionDir: payloadDir.path, enabled: true, pendingRestart: false,
            externallyManaged: false, issue: nil
        )
    }

    func verifyInstalled(manifest: PawHostManifest, profile: String, expectedPayloadDir: URL) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return installed[manifest.hostEntry.packageName]?.versionDir == expectedPayloadDir.path
    }

    func setEnabled(_ enabled: Bool, hostPackageName: String, profile: String) throws {}

    func removePlugin(hostPackageName: String, profile: String, cleanPersistentData: Bool, persistentPaths: [String]) throws {
        lock.lock()
        defer { lock.unlock() }
        installed.removeValue(forKey: hostPackageName)
    }
}

private func checkEndToEndDshAndSecondAdapter(repoRoot: URL, work: URL, python: String) throws {
    let fm = FileManager.default
    let pawkitPath = repoRoot.appendingPathComponent("plugin/pawkit.py").path
    let keysDir = work.appendingPathComponent("keys", isDirectory: true)
    let srcDir = work.appendingPathComponent("src", isDirectory: true)
    let distDir = work.appendingPathComponent("dist", isDirectory: true)

    _ = runPython(python, [pawkitPath, "keygen", "test.pub", "--name", "Test Pub", "--output", keysDir.path], cwd: repoRoot)
    let pubPriv = keysDir.appendingPathComponent("test.pub.private.pem").path
    let pubMeta = try JSONSerialization.jsonObject(with: Data(contentsOf: keysDir.appendingPathComponent("test.pub.pub.json"))) as! [String: Any]
    let pubKeyB64 = pubMeta["publicKey"] as! String
    let keyId = pubMeta["keyId"] as! String

    // Build v1.0.0, v1.0.1 (bugfix), v1.1.0 (permission expansion) for dsh
    _ = runPython(python, [
        pawkitPath, "init", "demo.e2e", "--kind", "host", "--host", "dsh",
        "--publisher-id", "test.pub", "--key-id", keyId,
        "--name", "E2E DSH Plugin", "--author", "Test Pub", "--output", srcDir.path
    ], cwd: repoRoot)
    let proj = srcDir.appendingPathComponent("demo.e2e", isDirectory: true)
    _ = runPython(python, [pawkitPath, "pack", proj.path, "--output", distDir.path, "--key", pubPriv], cwd: repoRoot)

    func bumpManifest(version: String, expandAsk: Bool) throws {
        let mURL = proj.appendingPathComponent("manifest.json")
        var m = try JSONSerialization.jsonObject(with: Data(contentsOf: mURL)) as! [String: Any]
        m["version"] = version
        if expandAsk {
            var caps = m["bridgeCapabilities"] as! [String]
            caps.append("paw.bridge.ask.v1")
            m["bridgeCapabilities"] = caps
            var perms = m["bridgePermissions"] as! [String: Any]
            perms["ask"] = true
            m["bridgePermissions"] = perms
        }
        try JSONSerialization.data(withJSONObject: m, options: [.prettyPrinted, .sortedKeys]).write(to: mURL)

        let pURL = proj.appendingPathComponent("payload/package.json")
        var p = try JSONSerialization.jsonObject(with: Data(contentsOf: pURL)) as! [String: Any]
        p["version"] = version
        try JSONSerialization.data(withJSONObject: p, options: [.prettyPrinted, .sortedKeys]).write(to: pURL)
    }

    try bumpManifest(version: "1.0.1", expandAsk: false)
    _ = runPython(python, [pawkitPath, "pack", proj.path, "--output", distDir.path, "--key", pubPriv], cwd: repoRoot)

    try bumpManifest(version: "1.1.0", expandAsk: true)
    _ = runPython(python, [pawkitPath, "pack", proj.path, "--output", distDir.path, "--key", pubPriv], cwd: repoRoot)

    // Create fake dsh tool + DSH_HOME with web (managed) and desktop (handoff)
    let dshHome = work.appendingPathComponent("dsh-home", isDirectory: true)
    let webDir = dshHome.appendingPathComponent("profiles/web", isDirectory: true)
    let desktopDir = dshHome.appendingPathComponent("profiles/desktop", isDirectory: true)
    try fm.createDirectory(at: webDir, withIntermediateDirectories: true)
    try fm.createDirectory(at: desktopDir, withIntermediateDirectories: true)
    try "{\"name\":\"web\",\"private\":true,\"dependencies\":{},\"dsh\":{\"profile\":{\"bundles\":[]}}}\n"
        .write(to: webDir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    try "{\"name\":\"desktop\",\"private\":true,\"dependencies\":{},\"dsh\":{\"profile\":{\"bundles\":[]}}}\n"
        .write(to: desktopDir.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
    let failFlag = work.appendingPathComponent("fail-next-dump")

    let fakeDsh = work.appendingPathComponent("dsh")
    let fakeDshScript = """
    #!/bin/sh
    exec "\(python)" - "$@" <<'PY'
    import json, os, sys
    from pathlib import Path
    args = sys.argv[1:]
    dsh_home = Path(os.environ["DSH_HOME"])
    if "--dump-config" in args:
        prof = args[args.index("--profile") + 1]
        pfile = dsh_home / "profiles" / prof / "package.json"
        doc = json.loads(pfile.read_text())
        if Path("\(failFlag.path)").exists() and "1.1.0-" in doc.get("dependencies", {}).get("demo-e2e", ""):
            sys.stderr.write("simulated startup config probe failure for v1.1.0\\n")
            sys.exit(2)
        sys.exit(0)
    assert args[0] == "plugin" and args[1] == "--profile"
    prof = args[2]
    op = args[3]
    target = args[4]
    pfile = dsh_home / "profiles" / prof / "package.json"
    doc = json.loads(pfile.read_text())
    deps = doc.setdefault("dependencies", {})
    bundles = doc.setdefault("dsh", {}).setdefault("profile", {}).setdefault("bundles", [])
    if op == "add":
        assert target.startswith("link:")
        pkg_dir = Path(target[5:])
        pkg_name = json.loads((pkg_dir / "package.json").read_text())["name"]
        deps[pkg_name] = target
        if pkg_name not in bundles:
            bundles.append(pkg_name)
    elif op == "remove":
        deps.pop(target, None)
        if target in bundles:
            bundles.remove(target)
    pfile.write_text(json.dumps(doc, indent=2) + "\\n")
    PY
    """
    try fakeDshScript.write(to: fakeDsh, atomically: true, encoding: .utf8)
    _ = chmod(fakeDsh.path, 0o755)

    let support = work.appendingPathComponent("support-e2e", isDirectory: true)
    let dshAdapter = PawDshHostAdapter(dshHome: dshHome, dshExecutable: fakeDsh, runConfigDumpProbe: true)
    let mockSecond = MockSecondHostAdapter()
    let center = PawHostPluginCenter(supportDir: support, adapters: [dshAdapter, mockSecond], hostNodeVersion: "22.5.0")

    // Check profile modes (web = managed, desktop = handoff)
    let profs = dshAdapter.inspectProfiles()
    expect(profs.first(where: { $0.name == "web" })?.mode == .managed, "web must be managed")
    expect(profs.first(where: { $0.name == "desktop" })?.mode == .handoff, "desktop must be handoff")

    // 1. Verify v1.0.0 archive and install to web
    let v1 = try PawHostValidator.verifyArchive(at: distDir.appendingPathComponent("demo.e2e-1.0.0.pawpkg"),
                                                trustedPublicKey: pubKeyB64, requireSignature: true)
    let plan1 = try center.buildPlan(verified: v1, profile: "web")
    expect(plan1.canProceed && plan1.requiresUserApproval, "fresh install requires user approval")
    // Unapproved must be blocked
    do {
        _ = try center.execute(plan: plan1, verified: v1, userApproved: false)
        expect(false, "unapproved install must throw approvalRequired")
    } catch let err as PawHostPluginError {
        expect(err == .approvalRequired, "expected approvalRequired")
    }
    let res1 = try center.execute(plan: plan1, verified: v1, userApproved: true)
    expect(res1.applied && res1.verified && !res1.rolledBack && res1.instanceCredential != nil, "v1.0.0 install succeeds")

    // Handoff profile prepares immutable cache without mutating desktop profile
    let planDesktop = try center.buildPlan(verified: v1, profile: "desktop")
    expect(planDesktop.profileMode == .handoff, "desktop plan mode must be handoff")
    let resDesktop = try center.execute(plan: planDesktop, verified: v1, userApproved: true)
    expect(!resDesktop.applied && resDesktop.installedVersionDir != nil, "handoff returns immutable dir")

    // 2. Bugfix update v1.0.1 -> autoUpdateEligible == true, requiresUserApproval == false
    let v101 = try PawHostValidator.verifyArchive(at: distDir.appendingPathComponent("demo.e2e-1.0.1.pawpkg"),
                                                  trustedPublicKey: pubKeyB64, requireSignature: true)
    let plan101 = try center.buildPlan(verified: v101, profile: "web")
    expect(plan101.autoUpdateEligible && !plan101.requiresUserApproval, "bugfix update is auto-update eligible")
    let res101 = try center.execute(plan: plan101, verified: v101, userApproved: false)
    expect(res101.applied && res101.verified, "v1.0.1 auto-update succeeds")

    // 3. Permission expansion v1.1.0 -> requiresUserApproval == true, rejection keeps v1.0.1 running!
    let v110 = try PawHostValidator.verifyArchive(at: distDir.appendingPathComponent("demo.e2e-1.1.0.pawpkg"),
                                                  trustedPublicKey: pubKeyB64, requireSignature: true)
    let plan110 = try center.buildPlan(verified: v110, profile: "web")
    expect(plan110.requiresUserApproval && !plan110.autoUpdateEligible && plan110.permissionDiff?.askExpanded == true,
           "v1.1.0 ask expansion must require re-approval")
    do {
        _ = try center.execute(plan: plan110, verified: v110, userApproved: false)
        expect(false, "rejected permission expansion must throw")
    } catch let err as PawHostPluginError {
        expect(err == .approvalRequired, "expected approvalRequired on expansion")
    }
    expect(dshAdapter.inspectProfiles().first(where: { $0.name == "web" })?.plugins.first?.version == "1.0.1",
           "v1.0.1 must keep running after user rejects v1.1.0")

    // 4. Failed probe during v1.1.0 update triggers automatic rollback to v1.0.1!
    try "fail".write(to: failFlag, atomically: true, encoding: .utf8)
    let failRes = try center.execute(plan: plan110, verified: v110, userApproved: true)
    try? fm.removeItem(at: failFlag)
    expect(!failRes.applied && failRes.rolledBack, "failed verification probe must auto-rollback")
    expect(dshAdapter.inspectProfiles().first(where: { $0.name == "web" })?.plugins.first?.version == "1.0.1",
           "rolled back to v1.0.1 after failed probe")

    // 5. Offline rollback from v1.0.1 back to v1.0.0 using immutable cache
    let rbRes = try center.rollbackOffline(host: "dsh", pluginId: "demo.e2e", profile: "web", targetVersion: "1.0.0")
    expect(rbRes.applied && rbRes.rolledBack, "offline rollback to v1.0.0 succeeds")
    expect(dshAdapter.inspectProfiles().first(where: { $0.name == "web" })?.plugins.first?.version == "1.0.0",
           "active version is now v1.0.0")

    // 6. Crash recovery journal reconciliation
    let cachedV1 = center.store.cachedVersions(host: "dsh", pluginId: "demo.e2e").first(where: { $0.version == "1.0.0" })!
    let crashedJournal = PawHostRecoveryRecord(
        id: "crash-1", host: "dsh", profile: "web", pluginId: "demo.e2e", hostPackageName: "demo-e2e",
        operation: .update, fromVersion: "1.0.0", fromVersionDir: cachedV1.payloadDirectory.path,
        toVersion: "9.9.9", toVersionDir: "/nonexistent/broken",
        phase: .applied, startedAt: Date(), updatedAt: Date(), note: nil
    )
    try center.store.journal.write(crashedJournal)
    let recovered = center.recoverPendingJournals(host: "dsh")
    expect(recovered == 1, "must recover interrupted journal")
    expect(center.store.journal.pendingRecords(host: "dsh").isEmpty, "pending journal cleared after recovery")

    // 7. Remove preserves persistent data by default, cleans only when explicitly selected, and revokes credential
    let dataFile = webDir.appendingPathComponent("state.json")
    try "{\"saved\":1}\n".write(to: dataFile, atomically: true, encoding: .utf8)
    try center.remove(host: "dsh", pluginId: "demo.e2e", hostPackageName: "demo-e2e", profile: "web",
                      cleanPersistentData: false, persistentPaths: ["state.json"])
    expect(fm.fileExists(atPath: dataFile.path), "persistent data must be preserved by default on remove")
    expect(center.credentials.list(host: "dsh", pluginId: "demo.e2e").isEmpty, "bridge credential must be revoked on remove")

    // Re-install and remove with cleanPersistentData: true
    let planReinstall = try center.buildPlan(verified: v1, profile: "web")
    _ = try center.execute(plan: planReinstall, verified: v1, userApproved: true)
    try center.remove(host: "dsh", pluginId: "demo.e2e", hostPackageName: "demo-e2e", profile: "web",
                      cleanPersistentData: true, persistentPaths: ["state.json"])
    expect(!fm.fileExists(atPath: dataFile.path), "persistent data must be deleted when cleanPersistentData == true")

    // 8. Unified host event preferences persistence
    try center.store.eventPrefs.update(host: "dsh", pluginId: "demo.e2e") { $0.mutedEvents.append("progress") }
    expect(center.store.eventPrefs.preference(host: "dsh", pluginId: "demo.e2e").mutedEvents == ["progress"],
           "host event mute preferences persist")

    // 9. Second host adapter conformance test (vscode) without modifying center or package format!
    _ = runPython(python, [
        pawkitPath, "init", "demo.vsc", "--kind", "host", "--host", "vscode",
        "--publisher-id", "test.pub", "--key-id", keyId,
        "--name", "VSCode Companion", "--author", "Test Pub", "--output", srcDir.path
    ], cwd: repoRoot)
    _ = runPython(python, [pawkitPath, "pack", srcDir.appendingPathComponent("demo.vsc").path, "--output", distDir.path, "--key", pubPriv], cwd: repoRoot)
    let vscPkg = try PawHostValidator.verifyArchive(at: distDir.appendingPathComponent("demo.vsc-1.0.0.pawpkg"),
                                                    trustedPublicKey: pubKeyB64, requireSignature: true)
    let vscPlan = try center.buildPlan(verified: vscPkg, profile: "default")
    let vscRes = try center.execute(plan: vscPlan, verified: vscPkg, userApproved: true)
    expect(vscRes.applied && vscRes.verified && vscRes.instanceCredential != nil, "second adapter passes shared flow")
    try center.remove(host: "vscode", pluginId: "demo.vsc", hostPackageName: "demo-vsc", profile: "default")
    expect(mockSecond.inspectProfiles().first?.plugins.isEmpty == true, "second adapter remove works")

    print("✓ End-to-end dsh adapter, rollback, crash recovery, data preservation, and second-adapter conformance passed")
}

@main
struct PawHostPluginCheck {
    static func main() throws {
        let args = CommandLine.arguments
        expect(args.count == 4, "Usage: PawHostPluginCheck <repoRoot> <workDir> <python>")
        let repoRoot = URL(fileURLWithPath: args[1], isDirectory: true)
        let work = URL(fileURLWithPath: args[2], isDirectory: true)
        let python = args[3]

        try checkGoldenVectors(repoRoot: repoRoot)
        try checkThinClientAndCredentials(root: work)
        try checkEndToEndDshAndSecondAdapter(repoRoot: repoRoot, work: work, python: python)
        print("ALL PAW HOST PLUGIN CHECKS PASSED.")
    }
}
