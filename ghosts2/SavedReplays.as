class SavedReplay {
    string path;
    string relativePath;
    string mapUid;
    string recordedTitle;
    string car;
    bool carChecked;
    uint time = 0xffffffff;
}

class SavedReplayGroup {
    array<SavedReplay@> files;
    string label;
    bool expanded;
}

class SavedReplayListLine {
    SavedReplayGroup@ group;
    SavedReplay@ file;
    bool nested;
}

array<SavedReplay@> g_savedReplays;
array<SavedReplayGroup@> g_savedVisible;
array<SavedReplayListLine@> g_savedLines;
string g_savedRoot;
string g_savedAdditionalRoot;
string g_savedMapUid;
string g_savedFilter;
bool g_savedScanning = false;
bool g_savedFoundFolder = false;
uint g_savedScanned = 0;
uint g_savedTotal = 0;
uint g_savedMapMatches = 0;

string SavedReplays_Folder() {
    if (S_ReplaysFolder.Length > 0) return NormalizeDir(S_ReplaysFolder);
    return NormalizeDir(IO::FromUserGameFolder("Replays"));
}

string SavedReplays_AdditionalFolder() {
    return NormalizeDir(S_AdditionalReplaysFolder.Trim());
}

// GBX replay header chunk 03093000 begins with an Ident (map UID, environment, author).
// Read the header alone so indexing a directory never decompresses replay bodies.
SavedReplay@ SavedReplays_ReadHeader(const string &in path) {
    try {
        IO::File file(path, IO::FileMode::Read);
        uint64 fileSize = file.Size();
        if (fileSize < 21) return null;
        auto intro = file.Read(21);
        if (intro.ReadString(3) != "GBX" || intro.ReadUInt16() < 6 || intro.ReadUInt8() != 66) return null;
        intro.Seek(9);
        if (intro.ReadUInt32() != 0x03093000) return null;
        uint headerSize = intro.ReadUInt32();
        uint count = intro.ReadUInt32();
        if (count == 0 || count > 256 || 4 + count * 8 > headerSize || 17 + uint64(headerSize) > fileSize)
            return null;

        auto chunks = file.Read(count * 8);
        uint64 start = 21 + count * 8;
        uint64 end = 17 + uint64(headerSize);
        for (uint i = 0; i < count; i++) {
            uint id = chunks.ReadUInt32();
            uint size = chunks.ReadUInt32() & 0x7fffffff;
            if (start + size > end) return null;
            if (id == 0x03093000 && size >= 16) {
                file.SetPos(uint(start));
                auto chunk = file.Read(Math::Min(size, 1024));
                uint version = chunk.ReadUInt32();
                uint lookbackVersion = chunk.ReadUInt32();
                uint uidToken = chunk.ReadUInt32();
                if (lookbackVersion != 3 || (uidToken != 0x40000000 && uidToken != 0x80000000)) return null;
                uint length = chunk.ReadUInt32();
                if (length == 0 || length > 64 || 16 + length > size) return null;
                SavedReplay row;
                row.path = path;
                row.mapUid = chunk.ReadString(length);
                // Skip the environment and author before the finish time. A new lookback string has index 0.
                for (uint field = 0; field < 2; field++) {
                    if (chunk.GetPosition() + 4 > size || chunk.GetPosition() + 4 > 1024) return row;
                    uint token = chunk.ReadUInt32();
                    if (token == 0x40000000 || token == 0x80000000) {
                        if (chunk.GetPosition() + 4 > size || chunk.GetPosition() + 4 > 1024) return row;
                        uint textLength = chunk.ReadUInt32();
                        if (textLength > 512 || chunk.GetPosition() + textLength > size
                            || chunk.GetPosition() + textLength > 1024) return row;
                        chunk.Seek(chunk.GetPosition() + textLength);
                    }
                }
                if (version >= 2 && chunk.GetPosition() + 4 <= size && chunk.GetPosition() + 4 <= 1024)
                    row.time = chunk.ReadUInt32();
                // Version 8 stores driver name, login and a lookback title ID.
                if (version == 8) {
                    for (uint field = 0; field < 2; field++) {
                        if (chunk.GetPosition() + 4 > Math::Min(size, 1024)) return row;
                        uint bytes = chunk.ReadUInt32();
                        if (bytes > 512 || chunk.GetPosition() + bytes > Math::Min(size, 1024)) return row;
                        chunk.Seek(chunk.GetPosition() + bytes);
                    }
                    if (chunk.GetPosition() + 9 > Math::Min(size, 1024)) return row;
                    chunk.ReadUInt8(); // replay flag before the title token
                    uint token = chunk.ReadUInt32();
                    uint bytes = chunk.ReadUInt32();
                    if ((token == 0x40000000 || token == 0x80000000) && bytes <= 128
                        && chunk.GetPosition() + bytes <= Math::Min(size, 1024))
                        row.recordedTitle = chunk.ReadString(bytes).ToLower();
                }
                return row;
            }
            start += size;
        }
    } catch {
        // The file may be moved or still being written. Refresh will pick it up when it is readable.
    }
    return null;
}

void SavedReplays_Filter(const string &in mapUid) {
    g_savedMapUid = mapUid;
    g_savedVisible.RemoveRange(0, g_savedVisible.Length);
    g_savedMapMatches = 0;
    string query = g_savedFilter.Trim().ToLower();
    dictionary byTime;
    for (uint i = 0; i < g_savedReplays.Length; i++) {
        auto row = g_savedReplays[i];
        if (row.mapUid != mapUid) continue;
        if (!row.carChecked) {
            row.car = SavedReplays_CarFromName(row.relativePath);
            row.carChecked = true;
        }
        g_savedMapMatches++;
        bool timed = row.time > 0 && row.time < 0x7fffffff;
        if (query.Length > 0 && !row.relativePath.ToLower().Contains(query)
            && !row.car.ToLower().Contains(query) && !(timed && FormatTime(row.time).Contains(query))) continue;
        SavedReplayGroup@ group;
        string key = "" + row.time;
        if (timed) byTime.Get(key, @group);
        if (group is null) {
            @group = SavedReplayGroup();
            g_savedVisible.InsertLast(group);
            if (timed) byTime.Set(key, @group);
        }
        group.files.InsertLast(row);
    }
    for (uint i = 0; i < g_savedVisible.Length; i++) {
        auto group = g_savedVisible[i];
        if (group.files.Length <= 1) continue;
        auto first = group.files[0];
        string car = first.car;
        for (uint j = 1; j < group.files.Length; j++) {
            string next = group.files[j].car;
            if (next.Length == 0) continue;
            if (car.Length > 0 && car != next) { car = ""; break; }
            car = next;
        }
        group.label = FormatTime(first.time) + (car.Length > 0 ? "  " + car : "")
            + "  ·  " + group.files.Length + " files";
    }
    SavedReplays_BuildLines();
}

void SavedReplays_BuildLines() {
    g_savedLines.RemoveRange(0, g_savedLines.Length);
    for (uint i = 0; i < g_savedVisible.Length; i++) {
        auto group = g_savedVisible[i];
        SavedReplayListLine line;
        if (group.files.Length == 1) {
            @line.file = group.files[0];
            g_savedLines.InsertLast(line);
            continue;
        }
        @line.group = group;
        g_savedLines.InsertLast(line);
        if (!group.expanded) continue;
        for (uint j = 0; j < group.files.Length; j++) {
            SavedReplayListLine fileLine;
            @fileLine.file = group.files[j];
            fileLine.nested = true;
            g_savedLines.InsertLast(fileLine);
        }
    }
}

string SavedReplays_CarFromName(const string &in path) {
#if MP4
    string name = BaseName(path);
    for (uint i = 0; i < LbVehicles.Length; i++) {
        string car = LbVehicles[i];
        if (name.Contains("[" + car + "]") || name.Contains("_" + car + "_")) return car;
    }
#endif
    return "";
}

void SavedReplays_Scan() {
    g_savedRoot = SavedReplays_Folder();
    g_savedAdditionalRoot = SavedReplays_AdditionalFolder();
    g_savedReplays.RemoveRange(0, g_savedReplays.Length);
    g_savedScanned = g_savedTotal = 0;
    g_savedFoundFolder = false;
    string folderKey = g_savedRoot.ToLower();
    string additionalKey = g_savedAdditionalRoot.ToLower();
    array<string> roots;
    if (IO::FolderExists(g_savedRoot) && (additionalKey.Length == 0 || !folderKey.StartsWith(additionalKey)))
        roots.InsertLast(g_savedRoot);
    if (additionalKey.Length > 0 && IO::FolderExists(g_savedAdditionalRoot)
        && (roots.IsEmpty() || !additionalKey.StartsWith(folderKey)))
        roots.InsertLast(g_savedAdditionalRoot);
    g_savedFoundFolder = !roots.IsEmpty();
    for (uint root = 0; root < roots.Length; root++) {
        try {
            auto entries = IO::IndexFolder(roots[root], true);
            entries.SortAsc();
            g_savedTotal += entries.Length;
#if MP4
            string mxFolder = Mx_ReplayFolder().ToLower();
#endif
            uint sliceStarted = Time::Now;
            for (uint i = 0; i < entries.Length; i++) {
                g_savedScanned++;
                if (i % 32 == 0 || Time::Now - sliceStarted >= 2) {
                    yield();
                    sliceStarted = Time::Now;
                }
                string path = entries[i].Replace("\\", "/");
                string key = path.ToLower();
                if (!key.EndsWith(".replay.gbx")) continue;
#if MP4
                if (key.StartsWith(mxFolder)) continue;
#endif
                auto row = SavedReplays_ReadHeader(path);
                if (row is null) continue;
                row.relativePath = key.StartsWith(folderKey) ? path.SubStr(g_savedRoot.Length) : path;
                g_savedReplays.InsertLast(row);
            }
        } catch {
            SetStatus("Could not read the entire replay folder. Refresh to retry.", false, true);
        }
    }
    SavedReplays_Filter(CurrentMapUid());
    g_savedScanning = false;
}

void SavedReplays_Refresh() {
    if (g_savedScanning) return;
    g_savedScanning = true;
    startnew(CoroutineFunc(SavedReplays_Scan));
}

bool g_browseSavedReplayFiles = false;

void SavedReplays_DrawFile(SavedReplay@ row, bool showTime) {
    string title = showTime && row.time < 0x7fffffff ? FormatTime(row.time) + "  " : "";
    if (row.car.Length > 0) title += row.car + "  ";
    title += row.relativePath;
    UI::PushID(row.path);
    bool selected = g_scrubGhost !is null && g_scrubGhost.source == row.path;
    UI::BeginDisabled(g_busy);
    if (UI::Selectable(title, selected)) Load_ReplayFile(row.path, true);
    UI::EndDisabled();
    AddSimpleTooltip("Load this replay and follow it when its ghost starts.");
    UI::PopID();
}

void DrawSavedReplaysTab() {
    if (UI::Button(g_browseSavedReplayFiles ? "Back to this map's saved replays" : "Browse files")) {
        g_browseSavedReplayFiles = !g_browseSavedReplayFiles;
    }
    if (g_browseSavedReplayFiles) {
        DrawReplayFileBrowser();
        return;
    }
    UI::SameLine();
    string mapUid = CurrentMapUid();
    if (mapUid.Length == 0) {
        UI::TextWrapped("Start a solo map to find saved replays for it.");
        return;
    }
    if (g_savedRoot != SavedReplays_Folder() || g_savedAdditionalRoot != SavedReplays_AdditionalFolder())
        SavedReplays_Refresh();
    if (UI::Button(Icons::Refresh + " Refresh")) SavedReplays_Refresh();
    AddSimpleTooltip("Scanning " + g_savedRoot + (g_savedAdditionalRoot.Length == 0 ? "" : "\nAlso scanning " + g_savedAdditionalRoot));
    UI::SameLine();
    bool filterChanged = false;
    string query = UI::InputText("Filter", g_savedFilter, filterChanged);
    AddSimpleTooltip("Filter by filename, folder, or finish time.");
    if (filterChanged) g_savedFilter = query;
    if (g_savedScanning) {
        UI::Text("Scanning replay folders (" + g_savedScanned + " / " + g_savedTotal + ")...");
        return;
    }
    if (!g_savedFoundFolder) {
        UI::TextWrapped("Replay folder missing. Set a custom folder in Loading settings.");
        return;
    }
    if (filterChanged || g_savedMapUid != mapUid) SavedReplays_Filter(mapUid);
    UI::Text(g_savedMapMatches + (g_savedMapMatches == 1 ? " replay file for this map" : " replay files for this map"));
    AddSimpleTooltip("Add another library under Loading settings to include saves outside the main replay folder.");
    if (g_savedVisible.IsEmpty()) return;
    bool rebuildLines = false;
    float listHeight = Math::Clamp(UI::GetContentRegionAvail().y, 75.0f, 240.0f);
    if (UI::BeginChild("saved-replays-list", vec2(0, listHeight), true, UI::WindowFlags::HorizontalScrollbar)) {
        UI::ListClipper clipper(int(g_savedLines.Length));
        while (clipper.Step()) {
            for (int i = clipper.DisplayStart; i < clipper.DisplayEnd; i++) {
                auto line = g_savedLines[i];
                if (line.group !is null) {
                    auto group = line.group;
                    string title = (group.expanded ? Icons::CaretDown : Icons::CaretRight) + "  " + group.label;
                    if (UI::Selectable(title + "##saved-time-" + group.files[0].time, false)) {
                        group.expanded = !group.expanded;
                        rebuildLines = true;
                    }
                } else {
                    if (line.nested) UI::Indent();
                    SavedReplays_DrawFile(line.file, !line.nested);
                    if (line.nested) UI::Unindent();
                }
            }
        }
    }
    UI::EndChild();
    if (rebuildLines) SavedReplays_BuildLines();
}
