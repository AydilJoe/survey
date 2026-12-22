import AVFoundation
let data = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let p = try! AVAudioPlayer(data: data)
print("duration", p.duration, "channels", p.numberOfChannels, "rate", p.format.sampleRate, "prepared", p.prepareToPlay())
precondition(p.duration > 4.2 && p.duration < 4.7 && p.numberOfChannels == 2)
