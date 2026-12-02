enum ContainerFormat { mkv, mp4 }

enum VideoCodecType { h264, hevc }

enum AudioCodecType { aac, mp3 }

enum RateControlMode { crf, cqp, cbr, vbr }

enum CaptureSourceType { fullScreen, customArea, activeWindow, cameraPiP }

enum RecordingState { idle, recording, paused, finalizing }

enum PresetSpeed { ultrafast, superfast, veryfast, faster, fast, medium, slow }

enum HwAccelType { auto, nvenc, qsv, amf, vaapi, mediaCodec, softwareCpu }

enum PipPosition { bottomRight, bottomLeft, topRight, topLeft }

enum PipSize { small, medium, large }

enum AudioTrackMode { mixToSingleTrack, separateTracks }

enum NoiseSuppressionEngine { rnNoise, speexFft }

enum VocalProfile {
  natural,
  broadcastWarmth,
  crystalClear,
  podcastStudio,
  ktvAirExciter,
  gamingRadio,
}

enum AutoTuneScale { chromatic, major, minor }

enum MusicalKey { c, db, d, eb, e, f, gb, g, ab, a, bb, b }

enum AudioMonitorMode { micOnly, masterMix }

enum DownscaleFilter { disable, bicubic, lanczos, bilinear }

enum BaseResolutionPreset {
  nativeDisplay,
  res1080p,
  res1440p,
  res4k,
  res900p,
  res768p,
  res720p,
  custom,
}

enum OutputResolutionPreset {
  sameAsBase,
  res1080p,
  res720p,
  res1440p,
  res4k,
  res900p,
  res540p,
  res480p,
  custom,
}

enum ScreenCaptureMethod { dxgiDesktopDuplication, gdiClassic }

enum SoundFxType {
  applause,
  victoryHorn,
  score100,
  laughMeme,
  airhorn,
  walkieBeep,
}

enum AudioDeviceFlow { render, capture }
