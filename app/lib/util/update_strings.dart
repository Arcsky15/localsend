import 'package:localsend_app/gen/strings.g.dart';

class UpdateStrings {
  final String sectionTitle;
  final String autoCheckLabel;
  final String autoCheckDescription;
  final String checkNowLabel;
  final String checkNowButton;
  final String checkingButton;
  final String viewUpdateButton;
  final String sourceRepoLabel;
  final String sourceRepoDescription;
  final String sourceRepoInvalid;
  final String resetSourceTooltip;
  final String upToDateMessage;
  final String Function(String version) updateAvailableMessage;
  final String checkFailedTitle;
  final String dialogTitle;
  final String noReleaseNotes;
  final String portableNotice;
  final String installerNotice;
  final String downloadingLabel;
  final String installingLabel;
  final String updateNowButton;
  final String openReleasePageButton;
  final String skipVersionButton;
  final String laterButton;
  final String cancelButton;
  final String retryButton;
  final String noWindowsAssetNotice;

  const UpdateStrings({
    required this.sectionTitle,
    required this.autoCheckLabel,
    required this.autoCheckDescription,
    required this.checkNowLabel,
    required this.checkNowButton,
    required this.checkingButton,
    required this.viewUpdateButton,
    required this.sourceRepoLabel,
    required this.sourceRepoDescription,
    required this.sourceRepoInvalid,
    required this.resetSourceTooltip,
    required this.upToDateMessage,
    required this.updateAvailableMessage,
    required this.checkFailedTitle,
    required this.dialogTitle,
    required this.noReleaseNotes,
    required this.portableNotice,
    required this.installerNotice,
    required this.downloadingLabel,
    required this.installingLabel,
    required this.updateNowButton,
    required this.openReleasePageButton,
    required this.skipVersionButton,
    required this.laterButton,
    required this.cancelButton,
    required this.retryButton,
    required this.noWindowsAssetNotice,
  });
}

UpdateStrings get updateStrings {
  return switch (LocaleSettings.currentLocale) {
    AppLocale.id => _idStrings,
    _ => _enStrings,
  };
}

final _enStrings = UpdateStrings(
  sectionTitle: 'Updates',
  autoCheckLabel: 'Check for updates automatically',
  autoCheckDescription: 'Check GitHub Releases when LocalSend starts',
  checkNowLabel: 'Application updates',
  checkNowButton: 'Check now',
  checkingButton: 'Checking...',
  viewUpdateButton: 'Update',
  sourceRepoLabel: 'Update source (GitHub)',
  sourceRepoDescription: 'Format: owner/repo or GitHub URL',
  sourceRepoInvalid: 'Invalid GitHub repository format (expected owner/repo).',
  resetSourceTooltip: 'Reset to default repository',
  upToDateMessage: 'You are using the latest version.',
  updateAvailableMessage: (version) => 'Version $version is available.',
  checkFailedTitle: 'Update check failed',
  dialogTitle: 'Update Available',
  noReleaseNotes: 'No release notes were provided for this version.',
  portableNotice: 'Portable mode detected: app files will be updated while keeping your settings.json.',
  installerNotice: 'LocalSend will close briefly to install the update and reopen automatically.',
  downloadingLabel: 'Downloading update...',
  installingLabel: 'Launching installer...',
  updateNowButton: 'Update Now',
  openReleasePageButton: 'Open Release Page',
  skipVersionButton: 'Skip Version',
  laterButton: 'Later',
  cancelButton: 'Cancel',
  retryButton: 'Retry',
  noWindowsAssetNotice: 'No compatible Windows installer asset was found in this release. You can download it manually from GitHub.',
);

final _idStrings = UpdateStrings(
  sectionTitle: 'Pembaruan',
  autoCheckLabel: 'Periksa pembaruan otomatis',
  autoCheckDescription: 'Periksa rilis GitHub saat LocalSend dibuka',
  checkNowLabel: 'Pembaruan aplikasi',
  checkNowButton: 'Periksa',
  checkingButton: 'Memeriksa...',
  viewUpdateButton: 'Perbarui',
  sourceRepoLabel: 'Sumber pembaruan (GitHub)',
  sourceRepoDescription: 'Format: owner/repo atau URL GitHub',
  sourceRepoInvalid: 'Format repositori GitHub tidak valid (gunakan owner/repo).',
  resetSourceTooltip: 'Kembalikan ke repositori bawaan',
  upToDateMessage: 'Anda sudah menggunakan versi terbaru.',
  updateAvailableMessage: (version) => 'Versi $version tersedia.',
  checkFailedTitle: 'Gagal memeriksa pembaruan',
  dialogTitle: 'Pembaruan Tersedia',
  noReleaseNotes: 'Tidak ada catatan rilis untuk versi ini.',
  portableNotice: 'Mode portabel terdeteksi: file aplikasi akan diperbarui tanpa menghapus settings.json Anda.',
  installerNotice: 'LocalSend akan menutup sebentar untuk memasang pembaruan lalu terbuka kembali otomatis.',
  downloadingLabel: 'Mengunduh pembaruan...',
  installingLabel: 'Menjalankan installer...',
  updateNowButton: 'Perbarui Sekarang',
  openReleasePageButton: 'Buka Halaman Rilis',
  skipVersionButton: 'Lewati Versi',
  laterButton: 'Nanti',
  cancelButton: 'Batal',
  retryButton: 'Coba Lagi',
  noWindowsAssetNotice: 'Asset installer Windows yang cocok tidak ditemukan di rilis ini. Anda bisa mengunduhnya manual dari GitHub.',
);
