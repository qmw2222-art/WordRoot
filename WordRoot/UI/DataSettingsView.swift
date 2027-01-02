import SwiftData
import SwiftUI
import UniformTypeIdentifiers

private struct SnapshotDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct DataSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SpeechPlayer.self) private var speaker
    let studyDefaults: UserDefaults
    let onLearningDataChanged: () -> Void
    @State private var document: SnapshotDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingRestore: Data?
    @State private var restoreDetails = ""
    @State private var confirmingRestore = false
    @State private var confirmingDelete = false
    @State private var message: String?
    @AppStorage(StudyJournal.storageKey) private var journalData = Data()
    @State private var reminderDenied = false
    @AppStorage(SpeechPace.storageKey) private var pace = SpeechPace.standard
    @AppStorage(EnglishVoice.storageKey) private var voice = EnglishVoice.standard
    @AppStorage(PhraseMeanings.storageKey) private var phraseMeanings = PhraseMeanings.standard

    /// "1.0（60）": the version, then the build the updater on the Mac names.
    static let version: String = {
        let info = Bundle.main.infoDictionary
        let number = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(number)（\(build)）"
    }()

    private var journal: StudyJournal { StudyJournal.decode(journalData) }

    private func updatePlan(_ change: (inout StudyJournal) -> Void) {
        var copy = journal
        change(&copy)
        journalData = copy.encoded
        let plan = copy
        Task {
            guard plan.reminderEnabled else { StudyReminder.cancel(); return }
            let allowed = await StudyReminder.schedule(hour: plan.reminderHour, minute: plan.reminderMinute)
            reminderDenied = !allowed
            if !allowed {
                var off = StudyJournal.decode(journalData)
                off.reminderEnabled = false
                journalData = off.encoded
            }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.date(from: DateComponents(hour: journal.reminderHour, minute: journal.reminderMinute)) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            updatePlan { $0.reminderHour = parts.hour ?? 20; $0.reminderMinute = parts.minute ?? 0 }
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("每天学习", selection: Binding { journal.dailyMinutes } set: { minutes in updatePlan { $0.dailyMinutes = minutes } }) {
                    ForEach(StudyJournal.minuteChoices, id: \.self) { Text("\($0) 分钟").tag($0) }
                }.accessibilityIdentifier("settings.dailyMinutes")
                Toggle("每天提醒我", isOn: Binding { journal.reminderEnabled } set: { on in updatePlan { $0.reminderEnabled = on } })
                    .accessibilityIdentifier("settings.reminder")
                if journal.reminderEnabled {
                    DatePicker("提醒时间", selection: reminderTime, displayedComponents: .hourAndMinute)
                }
                if reminderDenied {
                    Text("系统没有允许通知。请到「设置 › 通知」里为词根地图打开。").font(.footnote).foregroundStyle(MapStyle.secondary)
                }
            } header: { Text("学习计划") } footer: {
                Text("时长决定每天开口说的词数：30 分钟 4 个，45 分钟 6 个，60 分钟 10 个。")
            }
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(voice.label).font(.system(.title3, design: .serif, weight: .semibold))
                            .accessibilityIdentifier("settings.voice")
                        Text("用于单词、词根、例句和听音卡").font(.footnote).foregroundStyle(MapStyle.secondary)
                    }
                } icon: {
                    Image(systemName: "waveform").foregroundStyle(MapStyle.accent)
                }.padding(.vertical, 5)
                if speaker.voices.count > 1 {
                    Picker("选择声音", selection: $voice) {
                        ForEach(speaker.voices) { Text($0.label).tag($0) }
                    }.accessibilityIdentifier("settings.voice.choice")
                }
                NavigationLink("录音说明") { WordAudioSources() }
                Picker("朗读语速", selection: $pace) {
                    ForEach(SpeechPace.allCases) { Text($0.label).tag($0) }
                }.accessibilityIdentifier("settings.pace")
                SpeechButton(id: SpeechPlayer.auditionID, text: EnglishVoice.sample,
                             label: "试听声音", identifier: SpeechPlayer.auditionID)
            } header: { Text("英语发音") } footer: {
                if voice != .standard {
                    Text("这个声音的整句由手机现场合成，不联网。一句话第一次听可能要等一两秒，合成过的会存着，再听不用等。")
                        .accessibilityIdentifier("settings.voice.madeNote")
                }
            }
            Section {
                Picker("逐段看意思", selection: $phraseMeanings) {
                    ForEach(PhraseMeanings.allCases) { Text($0.label).tag($0) }
                }.accessibilityIdentifier("settings.phraseMeanings")
            } header: { Text("例句") } footer: {
                Text("例句下面按短语列出的中文意思。直接显示时，打开单词就能看到。")
            }
            Section("学习记录") {
                Button("导出备份") { export() }
                Button("从备份恢复") { importing = true }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Section { Button("删除本机学习记录", role: .destructive) { confirmingDelete = true } }
            Section {
                LabeledContent("版本", value: Self.version).accessibilityIdentifier("settings.version")
            } footer: {
                Text("括号里是构建号，和「iPhone 应用更新」里的一致。")
            }
        }
        .scrollContentBackground(.hidden)
        .background(MapStyle.page)
        .navigationTitle("设置")
        .onChange(of: pace) { speaker.stop(id: SpeechPlayer.auditionID) }
        .onChange(of: voice) { speaker.stop(id: SpeechPlayer.auditionID) }
        // A choice kept from a library that had more voices falls back to the one every library has.
        .onAppear { if !speaker.voices.contains(voice) { voice = .standard } }
        .onDisappear { speaker.stop(id: SpeechPlayer.auditionID) }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "WordRoot-Backup") { result in
            message = switch result {
            case .success: "已保存备份。"
            case .failure: "备份未能保存。"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let snapshot = try BackupService.validate(data)
                pendingRestore = data
                let lessonCount = snapshot.courseDays?.count ?? 0
                restoreDetails = "\(snapshot.exportedAt.formatted()) 的备份含 \(lessonCount) 天课程进度、\(snapshot.attempts.count) 条作答和 \(snapshot.reviewCards.count) 张卡片。恢复会替换本机记录。"
                if snapshot.spokenPractice == nil {
                    restoreDetails += "这份旧备份没有表达练习。恢复后，本机现有的表达回答和草稿也会清除。"
                }
                confirmingRestore = true
            } catch {
                message = "无法读取这份备份。当前记录已保留。"
            }
        }
        .alert("恢复备份", isPresented: $confirmingRestore) {
            Button("恢复", role: .destructive) { restore() }
            Button("取消", role: .cancel) { pendingRestore = nil }
        } message: { Text(restoreDetails) }
        .alert("删除本机学习记录？", isPresented: $confirmingDelete) {
            Button("删除", role: .destructive) { deleteHistory() }
            Button("先导出备份") { export() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("清除课程和地图进度、作答、练习草稿和复习卡片。再次打开课程会从第 1 天开始。课程权益和朗读设置会保留。")
        }
    }

    private func export() {
        do {
            document = SnapshotDocument(data: try BackupService.export(from: context, defaults: studyDefaults))
            exporting = true
        } catch {
            message = "无法生成备份。"
        }
    }

    private func restore() {
        guard let pendingRestore else { return }
        defer { self.pendingRestore = nil }
        do {
            let before = try BackupService.export(from: context, defaults: studyDefaults)
            let directory = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
            )
            try before.write(to: directory.appendingPathComponent("WordRoot-BeforeRestore.json"), options: .atomic)
            try BackupService.restore(pendingRestore, into: context, defaults: studyDefaults)
            clearPreviousNavigation()
            message = "已恢复学习记录。"
        } catch {
            message = "恢复未完成。请检查备份版本与内容。"
        }
    }

    // Map bookmarks describe the outgoing progress and are not part of a learning backup.
    private func clearPreviousNavigation() {
        studyDefaults.removeObject(forKey: FamilyMapView.currentFamilyKey)
        studyDefaults.removeObject(forKey: FamilyMapView.lastReadWordKey)
        onLearningDataChanged()
    }

    private func deleteHistory() {
        do {
            try BackupService.clearLearningRows(in: context)
            try context.save()
            BackupService.replaceFamilyCursors(with: [:], defaults: studyDefaults)
            BackupService.replacePractice(with: [:], defaults: studyDefaults)
            StudyReminder.cancel()
            clearPreviousNavigation()
            message = "学习进度已重置，可以从第 1 天开始。"
        } catch {
            context.rollback()
            message = "未能删除学习记录。"
        }
    }
}
