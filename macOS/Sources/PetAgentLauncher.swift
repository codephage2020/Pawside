import AppKit

enum PetPrompt {
    static let actions = [
        "Seated, blink, paw halfway, same paw waving high. Four phases walking RIGHT. Typing left and right on a miniature keyboard, resting and sleeping with head on left.",
        "Sit turned right, stand three-quarter, call mouth open, lick nose. Four running phases toward RIGHT. Stretch, crouch, jump up, belly up.",
        "Right-facing only. Look down, creep, lift paw, slap down. Gather, fly, pin, sniff. Look up, bat, reach, soar.",
        "Stand facing front, quarter, three quarter, right profile. Bend, push off, land, rear up. Swipe, tuck, rest, seated right.",
    ]
    static func prompt(dog: Bool, index: Int) -> String {
        let animal = dog ? "dog" : "cat"
        return """
            The FIRST image is exclusively a pose and layout guide. Replace every animal in it with the same individual \(animal) in the remaining reference photos. Use the photos alone for identity. Keep the reference pet's own age, face, body proportions, eye color, ears, muzzle, coat markings, paws, socks and tail precisely consistent across all twelve figures, including the left and right sides. High detail photoreal studio fur. Match the first image's poses, paws and directions exactly. \(actions[index])
            Output a transparent PNG sprite atlas with exactly 4 columns and 3 rows of equal cells. Exactly twelve isolated full-body animals, one centered in each cell, transparent gutters with padding around every paw and tail. No text, dividers, shadows, background, humans or collars.
            """
    }
}

struct PetAgentRuntime: Identifiable, Equatable, Sendable {
    let host: PawAgentSetup.Host
    let executable: URL
    var id: String { host.rawValue }
    var name: String { host.rawValue }

    static func discover() -> [Self] {
        let helper = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("paw").path ?? ""
        let setup = PawAgentSetup(cliPath: helper)
        return [PawAgentSetup.Host.codex, .claude].compactMap { host in
            setup.executableURL(host).map { Self(host: host, executable: $0) }
        }
    }
}

enum PetAgentLauncher {
    static func message(job: URL, prompts: String) -> String {
        """
        请在爪爪工作区 \(job.path) 制作一只桌宠。阅读 README.md、brief.json 和 prompt.md。
        以 reference/ 的照片确定宠物外观，templates/ 只用于确定动作和布局。调用可用的生图工具，将四张透明 PNG 写入 output/。保留已有的合格输出。爪爪会检查并安装新生成的四组动作。
        如缺少生图能力，请说明所需工具并暂停。禁止用姿态模板、示例素材或重复帧充当结果。

        \(prompts)
        """
    }

    static func commandText(_ runtime: PetAgentRuntime, job: URL, prompt: String) -> String {
        let quote = PawAgentSetup.quote
        let output = job.appendingPathComponent("output", isDirectory: true).path
        let reference = job.appendingPathComponent("reference", isDirectory: true).path
        let templates = job.appendingPathComponent("templates", isDirectory: true).path
        let brief = job.appendingPathComponent("brief.json").path
        let promptFile = job.appendingPathComponent("prompt.md").path
        return """
            #!/bin/zsh -f
            umask 077
            cd -- \(quote(job.path)) || exit 1
            export PAW_JOB_DIR=\(quote(job.path))
            export PAW_OUTPUT_DIR=\(quote(output))
            export PAW_REFERENCE_DIR=\(quote(reference))
            export PAW_TEMPLATE_DIR=\(quote(templates))
            export PAW_BRIEF=\(quote(brief))
            export PAW_PROMPT_FILE=\(quote(promptFile))
            [[ ! -e "$PAW_JOB_DIR/.paw-cancel" ]] || exit 0
            export PATH=\(quote(runtime.executable.deletingLastPathComponent().path)):"$PATH"
            agent_pid=$$
            (
              while kill -0 "$agent_pid" 2>/dev/null; do
                if [[ -e "$PAW_JOB_DIR/.paw-cancel" ]]; then
                  kill -TERM "$agent_pid" 2>/dev/null
                  exit 0
                fi
                /bin/sleep 0.5
              done
            ) &
            exec \(quote(runtime.executable.path)) \(quote(prompt))

            """
    }

    static func writeCommand(_ runtime: PetAgentRuntime, job: URL, prompt: String) throws -> URL {
        let url = job.appendingPathComponent(".paw-run-\(runtime.host.executable ?? "agent").command")
        try Data(commandText(runtime, job: job, prompt: prompt).utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    @MainActor static func launch(_ runtime: PetAgentRuntime, job: URL, prompts: String) throws {
        let prompt = message(job: job, prompts: prompts)
        let script = try writeCommand(runtime, job: job, prompt: prompt)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
        guard NSWorkspace.shared.open(script) else {
            throw PetFailure(PawL10n.tr("终端打开失败。请打开工作区，手动粘贴已复制的提示词。", "Terminal could not open. Open the workspace and paste the copied prompt into your agent."))
        }
    }
}
