import SwiftUI
import Speech
import AVFoundation

@main
struct MAPIApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}

struct Message: Identifiable { let id = UUID(); let fromUser: Bool; let text: String }

@MainActor
final class Mapi: ObservableObject {
    @Published var messages = [Message(fromUser: false, text: "Bonjour, je suis MAPI. Appuie sur le micro et dis « MAPI » suivi de ta demande.")]
    @Published var listening = false

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "fr-FR"))
    private let audio = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let synth = AVSpeechSynthesizer()
    private var transcript = ""

    private var memory: [String] {
        get { UserDefaults.standard.stringArray(forKey: "memoire") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "memoire") }
    }

    // MARK: Voix
    func say(_ text: String) {
        messages.append(Message(fromUser: false, text: text))
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        synth.speak(u)
    }

    // MARK: Cerveau (version 1)
    func send(_ raw: String) {
        let cmd = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cmd.isEmpty else { return }
        messages.append(Message(fromUser: true, text: cmd))
        let l = cmd.lowercased()

        if let r = l.range(of: "retiens que ") {
            let fact = String(cmd[r.upperBound...])
            memory.append(fact)
            say("C'est noté : \(fact).")
        } else if l.contains("oublie tout") {
            memory = []
            say("J'ai tout effacé de ma mémoire.")
        } else if l.contains("que sais-tu") || l.contains("souviens") || l.contains("qu'est-ce que tu sais") {
            say(memory.isEmpty ? "Je ne sais encore rien sur toi." : "Voici ce que je sais : " + memory.joined(separator: ". "))
        } else if l.contains("heure") {
            let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.timeStyle = .short
            say("Il est \(f.string(from: Date())).")
        } else if l.contains("bonjour") || l.contains("salut") {
            say("Bonjour ! Comment puis-je t'aider ?")
        } else {
            say("Je ne sais pas encore faire ça. Pour l'instant je peux retenir des choses, te les rappeler, les oublier et te donner l'heure.")
        }
    }

    // MARK: Écoute
    func toggle() { listening ? stop() : start() }

    private func start() {
        SFSpeechRecognizer.requestAuthorization { status in
            Task { @MainActor in
                guard status == .authorized else { self.say("J'ai besoin de l'autorisation de reconnaissance vocale dans les Réglages."); return }
                self.beginRecording()
            }
        }
    }

    private func beginRecording() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try session.setActive(true)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if recognizer?.supportsOnDeviceRecognition == true { req.requiresOnDeviceRecognition = true }
            request = req
            let input = audio.inputNode
            input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in req.append(buf) }
            audio.prepare()
            try audio.start()
            transcript = ""
            listening = true
            task = recognizer?.recognitionTask(with: req) { result, _ in
                if let t = result?.bestTranscription.formattedString {
                    Task { @MainActor in self.transcript = t }
                }
            }
        } catch {
            say("Je n'arrive pas à utiliser le micro.")
        }
    }

    private func stop() {
        audio.stop()
        audio.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        listening = false
        guard let r = transcript.range(of: "mapi", options: .caseInsensitive) else {
            if !transcript.isEmpty { say("Commence ta phrase par « MAPI » pour que je sache que tu me parles.") }
            return
        }
        let cmd = String(transcript[r.upperBound...]).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
        send(cmd)
    }
}

struct ContentView: View {
    @StateObject private var mapi = Mapi()
    @State private var text = ""

    var body: some View {
        VStack(spacing: 12) {
            Text("MAPI").font(.largeTitle.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(mapi.messages) { m in
                        Text(m.text)
                            .padding(10)
                            .background(m.fromUser ? Color.blue.opacity(0.2) : Color.gray.opacity(0.15))
                            .cornerRadius(12)
                            .frame(maxWidth: .infinity, alignment: m.fromUser ? .trailing : .leading)
                    }
                }
            }
            HStack {
                TextField("Écris à MAPI…", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { mapi.send(text); text = "" }
                Button { mapi.toggle() } label: {
                    Image(systemName: mapi.listening ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(mapi.listening ? .red : .blue)
                }
            }
        }
        .padding()
    }
}
