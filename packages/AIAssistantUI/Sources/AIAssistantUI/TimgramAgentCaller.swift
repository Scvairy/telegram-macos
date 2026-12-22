import Darwin
import Foundation
import InAppSettings
import Security

/// Timgram: names the program behind a bridge connection. The MCP server itself is a script that python runs, so the
/// program is its nearest ancestor that isn't a shell or an interpreter, for example Claude Code.
///
/// This tells apart programs that behave. Another program of the same user can still start the agent, or edit
/// Timgram's settings.
enum TimgramAgentCaller {
    private static let launchers: Set<String> = [
        "sh", "bash", "zsh", "dash", "fish", "env", "node", "npm", "npx", "bun", "deno", "uv", "uvx", "ruby", "perl", "nc",
        "login", "tmux", "screen", "sudo", "nice", "caffeinate", "timeout",
    ]

    static func program(client: Int32) -> TimgramAgentProgram? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(client, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return nil }
        return program(pid: pid_t(bitPattern: token.val.5))
    }

    static func program(pid caller: pid_t) -> TimgramAgentProgram? {
        guard let first = process(caller) else { return nil }
        var pid = caller
        for _ in 0 ..< 16 {
            guard pid > 1, let current = process(pid) else { break }
            if !isLauncher(current.path) {
                return signed(pid) ?? temporary(pid, current)
            }
            pid = current.parent
        }
        return temporary(caller, first)
    }

    static func isLauncher(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return launchers.contains(name) || name.hasPrefix("python")
    }

    /// Names come from the program itself and end up in a question to the user.
    static func displayName(_ raw: String) -> String {
        let line = raw.components(separatedBy: CharacterSet.controlCharacters.union(.newlines)).joined(separator: " ")
        let visible = String(line.unicodeScalars.filter { $0.properties.generalCategory != .format })
        let name = visible.trimmingCharacters(in: .whitespaces)
        return name.count > 40 ? String(name.prefix(39)) + "…" : name
    }

    private static func temporary(_ pid: pid_t, _ process: (path: String, parent: pid_t, started: String)) -> TimgramAgentProgram {
        return TimgramAgentProgram(id: "process:\(pid):\(process.started)", name: displayName((process.path as NSString).lastPathComponent), signer: nil, isRemembered: false)
    }

    private static func signed(_ pid: pid_t) -> TimgramAgentProgram? {
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &code) == errSecSuccess, let code else { return nil }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("anchor apple generic" as CFString, [], &requirement) == errSecSuccess,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { return nil }
        var file: SecStaticCode?
        var details: CFDictionary?
        guard SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &details) == errSecSuccess,
              let info = details as? [String: Any], let identifier = info[kSecCodeInfoIdentifier as String] as? String else { return nil }
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        let plist = info[kSecCodeInfoPList as String] as? [String: Any]
        let name = (plist?["CFBundleDisplayName"] ?? plist?["CFBundleName"]) as? String ?? identifier
        return TimgramAgentProgram(id: "signed:\(team ?? "apple"):\(identifier)", name: displayName(name),
                                   signer: team == nil ? "Apple" : signerName(info), isRemembered: true)
    }

    private static func signerName(_ info: [String: Any]) -> String {
        let certificate = (info[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first
        let summary = certificate.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? ""
        return displayName(summary.components(separatedBy: ": ").last ?? summary)
    }

    private static func process(_ pid: pid_t) -> (path: String, parent: pid_t, started: String)? {
        // Unlike proc_pidinfo this also answers for root's processes, such as the login between Terminal and a shell.
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let started = info.kp_proc.p_un.__p_starttime
        return (String(cString: buffer), info.kp_eproc.e_ppid, "\(started.tv_sec).\(started.tv_usec)")
    }
}
