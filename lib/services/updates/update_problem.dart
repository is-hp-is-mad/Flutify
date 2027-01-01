/// Why an update could not be installed, in a form the interface can explain.
enum UpdateProblem {
  // The signing files for HarmonyOS.
  signingMissing,
  signingIncomplete,
  keyStoreUnreadable,
  passwordWrong,
  keyPasswordWrong,
  certificateUnreadable,
  profileUnreadable,
  keyMismatch,
  profileMismatch,
  bundleMismatch,
  signingExpired,
  signingNotYetValid,

  // The connection to the HarmonyOS device the app runs on.
  debuggingOff,
  trustDenied,
  trustTimeout,
  deviceForbids,
  connectionLost,

  // What HarmonyOS said to the package.
  deviceNotInProfile,
  signatureDiffers,
  olderVersion,
  developerModeOff,
  systemTooOld,
  systemRefused,

  // Anywhere.
  noSpace,
  packageDamaged,
  folderNotWritable,
  runningFromDownload,
  permissionCancelled,
  helperFailed,
  noSigningApp,
}

class UpdateInstallException implements Exception {
  final UpdateProblem problem;

  /// The system's own words, for the log and for problems without a better
  /// explanation.
  final String detail;
  const UpdateInstallException(this.problem, [this.detail = '']);

  @override
  String toString() =>
      'UpdateInstallException(${problem.name}${detail.isEmpty ? '' : ': $detail'})';
}
