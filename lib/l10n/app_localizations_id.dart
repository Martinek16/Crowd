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
  String get betaBody =>
      'Bantu kami meningkatkan Crowd dengan membagikan data perangkat dan performa secara anonim. Tanpa info pribadi — hanya statistik yang kami butuhkan untuk membuat aplikasi lebih baik bagi semua orang.';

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
  String get orgDashStopBeforeReset =>
      'Hentikan acara sebelum mengatur ulang kode gabung.';

  @override
  String get orgDashResetTitle => 'Atur ulang kode gabung?';

  @override
  String get orgDashResetBody =>
      'Ini akan membuat kode 6 karakter dan QR baru.\n\nTamu dengan kode atau QR lama tidak akan bisa bergabung lagi.';

  @override
  String get orgDashResetConfirm => 'Atur ulang kode';

  @override
  String get orgDashResetFailed =>
      'Gagal mengatur ulang kode. Periksa koneksimu.';

  @override
  String get orgDashSaveNameFailed =>
      'Gagal menyimpan nama. Periksa koneksimu.';

  @override
  String get orgDashMaxPinned =>
      'Maksimal 8 preset disematkan. Lepas satu dulu.';

  @override
  String get orgDashPresetRemoved => 'Preset ini akan dihapus.';

  @override
  String get orgDashStopShowTitle => 'Hentikan show?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'Light show akan dijeda untuk $guests tamu yang terhubung. Mereka tetap terhubung.';
  }

  @override
  String get orgDashStopShowHold => 'Tahan untuk hentikan show';

  @override
  String get orgDashKeepRunning => 'Tetap jalan';

  @override
  String get orgDashLeaveTitle => 'Tinggalkan dasbor?';

  @override
  String get orgDashLeaveBody => 'Kamu harus memulai acara dari awal lagi.';

  @override
  String get orgDashLeaveHold => 'Tahan untuk keluar';

  @override
  String get orgDashStay => 'Tetap';

  @override
  String get orgDashStopEventTitle => 'Hentikan acara?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Ini akan memutus $guests tamu seketika.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Ini akan mengakhiri acara dan menutup lobi.';

  @override
  String get orgDashStopEventHold => 'Tahan untuk hentikan acara';

  @override
  String get orgDashSettings => 'PENGATURAN';

  @override
  String get orgDashShowSettings => 'Tampilkan pengaturan';

  @override
  String get orgDashPhaseOffline => 'Luring';

  @override
  String orgDashOnline(int guests) {
    return 'Daring · $guests';
  }

  @override
  String get orgDashTabEvent => 'Acara';

  @override
  String get orgDashTabShow => 'Show';

  @override
  String get orgDashTabFlow => 'Alur';

  @override
  String get orgDashTabControls => 'Kontrol';

  @override
  String get orgDashTabAudience => 'Penonton';

  @override
  String get orgDashTabAccess => 'Akses';

  @override
  String get orgDashTabStatus => 'Status';

  @override
  String get orgDashSettingsTitle => 'Pengaturan';

  @override
  String get orgDashStartingScreen => 'Layar awal';

  @override
  String get orgDashEndingScreen => 'Layar akhir';

  @override
  String get orgDashIntermission => 'Jeda';

  @override
  String get orgDashStarting => 'Memulai';

  @override
  String get orgDashEndShort => 'Selesai';

  @override
  String get orgDashBlackoutActive => 'Blackout aktif — ketuk untuk pulihkan';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Preset';

  @override
  String get orgDashBarInteractions => 'Interaksi';

  @override
  String get orgDashBarBeat => 'Beat';

  @override
  String get orgDashMessageFallback => 'Pesan';

  @override
  String get orgDashMicRequired => 'Izin mikrofon diperlukan';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'Menunggu bergabung ($count)';
  }

  @override
  String get orgDashGuest => 'Tamu';

  @override
  String get orgDashDeny => 'Tolak';

  @override
  String get orgDashAllow => 'Izinkan';

  @override
  String get orgDashTabEventSub => 'Nama, ikon & info umum';

  @override
  String get orgDashTabShowSub => 'Preset efek cahaya tersimpan';

  @override
  String get orgDashTabFlowSub => 'Waktu & layar acara';

  @override
  String get orgDashTabControlsSub => 'Mode show & interaksi penonton';

  @override
  String get orgDashTabAudienceSub => 'Izin tamu & peringatan';

  @override
  String get orgDashTabAccessSub => 'Visibilitas & aturan masuk';

  @override
  String get orgDashTabStatusSub => 'Diagnostik acara langsung';

  @override
  String get orgDashSaveName => 'Simpan nama';

  @override
  String get orgDashSectionDescription => 'DESKRIPSI';

  @override
  String get orgDashDescriptionHint =>
      'Tagline singkat yang ditampilkan ke tamu saat bergabung';

  @override
  String get orgDashSaveDescription => 'Simpan deskripsi';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Kode disalin ke papan klip';

  @override
  String get orgDashJoinCode => 'Kode gabung';

  @override
  String get orgDashTapToCopy => 'Ketuk untuk salin';

  @override
  String get orgDashResetJoinCode => 'Atur ulang kode gabung';

  @override
  String get orgDashGeneratesNewCode => 'Membuat kode dan QR baru';

  @override
  String get orgDashSectionVisibility => 'VISIBILITAS';

  @override
  String get orgDashPublicEvent => 'Acara publik';

  @override
  String get orgDashPublicEventSub => 'Tampil di daftar acara publik';

  @override
  String get orgDashSectionEntry => 'MASUK';

  @override
  String get orgDashLockEvent => 'Kunci acara';

  @override
  String get orgDashLockEventSub => 'Wajib PIN untuk bergabung';

  @override
  String get orgDashQrOnly => 'Hanya kode QR';

  @override
  String get orgDashQrOnlySub =>
      'Nonaktifkan gabung kode teks — wajib pindai QR';

  @override
  String get orgDashSectionRules => 'ATURAN';

  @override
  String get orgDashAllowRejoin => 'Izinkan gabung ulang';

  @override
  String get orgDashAllowRejoinSub => 'Tamu bisa bergabung lagi setelah keluar';

  @override
  String get orgDashAutoKick => 'Tendang otomatis yang diam';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Hapus tamu yang tidak aktif selama $minutes mnt';
  }

  @override
  String get orgDashIdleTimeout => 'Batas waktu diam';

  @override
  String get orgDashIdleTimeoutSub =>
      'Menit sebelum tamu yang tidak aktif dihapus';

  @override
  String get orgDashSectionJoining => 'BERGABUNG';

  @override
  String get orgDashApproveGuests => 'Setujui tamu';

  @override
  String get orgDashApproveGuestsSub =>
      'Konfirmasi manual setiap permintaan gabung sebelum masuk';

  @override
  String get orgDashLateJoin => 'Gabung terlambat';

  @override
  String get orgDashLateJoinSub =>
      'Izinkan tamu bergabung setelah show dimulai';

  @override
  String get orgDashSectionPermissions => 'IZIN';

  @override
  String get orgDashGuestReactions => 'Reaksi tamu';

  @override
  String get orgDashGuestReactionsSub =>
      'Tamu bisa kirim reaksi emoji yang terlihat oleh host';

  @override
  String get orgDashGuestEffects => 'Efek tamu';

  @override
  String get orgDashGuestEffectsSub =>
      'Tamu bisa memilih efek cahaya mereka sendiri';

  @override
  String get orgDashSectionCapacity => 'KAPASITAS';

  @override
  String get orgDashMaxGuests => 'Tamu maks.';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Disarankan untuk jaringan saat ini: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Batasi berapa tamu yang bisa bergabung';

  @override
  String orgDashSuggest(int n) {
    return 'Sarankan $n';
  }

  @override
  String get orgDashCapacityWarning => 'Peringatan kapasitas';

  @override
  String get orgDashCapacityWarningSub => 'Beri tahu saat ruangan mulai penuh';

  @override
  String get orgDashSectionSafety => 'KEAMANAN';

  @override
  String get orgDashFlashWarning => 'Peringatan kilat';

  @override
  String get orgDashFlashWarningSub =>
      'Tampilkan pemberitahuan fotosensitivitas ke tamu saat bergabung';

  @override
  String get orgDashLive => 'Langsung';

  @override
  String get orgDashEdit => 'Edit';

  @override
  String get orgDashSectionMode => 'MODE';

  @override
  String get orgDashManualBeat => 'Beat manual';

  @override
  String get orgDashManualBeatSub => 'Ketuk layar untuk memicu beat';

  @override
  String get orgDashManualBeatTitle => 'Mode beat manual';

  @override
  String get orgDashManualBeatBody =>
      'Dalam mode manual, ponsel berhenti mendengarkan musik. Efek hanya berubah saat kamu mengetuk tombol Beat di dasbor.\n\nGunakan ini untuk kontrol manual penuh atas light show.';

  @override
  String get orgDashEnable => 'Aktifkan';

  @override
  String get orgDashOpenBeatPad => 'Buka Beat Pad';

  @override
  String get orgDashAutomaticBeat => 'Otomatis – beat terdeteksi dari mikrofon';

  @override
  String get orgDashStrobeMode => 'Mode strobo';

  @override
  String get orgDashStrobeModeSub => 'Berkedip pada laju tetap — abaikan musik';

  @override
  String get orgDashStrobeBody =>
      'Strobo berkedip pada laju tetap. Ini bisa memicu epilepsi fotosensitif.\n\nGunakan hanya jika tamu sudah diperingatkan.';

  @override
  String get orgDashEnableStrobe => 'Aktifkan strobo';

  @override
  String get orgDashStrobeRate => 'Laju strobo';

  @override
  String get orgDashSectionInteractions => 'INTERAKSI';

  @override
  String get orgDashSectionStart => 'MULAI';

  @override
  String get orgDashScheduledStart => 'Mulai terjadwal';

  @override
  String get orgDashStartsImmediately => 'Mulai langsung saat diketuk';

  @override
  String get orgDashStartsScheduled => 'Mulai pada waktu terjadwal';

  @override
  String get orgDashScheduled => 'Terjadwal';

  @override
  String get orgDashKeepAppOpen =>
      'Biarkan aplikasi terbuka · Berada di lokasi';

  @override
  String get orgDashSectionScreens => 'LAYAR';

  @override
  String get orgDashStartingScreenSub => 'Ditampilkan saat show dimulai';

  @override
  String get orgDashIntermissionSub => 'Ditampilkan saat tamu menunggu';

  @override
  String get orgDashEndingScreenSub => 'Ditampilkan saat acara berakhir';

  @override
  String get orgDashChoose => 'Pilih';

  @override
  String get orgDashImageImportSoon => 'Impor gambar segera hadir';

  @override
  String get orgDashChooseImage => 'Pilih gambar';

  @override
  String get orgDashLogoHint =>
      'Logo atau grafismu — layar bermerek yang ditampilkan ke tamu';

  @override
  String get orgDashSectionEvent => 'ACARA';

  @override
  String get orgDashPhase => 'Fase';

  @override
  String get orgDashGuests => 'Tamu';

  @override
  String get orgDashDuration => 'Durasi';

  @override
  String get orgDashEffect => 'Efek';

  @override
  String get orgDashPalette => 'Palet';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energi';

  @override
  String get orgDashBpmConfidence => 'Keyakinan BPM';

  @override
  String get orgDashBrightness => 'Kecerahan';

  @override
  String get orgDashIoiBuffer => 'Buffer IOI';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transport';

  @override
  String get orgDashNotChecked => 'Belum diperiksa';

  @override
  String get orgDashSyncAge => 'Usia sinkron';

  @override
  String get orgDashAudioLag => 'Jeda audio';

  @override
  String get orgDashLatency => 'Latensi';

  @override
  String get orgDashRunSignalCheck => 'Jalankan pemeriksaan sinyal';

  @override
  String get orgDashSectionDisplay => 'TAMPILAN';

  @override
  String get orgDashLiveStatsBar => 'Bilah statistik langsung';

  @override
  String get orgDashLiveStatsBarSub =>
      'Tampilkan BPM, sinkron & metrik audio di atas pratinjau';

  @override
  String get orgDashSectionPresets => 'PRESET';

  @override
  String get orgDashNoPresets =>
      'Belum ada preset — ketuk Baru untuk menyimpan tampilan saat ini.';

  @override
  String orgDashStartsIn(String time) {
    return 'Mulai dalam $time';
  }

  @override
  String get orgDashScheduleEvent => 'Jadwalkan acara';

  @override
  String get orgDashStartEvent => 'Mulai acara';

  @override
  String get orgDashStopEvent => 'Hentikan acara';

  @override
  String get orgDashStartShow => 'Mulai show';

  @override
  String get orgDashStopShow => 'Hentikan show';

  @override
  String get orgDashNew => 'Baru';

  @override
  String get orgDashSave => 'Simpan';

  @override
  String get orgDashTypeMessage => 'Pesan';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz kilatan per detik';
  }

  @override
  String get orgDashTypeRaffle => 'Undian';

  @override
  String get orgDashTypePoll => 'Jajak pendapat';

  @override
  String get orgDashEditInteraction => 'Edit interaksi';

  @override
  String get orgDashNewInteraction => 'Interaksi baru';

  @override
  String get orgDashName => 'Nama';

  @override
  String get orgDashRaffleName => 'Nama undian';

  @override
  String get orgDashHowManyWinners => 'Berapa pemenang';

  @override
  String get orgDashWriteMessage => 'Tulis pesanmu di sini';

  @override
  String get orgDashQuestion => 'Pertanyaan';

  @override
  String get orgDashPollQuestion => 'Pertanyaan jajak pendapat';

  @override
  String get orgDashAnswers => 'Jawaban';

  @override
  String orgDashOptionN(int n) {
    return 'Opsi $n';
  }

  @override
  String get orgDashAddOption => 'Tambah opsi';

  @override
  String get orgDashNoGuestsConnected => 'Tidak ada tamu terhubung';

  @override
  String get orgDashReroll => 'Undi ulang';

  @override
  String get orgDashPickWinner => 'Pilih pemenang';

  @override
  String get orgDashSendToGuests => 'Kirim ke tamu';

  @override
  String get orgDashResendPoll => 'Kirim ulang jajak pendapat';

  @override
  String get orgDashSendPoll => 'Kirim jajak pendapat';

  @override
  String get orgDashStartingSoon => 'Segera dimulai';

  @override
  String get orgDashApplyNow => 'Terapkan sekarang';

  @override
  String get orgDashTapBeat => 'KETUK BEAT';

  @override
  String get orgDashInviteGuests => 'Undang tamu';

  @override
  String get orgDashInviteGuestsBody =>
      'Minta tamu memindai kode QR di aplikasi Crowd.';

  @override
  String get orgDashChoose2Colors => 'Pilih 2 warna';

  @override
  String get orgDashColorPickHint =>
      'Ketuk slot, lalu pilih warna dari skala di bawah.';

  @override
  String orgDashColorN(int n) {
    return 'Warna $n';
  }

  @override
  String get orgDashNoNetwork =>
      'Tidak ada jaringan tersedia – tidak bisa memulai acara';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Siap · hingga ~$devices perangkat · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Pemeriksaan lingkungan';

  @override
  String get orgDashEnvCheckBody =>
      'Memeriksa apakah perangkatmu siap menjadi host';

  @override
  String get orgDashCannotStart => 'Tidak bisa memulai';

  @override
  String get orgDashEffectBasic => 'Dasar';

  @override
  String get orgDashEffectPulse => 'Pulsa';

  @override
  String get orgDashEffectFlow => 'Alir';

  @override
  String get orgDashEffectFlash => 'Kilat';

  @override
  String get orgDashEditPreset => 'Edit preset';

  @override
  String get orgDashNewPreset => 'Preset baru';

  @override
  String get orgDashSaveChanges => 'Simpan perubahan';

  @override
  String get orgDashSavePreset => 'Simpan preset';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'BEAT';

  @override
  String get orgDashBeatPadHint =>
      'Ketuk untuk mengirim pulsa beat ke semua tamu';

  @override
  String get startupUpdateTitle => 'Pembaruan diperlukan';

  @override
  String get startupUpdateBody =>
      'Harap perbarui Crowd ke versi terbaru untuk melanjutkan.';

  @override
  String get startupUpdateAction => 'Sudah diperbarui, lanjutkan';

  @override
  String get onboardingSlide1Title => 'Ponselmu,\njadi lampu.';

  @override
  String get onboardingSlide1Tagline =>
      'Angkat ponselmu. Ia mendengar musik dan menyala mengikuti ketukan.';

  @override
  String get onboardingSlide2Title => 'Banyak ponsel,\nsatu pertunjukan.';

  @override
  String get onboardingSlide2Tagline =>
      'Mulai pertunjukan dan ponsel di sekitar ikut bergabung. Wi-Fi menyala, tanpa internet.';

  @override
  String get onboardingSlide3Title => 'Siap.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd memakai mikrofon hanya untuk mendengar ketukan. Suara tidak pernah direkam atau dikirim.';

  @override
  String get onboardingPhotoAck =>
      'Lampu berkedip terang. Saya tidak keberatan dengan itu.';

  @override
  String get onboardingGrantMic => 'Izinkan mikrofon';

  @override
  String get privacyResetTitle => 'Atur ulang pembelajaran audio?';

  @override
  String get privacyResetDone =>
      'Pembelajaran audio diatur ulang ke pengaturan default.';

  @override
  String get audioLearningTitle => 'Pembelajaran audio';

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
  String get latencyCalTitle => 'Penyelarasan speaker';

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
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count bergabung';
  }

  @override
  String get groupOnlyYourPhone => 'Hanya ponselmu';

  @override
  String get paletteCustom => 'Custom';

  @override
  String get settingsEditShow => 'Edit show';

  @override
  String get settingsShowIcon => 'Icon';

  @override
  String get settingsShowIconHint => 'Tap the icon for a new one';

  @override
  String get groupVisibleNearbyLabel => 'Visible to people nearby';

  @override
  String get groupVisibleNearbySub => 'Anyone nearby can join';

  @override
  String get groupQrOnlySub => 'Only via QR code';

  @override
  String get groupStatusStarting => 'Starting…';

  @override
  String get groupStatusLiveWifi => 'Live · On Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Live · On Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Live · Direct Wi-Fi';

  @override
  String get groupStatusLiveNoNetwork => 'Live · No network';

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
  String get visHostOffline => 'Mereka offline atau di luar jangkauan.';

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
  String get betaConfirmEnableBody =>
      'Ponselmu akan mengirim info anonim saat ada masalah dan fitur mana yang kamu pakai — agar kami bisa memperbaiki masalah dan membuat lampu mengikuti musik lebih baik. Kami tidak pernah mendengar audiomu dan tidak tahu siapa kamu.';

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
  String get audioFactLock => 'Kuncian beat (show terakhir)';

  @override
  String get audioLockGood => 'bagus';

  @override
  String get audioLockFair => 'cukup';

  @override
  String get audioLockWeak => 'lemah';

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
  String get settingsDeleteBody =>
      'Kirim pesan singkat dan kami akan menghapus semua yang dikirim ponselmu.';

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
      'Crowd mempelajari cara ponselmu menangkap beat agar lampu mengikutinya lebih rapat.';

  @override
  String get audioStatusNone => 'Belum ada penyetelan';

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
    return '$count show dipelajari';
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
  String get groupGuestEffectsOffSub => 'Tamu menampilkan efekmu';

  @override
  String get showBrightnessMusicSub => 'Lebih terang saat musik makin keras';

  @override
  String get showBrightnessSteadySub => 'Satu kecerahan tetap';

  @override
  String get batteryTitle => 'Biarkan pertunjukan tetap berjalan';

  @override
  String get batteryBody =>
      'Android bisa menjeda Crowd di latar belakang untuk menghemat baterai dan memotong pertunjukan cahaya. Izinkan aktivitas latar belakang agar tetap berjalan sepanjang acara.';

  @override
  String get batteryAllow => 'Izinkan aktivitas latar belakang';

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
      'Kamu di jaringan Wi-Fi. Ponsel di jaringan yang sama bergabung lewat situ. Beberapa Wi-Fi tamu memblokirnya.';

  @override
  String get netGoodBody =>
      'Wi-Fi menyala, tanpa jaringan. Beberapa ponsel pertama dapat tautan langsung cepat, sisanya lebih lambat. Hanya ponsel Android, di dekatmu.';

  @override
  String get netPoorBody =>
      'Wi-Fi menyala, tanpa jaringan. Ponsel berbicara langsung dengan ponselmu, tapi lambat. Hanya beberapa ponsel Android, di dekatmu.';

  @override
  String get netOfflineBody2 =>
      'Tanpa Wi-Fi dan tautan langsung, sebagian besar ponsel tidak bisa menjangkau ponselmu. Pertunjukan tetap jalan di ponsel ini.';

  @override
  String get netImproveTitle => 'Cara memperbaiki';

  @override
  String get netTipsExcellent =>
      'Minta tamu bergabung ke Wi-Fi yang sama.\nTetap dekat dengan router.';

  @override
  String get netTipsLink =>
      'Gabung ke Wi-Fi bersama tamu — tetap jalan tanpa internet. Jadinya Sangat baik.\nJaga ponsel tetap dekat dengan ponselmu.\nIzinkan “Perangkat sekitar” untuk Crowd.';

  @override
  String get netTipsOffline =>
      'Nyalakan Wi-Fi — tidak perlu bergabung ke jaringan.\nAtau gabung ke Wi-Fi bersama tamu.';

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
  String get onboardingSoundTitle => 'Atur\nsuara?';

  @override
  String get onboardingSoundTagline =>
      'Ponselmu memutar beberapa klik dan mengukur jedanya sendiri, agar lampu pas dengan ketukan. Beberapa detik, di tempat tenang.';
}
