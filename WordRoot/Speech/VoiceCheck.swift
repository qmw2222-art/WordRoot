#if DEBUG
import SwiftUI

/// Plays every voice on a phone that has no room for the UI test runner. Started with WORDROOT_TEST_VOICES=1 in a
/// test run, which plays at volume 0, it notes how long a word and a sentence kept the learner waiting.
@MainActor
enum VoiceCheck {
    private static let word = (text: "independent", pronunciation: "ˌɪndɪˈpɛndənt")
    private static let cold = "After careful consideration, we decided to sell the house."
    private static let prepared = "A broken cable interrupted the transmission of the signal."
    private static let dialogue = [
        "A big coffee brand. Management says it's very important.",
        "After a short examination, the doctor said I was fine.",
        "A famous American poet. Listen to this poem about the moon."
    ]

    static func run(with defaults: UserDefaults) async {
        guard ProcessInfo.processInfo.environment["WORDROOT_TEST_VOICES"] == "1", LessonPlaybackTrace.isEnabled else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        LessonPlaybackTrace.note("check opened \(sinceLaunch()) ms")
        let speaker = SpeechPlayer(defaults: defaults)
        for voice in speaker.voices {
            defaults.set(voice.rawValue, forKey: EnglishVoice.storageKey)
            await time(voice.rawValue + " word", speaker) { speaker.toggle(id: $0, text: word.text, pronunciation: word.pronunciation) }
            await time(voice.rawValue + " cold", speaker) { speaker.toggle(id: $0, text: cold) }
            await speaker.prepare([prepared])
            await time(voice.rawValue + " prepared", speaker) { speaker.toggle(id: $0, text: prepared) }
        }
        await time("dialogue", speaker) { speaker.toggle(id: $0, dialogue: dialogue) }
        LessonPlaybackTrace.note("check done")
    }

    private static func time(_ name: String, _ speaker: SpeechPlayer, play: (String) -> Bool) async {
        let id = "check." + name, tapped = ContinuousClock.now
        guard play(id) else { return LessonPlaybackTrace.note("check \(name) could not start") }
        while speaker.activeID == id, speaker.speakingID != id { try? await Task.sleep(for: .milliseconds(5)) }
        let waited = (ContinuousClock.now - tapped) / .milliseconds(1)
        while speaker.activeID == id { try? await Task.sleep(for: .milliseconds(50)) }
        let ended = speaker.lastCompletedID == id ? "finished" : "broke off"
        LessonPlaybackTrace.note("check \(name) waited \(Int(waited)) ms, \(ended), \(footprint()) MB, heat \(ProcessInfo.processInfo.thermalState.rawValue)")
    }

    private static func sinceLaunch() -> Int {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, UInt32(name.count), &info, &size, nil, 0) == 0 else { return -1 }
        let started = info.kp_proc.p_starttime
        return Int((Date.now.timeIntervalSince1970 - Double(started.tv_sec)) * 1000) - Int(started.tv_usec) / 1000
    }

    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Int(info.phys_footprint / 1_000_000) : -1
    }
}
#endif
