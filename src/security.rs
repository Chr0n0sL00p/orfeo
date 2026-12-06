use sha2::{Digest, Sha256};
use std::fs;

/// Genera un Hardware ID determinista y opaco (SHA-256) para anclaje anti-sharing.
pub fn compute_hwid() -> String {
    #[cfg(target_os = "windows")]
    let (machine_id, hostname, cpu_info) = {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x08000000;
        let guid = std::process::Command::new("reg")
            .args([
                "query",
                r"HKLM\SOFTWARE\Microsoft\Cryptography",
                "/v",
                "MachineGuid",
            ])
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            .ok()
            .and_then(|o| String::from_utf8(o.stdout).ok())
            .and_then(|s| {
                s.lines()
                    .find(|l| l.contains("MachineGuid"))
                    .and_then(|l| l.split_whitespace().last().map(|v| v.to_string()))
            })
            .unwrap_or_else(|| "win-machine".to_string());
        let host = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "win-host".to_string());
        let cpu = std::env::var("PROCESSOR_IDENTIFIER").unwrap_or_else(|_| "win-cpu".to_string());
        (guid, host, cpu)
    };

    #[cfg(not(target_os = "windows"))]
    let (machine_id, hostname, cpu_info) = {
        let m = fs::read_to_string("/etc/machine-id")
            .or_else(|_| fs::read_to_string("/var/lib/dbus/machine-id"))
            .unwrap_or_else(|_| "unknown-machine".to_string());
        let h = fs::read_to_string("/etc/hostname").unwrap_or_else(|_| "unknown-host".to_string());
        let c = fs::read_to_string("/proc/cpuinfo")
            .unwrap_or_default()
            .lines()
            .find(|l| l.starts_with("model name"))
            .unwrap_or("cpu")
            .to_string();
        (m, h, c)
    };

    let raw = format!(
        "AEGIS-HWID-V1|{}|{}|{}",
        machine_id.trim(),
        hostname.trim(),
        cpu_info.trim()
    );
    let mut hasher = Sha256::new();
    hasher.update(raw.as_bytes());
    hex::encode(hasher.finalize())
}

/// Detecta si el proceso está siendo depurado (ptrace / gdb / lldb) en Linux.
pub fn is_debugger_attached() -> bool {
    #[cfg(not(target_os = "windows"))]
    if let Ok(status) = fs::read_to_string("/proc/self/status") {
        for line in status.lines() {
            if let Some(rest) = line.strip_prefix("TracerPid:") {
                if let Ok(pid) = rest.trim().parse::<i32>() {
                    if pid != 0 {
                        return true;
                    }
                }
            }
        }
    }
    false
}
