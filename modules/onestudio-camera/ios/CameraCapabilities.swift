import AVFoundation

/// How a session's takes are captured. Chosen once per recording session and never
/// changed mid-session, so every take joins into the same geometry.
enum CaptureStrategy: String {
  /// 9:16 vertical video.
  case portrait
  /// 16:9 landscape while the phone is upright, using the front camera's square sensor
  /// (iOS 26 dynamic aspect ratio: iPhone 17 series, iPhone Air). Full quality.
  case nativeLandscape = "native-landscape"
  /// 16:9 landscape cut out of a vertical recording. Lower resolution.
  case crop
}

enum CameraCapabilities {
  /// Device types worth checking, in order of preference.
  static let deviceTypes: [AVCaptureDevice.DeviceType] = [
    .builtInUltraWideCamera,
    .builtInWideAngleCamera,
    .builtInTrueDepthCamera
  ]

  static func devices(position: AVCaptureDevice.Position) -> [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: deviceTypes,
      mediaType: .video,
      position: position
    ).devices
  }

  /// The camera used for portrait and crop recording.
  static func standardDevice(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
    AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
      ?? devices(position: position).first
  }

  /// A camera + format that can produce landscape frames while the phone is upright.
  static func nativeLandscapeCandidate(position: AVCaptureDevice.Position) -> (AVCaptureDevice, AVCaptureDevice.Format)? {
    guard #available(iOS 26.0, *) else { return nil }
    for device in devices(position: position) {
      // Largest landscape-capable format that is still video-sized (≤ 4K area), so files stay
      // manageable. Plain loops with typed values: chained closures with arithmetic on tuple
      // members are slow for the Swift type checker.
      let maxArea: Int = 4096 * 4096
      var best: AVCaptureDevice.Format?
      var bestArea: Int = 0
      for format in device.formats {
        guard supportsLandscape(format) else { continue }
        let area: Int = pixelArea(format)
        if area <= maxArea && area > bestArea {
          best = format
          bestArea = area
        }
      }
      if let best {
        return (device, best)
      }
    }
    return nil
  }

  @available(iOS 26.0, *)
  private static func supportsLandscape(_ format: AVCaptureDevice.Format) -> Bool {
    // 30 fps must be inside a supported range, or setting the frame duration raises an exception.
    var supports30fps = false
    for range in format.videoSupportedFrameRateRanges {
      let minRate: Double = range.minFrameRate
      let maxRate: Double = range.maxFrameRate
      if minRate <= 30.0 && maxRate >= 30.0 {
        supports30fps = true
      }
    }
    guard supports30fps else { return false }
    let ratios = format.supportedDynamicAspectRatios
    if ratios.contains(.ratio9x16) { return true }
    return ratios.contains(.ratio16x9)
  }

  private static func pixelArea(_ format: AVCaptureDevice.Format) -> Int {
    let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
    let width: Int = Int(dims.width)
    let height: Int = Int(dims.height)
    return width * height
  }

  /// Best preset for recording vertical video that will be cropped to 16:9.
  static func cropPreset(for device: AVCaptureDevice) -> AVCaptureSession.Preset {
    device.supportsSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
  }

  /// Portrait frame size (width x height, after rotation) that crop mode records at.
  static func cropSourceSize(position: AVCaptureDevice.Position) -> [String: Int]? {
    guard let device = standardDevice(position: position) else { return nil }
    let is4K = cropPreset(for: device) == .hd4K3840x2160
    return is4K ? ["width": 2160, "height": 3840] : ["width": 1080, "height": 1920]
  }

  static func describe() -> [String: Any] {
    var result: [String: Any] = [
      "nativeLandscapeFront": nativeLandscapeCandidate(position: .front) != nil,
      "nativeLandscapeBack": nativeLandscapeCandidate(position: .back) != nil,
      "hasFrontCamera": standardDevice(position: .front) != nil,
      "hasBackCamera": standardDevice(position: .back) != nil
    ]
    if let front = cropSourceSize(position: .front) {
      result["cropSourceFront"] = front
    }
    if let back = cropSourceSize(position: .back) {
      result["cropSourceBack"] = back
    }
    return result
  }
}
