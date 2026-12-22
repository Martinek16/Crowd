// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class AppLocalizationsId extends AppLocalizations {
  AppLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get homeStartTitle => 'Mulai pertunjukan';

  @override
  String get homeStartSubtitle => 'Ubah musik jadi warna';

  @override
  String get betaSkip => 'Nanti saja';

  @override
  String get actionCancel => 'Batal';

  @override
  String get actionApply => 'Terapkan';

  @override
  String get actionDone => 'Selesai';

  @override
  String get actionExit => 'Keluar';

  @override
  String get actionGotIt => 'Mengerti';

  @override
  String get actionStartShow => 'Mulai Pertunjukan Cahaya';

  @override
  String get actionReconnect => 'Sambungkan Ulang';

  @override
  String get actionConnect => 'Sambungkan';

  @override
  String get actionGoBack => 'Kembali';

  @override
  String get actionDismiss => 'Tutup';

  @override
  String get micAccessNeeded => 'Perlu akses mikrofon';

  @override
  String get micAllow => 'Izinkan mikrofon';

  @override
  String get startupUpdateTitle => 'Pembaruan diperlukan';

  @override
  String get startupUpdateBody =>
      'Harap perbarui Crowd ke versi terbaru untuk melanjutkan.';

  @override
  String get introMicNote =>
      'Crowd memakai mikrofon hanya untuk mendengar ketukan. Suara tidak pernah direkam atau dikirim.';

  @override
  String get introFlashNotice =>
      'Lampu berkedip terang — berhati-hatilah jika kamu sensitif terhadap cahaya.';

  @override
  String get privacyResetTitle => 'Atur ulang pembelajaran audio?';

  @override
  String get privacyResetDone =>
      'Pembelajaran audio diatur ulang ke pengaturan default.';

  @override
  String get audioLearningTitle => 'Disesuaikan ke ponsel ini';

  @override
  String get audioLearningResetWarn =>
      'Ini menghapus permanen penyetelan yang dipelajari di ponsel ini. Beberapa pertunjukan berikutnya akan belajar ulang dari awal.';

  @override
  String get audioLearningResetCta => 'Reset data audio';

  @override
  String get audioLearningResetConfirm => 'Ya, setel ulang penyetelan';

  @override
  String get audioLearningCancel => 'Batal';

  @override
  String get latencyCalTitle => 'Jeda speaker';

  @override
  String get latencyCalCta => 'Ukur';

  @override
  String get latencyCalRunning => 'Mendengarkan… tetap tenang beberapa detik.';

  @override
  String get latencyCalNoisy => 'Terlalu banyak bising latar — tidak disimpan.';

  @override
  String get latencyCalFailed => 'Pengukuran gagal — coba lagi.';

  @override
  String get settingsSetup => 'Pertunjukanmu';

  @override
  String get settingsColorPalette => 'Palet warna';

  @override
  String get settingsFlashNote => 'Pakai senter, tanpa warna';

  @override
  String get settingsEffectStyle => 'Gaya efek';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Undang tamu';

  @override
  String get settingsGroupMode => 'Tamu';

  @override
  String groupPhonesJoined(int count) {
    return '$count bergabung';
  }

  @override
  String get paletteCustom => 'Kustom';

  @override
  String get settingsEditShow => 'Edit pertunjukan';

  @override
  String get settingsShowIcon => 'Ikon';

  @override
  String get settingsShowIconHint => 'Ketuk ikon untuk mengganti';

  @override
  String get settingsCustomColors => 'Palet kustom';

  @override
  String get settingsColor1 => 'Warna 1';

  @override
  String get settingsColor2 => 'Warna 2';

  @override
  String get settingsSwapColors => 'Tukar warna';

  @override
  String get settingsLightness => 'Kecerahan';

  @override
  String get settingsAutoContrast => 'Kontras otomatis';

  @override
  String get settingsCvdWarning => 'Kontras rendah untuk buta warna';

  @override
  String get settingsCvdFix => 'Sesuaikan';

  @override
  String get effectBasic => 'Dasar';

  @override
  String get effectPulse => 'Denyut';

  @override
  String get effectFlow => 'Aliran';

  @override
  String get effectFlash => 'Kilat';

  @override
  String get netConnectingBest => 'Menyambung ke jaringan terbaik…';

  @override
  String get groupPrivateDescOn => 'Bergabung hanya melalui kode QR';

  @override
  String get groupEventName => 'Nama show';

  @override
  String get groupInvite => 'Undang';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Bergabung ke \"$ssid\" — ketuk Gabung pada permintaan sistem';
  }

  @override
  String get qrScanTitle => 'Pindai Kode QR';

  @override
  String get qrScanHint => 'Arahkan ke kode QR grup';

  @override
  String get invalidQrTitle => 'Kode QR tidak valid';

  @override
  String get invalidQrBody =>
      'Kode ini tidak termasuk dalam acara Crowd.\nPindai kode QR yang disediakan di acara.';

  @override
  String get eventNoNetworkBody =>
      'Tanpa jaringan — sambungkan ke Wi-Fi yang sama dengan host, atau jaga ponsel tetap berdekatan untuk mode offline';

  @override
  String get eventErrNotFound => 'Grup tidak ditemukan — pindai QR lagi';

  @override
  String get eventErrFull => 'Grup ini penuh';

  @override
  String get eventErrLateJoin =>
      'Pertunjukan sudah dimulai — bergabung terlambat dinonaktifkan';

  @override
  String get eventErrQrOnly => 'Kode QR diperlukan — pindai kode di lokasi';

  @override
  String get eventErrRejected =>
      'Tidak dapat bergabung — ketuk Sambungkan untuk mencoba lagi';

  @override
  String get eventHostNotRespondingNearby =>
      'Host tidak merespons — dekatkan ke perangkat host';

  @override
  String get eventHostNotRespondingWifi =>
      'Host tidak merespons — pastikan kedua ponsel berada di Wi-Fi yang sama, atau jaga tetap berdekatan untuk mode offline';

  @override
  String get eventFlashWarning =>
      'Pertunjukan ini mungkin berisi lampu berkedip. Tidak cocok untuk epilepsi fotosensitif.';

  @override
  String get visSessionAutoClose =>
      'Sesi akan ditutup otomatis dalam 5 menit (batas 4 jam).';

  @override
  String get visHostNotFound => 'Host tidak ditemukan';

  @override
  String get visHostDisconnected => 'Host terputus';

  @override
  String get visTapToExit => 'Ketuk 3× untuk keluar';

  @override
  String get visExitAgain => 'Ketuk lagi untuk keluar';

  @override
  String get visExitWait => 'Atau tunggu untuk tetap di sini';

  @override
  String get visHoldToExit => 'Tahan untuk keluar';

  @override
  String get visPaused => 'Dijeda';

  @override
  String get visUntilShowStarts => 'hingga pertunjukan dimulai';

  @override
  String get visHostAdjusting => 'Host sedang menyesuaikan pengaturan';

  @override
  String get visShowEnded => 'Pertunjukan berakhir';

  @override
  String get visStartingSoon => 'Segera dimulai';

  @override
  String get visHostMayHaveLeft => 'Host mungkin telah meninggalkan sesi.';

  @override
  String get visHostOffline => 'Host sedang offline atau di luar jangkauan.';

  @override
  String get visNoAudio => 'Tidak ada suara terdeteksi';

  @override
  String get visNoAudioBlocked => 'Mikrofon diblokir. Aktifkan di Pengaturan.';

  @override
  String get visNoAudioPermission => 'Izin mikrofon diperlukan.';

  @override
  String get visNoAudioMicBusy => 'Aplikasi lain sedang memakai mikrofon.';

  @override
  String get visNoAudioPlayMusic =>
      'Putar musik di dekat sini atau mendekatlah ke speaker.';

  @override
  String get visNoAudioTapHide => 'Ketuk untuk menyembunyikan selama show ini';

  @override
  String get visNoAudioTapRetry => 'Ketuk untuk mencoba lagi';

  @override
  String get visNoAudioTapAllow => 'Ketuk untuk mengizinkan mikrofon';

  @override
  String get visNoAudioTapSettings => 'Ketuk untuk membuka Pengaturan';

  @override
  String get betaConfirmEnableTitle => 'Bantu tingkatkan Crowd?';

  @override
  String get betaConfirmDisableTitle => 'Berhenti berbagi?';

  @override
  String get betaConfirmDisableBody =>
      'Ponselmu tidak akan mengirim apa pun lagi. Itu tidak masalah — kamu bisa mengaktifkannya lagi kapan saja.';

  @override
  String get betaConfirmEnableCta => 'Ya, bantu';

  @override
  String get betaConfirmDisableCta => 'Matikan';

  @override
  String get betaPointData => 'Data pakai menajamkan deteksi ketukan';

  @override
  String get betaPointPrivate => 'Tidak pernah audio, nama, atau lokasi';

  @override
  String get introHostTitle => 'Kamu tuan rumah';

  @override
  String get introGuestTitle => 'Kamu bergabung';

  @override
  String get introTapExit => 'Ketuk layar 3 kali untuk keluar';

  @override
  String get introTapToStart => 'Ketuk di mana saja untuk mulai';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Selengkapnya';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count setelan disesuaikan';
  }

  @override
  String get audioFactLock => 'Lampu sesuai ketukan';

  @override
  String get audioLockGood => 'Bagus';

  @override
  String get audioLockFair => 'Cukup';

  @override
  String get audioLockWeak => 'Kurang stabil';

  @override
  String get audioFactsDetail => 'Rincian pengukuran';

  @override
  String get audioDetailTones => 'Nada uji terdengar';

  @override
  String get audioDetailRoom => 'Ruangan saat mengukur';

  @override
  String get audioDetailReported => 'Ponsel melaporkan';

  @override
  String get audioDetailMeasured => 'Terukur sebenarnya';

  @override
  String get audioLockNone => 'Belum ada show';

  @override
  String get audioLockHintNone => 'Menampilkan hasil show terakhirmu.';

  @override
  String get audioLockHintWeak =>
      'Mendekatlah ke speaker atau besarkan musiknya.';

  @override
  String get audioTimingDone => 'Dikoreksi';

  @override
  String get audioTimingHintNone => 'Ketuk Ukur jika lampu terasa terlambat.';

  @override
  String get audioTimingHintDone =>
      'Lampu digeser agar tepat jatuh pada ketukan.';

  @override
  String get audioLearningHint =>
      'Crowd menyesuaikan diri sedikit setelah setiap show.';

  @override
  String get audioDetailCorrection => 'Koreksi jeda';

  @override
  String get audioDetailScore => 'Skor ketukan, show terakhir';

  @override
  String get audioDetailQuiet => 'cukup sepi';

  @override
  String get audioDetailLoud => 'terlalu bising';

  @override
  String get audioWhatMeasure =>
      '“Ukur” memainkan beberapa nada uji dan mengukur kapan mikrofon mendengarnya. Jeda itu dikurangi supaya lampu jatuh di beat.';

  @override
  String get latencyCalOk => 'Pengukuran berhasil.';

  @override
  String get latencyCalFailHeadset =>
      'Lepas headphone — perlu speaker ponsel sendiri.';

  @override
  String get latencyCalFailMusic => 'Hentikan musik di ponsel ini.';

  @override
  String get latencyCalFailVolume => 'Naikkan volume media.';

  @override
  String get latencyCalFailNoise =>
      'Di sini terlalu bising — ukur di tempat sepi.';

  @override
  String get latencyCalFailNoSignal =>
      'Mikrofon tidak mendengar speaker — dibisukan atau tertutup?';

  @override
  String get latencyCalFailMic => 'Aplikasi lain sedang memakai mikrofon.';

  @override
  String get latencyCalFailShow => 'Hentikan dulu pertunjukan cahaya.';

  @override
  String get feedbackSend => 'Kirim';

  @override
  String get feedbackHint => 'Jelaskan masalah atau idemu…';

  @override
  String get feedbackContactHint => 'Email (opsional)';

  @override
  String get homeHeadline => 'Satu irama.\nSemua cahaya.';

  @override
  String get homeNearbyFind => 'Cari show di sekitar';

  @override
  String get homeNearbyFindMeta => 'Ketuk untuk mencari';

  @override
  String get homeNearbyNone => 'Tidak ada show di sekitar';

  @override
  String get homeNearbyChoose => 'Ketuk untuk memilih';

  @override
  String get homeNearbyOffline => 'Tidak ada jaringan';

  @override
  String get homeNearbyOfflineMeta => 'Nyalakan Wi-Fi untuk menemukan show';

  @override
  String get nearbySheetTitle => 'Show di sekitar';

  @override
  String get homeTileFeedback => 'Masukan';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTileSettings => 'Pengaturan';

  @override
  String get homeTileFollow => 'Ikuti kami';

  @override
  String get settingsDeleteData => 'Hapus data saya';

  @override
  String get settingsBetaTitle => 'Bantu buat Crowd lebih baik';

  @override
  String get settingsBetaBody =>
      'Data anonim dari pertunjukanmu membantu kami memperbaiki Crowd.';

  @override
  String get settingsBetaNote =>
      'Suara tidak pernah direkam. Data disimpan dengan ID acak, bukan namamu. Kamu bisa mematikannya kapan saja.';

  @override
  String get settingsSectionShow => 'Pertunjukan cahaya';

  @override
  String get settingsSectionGeneral => 'Umum';

  @override
  String get settingsDeleteBody =>
      'Menghapus permanen log sesi dan error anonim yang terkait dengan ponsel ini serta mematikan pengiriman data.';

  @override
  String get settingsDeleteConfirmCta => 'Hapus permanen';

  @override
  String get settingsDeleteSuccess => 'Datamu telah dihapus.';

  @override
  String get settingsDeleteFailed =>
      'Tidak dapat menghapus saat ini. Periksa koneksimu dan coba lagi.';

  @override
  String get homeTileWebsite => 'Situs web';

  @override
  String get settingsLanguage => 'Bahasa';

  @override
  String get settingsTerms => 'Ketentuan penggunaan';

  @override
  String get settingsLicenses => 'Lisensi';

  @override
  String get settingsAbout => 'Tentang';

  @override
  String get aboutTagline =>
      'Menjadikan setiap ponsel bagian dari pertunjukan cahaya.';

  @override
  String get aboutPrivacy => 'Kebijakan privasi';

  @override
  String get aboutLicences => 'Lisensi sumber terbuka';

  @override
  String get aboutContact => 'Kontak';

  @override
  String get aboutEmail => 'Email';

  @override
  String get aboutEmailCopied => 'Alamat email disalin';

  @override
  String get settingsMusicBrightness => 'Kecerahan mengikuti musik';

  @override
  String get feedbackErrorNetwork =>
      'Gagal mengirim — periksa koneksi lalu coba lagi.';

  @override
  String get feedbackErrorDetail => 'Tambahkan sedikit detail lagi.';

  @override
  String get betaPointFix => 'Laporan crash mempercepat perbaikan';

  @override
  String get betaPointOff => 'Matikan kapan saja';

  @override
  String get reportIntro => 'Menemukan bug atau punya ide? Beri tahu kami.';

  @override
  String get reportSentBody => 'Masukanmu sedang dikirim. Terima kasih!';

  @override
  String get reportSentTitle => 'Terkirim';

  @override
  String get reportDone => 'Selesai';

  @override
  String get audioIntro => 'Seberapa pas lampu mengikuti musik di ponsel ini.';

  @override
  String get audioPageTitle => 'Audio ponsel';

  @override
  String get audioResetTitle => 'Reset data audio?';

  @override
  String get audioResetConfirm => 'Reset';

  @override
  String get audioShowsTitle => 'Show sejauh ini';

  @override
  String get audioShowsHint =>
      'Crowd menyesuaikan diri sedikit setelah setiap show.';

  @override
  String get audioResetBody =>
      'Menghapus yang dipelajari ponsel ini. Data yang sudah terkirim tetap ada; hapus di Pengaturan.';

  @override
  String get audioMeasureTitle => 'Ukur jeda speaker';

  @override
  String get audioMeasureBody =>
      'Memutar beberapa klik dan mengukur jeda speaker. Perlu ruangan tenang, tanpa headphone dan musik.';

  @override
  String get audioMeasureStart => 'Mulai';

  @override
  String get audioAdvPhone => 'Ponsel';

  @override
  String get audioAdvModel => 'Model';

  @override
  String get audioAdvMic => 'Mikrofon';

  @override
  String get audioAdvScreen => 'Layar';

  @override
  String get audioAdvClass => 'Performa';

  @override
  String get audioStatusNone => 'Belum';

  @override
  String get audioTimingNone => 'Belum diukur';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count perangkat',
    );
    return '$_temp0';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Setelah $count show';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Pertunjukan grup';

  @override
  String get groupPublicOnSub =>
      'Ponsel di sekitar melihatnya dan bisa bergabung';

  @override
  String get groupInvertLabel => 'Separuh terbalik';

  @override
  String get groupInvertOffSub => 'Semua ponsel menyala sama';

  @override
  String get groupInvertOnSub => 'Separuh ponsel menyala dengan warna lain';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max bergabung';
  }

  @override
  String get netConnectionTitle => 'Koneksi';

  @override
  String get netTierChecking => 'Memeriksa…';

  @override
  String get netTierExcellent => 'Sangat baik';

  @override
  String get netTierGood => 'Baik';

  @override
  String get netTierPoor => 'Lemah';

  @override
  String get netTierOffline => 'Tidak ada koneksi';

  @override
  String netTierCapacity(int max) {
    return 'Hingga $max tamu';
  }

  @override
  String netExplainExcellent(int max) {
    return 'Koneksi sangat baik: ponsel di jaringan yang sama saling menemukan, jadi hingga $max tamu bisa bergabung.';
  }

  @override
  String get netDoExcellent =>
      'Semua di jaringan yang sama dan sedekat mungkin dengan router. Makin dekat ponselnya, makin stabil.';

  @override
  String netExplainGood(int max) {
    return 'Koneksi bagus: ponsel Android di dekat terhubung langsung, tanpa jaringan. Satu ponsel hanya menahan sejumlah koneksi langsung, jadi hingga $max tamu bisa bergabung.';
  }

  @override
  String netExplainPoor(int max) {
    return 'Koneksi lemah: ponsel Android di dekat terhubung langsung, tetapi lambat, dan setiap ponsel tambahan memperlambatnya. Jadi hingga $max tamu bisa bergabung.';
  }

  @override
  String get netDoLink =>
      'Untuk lebih banyak tamu, taruh semua ponsel di jaringan yang sama. Jaga ponsel sedekat mungkin.';

  @override
  String get netExplainOfflineIos =>
      'iPhone ini sedang tidak menemukan ponsel lain, jadi belum ada yang bisa bergabung. Pertunjukan di ponsel ini tetap berjalan.';

  @override
  String get netDoOfflineIos =>
      'Taruh semua ponsel di jaringan yang sama: di rumah, di tempat acara, atau hotspot satu ponsel.';

  @override
  String get netExplainOfflineAndroid =>
      'Ponsel ini sedang tidak menemukan ponsel lain, jadi belum ada yang bisa bergabung. Pertunjukan di ponsel ini tetap berjalan.';

  @override
  String get netDoOfflineAndroid =>
      'Jika kamu melihat tombol Aktifkan, ketuk dan geser sakelarnya; kamu tidak perlu terhubung ke apa pun. Jika tidak, taruh semua ponsel di jaringan yang sama.';

  @override
  String get netImproveTitle => 'Cara memperbaiki';

  @override
  String get netHeadChecking => 'Memeriksa koneksi…';

  @override
  String get netHeadExcellent => 'Koneksi sangat baik';

  @override
  String get netHeadGood => 'Koneksi baik';

  @override
  String get netHeadPoor => 'Koneksi lemah';

  @override
  String get netHeadOffline => 'Tidak ada koneksi';

  @override
  String get eventErrNanWifiOff =>
      'Nyalakan Wi-Fi untuk sinkronisasi langsung (tanpa router).';

  @override
  String get eventErrHotspotUnavailable =>
      'Tidak dapat membuat hotspot untuk tamu tanpa Wi-Fi. Nyalakan Wi-Fi (tanpa router) lalu coba lagi.';

  @override
  String get startupUpdateOpenStore => 'Perbarui sekarang';

  @override
  String get permissionCameraTitle => 'Akses kamera diperlukan';

  @override
  String get permissionCameraBody =>
      'Crowd membutuhkan akses kamera untuk memindai kode QR acara. Aktifkan di Pengaturan.';

  @override
  String get permissionNearbyTitle => 'Izin perangkat di sekitar diperlukan';

  @override
  String get permissionNearbyBody =>
      'Crowd menggunakan perangkat di sekitar dan Bluetooth untuk menemukan serta menyinkronkan ponsel di dekatmu. Aktifkan di Pengaturan.';

  @override
  String get actionOpenSettings => 'Buka Pengaturan';

  @override
  String get settingsFlashNoHardware => 'Perangkat ini tidak memiliki senter';

  @override
  String get errorSurfaceTitle => 'Ada yang berhenti';

  @override
  String get errorSurfaceBody =>
      'Kembali atau buka ulang Crowd untuk melanjutkan.';

  @override
  String get connFixRadioTitle => 'Biarkan ponsel lain menemukanmu';

  @override
  String get connFixRadioBody =>
      'Ketuk Nyalakan, lalu geser sakelar di jendela yang terbuka. Tidak perlu memilih apa pun lagi.';

  @override
  String get connFixRadioAction => 'Nyalakan';

  @override
  String get actionNotNow => 'Nanti';

  @override
  String get connFixSameTitle => 'Ponsel belum saling melihat';

  @override
  String get connFixSameBody =>
      'Taruh semua ponsel di jaringan yang sama: di rumah, di lokasi, atau nyalakan hotspot di satu ponsel dan sambungkan yang lain ke sana.';

  @override
  String get connFixSameBodyIos =>
      'iPhone hanya menemukan ponsel lain lewat jaringan bersama. Buka Pengaturan di setiap ponsel dan pilih yang sama: di rumah, di lokasi, atau hotspot salah satu ponsel.';

  @override
  String get dndPromptTitle => 'Tanpa gangguan selama show';

  @override
  String get dndPromptBody =>
      'Crowd bisa membisukan panggilan dan notifikasi selama lampu menyala, lalu menyalakannya lagi. Ketuk Izinkan, lalu aktifkan Crowd di daftar.';

  @override
  String get dndPromptAllow => 'Izinkan';

  @override
  String get homeNearbyNoPhones => 'Tidak terlihat ponsel lain';

  @override
  String get homeNearbyHowTo => 'Ketuk untuk melihat caranya';

  @override
  String get betaConfirmEnableBody =>
      'Ponselmu akan mengirim info anonim saat ada masalah dan fitur mana yang kamu pakai — agar kami bisa memperbaiki masalah dan membuat lampu mengikuti musik lebih baik. Kami tidak pernah mendengar audiomu dan tidak tahu siapa kamu.';

  @override
  String get notifReminderTitle => 'Crowd.';

  @override
  String get notifReminderBody1 => 'Tonight’s crowd needs a light.';

  @override
  String get notifReminderBody2 => 'One beat. Every light.';

  @override
  String get notifReminderBody3 => 'Going out tonight? Bring the lights.';

  @override
  String get notifChannelName => 'Daily reminder';

  @override
  String get notifChannelDesc =>
      'Short evening reminder before tonight’s show.';

  @override
  String get iosShowDndTip =>
      'Aktifkan **Jangan Ganggu** atau **Mode Pesawat** agar notifikasi tidak mengganggu pertunjukan.';

  @override
  String get preJoinCta => 'Join show';

  @override
  String get hostLeaveTitle => 'Show is still live';

  @override
  String hostLeaveBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count guests are connected.',
      one: '1 guest is connected.',
    );
    return '$_temp0';
  }

  @override
  String get hostLeaveKeepLive => 'Keep live in background';

  @override
  String get hostLeaveEndShow => 'End show';

  @override
  String get guestLimitTitle => 'Guest limit';

  @override
  String guestLimitSub(int max) {
    return 'Safe limit for this connection: up to $max guests.';
  }

  @override
  String get homeReturnToShow => 'Return to your show';

  @override
  String get homeNearbyNoneCalm => 'No shows yet';

  @override
  String homeNearbyRejoin(String name) {
    return 'Back to $name';
  }

  @override
  String get homeNearbyRejoinMeta => 'Tap to rejoin';

  @override
  String homeNearbyManyCount(int count) {
    return '$count shows nearby';
  }

  @override
  String get shareLink => 'Share link';

  @override
  String defaultEventName(String code) {
    return 'Pesta $code';
  }

  @override
  String get settingsSafety => 'Mode nyaman';

  @override
  String get settingsTorch => 'Izinkan senter';

  @override
  String get settingsBetaPoint1 => 'Deteksi ketukan lebih baik';

  @override
  String get settingsBetaPoint2 => 'Lampu lebih mulus di setiap ponsel';

  @override
  String get settingsBetaPoint3 => 'Lebih sedikit error';

  @override
  String get settingsBetaNever =>
      '* Tidak pernah dikirim: suara, data pribadi, atau lokasi.';

  @override
  String get safetyIntro => 'Sesuaikan pertunjukan dengan kondisimu.';

  @override
  String get carefulTitle => 'Mode nyaman';

  @override
  String get carefulBody =>
      'Tanpa Flash dan senter, pergantian warna lebih tenang.';

  @override
  String get safetyNotSafe =>
      'Tidak menghilangkan semua risiko dan tidak mengatur lampu lain di lokasi.';

  @override
  String get safetyUnwell =>
      'Jika merasa tidak enak badan, berhenti dan temui dokter.';

  @override
  String get homeNearbyWaiting => 'Menunggu show';

  @override
  String get homeNearbyWaitingMeta => 'Muncul di sini otomatis';

  @override
  String get demoShowNoConnect =>
      'Ini show demo, tidak ada yang bisa dihubungkan.';

  @override
  String get homeNearbyTitle => 'Gabung ke show';

  @override
  String get homeNearbyNoneYet => 'Belum ada di sekitar';

  @override
  String homeNearbyManyShort(int count) {
    return '$count di sekitar';
  }

  @override
  String get comfortFlashesTitle => 'Lebih sedikit kedipan';

  @override
  String get comfortFlashesBody => 'Pergantian lebih lembut dan lambat';

  @override
  String get comfortLightTitle => 'Cahaya lebih lembut';

  @override
  String get comfortLightBody => 'Kurang terang, kurang biru';

  @override
  String get comfortMotionTitle => 'Lebih sedikit gerakan';

  @override
  String get comfortMotionBody => 'Tanpa cincin atau gelombang bergerak';

  @override
  String get comfortColoursTitle => 'Warna lebih jelas';

  @override
  String get comfortColoursBody => 'Pasangan yang mudah dibedakan';

  @override
  String get comfortPreviewNote =>
      'Versi uji: empat pengaturan di bawah belum berfungsi.';
}
