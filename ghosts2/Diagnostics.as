[Setting category="Diagnostics" name="Verbose replay console logging" description="Enable routine load, hook, replay tracking and telemetry messages for troubleshooting. Warnings remain visible independently."]
bool S_ReplayDiagnostics = false;

void ReplayTrace(const string &in message) {
    if (S_ReplayDiagnostics && message.Length > 0) trace(message);
}
