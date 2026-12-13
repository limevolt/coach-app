// CaptureMouvement.swift — tire le squelette 3D d'une vidéo d'exercice (issue #217).
// Lancé sur le Mac par « capture/Capturer un mouvement.command » ; jamais compilé dans l'app.
//
// Entrée : une vidéo (.mov, .mp4) où une seule personne fait l'exercice, corps entier dans l'image,
//          de profil, bonne lumière, 2–3 répétitions.
// Sortie : un fichier JSON avec, pour ~15 images par seconde, la position 3D (en mètres, par rapport
//          au bassin) de 17 articulations. Ni image ni visage : seulement le mouvement.
// Moteur : Vision d'Apple (`VNDetectHumanBodyPose3DRequest`, macOS 14 et plus), tout sur le Mac.
// La vidéo n'est ni copiée ni envoyée nulle part.

import Foundation
import AVFoundation
import Vision
import simd

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("Usage : xcrun swift CaptureMouvement.swift <vidéo> <sortie.json>")
    exit(1)
}
let videoURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments[2])
let imagesParSeconde = 15.0

/// Noms des articulations dans le fichier, dans le même ordre que `articulations` ci-dessous.
let noms = ["bassin", "dos", "epaules", "cou", "tete",
            "epauleG", "coudeG", "poignetG", "epauleD", "coudeD", "poignetD",
            "hancheG", "genouG", "chevilleG", "hancheD", "genouD", "chevilleD"]

/// Orientation de l'image d'après la rotation enregistrée par l'iPhone (vidéo filmée en portrait…).
func orientation(of track: AVAssetTrack) -> CGImagePropertyOrientation {
    let t = track.preferredTransform
    let angle = atan2(Double(t.b), Double(t.a)) * 180 / .pi
    switch Int(angle.rounded()) {
    case 90: return .right
    case -90: return .left
    case 180, -180: return .down
    default: return .up
    }
}

/// Lissage léger (moyenne sur 3 images) pour enlever les tremblements.
func lisse(_ images: [[[Float]]?]) -> [[[Float]]?] {
    images.indices.map { i in
        guard let centre = images[i] else { return nil }
        let voisins = [i - 1, i, i + 1].compactMap { j in images.indices.contains(j) ? images[j] : nil }
        return centre.indices.map { k in
            let valides = voisins.map { $0[k] }.filter { $0.count == 3 }
            guard !valides.isEmpty else { return centre[k] }
            return (0..<3).map { c in valides.map { $0[c] }.reduce(0, +) / Float(valides.count) }
        }
    }
}

struct Mouvement: Codable {
    var version = 1
    var imagesParSeconde: Double
    var tailleCorps: Float
    var articulations: [String]
    /// Une entrée par image : 17 points [x, y, z] en mètres (vide si l'articulation n'est pas vue),
    /// ou null si personne n'est détecté sur cette image.
    var images: [[[Float]]?]
}

@available(macOS 14.0, *)
func analyser() {
    /// Articulations gardées, dans cet ordre dans le fichier.
    let articulations: [VNHumanBodyPose3DObservation.JointName] = [
        .root, .spine, .centerShoulder, .centerHead, .topHead,
        .leftShoulder, .leftElbow, .leftWrist, .rightShoulder, .rightElbow, .rightWrist,
        .leftHip, .leftKnee, .leftAnkle, .rightHip, .rightKnee, .rightAnkle
    ]

    let asset = AVURLAsset(url: videoURL)
    guard let track = asset.tracks(withMediaType: .video).first else {
        print("❌ Pas de piste vidéo dans \(videoURL.lastPathComponent).")
        exit(1)
    }
    let sens = orientation(of: track)

    let reader: AVAssetReader
    do { reader = try AVAssetReader(asset: asset) } catch {
        print("❌ Vidéo illisible : \(error.localizedDescription)")
        exit(1)
    }
    let sortieVideo = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    sortieVideo.alwaysCopiesSampleData = false
    reader.add(sortieVideo)
    reader.startReading()

    var images: [[[Float]]?] = []
    var tailles: [Float] = []
    var dernier = -1.0
    var trouvees = 0
    print("▶︎ Analyse de \(videoURL.lastPathComponent)…")

    while let echantillon = sortieVideo.copyNextSampleBuffer() {
        let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(echantillon))
        if dernier >= 0, t - dernier < 1 / imagesParSeconde - 0.001 { continue }
        guard let pixels = CMSampleBufferGetImageBuffer(echantillon) else { continue }
        dernier = t

        let requete = VNDetectHumanBodyPose3DRequest()
        let analyse = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: sens, options: [:])
        do { try analyse.perform([requete]) } catch {
            images.append(nil)
            continue
        }
        guard let corps = requete.results?.first else {
            images.append(nil)
            continue
        }
        var points: [[Float]] = []
        for nom in articulations {
            if let point = try? corps.recognizedPoint(nom) {
                let p = point.position.columns.3
                points.append([p.x, p.y, p.z])
            } else {
                points.append([])
            }
        }
        images.append(points)
        tailles.append(corps.bodyHeight)
        trouvees += 1
        if trouvees % 15 == 0 { print("  \(trouvees) images analysées…") }
    }

    guard reader.status == .completed || reader.status == .reading else {
        print("❌ Lecture interrompue : \(reader.error?.localizedDescription ?? "erreur inconnue").")
        exit(1)
    }
    guard trouvees > 0 else {
        print("❌ Personne n'a été détecté. Corps entier dans l'image, bonne lumière, une seule personne.")
        exit(1)
    }

    let taille = tailles.sorted()[tailles.count / 2]
    let mouvement = Mouvement(imagesParSeconde: imagesParSeconde, tailleCorps: taille,
                              articulations: noms, images: lisse(images))
    let encodeur = JSONEncoder()
    do {
        try encodeur.encode(mouvement).write(to: outputURL)
    } catch {
        print("❌ Impossible d'écrire \(outputURL.path) : \(error.localizedDescription)")
        exit(1)
    }
    print("✅ \(trouvees) images sur \(images.count) avec un corps détecté → \(outputURL.lastPathComponent)")
}

if #available(macOS 14.0, *) {
    analyser()
} else {
    print("❌ Il faut macOS 14 (Sonoma) ou plus récent.")
    exit(1)
}
