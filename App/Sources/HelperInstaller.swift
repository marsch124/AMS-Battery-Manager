import Foundation

/// Puts the helper in place, updates it, or takes it away. All of it needs the Mac's deepest rights, so the
/// Mac asks for the password in its own dialog, once; the app never sees it.
enum HelperInstaller {
    enum Outcome: Equatable {
        case done
        /// The password dialog was closed with Cancel.
        case cancelled
        case failed(String)
    }

    /// The helper as it travels inside the app.
    static var bundledTool: String { Bundle.main.bundlePath + "/Contents/Library/HelperTools/" + HelperInfo.label }

    /// The start order for the Mac, written out by the install step itself. It is never copied from a file:
    /// a file inside the app could be changed by any program before the password is typed.
    static var orderText: String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">"
            + "<plist version=\"1.0\"><dict>"
            + "<key>Label</key><string>\(HelperInfo.label)</string>"
            + "<key>ProgramArguments</key><array><string>\(HelperInfo.toolPath)</string></array>"
            + "<key>MachServices</key><dict><key>\(HelperInfo.label)</key><true/></dict>"
            + "<key>AssociatedBundleIdentifiers</key><array><string>\(HelperInfo.appID)</string></array>"
            + "</dict></plist>"
    }

    static var installed: Bool {
        FileManager.default.fileExists(atPath: HelperInfo.toolPath) && FileManager.default.fileExists(atPath: HelperInfo.orderPath)
    }

    /// What runs with the Mac's deepest rights when you allow the helper. In order: copy the helper into a
    /// fresh folder that only the Mac's administrator can touch, check THAT copy is the real one (so it cannot
    /// be swapped between the check and the copy), stop an older helper, put the checked copy in place, write
    /// the start order from the fixed text above, and tell the Mac to start the helper whenever the app asks.
    /// Nothing a normal program can change is ever run or trusted. The same steps install and update.
    static func installScript(tool: String) -> String {
        let label = HelperInfo.label
        return [
            "umask 022",
            "/bin/mkdir -p /Library/PrivilegedHelperTools",
            "/usr/sbin/chown root:wheel /Library/PrivilegedHelperTools",
            "/bin/chmod 755 /Library/PrivilegedHelperTools",
            "D=$(/usr/bin/mktemp -d /Library/PrivilegedHelperTools/.amsbattery.XXXXXX)",
            "/bin/cp -f '\(tool)' \"$D/helper\"",
            "/usr/sbin/chown root:wheel \"$D/helper\"",
            "/bin/chmod 755 \"$D/helper\"",
            "{ /usr/bin/codesign -v -R='\(HelperInfo.helperRequirement)' \"$D/helper\" || { /bin/rm -rf \"$D\"; exit 1; }; }",
            "{ /bin/launchctl bootout system/\(label) 2>/dev/null && /bin/sleep 1; /usr/bin/true; }",
            "/bin/mv -f \"$D/helper\" '\(HelperInfo.toolPath)'",
            "/bin/rmdir \"$D\"",
            "/usr/bin/printf '%s' '\(orderText)' > '\(HelperInfo.orderPath)'",
            "/usr/sbin/chown root:wheel '\(HelperInfo.orderPath)'",
            "/bin/chmod 644 '\(HelperInfo.orderPath)'",
            "/bin/launchctl bootstrap system '\(HelperInfo.orderPath)'",
        ].joined(separator: " && ")
    }

    /// Stops the helper and removes it. A wake it had scheduled is cancelled first by the app (cancelWake);
    /// the helper's own log and wake note stay, they are tiny.
    static var removeScript: String {
        "{ /bin/launchctl bootout system/\(HelperInfo.label) 2>/dev/null; /usr/bin/true; } && "
            + "/bin/rm -f '\(HelperInfo.toolPath)' '\(HelperInfo.orderPath)'"
    }

    /// Installs the helper, or updates an older one. One password box.
    static func install(_ done: @escaping (Outcome) -> Void) {
        let tool = bundledTool
        guard FileManager.default.fileExists(atPath: tool), !tool.contains("'") else {
            Diary.note("Helper install: the helper is missing from the app")
            done(.failed("the helper is missing from the app"))
            return
        }
        Diary.note("Helper install asked for (version \(HelperInfo.version))")
        asAdministrator(installScript(tool: tool),
                        prompt: "AMS Battery Manager wants to add its small helper, so it can switch Low Power Mode by itself and wake the Mac for Full by and set the charger light.") { outcome in
            Diary.note("Helper install: \(outcome)")
            done(outcome)
        }
    }

    /// Same as install, for a helper that is older than the one in the app.
    static func update(_ done: @escaping (Outcome) -> Void) { install(done) }

    /// Takes the helper away. One password box.
    static func remove(_ done: @escaping (Outcome) -> Void) {
        Diary.note("Helper removal asked for")
        asAdministrator(removeScript, prompt: "AMS Battery Manager will remove its small helper.") { outcome in
            Diary.note("Helper removal: \(outcome)")
            done(outcome)
        }
    }

    /// Text inside an AppleScript string.
    private static func quoted(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func asAdministrator(_ shell: String, prompt: String, _ done: @escaping (Outcome) -> Void) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", "do shell script \(quoted(shell)) with prompt \(quoted(prompt)) with administrator privileges"]
        let complaints = Pipe()
        task.standardError = complaints
        task.standardOutput = FileHandle.nullDevice
        task.terminationHandler = { finished in
            let said = String(data: complaints.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let outcome: Outcome
            if finished.terminationStatus == 0 {
                outcome = .done
            } else if said.contains("-128") || said.localizedCaseInsensitiveContains("cancel") {
                outcome = .cancelled
            } else {
                outcome = .failed(said.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            DispatchQueue.main.async { done(outcome) }
        }
        do { try task.run() } catch { done(.failed(error.localizedDescription)) }
    }
}
