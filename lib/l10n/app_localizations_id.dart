// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Indonesian (`id`).
class AppLocalizationsId extends AppLocalizations {
  AppLocalizationsId([String locale = 'id']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Ubah ponselmu menjadi ';

  @override
  String get homeTaglineHighlight => 'pertunjukan cahaya';

  @override
  String get homeWorksOffline => 'BERFUNGSI OFFLINE';

  @override
  String get homeNoLogin => 'TANPA LOGIN';

  @override
  String get settingsAndPrivacy => 'Opsi';

  @override
  String get joinGroupTitle => 'Gabung Grup';

  @override
  String get joinGroupSubtitle => 'Gabung ke pertunjukan teman';

  @override
  String get homeStartTitle => 'Mulai pertunjukan';

  @override
  String get homeStartSubtitle => 'Ubah musik jadi warna';

  @override
  String get usernameChooseTitle => 'Pilih nama pengguna';

  @override
  String get usernameChooseSubtitle =>
      'Gunakan nama pengguna yang sama di perangkat mana pun untuk mengakses acaramu.';

  @override
  String get usernameErrMin => 'Minimal 3 karakter';

  @override
  String get usernameErrMax => 'Maksimal 20 karakter';

  @override
  String get usernameErrChars => 'Hanya huruf, angka, dan _';

  @override
  String get usernameErrNotFound =>
      'Nama pengguna tidak ditemukan. Hubungi dukungan untuk mendapatkan akses.';

  @override
  String get actionContinue => 'Lanjut';

  @override
  String get betaTitle => 'Gabung Program Beta';

  @override
  String get betaInfoDevice => 'Model perangkat dan versi OS';

  @override
  String get betaInfoNetwork => 'Jenis jaringan (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Performa aplikasi dan kualitas sinkronisasi';

  @override
  String get betaInfoNoPersonal =>
      'Tanpa kontak, pengidentifikasi pribadi, atau riwayat penggunaan';

  @override
  String get betaJoin => 'Gabung Beta';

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
  String get actionTryAgain => 'Coba Lagi';

  @override
  String get actionStartShow => 'Mulai Pertunjukan Cahaya';

  @override
  String get actionReconnect => 'Sambungkan Ulang';

  @override
  String get actionConnect => 'Sambungkan';

  @override
  String get actionSkip => 'Lewati';

  @override
  String get actionSend => 'Kirim';

  @override
  String get actionGoBack => 'Kembali';

  @override
  String get actionDismiss => 'Tutup';

  @override
  String get actionCopy => 'Salin';

  @override
  String get micAccessNeeded => 'Perlu akses mikrofon';

  @override
  String get micAllow => 'Izinkan mikrofon';

  @override
  String get orgMyEvents => 'Acara Saya';

  @override
  String get orgNew => 'Baru';

  @override
  String get orgNoEventsTitle => 'Belum ada acara';

  @override
  String get orgNoEventsBody =>
      'Buat acara pertamamu dan kendalikan pertunjukan cahayamu.';

  @override
  String get orgCreateEvent => 'Buat acara';

  @override
  String get orgNewEvent => 'Acara baru';

  @override
  String get orgRenameEvent => 'Ganti nama acara';

  @override
  String get orgEnterEventName => 'Masukkan nama acara';

  @override
  String get orgEditEvent => 'Edit acara';

  @override
  String get orgEditEventDesc => 'Ubah nama atau ikon';

  @override
  String get orgDeleteEvent => 'Hapus acara';

  @override
  String get orgDeleteEventDesc =>
      'Menghapus acara dan semua datanya secara permanen';

  @override
  String orgDeleteConfirm(String name) {
    return 'Hapus \"$name\"?';
  }

  @override
  String get orgDelete => 'Hapus';

  @override
  String get orgSave => 'Simpan';

  @override
  String get orgLoadFailed => 'Gagal memuat acara.';

  @override
  String get orgCreateFailed =>
      'Gagal membuat acara. Periksa koneksi internetmu.';

  @override
  String get orgSaveFailed => 'Gagal menyimpan perubahan. Periksa koneksimu.';

  @override
  String get orgDeleteFailed => 'Gagal menghapus acara.';

  @override
  String get orgNeverOpened => 'Belum pernah dibuka';

  @override
  String get orgToday => 'Hari ini';

  @override
  String get orgYesterday => 'Kemarin';

  @override
  String orgDaysAgo(int n) {
    return '$n hr lalu';
  }

  @override
  String orgWeeksAgo(int n) {
    return '$n mgg lalu';
  }

  @override
  String orgMonthsAgo(int n) {
    return '$n bln lalu';
  }

  @override
  String get commonLive => 'LIVE';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get startupUpdateTitle => 'Pembaruan diperlukan';

  @override
  String get startupUpdateBody =>
      'Harap perbarui Crowd ke versi terbaru untuk melanjutkan.';

  @override
  String get startupUpdateAction => 'Sudah diperbarui, lanjutkan';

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
  String get audioLearningWhatTitle => 'Apa ini';

  @override
  String get audioLearningWhatBody =>
      'Mikrofon setiap ponsel mendengar musik sedikit berbeda. Crowd mempelajari bagaimana milikmu merespons dan menyesuaikan deteksi ketukannya agar cocok — sehingga pertunjukan terasa lebih presisi khususnya di perangkatmu.';

  @override
  String get audioLearningHowTitle => 'Cara kerjanya';

  @override
  String get audioLearningHowBody =>
      'Setelah setiap pertunjukan, Crowd meninjau seberapa baik lampu mengikuti musik dan dengan lembut menyesuaikan pengaturan audionya sendiri. Ini terjadi sepenuhnya di ponselmu — tidak ada audio yang direkam atau disimpan, dan tidak ada yang pernah diunggah.';

  @override
  String get audioLearningWhenTitle => 'Kapan menyetel ulang';

  @override
  String get audioLearningWhenBody =>
      'Jika lampu terasa meleset dari ketukan — misalnya setelah memakai aplikasi di ruangan yang sangat berbeda atau dengan sistem suara baru — setel ulang penyetelan untuk menghapus yang telah dipelajari dan mulai dari awal.';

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
  String get settingsVersionDate => 'Juni 2026';

  @override
  String get settingsSetup => 'Pertunjukanmu';

  @override
  String get settingsColorPalette => 'Palet warna';

  @override
  String get settingsFlashNote => 'Pakai senter, tanpa warna';

  @override
  String get settingsEffectStyle => 'Gaya efek';

  @override
  String get settingsStarting => 'Memulai…';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Undang tamu';

  @override
  String get settingsGroupMode => 'Tamu';

  @override
  String get settingsHostGroup => 'Biarkan yang lain bergabung';

  @override
  String get settingsJoinCode => 'Kode gabung';

  @override
  String get groupVisibleNearby => 'Terlihat di sekitar';

  @override
  String get groupQrOnly => 'Hanya QR';

  @override
  String get groupSharingOff => 'Nonaktif';

  @override
  String get groupLetOthersJoinSub =>
      'Ponsel lain dapat bergabung ke pertunjukan ini';

  @override
  String groupPhonesJoined(int count) {
    return '$count bergabung';
  }

  @override
  String get groupOnlyYourPhone => 'Hanya ponselmu';

  @override
  String get paletteCustom => 'Kustom';

  @override
  String get settingsEditShow => 'Edit pertunjukan';

  @override
  String get settingsShowIcon => 'Ikon';

  @override
  String get settingsShowIconHint => 'Ketuk ikon untuk mengganti';

  @override
  String get groupVisibleNearbyLabel => 'Terlihat oleh orang di sekitar';

  @override
  String get groupVisibleNearbySub => 'Siapa saja di sekitar dapat bergabung';

  @override
  String get groupQrOnlySub => 'Hanya melalui kode QR';

  @override
  String get groupStatusStarting => 'Memulai…';

  @override
  String get groupStatusLiveWifi => 'Live · Di Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Live · Di Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Live · Wi-Fi langsung';

  @override
  String get groupStatusLiveNoNetwork => 'Live · Tanpa jaringan';

  @override
  String get groupPrivateShort => 'Privat';

  @override
  String get groupPrivateHiddenDesc =>
      'Tersembunyi dari sekitar · gabung lewat QR saja';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max bergabung';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Hingga $count lewat Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Kode disalin';

  @override
  String get actionShare => 'Bagikan';

  @override
  String get settingsConfigureNameGuest => 'Atur nama dan pengaturan tamu';

  @override
  String get settingsCustomColors => 'Palet kustom';

  @override
  String get settingsColor1 => 'Warna 1';

  @override
  String get settingsColor2 => 'Warna 2';

  @override
  String get settingsSwapColors => 'Tukar warna';

  @override
  String get settingsColorsMustDiffer => 'Pilih dua warna yang jelas berbeda';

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
  String get shareBody => 'Gabung pertunjukan cahaya Crowd-ku!';

  @override
  String get shareSubject => 'Pertunjukan cahaya Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Setiap ponsel tersinkron lewat Wi-Fi kamu, jadi seluruh pertunjukan cahaya tetap pas dengan irama. Tamu bisa bergabung dari mana saja di jaringan yang sama — tanpa internet.';

  @override
  String get netNanTitle => 'Tanpa router — sinkron langsung';

  @override
  String get netNanBody =>
      'Tak perlu router Wi-Fi — ponsel terhubung langsung satu sama lain. Ini berfungsi di mana saja, tetapi jangkauan dan jumlah tamu lebih terbatas.';

  @override
  String get netOfflineTitle => 'Tidak ada jaringan';

  @override
  String get netOfflineBody =>
      'Tidak ada jaringan ditemukan, jadi ponsel lain belum bisa melihat ponsel ini. Kamu tetap bisa menjalankan pertunjukan cahaya solo di perangkat ini.';

  @override
  String get netHowLabel => 'Cara kerjanya';

  @override
  String get netImproveLabel => 'Hubungkan lebih banyak';

  @override
  String get netNanImprove =>
      'Sambungkan semua ponsel ke Wi-Fi yang sama — bahkan tanpa internet — untuk menjangkau seluruh ruangan dan menyambut lebih banyak tamu.';

  @override
  String get netOfflineImprove =>
      'Nyalakan Wi-Fi dan gabung ke jaringan agar ponsel bisa saling menemukan. Di Android, kamu juga bisa menjadi host ponsel terdekat dengan Wi-Fi mati.';

  @override
  String get capUpTo20 => 'Hingga 20 tamu';

  @override
  String get capUpTo8 => 'Hingga 8 tamu';

  @override
  String capUpToGuests(int count) {
    return 'Hingga $count tamu';
  }

  @override
  String get capSoloOnly => 'Hanya solo';

  @override
  String get groupCapacity => 'Kapasitas';

  @override
  String get netConnectingBest => 'Menyambung ke jaringan terbaik…';

  @override
  String get netWifiConnected => 'Wi-Fi tersambung';

  @override
  String get netNoRouterP2p => 'Tanpa router — sinkron langsung';

  @override
  String get netNoNetworkDetected => 'Tidak ada jaringan terdeteksi';

  @override
  String get groupMaxGuests => 'Tamu maksimal';

  @override
  String groupConnected(int count) {
    return '$count tersambung';
  }

  @override
  String get groupLimitJoin => 'Batasi jumlah yang dapat bergabung';

  @override
  String get groupSecurity => 'Keamanan';

  @override
  String get groupPrivateEvent => 'Show privat';

  @override
  String get groupPrivateDescOn =>
      'Bergabung hanya melalui kode QR atau entri kode manual';

  @override
  String get groupPrivateDescOff =>
      'Terlihat oleh semua orang di sekitar tanpa kode';

  @override
  String get groupLockPin => 'Kunci dengan PIN';

  @override
  String get groupLockPinDescOn => 'Tamu memerlukan PIN 4 digit';

  @override
  String get groupLockPinDescOff => 'Siapa pun dengan kode dapat bergabung';

  @override
  String get groupEnterPinError => 'Masukkan PIN 4 digit';

  @override
  String get groupSetup => 'Penyiapan Grup';

  @override
  String get groupEventName => 'Nama show';

  @override
  String get groupInvite => 'Undang';

  @override
  String get groupShowQr => 'Tampilkan kode QR';

  @override
  String get groupShowQrDesc =>
      'Ketuk untuk membuka — pindai untuk langsung bergabung';

  @override
  String get groupInviteFriends => 'Undang teman';

  @override
  String get groupInviteFriendsDesc =>
      'Pindai untuk bergabung · ketuk untuk berbagi';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Bergabung ke \"$ssid\" — ketuk Gabung pada permintaan sistem';
  }

  @override
  String get groupModeJoinTitle => 'Gabung Grup';

  @override
  String get groupModeSearchHint => 'Masukkan nama atau kode grup';

  @override
  String get groupModeNoWifiSearching =>
      'Tanpa Wi-Fi — mencari perangkat terdekat secara langsung';

  @override
  String get groupModeLiveEvents => 'Acara live';

  @override
  String get groupModeNoMatching => 'Tidak ada grup yang cocok';

  @override
  String get groupModeNoGroups => 'Tidak ada grup ditemukan';

  @override
  String get groupModeTryDifferent => 'Coba nama lain atau masukkan kode';

  @override
  String get groupModePullRefresh =>
      'Tarik ke bawah untuk menyegarkan atau masukkan kode di atas';

  @override
  String get groupModeHideSearch => 'Sembunyikan pencarian';

  @override
  String get groupModeSearchScan => 'Cari atau pindai kode';

  @override
  String get qrScanTitle => 'Pindai Kode QR';

  @override
  String get qrScanHint => 'Arahkan ke kode QR grup';

  @override
  String get qrScanChecking => 'Memeriksa…';

  @override
  String get qrScanNotFound =>
      'Grup ini tidak aktif — periksa kode atau coba lagi';

  @override
  String get qrScanTryAnyway => 'Tetap coba';

  @override
  String get invalidQrTitle => 'Kode QR tidak valid';

  @override
  String get invalidQrBody =>
      'Kode ini tidak termasuk dalam acara Crowd.\nPindai kode QR yang disediakan di acara.';

  @override
  String get groupCardRecent => 'TERBARU';

  @override
  String get groupCardPrivate => 'PRIBADI';

  @override
  String get eventNoNetworkBody =>
      'Tanpa jaringan — sambungkan ke Wi-Fi yang sama dengan host, atau jaga ponsel tetap berdekatan untuk mode offline';

  @override
  String get eventErrWrongPin => 'PIN salah — coba lagi';

  @override
  String get eventErrNotFound => 'Grup tidak ditemukan — periksa kodenya';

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
  String get eventJoiningByCode => 'Bergabung dengan kode';

  @override
  String get eventPinRequired => 'PIN diperlukan';

  @override
  String get eventEnterPin => 'Masukkan PIN 4 digit';

  @override
  String get eventOrganizedBadge => 'ACARA TERORGANISIR';

  @override
  String eventMembersListening(String count) {
    return '$count mendengarkan';
  }

  @override
  String get eventDetailConnection => 'Koneksi';

  @override
  String get eventDetailGuests => 'Tamu';

  @override
  String get eventDetailAccess => 'Akses';

  @override
  String get eventConnManualCode => 'Kode manual';

  @override
  String get eventConnUnknown => 'Tidak diketahui';

  @override
  String get eventConnNearbyShort => 'Terdekat';

  @override
  String get eventConnLimitedShort => 'Terbatas';

  @override
  String get eventConnTypeOnJoin => 'Jenis koneksi ditentukan saat bergabung';

  @override
  String get eventConnTriesWifi =>
      'Aplikasi mencoba Wi-Fi dulu, lalu perangkat terdekat';

  @override
  String get eventConnUseJoinScreen =>
      'Gunakan layar Gabung untuk menemukan ruang secara otomatis demi koneksi yang lebih mulus';

  @override
  String get eventConnNearby => 'Terdekat (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Kapasitas terbatas';

  @override
  String get eventConnDirectDevice => 'Langsung antar perangkat · tanpa router';

  @override
  String get eventConnRange30 => 'Jangkauan hingga ~30 m · sama seperti Wi-Fi';

  @override
  String get eventConnBestGroups30 => 'Terbaik untuk grup hingga ~30 perangkat';

  @override
  String get eventConnJoinSameWifi =>
      'Gabung ke jaringan Wi-Fi yang sama untuk hingga ~100 tamu';

  @override
  String get eventConnKeepForeground =>
      'Tetap buka aplikasi di latar depan selama pertunjukan';

  @override
  String get eventConnWifiNetwork => 'Jaringan Wi-Fi';

  @override
  String get eventConnOptimal => 'Optimal';

  @override
  String get eventConnSameLocalNet => 'Jaringan lokal yang sama dengan host';

  @override
  String get eventConnSupports100 => 'Mendukung hingga ~100 tamu';

  @override
  String get eventConnBestSync => 'Kualitas sinkronisasi dan jangkauan terbaik';

  @override
  String get eventConnCurrent => 'Saat ini';

  @override
  String get eventConnBestType =>
      'Kamu menggunakan jenis koneksi terbaik. Tetap buka aplikasi di latar depan selama pertunjukan.';

  @override
  String get eventConnHowToImprove => 'Cara meningkatkan';

  @override
  String get visSessionAutoClose =>
      'Sesi akan ditutup otomatis dalam 5 menit (batas 4 jam).';

  @override
  String get visHostNotFound => 'Host tidak ditemukan';

  @override
  String get visHostDisconnected => 'Host terputus';

  @override
  String get visSwipeToChange => 'Geser untuk mengubah';

  @override
  String get visTapToExit => 'Ketuk 3× untuk keluar';

  @override
  String get visHoldToExit => 'Tahan untuk keluar';

  @override
  String get visBeatSyncQuestion => 'Seberapa baik sinkronisasi iramanya?';

  @override
  String get visBeatSyncHelp => 'Membantu kami meningkatkan deteksi BPM';

  @override
  String get visFeedbackHint => 'Ada hal lain? (opsional)';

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
  String get visRaffleWinner => 'Pemenang';

  @override
  String get visIsWinner => 'adalah pemenangnya!';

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
  String get betaPointHelp =>
      'Kamu menguji versi awal — dan membantu membentuknya';

  @override
  String get betaPointData => 'Data pakai menajamkan deteksi ketukan';

  @override
  String get betaPointPrivate => 'Tidak pernah audio, nama, atau lokasi';

  @override
  String get netWifiImprove =>
      'Jaga semua ponsel di Wi-Fi yang sama dan dekat router — begitulah paling banyak tamu tetap tersinkron sempurna.';

  @override
  String get netKeepStrongLabel => 'Jaga tetap kuat';

  @override
  String get introHostTitle => 'Kamu tuan rumah';

  @override
  String get introGuestTitle => 'Kamu bergabung';

  @override
  String get introSwipeEffect => 'Geser kiri atau kanan untuk ganti efek';

  @override
  String get introTapExit => 'Ketuk layar 3 kali untuk keluar';

  @override
  String get introTapToStart => 'Ketuk di mana saja untuk mulai';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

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
  String get audioWhatReset =>
      '“Reset” menghapus apa yang dipelajari ponsel ini dari mendengar musik. Pakai hanya jika lampu jadi lebih buruk.';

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
  String get feedbackHint => 'Apa yang terjadi? Semakin detail, semakin baik.';

  @override
  String get feedbackContactHint => 'Email (opsional, jika ingin dibalas)';

  @override
  String get homeHeadline => 'Satu irama.\nSemua cahaya.';

  @override
  String get homeNearbyFind => 'Cari show di sekitar';

  @override
  String get homeNearbyFindMeta => 'Ketuk untuk mencari';

  @override
  String get homeNearbyNone => 'Tidak ada show di sekitar';

  @override
  String get homeNearbyNoneMeta => 'Ketuk untuk mencari lagi';

  @override
  String get homeNearbySearching => 'Mencari…';

  @override
  String get homeNearbyJoin => 'Ketuk untuk bergabung';

  @override
  String get homeNearbyMany => 'Show di sekitar';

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
  String get homeTilePrivacy => 'Privasi';

  @override
  String get homeTileSettings => 'Pengaturan';

  @override
  String get homeTileFollow => 'Ikuti kami';

  @override
  String get settingsDarkMode => 'Mode gelap';

  @override
  String get settingsDeleteData => 'Hapus data saya';

  @override
  String get settingsBetaTitle => 'Bantu buat Crowd lebih baik';

  @override
  String get settingsBetaBody =>
      'Setelah setiap show, ponselmu mengirim laporan singkat dan anonim tentang cara kerja lampu.';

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
  String get settingsPermissions => 'Izin';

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
  String get settingsTorch => 'Izinkan senter';

  @override
  String get settingsLanguagePhone => 'Bahasa ponsel';

  @override
  String get homeTileImprove => 'Tingkatkan';

  @override
  String get audioLearningLastToday => 'hari ini';

  @override
  String get audioLearningLastYesterday => '1 h lalu';

  @override
  String get latencyCalGood =>
      'Pengukuran bagus. Simpan agar ketukannya lebih presisi.';

  @override
  String get feedbackSent => 'Terkirim';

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
  String get reportIntro =>
      'Ceritakan apa yang terjadi atau apa yang perlu diperbaiki.';

  @override
  String get reportSentBody => 'Masukanmu sedang dikirim. Terima kasih!';

  @override
  String get reportDone => 'Selesai';

  @override
  String get audioIntro =>
      'Crowd menyesuaikan diri dengan ponselmu. Di sini kamu bisa melihat seberapa pas lampu mengikuti musik, dan memperbaikinya jika terasa terlambat.';

  @override
  String get audioStatusNone => 'Belum';

  @override
  String get audioTimingNone => 'Belum diukur';

  @override
  String get latencyCalChecking => 'Menyiapkan ponsel…';

  @override
  String get latencyCalReady => 'Speaker, volume, dan ruangan sudah diperiksa.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ponsel',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return '$count h lalu';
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
  String audioDetailLine(
    Object db,
    Object kept,
    Object played,
    Object verdict,
  ) {
    return 'Nada terdengar $kept dari $played · ruangan $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Ponsel melaporkan $reported ms, sebenarnya $measured ms';
  }

  @override
  String get groupPublicLabel => 'Pertunjukan publik';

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
  String get groupGuestEffectsOffSub => 'Tamu menampilkan efekmu';

  @override
  String get showBrightnessMusicSub => 'Lebih terang saat musik makin keras';

  @override
  String get showBrightnessSteadySub => 'Satu kecerahan tetap';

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
  String get netExcellentBody =>
      'Ponsel di jaringan yang sama dengan ponsel ini menemukan show sendiri. Beberapa jaringan tamu memblokirnya.';

  @override
  String get netGoodBody =>
      'Tidak perlu jaringan: ponsel bicara langsung dengan ponsel ini. Beberapa yang pertama paling cepat. Hanya ponsel Android di sekitar.';

  @override
  String get netPoorBody =>
      'Tidak perlu jaringan: ponsel bicara langsung dengan ponsel ini, tapi lambat. Hanya beberapa ponsel Android di sekitar.';

  @override
  String get netOfflineBody2 =>
      'Ponsel lain belum bisa menemukan ponsel ini. Pertunjukan tetap jalan di ponsel ini.';

  @override
  String get netImproveTitle => 'Cara memperbaiki';

  @override
  String get netTipsExcellent => 'Tamu memakai jaringan yang sama denganmu.';

  @override
  String get netTipsLink =>
      'Untuk lebih banyak tamu, taruh semua ponsel di satu jaringan: di rumah, di lokasi, atau hotspot salah satu ponsel.\nJaga ponsel tetap dekat dengan ponselmu.\nIzinkan “Perangkat sekitar” untuk Crowd.';

  @override
  String get netTipsOffline =>
      'Taruh semua ponsel di satu jaringan: di rumah, di lokasi, atau hotspot salah satu ponsel.';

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
  String get enterCodeTitle => 'Masukkan kode';

  @override
  String get enterCodeHint => 'Kode 6 karakter';

  @override
  String get enterCodeInvalid =>
      'Masukkan kode 6 karakter yang valid (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Gabung';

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
  String get settingsFlashDisabled => 'Senter dimatikan di Pengaturan';

  @override
  String get settingsFlashEnable => 'Aktifkan';

  @override
  String get settingsFlashNoHardware => 'Perangkat ini tidak memiliki senter';

  @override
  String get errorSurfaceTitle => 'Ada yang berhenti';

  @override
  String get errorSurfaceBody =>
      'Kembali atau buka ulang Crowd untuk melanjutkan.';

  @override
  String get settingsBrightnessLabel => 'Kecerahan';

  @override
  String get inviteCodePrefix => 'Kode';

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
  String get dndPromptBodyIos =>
      'Agar tidak ada yang muncul di atas lampu, sebelum show geser ke bawah dari pojok kanan atas dan ketuk bulan (Jangan Ganggu).';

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
  String get settingsBetaGetBeat => 'Apakah lampu mengikuti irama';

  @override
  String get settingsBetaGetCrash => 'Apakah aplikasi macet atau tertutup';

  @override
  String get settingsBetaGetPhone => 'Model ponsel dan versi sistemmu';

  @override
  String get settingsBetaNever => 'Tidak pernah suara, nama, atau lokasimu';

  @override
  String get settingsBetaDeleteAsk => 'Ingin datanya dihapus? ';

  @override
  String get homeEventName => 'Nama acara';

  @override
  String get homeEventYours => 'Acaramu di sini';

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
  String get settingsTestNotification => 'Test notification (10 s)';

  @override
  String get settingsTestNotificationScheduled =>
      'Notification scheduled in 10 s. Lock your phone to preview.';

  @override
  String get settingsHideNotifications => 'Hide notifications during show';

  @override
  String get iosShowDndTip =>
      'For a clean screen, swipe from top-right and tap Do Not Disturb.';

  @override
  String get settingsIosStageSilence => 'Auto Do Not Disturb (Shortcuts)';

  @override
  String get settingsIosStageSilenceHint =>
      'If alerts still appear, set Settings → Focus → Do Not Disturb → Options → Silence Notifications to Always.';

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
}
