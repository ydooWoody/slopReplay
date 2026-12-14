#if MP4 || TURBO
class ReplayBookmark {
    uint time;
    string label;

    ReplayBookmark(uint time, const string &in label) {
        this.time = time;
        this.label = label;
    }
}

const uint MaxReplayBookmarks = 24;
string bookmarkPath;
string bookmarkLabel;
string bookmarkError;
array<ReplayBookmark@> replayBookmarks;

void Bookmarks_Open(PluginGhost@ ghost) {
    bookmarkPath = "";
    bookmarkLabel = "";
    bookmarkError = "";
    replayBookmarks.Resize(0);
    string map = CurrentMapUid();
    if (map.Length == 0) return;
    // Distinguish imported copies with the same driver and finish time when the file is known.
    string source = LooksLikeGhostFile(ghost.source) ? ghost.source.ToLower() : "";
    string id = Crypto::MD5(map + "|" + ghost.key + "|" + source);
    bookmarkPath = IO::FromStorageFolder("bookmarks/" + id + ".json");
    if (!IO::FileExists(bookmarkPath)) return;
    try {
        auto saved = Json::FromFile(bookmarkPath);
        if (saved is null || saved.GetType() != Json::Type::Array) {
            bookmarkPath = "";
            bookmarkError = "Could not read the saved bookmarks.";
            return;
        }
        for (uint i = 0; i < saved.Length && replayBookmarks.Length < MaxReplayBookmarks; i++) {
            auto row = saved[i];
            if (row.GetType() != Json::Type::Object || !row.HasKey("time") || !row.HasKey("label")) continue;
            int time = int(row["time"]);
            if (time >= 0 && uint(time) <= ghost.raceTime)
                replayBookmarks.InsertLast(ReplayBookmark(uint(time), string(row["label"])));
        }
    } catch {
        bookmarkPath = "";
        bookmarkError = "Could not read the saved bookmarks.";
    }
}

bool Bookmarks_Save() {
    try {
        auto saved = Json::Array();
        for (uint i = 0; i < replayBookmarks.Length; i++) {
            auto row = Json::Object();
            row["time"] = replayBookmarks[i].time;
            row["label"] = replayBookmarks[i].label;
            saved.Add(row);
        }
        IO::CreateFolder(IO::FromStorageFolder("bookmarks"));
        IO::File file(bookmarkPath, IO::FileMode::Write);
        file.WriteLine(Json::Write(saved));
        bookmarkError = "";
        return true;
    } catch {
        bookmarkError = "Could not save bookmarks.";
        return false;
    }
}

void Bookmarks_Draw(PluginGhost@ ghost, int now) {
    vec2 anchor = UI::GetCursorScreenPos();
    if (UI::Button("Bookmarks")) {
        Bookmarks_Open(ghost);
        UI::OpenPopup("replay-bookmarks");
    }
    AddSimpleTooltip("Save replay positions and jump back to them later.");
    UI::SetNextWindowPos(int(anchor.x), int(anchor.y - 5.0f), UI::Cond::Always, 0, 1);
    if (!UI::BeginPopup("replay-bookmarks")) return;
    UI::SetNextItemWidth(180);
    bookmarkLabel = UI::InputText("Label", bookmarkLabel);
    bool canAdd = bookmarkPath.Length > 0 && replayBookmarks.Length < MaxReplayBookmarks;
    UI::BeginDisabled(!canAdd);
    if (UI::Button("Add at " + FormatTime(uint(now)))) {
        uint index = 0;
        while (index < replayBookmarks.Length && replayBookmarks[index].time <= uint(now)) index++;
        replayBookmarks.InsertAt(index, ReplayBookmark(uint(now), bookmarkLabel.SubStr(0, 48)));
        if (Bookmarks_Save()) bookmarkLabel = "";
        else replayBookmarks.RemoveAt(index);
    }
    UI::EndDisabled();
    if (bookmarkError.Length > 0) UI::TextDisabled(bookmarkError);
    if (replayBookmarks.Length > 0) {
        UI::Separator();
        UI::BeginChild("##bookmark-list", vec2(278, Math::Min(220.0f, replayBookmarks.Length * 28.0f)), false);
        int remove = -1;
        for (uint i = 0; i < replayBookmarks.Length; i++) {
            auto mark = replayBookmarks[i];
            string suffix = "##bookmark-" + i;
            if (UI::Button(Icons::Times + suffix)) remove = int(i);
            AddSimpleTooltip("Delete bookmark.");
            UI::SameLine();
            if (UI::Button(FormatTime(mark.time) + suffix + "-seek")) {
                analysisLoopEnabled = false;
                Ctl_SetPaused(ghost, true);
                Ctl_Seek(ghost, mark.time);
                UI::CloseCurrentPopup();
            }
            if (mark.label.Length > 0) {
                UI::SameLine();
                UI::Text(mark.label);
            }
        }
        if (remove >= 0) {
            auto mark = replayBookmarks[remove];
            replayBookmarks.RemoveAt(remove);
            if (!Bookmarks_Save()) replayBookmarks.InsertAt(remove, mark);
        }
        UI::EndChild();
    }
    UI::EndPopup();
}
#endif
