// Conditional export: picks native IO implementation on native platforms
// (runtime-gated to Android via PlatformSupport.supportsScan) and stub elsewhere.

export 'scanner_stub.dart'
    if (dart.library.io) 'scanner_android.dart';