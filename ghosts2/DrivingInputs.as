#if MP4 || TURBO
enum DrivingInputDevice {
    KeyboardAndController, KeyboardOnly, ControllerOnly
}

// Settings values remain stable. Convert to VirtualKey for the input callback.
enum DrivingKey {
    None = 0, LeftArrow = 513, RightArrow = 514, UpArrow = 515, DownArrow = 516,
    Space = 524, LeftCtrl = 527, LeftShift = 528, LeftAlt = 529,
    RightCtrl = 531, RightShift = 532, RightAlt = 533,
    A = 546, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z,
    Numpad0 = 612, Numpad1, Numpad2, Numpad3, Numpad4, Numpad5, Numpad6, Numpad7, Numpad8, Numpad9
}

enum DrivingStick { LeftStick, RightStick, DPad }
enum DrivingPedal { LeftTrigger, RightTrigger, A, B, X, Y, LeftShoulder, RightShoulder, DPadUp, DPadDown }

[Setting category="Live input bindings" name="Input devices" description="Choose the devices you drive with. Mirror your in-game bindings below if you remapped the controls."]
DrivingInputDevice S_DrivingInputDevice = DrivingInputDevice::KeyboardAndController;
[Setting category="Live input bindings" name="Keyboard left"]
DrivingKey S_DrivingKeyLeft = DrivingKey::LeftArrow;
[Setting category="Live input bindings" name="Keyboard right"]
DrivingKey S_DrivingKeyRight = DrivingKey::RightArrow;
[Setting category="Live input bindings" name="Keyboard accelerate"]
DrivingKey S_DrivingKeyGas = DrivingKey::UpArrow;
[Setting category="Live input bindings" name="Keyboard brake"]
DrivingKey S_DrivingKeyBrake = DrivingKey::DownArrow;
[Setting category="Live input bindings" name="Controller steering"]
DrivingStick S_DrivingStick = DrivingStick::LeftStick;
[Setting category="Live input bindings" name="Controller accelerate"]
DrivingPedal S_DrivingPadGas = DrivingPedal::RightTrigger;
[Setting category="Live input bindings" name="Controller brake"]
DrivingPedal S_DrivingPadBrake = DrivingPedal::LeftTrigger;

int DrivingInputs_VirtualKey(DrivingKey key) {
    if (key >= DrivingKey::A && key <= DrivingKey::Z) return int(key) - int(DrivingKey::A) + 65;
    if (key >= DrivingKey::Numpad0 && key <= DrivingKey::Numpad9) return int(key) - int(DrivingKey::Numpad0) + 96;
    switch (key) {
        case DrivingKey::LeftArrow: return 37;
        case DrivingKey::RightArrow: return 39;
        case DrivingKey::UpArrow: return 38;
        case DrivingKey::DownArrow: return 40;
        case DrivingKey::Space: return 32;
        case DrivingKey::LeftShift:
        case DrivingKey::RightShift: return 16;
        case DrivingKey::LeftCtrl:
        case DrivingKey::RightCtrl: return 17;
        case DrivingKey::LeftAlt:
        case DrivingKey::RightAlt: return 18;
    }
    return 0;
}

array<bool> drivingKeysHeld(106);

void DrivingInputs_OnKey(bool down, VirtualKey key) {
    int code = int(key);
    if (code <= 0 || code >= int(drivingKeysHeld.Length)) return;
    // Remember only the configured driving keys. Always accept releases, even
    // if the HUD has been hidden or the binding has changed during the hold.
    if (!down || (S_ShowDrivingHud && S_DrivingHudInputs
        && (code == DrivingInputs_VirtualKey(S_DrivingKeyLeft)
            || code == DrivingInputs_VirtualKey(S_DrivingKeyRight)
            || code == DrivingInputs_VirtualKey(S_DrivingKeyGas)
            || code == DrivingInputs_VirtualKey(S_DrivingKeyBrake))))
        drivingKeysHeld[code] = down;
}

float DrivingInputs_Key(DrivingKey key) {
#if TURBO
    // During play Turbo can report a held key through ImGui before the
    // Openplanet key callback reaches this plugin.
    if (key != DrivingKey::None && UI::IsKeyDown(UI::Key(int(key)))) return 1.0f;
#endif
    return drivingKeysHeld[DrivingInputs_VirtualKey(key)] ? 1.0f : 0.0f;
}

void DrivingInputs_ClearKeys() {
    for (uint i = 0; i < drivingKeysHeld.Length; i++) drivingKeysHeld[i] = false;
}

float DrivingInputs_Pedal(CInputScriptPad@ pad, DrivingPedal pedal) {
    switch (pedal) {
        case DrivingPedal::LeftTrigger: return pad.L2;
        case DrivingPedal::RightTrigger: return pad.R2;
        case DrivingPedal::A: return pad.A > 0 ? 1.0f : 0.0f;
        case DrivingPedal::B: return pad.B > 0 ? 1.0f : 0.0f;
        case DrivingPedal::X: return pad.X > 0 ? 1.0f : 0.0f;
        case DrivingPedal::Y: return pad.Y > 0 ? 1.0f : 0.0f;
        case DrivingPedal::LeftShoulder: return pad.L1 > 0 ? 1.0f : 0.0f;
        case DrivingPedal::RightShoulder: return pad.R1 > 0 ? 1.0f : 0.0f;
        case DrivingPedal::DPadUp: return pad.Up > 0 ? 1.0f : 0.0f;
        case DrivingPedal::DPadDown: return pad.Down > 0 ? 1.0f : 0.0f;
    }
    return 0.0f;
}

void DrivingHud_ReadDevice(DrivingHudSample@ hud) {
    hud.left = hud.right = 0.0f;
    bool keyboard = S_DrivingInputDevice != DrivingInputDevice::ControllerOnly;
#if MP4
    auto focusApp = GetApp();
    if (focusApp !is null && focusApp.InputPort !is null && !focusApp.InputPort.IsFocused)
        DrivingInputs_ClearKeys();
#endif
    if (keyboard) {
        hud.left = DrivingInputs_Key(S_DrivingKeyLeft);
        hud.right = DrivingInputs_Key(S_DrivingKeyRight);
        hud.throttle = DrivingInputs_Key(S_DrivingKeyGas);
        hud.brake = DrivingInputs_Key(S_DrivingKeyBrake);
    }
    CInputScriptPad@ pad;
    if (S_DrivingInputDevice != DrivingInputDevice::KeyboardOnly) {
        auto app = GetApp();
        auto port = app is null ? null : app.InputPort;
        if (port !is null) {
            for (uint i = 0; i < port.Script_Pads.Length; i++) {
                auto candidate = port.Script_Pads[i];
                if (candidate is null || candidate.Type == CInputScriptPad::EPadType::Keyboard) continue;
#if MP4
                if (candidate.Type == CInputScriptPad::EPadType::Mouse) continue;
#endif
                if (pad is null || candidate.IdleDuration < pad.IdleDuration) @pad = candidate;
            }
        }
    }
    if (pad !is null) {
        if (S_DrivingStick == DrivingStick::DPad) {
            if (pad.Left > 0) hud.left = 1.0f;
            if (pad.Right > 0) hud.right = 1.0f;
        } else {
            float axis = S_DrivingStick == DrivingStick::RightStick ? pad.RightStickX : pad.LeftStickX;
            hud.left = Math::Max(hud.left, -axis);
            hud.right = Math::Max(hud.right, axis);
        }
        hud.throttle = Math::Max(hud.throttle, DrivingInputs_Pedal(pad, S_DrivingPadGas));
        hud.brake = Math::Max(hud.brake, DrivingInputs_Pedal(pad, S_DrivingPadBrake));
    }
    hud.steer = hud.right - hud.left;
    hud.hasInputs = keyboard || pad !is null;
    hud.source = hud.hasInputs ? "Driving" : "Controller unavailable";
}
#endif
