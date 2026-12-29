// TEMPORARY: prints the text in a picture with its centre, as fractions from the top left.
import Foundation
import Vision
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let r = VNRecognizeTextRequest(); r.recognitionLevel = .accurate; r.recognitionLanguages = ["zh-Hans", "en-US"]
r.usesCPUOnly = true
try VNImageRequestHandler(url: url).perform([r])
for o in r.results ?? [] { let b = o.boundingBox; print(String(format: "%.4f %.4f %@", b.midX, 1 - b.midY, o.topCandidates(1)[0].string)) }
