import Darwin
import Foundation

/// Terminates an entire game process tree (direct PID, descendants, `HAKU_SESSION_ID`-tagged children,
/// and optional `wineserver -k` / `-k9` for Micro-Wine prefixes) with graceful SIGTERM → SIGKILL escalation.
public enum ProcessTreeTerminator {
    public nonisolated static func terminateTreeSync(
        sessionID: UUID?,
        seedPIDs: Set<pid_t>,
        isWine: Bool,
        winePrefixPath: String?,
        wineExecutableURL: URL?,
        gracefulTimeout: TimeInterval = 1.2
    ) {
        let selfPID = getpid()
        var targets: Set<pid_t> = []

        for seed in seedPIDs where seed > 1 && seed != selfPID {
            targets.insert(seed)
            targets.formUnion(GameTelemetryMonitor.collectDescendantPIDs(rootPID: seed))
        }
        if let sessionID {
            let envMatches = GameTelemetryMonitor.findPIDsMatchingSessionEnv(sessionID: sessionID)
            for pid in envMatches where pid > 1 && pid != selfPID {
                targets.insert(pid)
                targets.formUnion(GameTelemetryMonitor.collectDescendantPIDs(rootPID: pid))
            }
        }
        targets.remove(selfPID)

        // 1. Send graceful SIGTERM to all discovered PIDs.
        for pid in targets {
            if Darwin.kill(pid, 0) == 0 {
                Darwin.kill(pid, SIGTERM)
            }
        }

        // 2. For Micro-Wine prefixes not shared by another running session, request wineserver -k.
        if isWine,
           let winePrefixPath, !winePrefixPath.isEmpty,
           let wineExecutableURL {
            runWineserverKill(
                prefixURL: URL(fileURLWithPath: winePrefixPath),
                wineExecutable: wineExecutableURL,
                force: false
            )
        }

        // 3. Poll briefly for clean exit.
        let deadline = CFAbsoluteTimeGetCurrent() + max(0.1, gracefulTimeout)
        var alive = targets.filter { Darwin.kill($0, 0) == 0 }
        while !alive.isEmpty && CFAbsoluteTimeGetCurrent() < deadline {
            usleep(60_000)
            // Re-discover any child spawned during shutdown.
            var extra: Set<pid_t> = []
            for pid in alive {
                extra.formUnion(GameTelemetryMonitor.collectDescendantPIDs(rootPID: pid))
            }
            targets.formUnion(extra.subtracting([selfPID]))
            alive = targets.filter { Darwin.kill($0, 0) == 0 }
        }

        // 4. Escalate stubborn processes to SIGKILL (+ wineserver -k9 if Wine).
        if !alive.isEmpty {
            for pid in alive where pid > 1 && pid != selfPID {
                Darwin.kill(pid, SIGKILL)
            }
            if isWine,
               let winePrefixPath, !winePrefixPath.isEmpty,
               let wineExecutableURL {
                runWineserverKill(
                    prefixURL: URL(fileURLWithPath: winePrefixPath),
                    wineExecutable: wineExecutableURL,
                    force: true
                )
            }
        }
    }

    public nonisolated static func terminateAuxiliaryPIDsSync(_ pids: Set<pid_t>, timeout: TimeInterval = 0.6) {
        let selfPID = getpid()
        let filtered = pids.filter { $0 > 1 && $0 != selfPID }
        guard !filtered.isEmpty else { return }

        var allTargets = Set<pid_t>()
        for pid in filtered {
            allTargets.insert(pid)
            allTargets.formUnion(GameTelemetryMonitor.collectDescendantPIDs(rootPID: pid))
        }
        allTargets.remove(selfPID)

        for pid in allTargets where Darwin.kill(pid, 0) == 0 {
            Darwin.kill(pid, SIGTERM)
        }
        let deadline = CFAbsoluteTimeGetCurrent() + max(0.1, timeout)
        while CFAbsoluteTimeGetCurrent() < deadline {
            if !allTargets.contains(where: { Darwin.kill($0, 0) == 0 }) {
                return
            }
            usleep(50_000)
        }
        for pid in allTargets where Darwin.kill(pid, 0) == 0 {
            Darwin.kill(pid, SIGKILL)
        }
    }

    public nonisolated static func runWineserverKill(
        prefixURL: URL,
        wineExecutable: URL,
        force: Bool
    ) {
        let manager = MicroWineManager()
        manager.killWineserver(prefixURL: prefixURL, wineExecutable: wineExecutable, force: force)
    }
}
