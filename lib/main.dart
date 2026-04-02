import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

class GameLog {
  static void info(String category, String message, {Object? error}) {
    final line = '[$category] $message';
    developer.log(line, name: 'AetherLexicon', error: error);
    debugPrint(line);
  }
}

enum RewardedAdShowOutcome {
  rewarded,
  dismissed,
  failedToShow,
  unavailable,
  timedOut,
}

class AdBootstrap {
  AdBootstrap._();

  static final AdBootstrap instance = AdBootstrap._();

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    GameLog.info('ads.init', 'Initializing Mobile Ads SDK');
    final status = await MobileAds.instance.initialize();
    _initialized = true;
    GameLog.info(
      'ads.init',
      'Mobile Ads initialized with ${status.adapterStatuses.length} adapters',
    );
  }
}

class GameFeedback {
  GameFeedback._() {
    _musicPlayer.onPlayerComplete.listen((_) {
      if (_settings.musicOn) {
        unawaited(nextTrack());
      }
    });
  }

  static final GameFeedback instance = GameFeedback._();

  final AudioPlayer _musicPlayer = AudioPlayer();
  AppSettings _settings = const AppSettings(
    soundOn: true,
    musicOn: true,
    animationsOn: true,
    intenseTheme: true,
    hardMode: false,
  );
  String? _currentTrack;
  List<String> _playlist = const [];
  int _playlistIndex = 0;
  MusicMode _mode = MusicMode.none;

  Future<void> syncSettings(AppSettings settings) async {
    _settings = settings;
    await _musicPlayer.setVolume(settings.musicOn ? 0.42 : 0);
    if (!settings.musicOn) {
      await _musicPlayer.pause();
    } else if (_currentTrack != null) {
      await _playCurrentTrack();
    }
  }

  Future<void> playMenuMusic() => _switchTo(
    mode: MusicMode.background,
    playlist: const [
      'music/Celestial Bloom Intro.mp3',
      'music/Celestial Bloom Soul.mp3',
    ],
  );

  Future<void> playGameMusic() => playMenuMusic();

  Future<void> _switchTo({
    required MusicMode mode,
    required List<String> playlist,
  }) async {
    final samePlaylist =
        _mode == mode &&
        _playlist.length == playlist.length &&
        _playlist.join('|') == playlist.join('|');
    if (samePlaylist) return;

    _mode = mode;
    _playlist = playlist;
    _playlistIndex = 0;
    await _playCurrentTrack();
  }

  Future<void> _playCurrentTrack() async {
    if (_playlist.isEmpty) return;
    _currentTrack = _playlist[_playlistIndex];
    try {
      await _musicPlayer.setReleaseMode(ReleaseMode.stop);
      await _musicPlayer.stop();
      if (!_settings.musicOn) return;
      await _musicPlayer.play(AssetSource(_currentTrack!));
      await _musicPlayer.setVolume(0.42);
    } catch (_) {
      // Keep the game playable even if audio assets are unavailable.
    }
  }

  Future<void> nextTrack() async {
    if (_playlist.isEmpty) return;
    _playlistIndex = (_playlistIndex + 1) % _playlist.length;
    await _playCurrentTrack();
  }

  Future<void> tap() async {
    if (_settings.soundOn) {
      await SystemSound.play(SystemSoundType.click);
    }
    unawaited(HapticFeedback.selectionClick());
  }

  Future<void> hint() async {
    if (_settings.soundOn) {
      await SystemSound.play(SystemSoundType.click);
    }
    unawaited(HapticFeedback.lightImpact());
  }

  Future<void> success() async {
    if (_settings.soundOn) {
      await SystemSound.play(SystemSoundType.alert);
    }
    unawaited(HapticFeedback.mediumImpact());
  }

  Future<void> failure() async {
    if (_settings.soundOn) {
      await SystemSound.play(SystemSoundType.alert);
    }
    unawaited(HapticFeedback.heavyImpact());
  }
}

enum MusicMode { none, background }

class RewardedLifeService {
  RewardedLifeService._();

  static final RewardedLifeService instance = RewardedLifeService._();

  RewardedAd? _rewardedAd;
  bool _isLoading = false;
  DateTime? _lastLoadStartedAt;
  String? _lastLoadFailure;

  bool get isReady => _rewardedAd != null;
  bool get isLoading => _isLoading;
  String? get lastLoadFailure => _lastLoadFailure;

  String? get _adUnitId {
    if (kIsWeb) return null;
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ca-app-pub-6872966866625773/6978870372';
      case TargetPlatform.android:
        return 'ca-app-pub-3940256099942544/5224354917';
      default:
        return null;
    }
  }

  String get _appId {
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ca-app-pub-6872966866625773~6671047917';
      case TargetPlatform.android:
        return 'unknown-android-app-id';
      default:
        return 'unsupported-platform';
    }
  }

  Future<void> preload({bool force = false}) async {
    if (_isLoading) {
      GameLog.info(
        'ads.rewarded',
        'Preload skipped because a load is in flight',
      );
      return;
    }
    if (!force && _rewardedAd != null) {
      GameLog.info(
        'ads.rewarded',
        'Preload skipped because rewarded ad is ready',
      );
      return;
    }
    final adUnitId = _adUnitId;
    if (adUnitId == null) {
      GameLog.info(
        'ads.rewarded',
        'Preload skipped because platform is unsupported',
      );
      return;
    }

    _isLoading = true;
    _lastLoadFailure = null;
    _lastLoadStartedAt = DateTime.now();
    _rewardedAd?.dispose();
    _rewardedAd = null;
    GameLog.info(
      'ads.rewarded',
      'Loading rewarded ad. appId=$_appId unitId=$adUnitId platform=$defaultTargetPlatform',
    );

    RewardedAd.load(
      adUnitId: adUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _isLoading = false;
          _rewardedAd = ad;
          final duration = _lastLoadStartedAt == null
              ? null
              : DateTime.now().difference(_lastLoadStartedAt!);
          GameLog.info(
            'ads.rewarded',
            'Rewarded ad loaded in ${duration?.inMilliseconds ?? 0}ms '
                'response=${ad.responseInfo?.responseId ?? 'n/a'}',
          );
        },
        onAdFailedToLoad: (error) {
          _isLoading = false;
          _rewardedAd = null;
          _lastLoadFailure =
              'code=${error.code} domain=${error.domain} message=${error.message}';
          GameLog.info(
            'ads.rewarded',
            'Rewarded ad failed to load: $_lastLoadFailure',
            error: error,
          );
        },
      ),
    );
  }

  Future<bool> ensureLoaded({
    Duration timeout = const Duration(seconds: 8),
    bool forceReload = false,
  }) async {
    if (isReady) {
      GameLog.info(
        'ads.rewarded',
        'ensureLoaded resolved immediately from cache',
      );
      return true;
    }
    await preload(force: forceReload);

    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (isReady) return true;
      if (!_isLoading) break;
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    final ready = isReady;
    GameLog.info(
      'ads.rewarded',
      ready
          ? 'ensureLoaded finished with a ready ad'
          : 'ensureLoaded timed out or stopped loading. lastError=${_lastLoadFailure ?? 'none'}',
    );
    return ready;
  }

  Future<RewardedAdShowOutcome> show({
    required VoidCallback onRewarded,
    VoidCallback? onDismissed,
    Duration timeout = const Duration(seconds: 75),
  }) async {
    if (_rewardedAd == null) {
      GameLog.info('ads.rewarded', 'Show requested with no cached rewarded ad');
      return RewardedAdShowOutcome.unavailable;
    }

    final ad = _rewardedAd!;
    _rewardedAd = null;
    var rewarded = false;
    final completer = Completer<RewardedAdShowOutcome>();
    Timer? timeoutTimer;

    void complete(RewardedAdShowOutcome outcome) {
      if (completer.isCompleted) return;
      timeoutTimer?.cancel();
      completer.complete(outcome);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        GameLog.info(
          'ads.rewarded',
          rewarded
              ? 'Rewarded ad dismissed after reward'
              : 'Rewarded ad dismissed before reward',
        );
        ad.dispose();
        if (!rewarded) {
          onDismissed?.call();
          complete(RewardedAdShowOutcome.dismissed);
        } else {
          complete(RewardedAdShowOutcome.rewarded);
        }
        unawaited(preload());
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        GameLog.info(
          'ads.rewarded',
          'Rewarded ad failed to show: code=${error.code} message=${error.message}',
          error: error,
        );
        ad.dispose();
        onDismissed?.call();
        complete(RewardedAdShowOutcome.failedToShow);
        unawaited(preload());
      },
    );

    timeoutTimer = Timer(timeout, () {
      GameLog.info(
        'ads.rewarded',
        'Rewarded ad show timed out after ${timeout.inSeconds}s',
      );
      onDismissed?.call();
      complete(RewardedAdShowOutcome.timedOut);
      ad.dispose();
      unawaited(preload());
    });

    GameLog.info('ads.rewarded', 'Showing rewarded ad');
    await ad.show(
      onUserEarnedReward: (ad, reward) {
        rewarded = true;
        GameLog.info(
          'ads.rewarded',
          'User earned reward type=${reward.type} amount=${reward.amount}',
        );
        onRewarded();
      },
    );

    return completer.future;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AdBootstrap.instance.initialize();
  unawaited(RewardedLifeService.instance.preload());
  final saveBundle = await GameStorage.load();
  runApp(AetherLexiconApp(initialSave: saveBundle));
}

class AetherLexiconApp extends StatelessWidget {
  const AetherLexiconApp({super.key, required this.initialSave});

  final SaveBundle initialSave;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Aether Lexicon',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: RootCoordinator(initialSave: initialSave),
    );
  }
}

enum AppScreen { splash, menu, levels, settings, about, game }

class RootCoordinator extends StatefulWidget {
  const RootCoordinator({super.key, required this.initialSave});

  final SaveBundle initialSave;

  @override
  State<RootCoordinator> createState() => _RootCoordinatorState();
}

class _RootCoordinatorState extends State<RootCoordinator> {
  late SaveBundle _saveBundle;
  AppScreen _screen = AppScreen.splash;
  int _selectedLevelIndex = 0;

  @override
  void initState() {
    super.initState();
    _saveBundle = widget.initialSave;
    unawaited(GameFeedback.instance.syncSettings(_saveBundle.settings));
  }

  Future<void> _persist() async {
    GameLog.info(
      'nav.save',
      'Persisting progress: unlocked=${_saveBundle.unlockedLevelCount} '
          'last=${_saveBundle.lastLevelIndex}',
    );
    await GameStorage.save(_saveBundle);
  }

  void _goTo(AppScreen screen) {
    GameLog.info('nav.screen', 'Switching screen $_screen -> $screen');
    setState(() => _screen = screen);
    if (screen != AppScreen.splash) {
      unawaited(GameFeedback.instance.playGameMusic());
    }
  }

  void _goToLevel(int index) {
    final maxUnlockedIndex = max(0, _saveBundle.unlockedLevelCount - 1);
    final safeIndex = index.clamp(0, levels.length - 1);
    if (safeIndex > maxUnlockedIndex) {
      GameLog.info(
        'nav.level',
        'Blocked attempt to open locked level index=$safeIndex unlockedUntil=$maxUnlockedIndex',
      );
      return;
    }

    GameLog.info('nav.level', 'Opening level index=$safeIndex');
    setState(() {
      _selectedLevelIndex = safeIndex;
      _saveBundle = _saveBundle.copyWith(lastLevelIndex: safeIndex);
      _screen = AppScreen.game;
    });
    unawaited(GameFeedback.instance.playGameMusic());
    _persist();
  }

  void _updateSettings(AppSettings settings) {
    setState(() {
      _saveBundle = _saveBundle.copyWith(settings: settings);
    });
    unawaited(GameFeedback.instance.syncSettings(settings));
    _persist();
  }

  Future<void> _resetProgress() async {
    setState(() {
      _saveBundle = SaveBundle(
        settings: _saveBundle.settings,
        unlockedLevelCount: 1,
        lastLevelIndex: 0,
        levelProgress: const {},
      );
    });
    await _persist();
  }

  void _completeLevel(LevelResult result) {
    final oldProgress = Map<int, LevelProgress>.from(_saveBundle.levelProgress);
    final existing = oldProgress[result.levelId];
    oldProgress[result.levelId] = LevelProgress(
      completed: true,
      bestScore: max(existing?.bestScore ?? 0, result.score),
      stars: max(existing?.stars ?? 0, result.stars),
      bestTimeBonus: max(existing?.bestTimeBonus ?? 0, result.timeBonus),
    );

    final nextUnlocked = _deriveUnlockedLevelCount(oldProgress);
    final nextLevelIndex = min(result.levelIndex + 1, nextUnlocked - 1);
    GameLog.info(
      'level.complete',
      'Completed level=${result.levelIndex + 1} score=${result.score} '
          'stars=${result.stars} unlocked=$nextUnlocked next=$nextLevelIndex',
    );

    setState(() {
      _saveBundle = _saveBundle.copyWith(
        unlockedLevelCount: nextUnlocked,
        lastLevelIndex: nextLevelIndex,
        levelProgress: oldProgress,
      );
    });
    _persist();
  }

  int get _continueLevelIndex {
    final stored = _saveBundle.lastLevelIndex.clamp(0, levels.length - 1);
    final progress = _saveBundle.levelProgress[levels[stored].id];
    if ((progress?.completed ?? false) &&
        stored + 1 < _saveBundle.unlockedLevelCount) {
      return stored + 1;
    }
    return min(stored, _saveBundle.unlockedLevelCount - 1);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 650),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
        final slide = Tween<Offset>(
          begin: const Offset(0.08, 0.02),
          end: Offset.zero,
        ).animate(fade);
        final scale = Tween<double>(begin: 0.96, end: 1).animate(fade);
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: slide,
            child: ScaleTransition(scale: scale, child: child),
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey(_screen),
        child: switch (_screen) {
          AppScreen.splash => SplashScreen(
            settings: _saveBundle.settings,
            onDone: () => _goTo(AppScreen.menu),
          ),
          AppScreen.menu => MainMenuScreen(
            settings: _saveBundle.settings,
            unlockedCount: _saveBundle.unlockedLevelCount,
            continueLevelIndex: _continueLevelIndex,
            onStart: () => _goToLevel(0),
            onContinue: () => _goToLevel(_continueLevelIndex),
            onLevels: () => _goTo(AppScreen.levels),
            onSettings: () => _goTo(AppScreen.settings),
            onAbout: () => _goTo(AppScreen.about),
          ),
          AppScreen.levels => LevelSelectScreen(
            settings: _saveBundle.settings,
            unlockedCount: _saveBundle.unlockedLevelCount,
            progressMap: _saveBundle.levelProgress,
            onBack: () => _goTo(AppScreen.menu),
            onPlayLevel: _goToLevel,
          ),
          AppScreen.settings => SettingsScreen(
            settings: _saveBundle.settings,
            onBack: () => _goTo(AppScreen.menu),
            onChanged: _updateSettings,
            onResetProgress: _resetProgress,
          ),
          AppScreen.about => AboutScreen(
            settings: _saveBundle.settings,
            onBack: () => _goTo(AppScreen.menu),
          ),
          AppScreen.game => GameplayScreen(
            key: ValueKey(levels[_selectedLevelIndex].id),
            level: levels[_selectedLevelIndex],
            settings: _saveBundle.settings,
            previousProgress:
                _saveBundle.levelProgress[levels[_selectedLevelIndex].id],
            onBackToMenu: () => _goTo(AppScreen.menu),
            onOpenLevels: () => _goTo(AppScreen.levels),
            onUpdateSettings: _updateSettings,
            onLevelCompleted: _completeLevel,
            onPlayLevel: _goToLevel,
            unlockedCount: _saveBundle.unlockedLevelCount,
          ),
        },
      ),
    );
  }
}

class AppSettings {
  const AppSettings({
    required this.soundOn,
    required this.musicOn,
    required this.animationsOn,
    required this.intenseTheme,
    required this.hardMode,
  });

  final bool soundOn;
  final bool musicOn;
  final bool animationsOn;
  final bool intenseTheme;
  final bool hardMode;

  AppSettings copyWith({
    bool? soundOn,
    bool? musicOn,
    bool? animationsOn,
    bool? intenseTheme,
    bool? hardMode,
  }) {
    return AppSettings(
      soundOn: soundOn ?? this.soundOn,
      musicOn: musicOn ?? this.musicOn,
      animationsOn: animationsOn ?? this.animationsOn,
      intenseTheme: intenseTheme ?? this.intenseTheme,
      hardMode: hardMode ?? this.hardMode,
    );
  }
}

class LevelProgress {
  const LevelProgress({
    required this.completed,
    required this.bestScore,
    required this.stars,
    required this.bestTimeBonus,
  });

  final bool completed;
  final int bestScore;
  final int stars;
  final int bestTimeBonus;
}

class SaveBundle {
  const SaveBundle({
    required this.settings,
    required this.unlockedLevelCount,
    required this.lastLevelIndex,
    required this.levelProgress,
  });

  final AppSettings settings;
  final int unlockedLevelCount;
  final int lastLevelIndex;
  final Map<int, LevelProgress> levelProgress;

  SaveBundle copyWith({
    AppSettings? settings,
    int? unlockedLevelCount,
    int? lastLevelIndex,
    Map<int, LevelProgress>? levelProgress,
  }) {
    return SaveBundle(
      settings: settings ?? this.settings,
      unlockedLevelCount: unlockedLevelCount ?? this.unlockedLevelCount,
      lastLevelIndex: lastLevelIndex ?? this.lastLevelIndex,
      levelProgress: levelProgress ?? this.levelProgress,
    );
  }
}

class GameStorage {
  static const _soundKey = 'sound_on';
  static const _musicKey = 'music_on';
  static const _animationsKey = 'animations_on';
  static const _themeKey = 'intense_theme';
  static const _hardModeKey = 'hard_mode';
  static const _unlockedKey = 'unlocked_level_count';
  static const _lastLevelKey = 'last_level_index';
  static const _scorePrefix = 'level_score_';
  static const _starsPrefix = 'level_stars_';
  static const _completePrefix = 'level_complete_';
  static const _timePrefix = 'level_time_bonus_';

  static Future<SaveBundle> load() async {
    final prefs = await SharedPreferences.getInstance();
    final progress = <int, LevelProgress>{};

    for (final level in levels) {
      final completed = prefs.getBool('$_completePrefix${level.id}') ?? false;
      final bestScore = prefs.getInt('$_scorePrefix${level.id}') ?? 0;
      final stars = prefs.getInt('$_starsPrefix${level.id}') ?? 0;
      final bestTimeBonus = prefs.getInt('$_timePrefix${level.id}') ?? 0;
      if (completed || bestScore > 0 || stars > 0) {
        progress[level.id] = LevelProgress(
          completed: completed,
          bestScore: bestScore,
          stars: stars,
          bestTimeBonus: bestTimeBonus,
        );
      }
    }

    final normalizedUnlocked = _deriveUnlockedLevelCount(progress);
    final storedLastLevel = prefs.getInt(_lastLevelKey) ?? 0;
    final normalizedLastLevel = storedLastLevel.clamp(
      0,
      normalizedUnlocked - 1,
    );
    GameLog.info(
      'storage.load',
      'Loaded progress: storedUnlocked=${prefs.getInt(_unlockedKey) ?? 1} '
          'normalizedUnlocked=$normalizedUnlocked storedLast=$storedLastLevel '
          'normalizedLast=$normalizedLastLevel',
    );

    return SaveBundle(
      settings: AppSettings(
        soundOn: prefs.getBool(_soundKey) ?? true,
        musicOn: prefs.getBool(_musicKey) ?? true,
        animationsOn: prefs.getBool(_animationsKey) ?? true,
        intenseTheme: prefs.getBool(_themeKey) ?? true,
        hardMode: prefs.getBool(_hardModeKey) ?? false,
      ),
      unlockedLevelCount: normalizedUnlocked,
      lastLevelIndex: normalizedLastLevel,
      levelProgress: progress,
    );
  }

  static Future<void> save(SaveBundle bundle) async {
    final prefs = await SharedPreferences.getInstance();
    final normalizedUnlocked = _deriveUnlockedLevelCount(bundle.levelProgress);
    final safeUnlocked = normalizedUnlocked;
    final safeLastLevel = bundle.lastLevelIndex.clamp(0, safeUnlocked - 1);
    GameLog.info(
      'storage.save',
      'Saving progress: requestedUnlocked=${bundle.unlockedLevelCount} '
          'safeUnlocked=$safeUnlocked last=$safeLastLevel',
    );
    await prefs.setBool(_soundKey, bundle.settings.soundOn);
    await prefs.setBool(_musicKey, bundle.settings.musicOn);
    await prefs.setBool(_animationsKey, bundle.settings.animationsOn);
    await prefs.setBool(_themeKey, bundle.settings.intenseTheme);
    await prefs.setBool(_hardModeKey, bundle.settings.hardMode);
    await prefs.setInt(_unlockedKey, safeUnlocked);
    await prefs.setInt(_lastLevelKey, safeLastLevel);

    for (final level in levels) {
      final progress = bundle.levelProgress[level.id];
      await prefs.setBool(
        '$_completePrefix${level.id}',
        progress?.completed ?? false,
      );
      await prefs.setInt('$_scorePrefix${level.id}', progress?.bestScore ?? 0);
      await prefs.setInt('$_starsPrefix${level.id}', progress?.stars ?? 0);
      await prefs.setInt(
        '$_timePrefix${level.id}',
        progress?.bestTimeBonus ?? 0,
      );
    }
  }
}

int _deriveUnlockedLevelCount(Map<int, LevelProgress> progress) {
  var unlocked = 1;
  for (var index = 0; index < levels.length; index++) {
    final levelId = levels[index].id;
    final completed = progress[levelId]?.completed ?? false;
    if (!completed) {
      break;
    }
    unlocked = min(levels.length, index + 2);
  }
  return unlocked;
}

class LevelDefinition {
  const LevelDefinition({
    required this.id,
    required this.word,
    required this.category,
    required this.difficulty,
    required this.clue,
    this.extraLetters = const [],
    this.fixedLetters = const {},
    this.timeLimitSeconds,
    this.baseScore = 1000,
  });

  final int id;
  final String word;
  final String category;
  final String difficulty;
  final String clue;
  final List<String> extraLetters;
  final Map<int, String> fixedLetters;
  final int? timeLimitSeconds;
  final int baseScore;

  String get upperWord => word.toUpperCase();
}

class LevelSeed {
  const LevelSeed(this.word, this.category);

  final String word;
  final String category;
}

final List<LevelDefinition> levels = _buildLevels();

List<LevelDefinition> _buildLevels() {
  return List<LevelDefinition>.generate(_levelSeeds.length, (index) {
    final seed = _levelSeeds[index];
    final word = seed.word.toUpperCase();
    final fixedLetters = _fixedLettersForWord(word, index);
    final extraLetters = _extraLettersForWord(word, index);
    final timedLevel = index >= 28;
    final timeLimit = timedLevel
        ? max(24, 66 - ((index ~/ 12) * 3) - (word.length > 6 ? 5 : 0))
        : null;

    return LevelDefinition(
      id: index + 1,
      word: seed.word.toLowerCase(),
      category: seed.category,
      difficulty: _difficultyForLevel(index),
      clue:
          '${seed.category} • ${word.length} letters. Decode the hidden English word.',
      extraLetters: extraLetters,
      fixedLetters: fixedLetters,
      timeLimitSeconds: timeLimit,
      baseScore: 920 + (word.length * 90) + (index * 14),
    );
  });
}

String _difficultyForLevel(int index) {
  if (index < 20) return 'Easy';
  if (index < 80) return 'Medium';
  if (index < 150) return 'Hard';
  return 'Expert';
}

Map<int, String> _fixedLettersForWord(String word, int index) {
  final fixed = <int, String>{};
  if (word.length >= 6 && index >= 8 && index % 3 == 0) {
    final firstIndex = (index + 1) % word.length;
    fixed[firstIndex] = word[firstIndex];
  }
  if (word.length >= 7 && index >= 70 && index % 4 == 0) {
    final secondIndex = (index + 3) % word.length;
    fixed[secondIndex] = word[secondIndex];
  }
  if (word.length >= 9 && index >= 140 && index % 5 == 0) {
    final thirdIndex = (index + 5) % word.length;
    fixed[thirdIndex] = word[thirdIndex];
  }
  return fixed;
}

List<String> _extraLettersForWord(String word, int index) {
  final bank = 'ETAOINSHRDLCUMWFGYPBVKJXQZ'.split('');
  final extras = <String>[];
  final targetCount = switch (index) {
    < 10 => 0,
    < 35 => 1,
    < 90 => 2,
    < 155 => 3,
    _ => 4,
  };

  var cursor = index;
  while (extras.length < targetCount) {
    final candidate = bank[cursor % bank.length];
    if (!word.contains(candidate) && !extras.contains(candidate)) {
      extras.add(candidate);
    }
    cursor += 3;
  }
  return extras;
}

const List<LevelSeed> _levelSeeds = [
  LevelSeed('cat', 'Animals'),
  LevelSeed('sun', 'Nature'),
  LevelSeed('cake', 'Food'),
  LevelSeed('blue', 'Colors'),
  LevelSeed('leaf', 'Nature'),
  LevelSeed('dog', 'Animals'),
  LevelSeed('map', 'Travel'),
  LevelSeed('book', 'School'),
  LevelSeed('moon', 'Space'),
  LevelSeed('song', 'Music'),
  LevelSeed('fox', 'Animals'),
  LevelSeed('rain', 'Nature'),
  LevelSeed('bread', 'Food'),
  LevelSeed('green', 'Colors'),
  LevelSeed('class', 'School'),
  LevelSeed('train', 'Travel'),
  LevelSeed('phone', 'Technology'),
  LevelSeed('orbit', 'Space'),
  LevelSeed('piano', 'Music'),
  LevelSeed('chair', 'Home'),
  LevelSeed('lion', 'Animals'),
  LevelSeed('river', 'Nature'),
  LevelSeed('apple', 'Food'),
  LevelSeed('amber', 'Colors'),
  LevelSeed('pencil', 'School'),
  LevelSeed('hotel', 'Travel'),
  LevelSeed('server', 'Technology'),
  LevelSeed('planet', 'Space'),
  LevelSeed('guitar', 'Music'),
  LevelSeed('window', 'Home'),
  LevelSeed('tiger', 'Animals'),
  LevelSeed('forest', 'Nature'),
  LevelSeed('pizza', 'Food'),
  LevelSeed('yellow', 'Colors'),
  LevelSeed('campus', 'School'),
  LevelSeed('ticket', 'Travel'),
  LevelSeed('signal', 'Technology'),
  LevelSeed('comet', 'Space'),
  LevelSeed('violin', 'Music'),
  LevelSeed('garden', 'Home'),
  LevelSeed('zebra', 'Animals'),
  LevelSeed('ocean', 'Nature'),
  LevelSeed('pasta', 'Food'),
  LevelSeed('violet', 'Colors'),
  LevelSeed('lesson', 'School'),
  LevelSeed('airport', 'Travel'),
  LevelSeed('robot', 'Technology'),
  LevelSeed('meteor', 'Space'),
  LevelSeed('rhythm', 'Music'),
  LevelSeed('kitchen', 'Home'),
  LevelSeed('panda', 'Animals'),
  LevelSeed('desert', 'Nature'),
  LevelSeed('cookie', 'Food'),
  LevelSeed('silver', 'Colors'),
  LevelSeed('report', 'School'),
  LevelSeed('journey', 'Travel'),
  LevelSeed('coding', 'Technology'),
  LevelSeed('nebula', 'Space'),
  LevelSeed('chorus', 'Music'),
  LevelSeed('candle', 'Home'),
  LevelSeed('rabbit', 'Animals'),
  LevelSeed('flower', 'Nature'),
  LevelSeed('coffee', 'Food'),
  LevelSeed('orange', 'Colors'),
  LevelSeed('school', 'School'),
  LevelSeed('luggage', 'Travel'),
  LevelSeed('laptop', 'Technology'),
  LevelSeed('saturn', 'Space'),
  LevelSeed('melody', 'Music'),
  LevelSeed('pillow', 'Home'),
  LevelSeed('dolphin', 'Animals'),
  LevelSeed('thunder', 'Nature'),
  LevelSeed('carrot', 'Food'),
  LevelSeed('indigo', 'Colors'),
  LevelSeed('grammar', 'School'),
  LevelSeed('passport', 'Travel'),
  LevelSeed('circuit', 'Technology'),
  LevelSeed('galaxy', 'Space'),
  LevelSeed('record', 'Music'),
  LevelSeed('mirror', 'Home'),
  LevelSeed('turtle', 'Animals'),
  LevelSeed('mountain', 'Nature'),
  LevelSeed('berry', 'Food'),
  LevelSeed('crimson', 'Colors'),
  LevelSeed('library', 'School'),
  LevelSeed('station', 'Travel'),
  LevelSeed('battery', 'Technology'),
  LevelSeed('cosmos', 'Space'),
  LevelSeed('concert', 'Music'),
  LevelSeed('blanket', 'Home'),
  LevelSeed('falcon', 'Animals'),
  LevelSeed('glacier', 'Nature'),
  LevelSeed('mango', 'Food'),
  LevelSeed('scarlet', 'Colors'),
  LevelSeed('notebook', 'School'),
  LevelSeed('shuttle', 'Travel'),
  LevelSeed('network', 'Technology'),
  LevelSeed('lunar', 'Space'),
  LevelSeed('singer', 'Music'),
  LevelSeed('shower', 'Home'),
  LevelSeed('otter', 'Animals'),
  LevelSeed('canyon', 'Nature'),
  LevelSeed('noodle', 'Food'),
  LevelSeed('bronze', 'Colors'),
  LevelSeed('teacher', 'School'),
  LevelSeed('harbor', 'Travel'),
  LevelSeed('tablet', 'Technology'),
  LevelSeed('asteroid', 'Space'),
  LevelSeed('speaker', 'Music'),
  LevelSeed('balcony', 'Home'),
  LevelSeed('eagle', 'Animals'),
  LevelSeed('meadow', 'Nature'),
  LevelSeed('tomato', 'Food'),
  LevelSeed('teal', 'Colors'),
  LevelSeed('student', 'School'),
  LevelSeed('subway', 'Travel'),
  LevelSeed('kernel', 'Technology'),
  LevelSeed('eclipse', 'Space'),
  LevelSeed('playlist', 'Music'),
  LevelSeed('doormat', 'Home'),
  LevelSeed('koala', 'Animals'),
  LevelSeed('breeze', 'Nature'),
  LevelSeed('butter', 'Food'),
  LevelSeed('ivory', 'Colors'),
  LevelSeed('science', 'School'),
  LevelSeed('runway', 'Travel'),
  LevelSeed('browser', 'Technology'),
  LevelSeed('gravity', 'Space'),
  LevelSeed('harmony', 'Music'),
  LevelSeed('bedroom', 'Home'),
  LevelSeed('monkey', 'Animals'),
  LevelSeed('island', 'Nature'),
  LevelSeed('cheese', 'Food'),
  LevelSeed('magenta', 'Colors'),
  LevelSeed('history', 'School'),
  LevelSeed('cruise', 'Travel'),
  LevelSeed('sensor', 'Technology'),
  LevelSeed('starlight', 'Space'),
  LevelSeed('tempo', 'Music'),
  LevelSeed('laundry', 'Home'),
  LevelSeed('parrot', 'Animals'),
  LevelSeed('volcano', 'Nature'),
  LevelSeed('cereal', 'Food'),
  LevelSeed('charcoal', 'Colors'),
  LevelSeed('algebra', 'School'),
  LevelSeed('compass', 'Travel'),
  LevelSeed('matrix', 'Technology'),
  LevelSeed('telescope', 'Space'),
  LevelSeed('anthem', 'Music'),
  LevelSeed('ceiling', 'Home'),
  LevelSeed('jaguar', 'Animals'),
  LevelSeed('valley', 'Nature'),
  LevelSeed('banana', 'Food'),
  LevelSeed('azure', 'Colors'),
  LevelSeed('diploma', 'School'),
  LevelSeed('voyage', 'Travel'),
  LevelSeed('quantum', 'Technology'),
  LevelSeed('universe', 'Space'),
  LevelSeed('studio', 'Music'),
  LevelSeed('hallway', 'Home'),
  LevelSeed('falcon', 'Animals'),
  LevelSeed('sunset', 'Nature'),
  LevelSeed('garlic', 'Food'),
  LevelSeed('maroon', 'Colors'),
  LevelSeed('journal', 'School'),
  LevelSeed('motel', 'Travel'),
  LevelSeed('archive', 'Technology'),
  LevelSeed('vacuum', 'Space'),
  LevelSeed('keyboard', 'Music'),
  LevelSeed('garage', 'Home'),
  LevelSeed('beaver', 'Animals'),
  LevelSeed('coral', 'Nature'),
  LevelSeed('honey', 'Food'),
  LevelSeed('lilac', 'Colors'),
  LevelSeed('recess', 'School'),
  LevelSeed('baggage', 'Travel'),
  LevelSeed('firewall', 'Technology'),
  LevelSeed('aurora', 'Space'),
  LevelSeed('acoustic', 'Music'),
  LevelSeed('chimney', 'Home'),
  LevelSeed('walrus', 'Animals'),
  LevelSeed('willow', 'Nature'),
  LevelSeed('muffin', 'Food'),
  LevelSeed('turquoise', 'Colors'),
  LevelSeed('locker', 'School'),
  LevelSeed('customs', 'Travel'),
  LevelSeed('console', 'Technology'),
  LevelSeed('solar', 'Space'),
  LevelSeed('remix', 'Music'),
  LevelSeed('cabinet', 'Home'),
  LevelSeed('badger', 'Animals'),
  LevelSeed('storm', 'Nature'),
  LevelSeed('walnut', 'Food'),
  LevelSeed('emerald', 'Colors'),
  LevelSeed('syllabus', 'School'),
  LevelSeed('transit', 'Travel'),
  LevelSeed('virtual', 'Technology'),
  LevelSeed('capsule', 'Space'),
  LevelSeed('octave', 'Music'),
  LevelSeed('rooftop', 'Home'),
];

class LevelResult {
  const LevelResult({
    required this.levelId,
    required this.levelIndex,
    required this.score,
    required this.stars,
    required this.timeBonus,
  });

  final int levelId;
  final int levelIndex;
  final int score;
  final int stars;
  final int timeBonus;
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.settings, required this.onDone});

  final AppSettings settings;
  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _progress = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    _timer = Timer.periodic(const Duration(milliseconds: 80), (timer) {
      setState(() => _progress = min(1, _progress + 0.04));
      if (_progress >= 1) {
        _timer?.cancel();
        Future<void>.delayed(const Duration(milliseconds: 300), widget.onDone);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GameSurface(
      settings: widget.settings,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                final t = Curves.easeInOut.transform(_controller.value);
                return Transform.scale(scale: 0.96 + (t * 0.08), child: child);
              },
              child: GlassPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 26,
                ),
                glowColor: const Color(0xFF57E7FF),
                child: Column(
                  children: [
                    Text(
                      'AETHER',
                      style: TextStyle(
                        fontSize: 18,
                        letterSpacing: 8,
                        color: Colors.white.withValues(alpha: 0.85),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ShaderMask(
                      shaderCallback: (bounds) {
                        return const LinearGradient(
                          colors: [
                            Color(0xFFEAFBFF),
                            Color(0xFF88EEFF),
                            Color(0xFF5A75FF),
                          ],
                        ).createShader(bounds);
                      },
                      child: const Text(
                        'LEXICON',
                        style: TextStyle(
                          fontSize: 42,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 6,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Future word systems booting',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.white.withValues(alpha: 0.74),
                        letterSpacing: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: 240,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  valueColor: const AlwaysStoppedAnimation(Color(0xFF53D5FF)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '${(_progress * 100).round()}%',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.88),
                letterSpacing: 3,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({
    super.key,
    required this.settings,
    required this.unlockedCount,
    required this.continueLevelIndex,
    required this.onStart,
    required this.onContinue,
    required this.onLevels,
    required this.onSettings,
    required this.onAbout,
  });

  final AppSettings settings;
  final int unlockedCount;
  final int continueLevelIndex;
  final VoidCallback onStart;
  final VoidCallback onContinue;
  final VoidCallback onLevels;
  final VoidCallback onSettings;
  final VoidCallback onAbout;

  bool get _showExitButton =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
    return GameSurface(
      settings: settings,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 760;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 36,
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    GlassPanel(
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: compact ? 18 : 24,
                      ),
                      width: min(constraints.maxWidth, 620.0),
                      glowColor: const Color(0xFF64F0FF),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              color: Colors.white.withValues(alpha: 0.08),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.18),
                              ),
                            ),
                            child: Text(
                              'Premium Futuristic Word Puzzle',
                              style: TextStyle(
                                fontSize: 12,
                                letterSpacing: 2.6,
                                color: Colors.white.withValues(alpha: 0.8),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'AETHER',
                            style: TextStyle(
                              fontSize: 18,
                              letterSpacing: 10,
                              color: Color(0xFF9FE9FF),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [
                                Color(0xFFF7FCFF),
                                Color(0xFF9EEBFF),
                                Color(0xFF6D8EFF),
                              ],
                            ).createShader(bounds),
                            child: const Text(
                              'LEXICON',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 44,
                                letterSpacing: 6,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Build words. Unlock constellations of vocabulary. '
                            'Master glowing puzzle cells across 200 handcrafted levels.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.45,
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            alignment: WrapAlignment.center,
                            children: [
                              _InfoChip(
                                icon: Icons.auto_awesome,
                                label:
                                    '$unlockedCount / ${levels.length} unlocked',
                              ),
                              _InfoChip(
                                icon: Icons.bolt,
                                label:
                                    'Continue at level ${continueLevelIndex + 1}',
                              ),
                              _InfoChip(
                                icon: Icons.style,
                                label: 'Glass neon interface',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        children: [
                          MenuButton(
                            label: 'Start Game',
                            icon: Icons.play_arrow_rounded,
                            onPressed: onStart,
                            primary: true,
                          ),
                          const SizedBox(height: 12),
                          MenuButton(
                            label: 'Continue',
                            icon: Icons.flash_on_rounded,
                            onPressed: onContinue,
                          ),
                          const SizedBox(height: 12),
                          MenuButton(
                            label: 'Levels',
                            icon: Icons.grid_view_rounded,
                            onPressed: onLevels,
                          ),
                          const SizedBox(height: 12),
                          MenuButton(
                            label: 'Settings',
                            icon: Icons.tune_rounded,
                            onPressed: onSettings,
                          ),
                          const SizedBox(height: 12),
                          MenuButton(
                            label: 'About',
                            icon: Icons.info_outline_rounded,
                            onPressed: onAbout,
                          ),
                          if (_showExitButton) ...[
                            const SizedBox(height: 12),
                            MenuButton(
                              label: 'Exit',
                              icon: Icons.close_rounded,
                              onPressed: SystemNavigator.pop,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class LevelSelectScreen extends StatelessWidget {
  const LevelSelectScreen({
    super.key,
    required this.settings,
    required this.unlockedCount,
    required this.progressMap,
    required this.onBack,
    required this.onPlayLevel,
  });

  final AppSettings settings;
  final int unlockedCount;
  final Map<int, LevelProgress> progressMap;
  final VoidCallback onBack;
  final ValueChanged<int> onPlayLevel;

  @override
  Widget build(BuildContext context) {
    return GameSurface(
      settings: settings,
      child: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Levels',
              subtitle:
                  '${levels.length} handcrafted stages across 10 categories',
              onBack: onBack,
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 0.72,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                ),
                itemCount: levels.length,
                itemBuilder: (context, index) {
                  final level = levels[index];
                  final unlocked = index < unlockedCount;
                  final progress = progressMap[level.id];
                  return LevelCard(
                    level: level,
                    levelNumber: index + 1,
                    unlocked: unlocked,
                    progress: progress,
                    highlight: index == unlockedCount - 1,
                    onPressed: unlocked ? () => onPlayLevel(index) : null,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    required this.onBack,
    required this.onChanged,
    required this.onResetProgress,
  });

  final AppSettings settings;
  final VoidCallback onBack;
  final ValueChanged<AppSettings> onChanged;
  final Future<void> Function() onResetProgress;

  Future<void> _confirmReset(BuildContext context) async {
    final reset =
        await showDialog<bool>(
          context: context,
          barrierDismissible: true,
          builder: (context) {
            return AlertDialog(
              backgroundColor: const Color(0xFF10182C),
              title: const Text('Reset progress?'),
              content: const Text(
                'This clears unlocked levels, stars, and saved scores.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Reset'),
                ),
              ],
            );
          },
        ) ??
        false;

    if (reset) {
      await onResetProgress();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Progress reset successfully.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GameSurface(
      settings: settings,
      child: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'Settings',
              subtitle: 'Tune the interface and challenge level',
              onBack: onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                children: [
                  GlassPanel(
                    child: Column(
                      children: [
                        SettingsToggleTile(
                          title: 'Sound Effects',
                          subtitle:
                              'Hooks for taps, correct answers, and mistakes',
                          value: settings.soundOn,
                          onChanged: (value) =>
                              onChanged(settings.copyWith(soundOn: value)),
                        ),
                        SettingsToggleTile(
                          title: 'Music',
                          subtitle:
                              'Turns the shared background soundtrack on or off',
                          value: settings.musicOn,
                          onChanged: (value) =>
                              onChanged(settings.copyWith(musicOn: value)),
                        ),
                        SettingsToggleTile(
                          title: 'Animations',
                          subtitle: 'Turn motion and pulsing effects on or off',
                          value: settings.animationsOn,
                          onChanged: (value) =>
                              onChanged(settings.copyWith(animationsOn: value)),
                        ),
                        SettingsToggleTile(
                          title: 'Theme Intensity',
                          subtitle: 'Boost glass glow and neon contrast',
                          value: settings.intenseTheme,
                          onChanged: (value) =>
                              onChanged(settings.copyWith(intenseTheme: value)),
                        ),
                        SettingsToggleTile(
                          title: 'Hard Mode',
                          subtitle: 'Fewer safe mistakes and tighter scoring',
                          value: settings.hardMode,
                          onChanged: (value) =>
                              onChanged(settings.copyWith(hardMode: value)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Save Data',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Settings, unlocked levels, best scores, and stars are '
                          'saved automatically on this device.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.76),
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.tonal(
                          onPressed: () => _confirmReset(context),
                          child: const Text('Reset Progress'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, required this.settings, required this.onBack});

  final AppSettings settings;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return GameSurface(
      settings: settings,
      child: SafeArea(
        child: Column(
          children: [
            ScreenHeader(
              title: 'About',
              subtitle: 'A polished English word puzzle prototype',
              onBack: onBack,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                children: const [
                  AboutPanel(
                    title: 'Game Description',
                    body:
                        'AETHER Lexicon is a stylish word puzzle where players build '
                        'English vocabulary using glowing futuristic cells and a '
                        'dynamic glassmorphism interface.',
                  ),
                  SizedBox(height: 16),
                  AboutPanel(
                    title: 'How To Play',
                    body:
                        'Tap or drag letter tiles into the transparent puzzle cells. '
                        'Use hints when you get stuck, shuffle to remix the tray, and '
                        'finish quickly for higher scores and more stars.',
                  ),
                  SizedBox(height: 16),
                  AboutPanel(
                    title: 'Credits',
                    body:
                        'Design, gameplay loop, and visuals are generated entirely in '
                        'Flutter widgets and painters. Replace this section with your '
                        'studio, artist, or publisher credits when needed.',
                  ),
                  SizedBox(height: 16),
                  AboutPanel(
                    title: 'Version',
                    body: 'Version 1.0.0 placeholder',
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GameplayScreen extends StatefulWidget {
  const GameplayScreen({
    super.key,
    required this.level,
    required this.settings,
    required this.previousProgress,
    required this.onBackToMenu,
    required this.onOpenLevels,
    required this.onUpdateSettings,
    required this.onLevelCompleted,
    required this.onPlayLevel,
    required this.unlockedCount,
  });

  final LevelDefinition level;
  final AppSettings settings;
  final LevelProgress? previousProgress;
  final VoidCallback onBackToMenu;
  final VoidCallback onOpenLevels;
  final ValueChanged<AppSettings> onUpdateSettings;
  final ValueChanged<LevelResult> onLevelCompleted;
  final ValueChanged<int> onPlayLevel;
  final int unlockedCount;

  @override
  State<GameplayScreen> createState() => _GameplayScreenState();
}

class _GameplayScreenState extends State<GameplayScreen>
    with TickerProviderStateMixin {
  late final AnimationController _shakeController;
  late final AnimationController _pulseController;
  late final AnimationController _celebrationController;

  late List<SlotState> _slots;
  late List<LetterTileData> _tiles;
  late int _remainingSeconds;
  late int _lives;
  late DateTime _startTime;

  Timer? _timer;
  bool _paused = false;
  bool _solved = false;
  bool _failed = false;
  bool _showCompletion = false;
  bool _showFailure = false;
  bool _showRewardAd = false;
  bool _showAdRecovery = false;
  bool _allowRetryAfterFailure = true;
  bool _rewardAdUsed = false;
  bool _rewardAdLoading = false;
  bool _rewardAdAvailable = false;
  bool _courtesyContinueUsed = false;
  int _score = 0;
  int _mistakes = 0;
  int _hintsUsed = 0;
  int _timeBonus = 0;
  String _adRecoveryMessage =
      'Rewarded ad could not restore lives for this run.';
  String _failureMessage = 'Try again.';

  @override
  void initState() {
    super.initState();
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
    _celebrationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _startLevel();
  }

  @override
  void didUpdateWidget(covariant GameplayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.level.id != widget.level.id ||
        oldWidget.settings.hardMode != widget.settings.hardMode) {
      _startLevel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _shakeController.dispose();
    _pulseController.dispose();
    _celebrationController.dispose();
    super.dispose();
  }

  void _startLevel() {
    _timer?.cancel();
    _solved = false;
    _failed = false;
    _showCompletion = false;
    _showFailure = false;
    _showRewardAd = false;
    _showAdRecovery = false;
    _allowRetryAfterFailure = true;
    _rewardAdUsed = false;
    _rewardAdLoading = false;
    _rewardAdAvailable = false;
    _courtesyContinueUsed = false;
    _score = 0;
    _mistakes = 0;
    _hintsUsed = 0;
    _timeBonus = 0;
    _remainingSeconds = widget.level.timeLimitSeconds ?? 0;
    _lives = _baseLifeCount;
    _startTime = DateTime.now();
    _buildSlots();
    _buildTiles();
    GameLog.info(
      'level.state',
      'Starting level=${widget.level.id} lives=$_lives hardMode=${widget.settings.hardMode}',
    );
    unawaited(RewardedLifeService.instance.preload());
    if (widget.level.timeLimitSeconds != null) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_paused || _solved || _failed || _showRewardAd) {
          return;
        }
        if (_remainingSeconds > 0) {
          setState(() => _remainingSeconds--);
        }
        if (_remainingSeconds <= 0) {
          _triggerFailure('Time faded out. Try a faster path.');
        }
      });
    }
    if (mounted) {
      setState(() {});
    }
  }

  int get _baseLifeCount => widget.settings.hardMode ? 2 : 3;

  void _buildSlots() {
    final letters = widget.level.upperWord.split('');
    _slots = List.generate(letters.length, (index) {
      final fixed = widget.level.fixedLetters[index];
      return SlotState(
        correctLetter: letters[index],
        currentLetter: fixed,
        tileId: null,
        locked: fixed != null,
        fixed: fixed != null,
      );
    });
  }

  void _buildTiles() {
    final bank = <String>[];
    final letters = widget.level.upperWord.split('');
    for (var i = 0; i < letters.length; i++) {
      if (!widget.level.fixedLetters.containsKey(i)) {
        bank.add(letters[i]);
      }
    }
    bank.addAll(widget.level.extraLetters.map((e) => e.toUpperCase()));
    bank.shuffle(Random(widget.level.id * 97));
    _tiles = List.generate(
      bank.length,
      (index) => LetterTileData(id: index, letter: bank[index], used: false),
    );
  }

  void _togglePause() {
    if (_solved || _failed) return;
    unawaited(GameFeedback.instance.tap());
    setState(() => _paused = !_paused);
  }

  void _shuffleTiles() {
    if (_solved || _failed) return;
    unawaited(GameFeedback.instance.tap());
    setState(() {
      final rng = Random(DateTime.now().microsecondsSinceEpoch);
      _tiles.shuffle(rng);
    });
  }

  void _resetWord() {
    if (_solved || _failed) return;
    unawaited(GameFeedback.instance.tap());
    _resetBoardState();
  }

  void _resetBoardState() {
    setState(() {
      for (final slot in _slots) {
        if (slot.fixed ||
            slot.locked &&
                slot.currentLetter == slot.correctLetter &&
                slot.tileId == null) {
          continue;
        }
        if (slot.tileId != null) {
          final tileIndex = _tiles.indexWhere((tile) => tile.id == slot.tileId);
          if (tileIndex != -1) {
            _tiles[tileIndex] = _tiles[tileIndex].copyWith(used: false);
          }
        }
        slot
          ..currentLetter = null
          ..tileId = null
          ..locked = false;
      }
      for (final entry in widget.level.fixedLetters.entries) {
        _slots[entry.key]
          ..currentLetter = entry.value
          ..locked = true
          ..fixed = true;
      }
    });
  }

  void _removeFromSlot(int slotIndex) {
    final slot = _slots[slotIndex];
    if (slot.fixed ||
        slot.locked && slot.tileId == null ||
        _solved ||
        _failed) {
      return;
    }
    unawaited(GameFeedback.instance.tap());
    setState(() {
      if (slot.tileId != null) {
        final tileIndex = _tiles.indexWhere((tile) => tile.id == slot.tileId);
        if (tileIndex != -1) {
          _tiles[tileIndex] = _tiles[tileIndex].copyWith(used: false);
        }
      }
      slot
        ..currentLetter = null
        ..tileId = null
        ..locked = false;
    });
  }

  void _placeByTap(int tileId) {
    if (_solved || _failed) return;
    final slotIndex = _slots.indexWhere(
      (slot) => !slot.locked && slot.currentLetter == null,
    );
    if (slotIndex != -1) {
      _placeTile(tileId, slotIndex);
    }
  }

  void _placeTile(int tileId, int slotIndex) {
    final slot = _slots[slotIndex];
    final tileIndex = _tiles.indexWhere((tile) => tile.id == tileId);
    if (tileIndex == -1 ||
        _tiles[tileIndex].used ||
        slot.locked ||
        slot.currentLetter != null ||
        _solved ||
        _failed) {
      return;
    }

    unawaited(GameFeedback.instance.tap());
    setState(() {
      _tiles[tileIndex] = _tiles[tileIndex].copyWith(used: true);
      slot.currentLetter = _tiles[tileIndex].letter;
      slot.tileId = tileId;
    });

    if (_slots.every((slot) => slot.currentLetter != null)) {
      Future<void>.delayed(const Duration(milliseconds: 180), _validateWord);
    }
  }

  void _useHint() {
    if (_solved || _failed) return;
    final slotIndex = _slots.indexWhere(
      (slot) => !slot.fixed && slot.currentLetter != slot.correctLetter,
    );
    if (slotIndex == -1) {
      return;
    }

    unawaited(GameFeedback.instance.hint());
    setState(() {
      _hintsUsed++;
      final slot = _slots[slotIndex];
      if (slot.tileId != null) {
        final tileIndex = _tiles.indexWhere((tile) => tile.id == slot.tileId);
        if (tileIndex != -1) {
          _tiles[tileIndex] = _tiles[tileIndex].copyWith(used: false);
        }
      }
      slot
        ..currentLetter = slot.correctLetter
        ..tileId = null
        ..locked = true;
    });

    if (_slots.every((slot) => slot.currentLetter != null)) {
      Future<void>.delayed(const Duration(milliseconds: 180), _validateWord);
    }
  }

  void _validateWord() {
    if (_solved || _failed) return;
    final builtWord = _slots.map((slot) => slot.currentLetter ?? '').join();
    if (builtWord == widget.level.upperWord) {
      _completeLevel();
      return;
    }

    _mistakes++;
    _lives--;
    unawaited(GameFeedback.instance.failure());
    GameLog.info(
      'level.state',
      'Wrong answer on level=${widget.level.id} mistakes=$_mistakes lives=$_lives',
    );
    _shakeController.forward(from: 0);
    if (_lives <= 0) {
      _offerRewardedContinue();
      return;
    }

    _resetBoardState();
  }

  void _completeLevel() {
    _timer?.cancel();
    final elapsedSeconds = DateTime.now().difference(_startTime).inSeconds;
    final timeLimit = widget.level.timeLimitSeconds;
    _timeBonus = timeLimit == null
        ? max(0, 300 - (elapsedSeconds * 12))
        : max(0, _remainingSeconds * 18);
    final hintPenalty = _hintsUsed * 110;
    final mistakePenalty = _mistakes * 80;
    _score = widget.level.baseScore + _timeBonus - hintPenalty - mistakePenalty;
    _score = max(_score, 200);
    final stars = _calculateStars(_score);

    widget.onLevelCompleted(
      LevelResult(
        levelId: widget.level.id,
        levelIndex: levels.indexWhere((level) => level.id == widget.level.id),
        score: _score,
        stars: stars,
        timeBonus: _timeBonus,
      ),
    );

    setState(() {
      _solved = true;
      _showCompletion = true;
    });
    unawaited(GameFeedback.instance.success());
    _celebrationController.forward(from: 0);
  }

  int _calculateStars(int score) {
    if (_hintsUsed == 0 &&
        _mistakes == 0 &&
        score >= widget.level.baseScore + 220) {
      return 3;
    }
    if (score >= widget.level.baseScore - 50) {
      return 3;
    }
    if (score >= widget.level.baseScore - 220) {
      return 2;
    }
    return 1;
  }

  Future<void> _offerRewardedContinue() async {
    if (_rewardAdUsed) {
      _triggerFailure('The word field destabilized. Recharge and retry.');
      return;
    }

    GameLog.info(
      'ads.flow',
      'Out of lives on level=${widget.level.id}. ready=${RewardedLifeService.instance.isReady}',
    );
    setState(() {
      _showRewardAd = true;
      _showAdRecovery = false;
      _rewardAdLoading = true;
      _rewardAdAvailable = RewardedLifeService.instance.isReady;
    });

    final loaded = await RewardedLifeService.instance.ensureLoaded();
    if (!mounted || !_showRewardAd) return;
    setState(() {
      _rewardAdLoading = false;
      _rewardAdAvailable = loaded;
    });
    if (!loaded) {
      _showAdRecoveryOptions(
        RewardedLifeService.instance.lastLoadFailure == null
            ? 'Rewarded ad is unavailable right now.'
            : 'Rewarded ad failed to load. ${RewardedLifeService.instance.lastLoadFailure}',
      );
    }
  }

  Future<void> _claimRewardedLives() async {
    if (!_rewardAdAvailable) {
      _showAdRecoveryOptions(
        RewardedLifeService.instance.lastLoadFailure == null
            ? 'Rewarded ad is unavailable right now.'
            : 'Rewarded ad failed to load. ${RewardedLifeService.instance.lastLoadFailure}',
      );
      return;
    }
    setState(() => _rewardAdLoading = true);
    final outcome = await RewardedLifeService.instance.show(
      onRewarded: _grantRewardedLives,
      onDismissed: () {
        if (mounted && !_rewardAdUsed) {
          _showAdRecoveryOptions(
            'Rewarded ad was closed before the reward landed.',
          );
        }
      },
    );
    if (!mounted) return;
    setState(() => _rewardAdLoading = false);
    switch (outcome) {
      case RewardedAdShowOutcome.rewarded:
        return;
      case RewardedAdShowOutcome.dismissed:
        return;
      case RewardedAdShowOutcome.failedToShow:
        _showAdRecoveryOptions('Rewarded ad failed to show on this device.');
        return;
      case RewardedAdShowOutcome.unavailable:
        _showAdRecoveryOptions('Rewarded ad is no longer available.');
        return;
      case RewardedAdShowOutcome.timedOut:
        _showAdRecoveryOptions('Rewarded ad timed out before completing.');
        return;
    }
  }

  void _grantRewardedLives() {
    unawaited(GameFeedback.instance.success());
    if (!mounted) return;
    GameLog.info('ads.flow', 'Reward granted on level=${widget.level.id}');
    setState(() {
      _rewardAdUsed = true;
      _showRewardAd = false;
      _showAdRecovery = false;
      _lives = _baseLifeCount;
    });
    _resetBoardState();
  }

  void _showAdRecoveryOptions(String message) {
    if (!mounted) return;
    GameLog.info('ads.flow', 'Showing ad recovery options: $message');
    setState(() {
      _showRewardAd = false;
      _showAdRecovery = true;
      _rewardAdLoading = false;
      _adRecoveryMessage = message;
    });
  }

  void _continueWithoutAd() {
    if (_courtesyContinueUsed) {
      _triggerFailure(
        'No more courtesy continues remain for this run.',
        allowRetry: true,
      );
      return;
    }
    GameLog.info(
      'ads.flow',
      'Granting courtesy continue on level=${widget.level.id}',
    );
    setState(() {
      _courtesyContinueUsed = true;
      _showAdRecovery = false;
      _showRewardAd = false;
      _lives = _baseLifeCount;
    });
    _resetBoardState();
  }

  void _triggerFailure(String message, {bool allowRetry = true}) {
    _timer?.cancel();
    unawaited(GameFeedback.instance.failure());
    GameLog.info(
      'level.failure',
      'Failing level=${widget.level.id} allowRetry=$allowRetry message=$message',
    );
    setState(() {
      _failed = true;
      _showFailure = true;
      _showRewardAd = false;
      _showAdRecovery = false;
      _allowRetryAfterFailure = allowRetry;
      _failureMessage = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final levelNumber =
        levels.indexWhere((level) => level.id == widget.level.id) + 1;
    final stars = widget.previousProgress?.stars ?? 0;

    return GameSurface(
      settings: widget.settings,
      child: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
                  child: Row(
                    children: [
                      IconButton.filledTonal(
                        onPressed: widget.onOpenLevels,
                        icon: const Icon(Icons.grid_view_rounded),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Level $levelNumber',
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.5,
                              ),
                            ),
                            Text(
                              '${widget.level.category}  •  ${widget.level.difficulty}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                letterSpacing: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton.filledTonal(
                        onPressed: _togglePause,
                        icon: Icon(
                          _paused
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: StatGlass(
                          label: 'Score',
                          value: '$_score',
                          icon: Icons.bolt_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatGlass(
                          label: 'Lives',
                          value: '$_lives',
                          icon: Icons.favorite_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: StatGlass(
                          label: widget.level.timeLimitSeconds == null
                              ? 'Hints'
                              : 'Timer',
                          value: widget.level.timeLimitSeconds == null
                              ? '${max(0, 3 - _hintsUsed)}'
                              : '${_remainingSeconds}s',
                          icon: widget.level.timeLimitSeconds == null
                              ? Icons.lightbulb_rounded
                              : Icons.timer_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 26),
                    child: Column(
                      children: [
                        GlassPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.stars_rounded,
                                    color: Color(0xFF97F4FF),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      widget.level.clue,
                                      style: TextStyle(
                                        fontSize: 15,
                                        height: 1.45,
                                        color: Colors.white.withValues(
                                          alpha: 0.84,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Text(
                                    'Best stars: ',
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.66,
                                      ),
                                    ),
                                  ),
                                  StarRow(stars: stars),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        AnimatedBuilder(
                          animation: _shakeController,
                          builder: (context, child) {
                            final shake =
                                sin(_shakeController.value * pi * 8) *
                                (1 - _shakeController.value) *
                                11;
                            return Transform.translate(
                              offset: Offset(shake, 0),
                              child: child,
                            );
                          },
                          child: GlassPanel(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 18,
                            ),
                            glowColor: _solved
                                ? const Color(0xFF7CFFCB)
                                : const Color(0xFF62E8FF),
                            child: Column(
                              children: [
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    const spacing = 10.0;
                                    final width = constraints.maxWidth;
                                    final cellsPerRow = _slots.length > 7
                                        ? 5
                                        : _slots.length;
                                    final cellWidth =
                                        (width -
                                            ((cellsPerRow - 1) * spacing)) /
                                        cellsPerRow;
                                    return Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: spacing,
                                      runSpacing: spacing,
                                      children: List.generate(_slots.length, (
                                        index,
                                      ) {
                                        return SizedBox(
                                          width: min(cellWidth, 66.0),
                                          child: WordSlotCell(
                                            slot: _slots[index],
                                            pulseAnimation: _pulseController,
                                            animationsOn:
                                                widget.settings.animationsOn,
                                            onTap: () => _removeFromSlot(index),
                                            onAcceptTile: (tileId) =>
                                                _placeTile(tileId, index),
                                          ),
                                        );
                                      }),
                                    );
                                  },
                                ),
                                const SizedBox(height: 18),
                                Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    for (final tile in _tiles)
                                      LetterTile(
                                        tile: tile,
                                        onTap: tile.used
                                            ? null
                                            : () => _placeByTap(tile.id),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            ActionGlassButton(
                              label: 'Hint',
                              icon: Icons.lightbulb_rounded,
                              accent: const Color(0xFF63F7D1),
                              onPressed: (_hintsUsed >= 3 || _solved || _failed)
                                  ? null
                                  : _useHint,
                            ),
                            ActionGlassButton(
                              label: 'Shuffle',
                              icon: Icons.shuffle_rounded,
                              accent: const Color(0xFF6EE0FF),
                              onPressed: _shuffleTiles,
                            ),
                            ActionGlassButton(
                              label: 'Reset',
                              icon: Icons.refresh_rounded,
                              accent: const Color(0xFFFFB86F),
                              onPressed: _resetWord,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_paused)
              PauseOverlay(
                settings: widget.settings,
                onResume: _togglePause,
                onRestart: () {
                  setState(() => _paused = false);
                  _startLevel();
                },
                onBackToMenu: widget.onBackToMenu,
                onToggleSound: (value) => widget.onUpdateSettings(
                  widget.settings.copyWith(soundOn: value),
                ),
                onToggleMusic: (value) => widget.onUpdateSettings(
                  widget.settings.copyWith(musicOn: value),
                ),
              ),
            if (_showCompletion)
              CompletionOverlay(
                controller: _celebrationController,
                score: _score,
                timeBonus: _timeBonus,
                hintsUsed: _hintsUsed,
                stars: _calculateStars(_score),
                onReplay: () {
                  setState(() => _showCompletion = false);
                  _startLevel();
                },
                onNext: () {
                  final nextIndex =
                      levels.indexWhere(
                        (level) => level.id == widget.level.id,
                      ) +
                      1;
                  if (nextIndex < levels.length) {
                    widget.onPlayLevel(nextIndex);
                  } else {
                    widget.onBackToMenu();
                  }
                },
              ),
            if (_showRewardAd)
              RewardedAdOverlay(
                isLoading: _rewardAdLoading,
                adAvailable: _rewardAdAvailable,
                onClaim: _rewardAdLoading ? null : _claimRewardedLives,
                onSkip: () => _showAdRecoveryOptions(
                  'Rewarded ad was skipped before it could restore lives.',
                ),
              ),
            if (_showAdRecovery)
              AdRecoveryOverlay(
                message: _adRecoveryMessage,
                canRetryLoad: !_rewardAdLoading,
                canContinue: !_courtesyContinueUsed,
                onRetryLoad: () => _offerRewardedContinue(),
                onContinue: _continueWithoutAd,
                onBackToLevels: widget.onOpenLevels,
              ),
            if (_showFailure)
              FailureOverlay(
                message: _failureMessage,
                canRetry: _allowRetryAfterFailure,
                onRetry: _allowRetryAfterFailure
                    ? () {
                        setState(() => _showFailure = false);
                        _startLevel();
                      }
                    : null,
                onBackToLevels: widget.onOpenLevels,
              ),
          ],
        ),
      ),
    );
  }
}

class SlotState {
  SlotState({
    required this.correctLetter,
    required this.currentLetter,
    required this.tileId,
    required this.locked,
    required this.fixed,
  });

  final String correctLetter;
  String? currentLetter;
  int? tileId;
  bool locked;
  bool fixed;
}

class LetterTileData {
  const LetterTileData({
    required this.id,
    required this.letter,
    required this.used,
  });

  final int id;
  final String letter;
  final bool used;

  LetterTileData copyWith({bool? used}) {
    return LetterTileData(id: id, letter: letter, used: used ?? this.used);
  }
}

class GameSurface extends StatelessWidget {
  const GameSurface({super.key, required this.settings, required this.child});

  final AppSettings settings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          AnimatedBackdrop(intenseTheme: settings.intenseTheme),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: settings.intenseTheme
                      ? [
                          const Color(0xFF050814),
                          const Color(0xFF07162E),
                          const Color(0xFF120D23),
                        ]
                      : [
                          const Color(0xFF081018),
                          const Color(0xFF0C1A26),
                          const Color(0xFF111828),
                        ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.72, -0.78),
                    radius: 1.2,
                    colors: [
                      const Color(0xFF5BD4FF).withValues(alpha: 0.18),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class AnimatedBackdrop extends StatefulWidget {
  const AnimatedBackdrop({super.key, required this.intenseTheme});

  final bool intenseTheme;

  @override
  State<AnimatedBackdrop> createState() => _AnimatedBackdropState();
}

class _AnimatedBackdropState extends State<AnimatedBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          painter: FuturisticBackdropPainter(
            progress: _controller.value,
            intenseTheme: widget.intenseTheme,
          ),
          child: child,
        );
      },
      child: const SizedBox.expand(),
    );
  }
}

class FuturisticBackdropPainter extends CustomPainter {
  FuturisticBackdropPainter({
    required this.progress,
    required this.intenseTheme,
  });

  final double progress;
  final bool intenseTheme;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(
        0xFF9FEAFF,
      ).withValues(alpha: intenseTheme ? 0.14 : 0.08);

    final glowPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = const Color(
        0xFF5EE4FF,
      ).withValues(alpha: intenseTheme ? 0.18 : 0.11)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60);

    canvas.drawCircle(
      Offset(size.width * 0.18, size.height * 0.22),
      size.shortestSide * 0.15,
      glowPaint,
    );
    canvas.drawCircle(
      Offset(size.width * 0.86, size.height * 0.72),
      size.shortestSide * 0.18,
      glowPaint..color = const Color(0xFF7B74FF).withValues(alpha: 0.13),
    );

    final cellPaint = Paint()
      ..style = PaintingStyle.fill
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.01),
        ],
      ).createShader(Offset.zero & size);

    for (var i = 0; i < 18; i++) {
      final x = (i % 6) * (size.width / 5.4) - 40;
      final y = (i ~/ 6) * 180 + sin((progress * 2 * pi) + (i * 0.7)) * 24;
      final rect = Rect.fromLTWH(x, y + 60, 110, 110);
      final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(26));
      canvas.save();
      canvas.translate(rect.center.dx, rect.center.dy);
      canvas.rotate((sin(progress * 2 * pi + i) * 0.05));
      canvas.translate(-rect.center.dx, -rect.center.dy);
      canvas.drawRRect(rrect, cellPaint);
      canvas.drawRRect(rrect, gridPaint);
      canvas.restore();
    }

    final particlePaint = Paint()
      ..style = PaintingStyle.fill
      ..color = Colors.white.withValues(alpha: 0.32);

    for (var i = 0; i < 36; i++) {
      final dx = ((i * 73.0) + (progress * size.width * 1.4)) % size.width;
      final dy =
          (((i * 41.0) + (progress * size.height * 0.8)) % (size.height + 60)) -
          30;
      final radius = 1.5 + ((i % 3) * 0.7);
      canvas.drawCircle(Offset(dx, dy), radius, particlePaint);
    }
  }

  @override
  bool shouldRepaint(covariant FuturisticBackdropPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.intenseTheme != intenseTheme;
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.width,
    this.glowColor = const Color(0xFF4FD9FF),
  });

  final Widget child;
  final EdgeInsets padding;
  final double? width;
  final Color glowColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: glowColor.withValues(alpha: 0.18),
            blurRadius: 24,
            spreadRadius: -8,
          ),
          const BoxShadow(
            color: Color(0x55000000),
            blurRadius: 30,
            offset: Offset(0, 16),
            spreadRadius: -10,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.14),
                  Colors.white.withValues(alpha: 0.05),
                ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onBack,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Row(
        children: [
          IconButton.filledTonal(
            onPressed: () {
              unawaited(GameFeedback.instance.tap());
              onBack();
            },
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.4,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    letterSpacing: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class MenuButton extends StatelessWidget {
  const MenuButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final gradient = primary
        ? const [Color(0xFF6AF1FF), Color(0xFF6A8CFF)]
        : [
            Colors.white.withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.06),
          ];

    return SizedBox(
      width: double.infinity,
      child: Opacity(
        opacity: onPressed == null ? 0.5 : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: (primary ? const Color(0xFF56DFFF) : Colors.black)
                    .withValues(alpha: primary ? 0.32 : 0.18),
                blurRadius: 20,
                offset: const Offset(0, 12),
                spreadRadius: -8,
              ),
            ],
            gradient: LinearGradient(colors: gradient),
          ),
          child: FilledButton.icon(
            onPressed: onPressed == null
                ? null
                : () {
                    unawaited(GameFeedback.instance.tap());
                    onPressed?.call();
                  },
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              shadowColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
              ),
            ),
            icon: Icon(icon),
            label: Text(
              label,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: const Color(0xFF8FEBFF)),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class LevelCard extends StatelessWidget {
  const LevelCard({
    super.key,
    required this.level,
    required this.levelNumber,
    required this.unlocked,
    required this.progress,
    required this.highlight,
    required this.onPressed,
  });

  final LevelDefinition level;
  final int levelNumber;
  final bool unlocked;
  final LevelProgress? progress;
  final bool highlight;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final lockedDetails = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          level.category,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.68),
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          level.upperWord,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          level.difficulty,
          style: const TextStyle(color: Color(0xFF95EDFF)),
        ),
        const SizedBox(height: 12),
        StarRow(stars: progress?.stars ?? 0),
      ],
    );

    return Opacity(
      opacity: unlocked ? 1 : 0.6,
      child: InkWell(
        onTap: onPressed == null
            ? null
            : () {
                unawaited(GameFeedback.instance.tap());
                onPressed?.call();
              },
        borderRadius: BorderRadius.circular(24),
        child: GlassPanel(
          glowColor: highlight
              ? const Color(0xFF8AF5FF)
              : const Color(0xFF5A7FFF),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(
                      'LEVEL $levelNumber',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    unlocked ? Icons.lock_open_rounded : Icons.lock_rounded,
                    color: unlocked ? const Color(0xFF8BF2FF) : Colors.white54,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (unlocked)
                lockedDetails
              else
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                  child: lockedDetails,
                ),
              const Spacer(),
              const SizedBox(height: 8),
              Text(
                unlocked
                    ? 'Best score: ${progress?.bestScore ?? 0}'
                    : 'Finish previous level',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.66),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AboutPanel extends StatelessWidget {
  const AboutPanel({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: TextStyle(
              height: 1.5,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsToggleTile extends StatelessWidget {
  const SettingsToggleTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SwitchListTile.adaptive(
        value: value,
        contentPadding: EdgeInsets.zero,
        activeThumbColor: const Color(0xFF7CEFFF),
        activeTrackColor: const Color(0xFF7CEFFF).withValues(alpha: 0.38),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        onChanged: onChanged,
      ),
    );
  }
}

class StatGlass extends StatelessWidget {
  const StatGlass({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF8DF0FF)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.1,
                    color: Colors.white.withValues(alpha: 0.64),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class WordSlotCell extends StatelessWidget {
  const WordSlotCell({
    super.key,
    required this.slot,
    required this.pulseAnimation,
    required this.animationsOn,
    required this.onTap,
    required this.onAcceptTile,
  });

  final SlotState slot;
  final Animation<double> pulseAnimation;
  final bool animationsOn;
  final VoidCallback onTap;
  final ValueChanged<int> onAcceptTile;

  @override
  Widget build(BuildContext context) {
    final baseGlow = slot.currentLetter == null
        ? const Color(0xFF62DFFF)
        : slot.currentLetter == slot.correctLetter
        ? const Color(0xFF75FFD0)
        : const Color(0xFFFFAA6E);

    return AnimatedBuilder(
      animation: pulseAnimation,
      builder: (context, child) {
        final wave = animationsOn
            ? 0.5 + (sin(pulseAnimation.value * pi * 2) * 0.5)
            : 0.4;
        return DragTarget<int>(
          onWillAcceptWithDetails: (details) =>
              !slot.locked && slot.currentLetter == null,
          onAcceptWithDetails: (details) => onAcceptTile(details.data),
          builder: (context, candidateData, rejectedData) {
            final hovering = candidateData.isNotEmpty;
            return GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: baseGlow.withValues(
                        alpha: hovering ? 0.42 : 0.22 + (wave * 0.15),
                      ),
                      blurRadius: hovering ? 26 : 20,
                      spreadRadius: -4,
                    ),
                  ],
                  border: Border.all(
                    color: Colors.white.withValues(
                      alpha: hovering ? 0.38 : 0.18,
                    ),
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Colors.white.withValues(alpha: hovering ? 0.22 : 0.12),
                      Colors.white.withValues(alpha: 0.05),
                    ],
                  ),
                ),
                child: Center(
                  child: Text(
                    slot.currentLetter ?? '',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: Colors.white.withValues(alpha: 0.96),
                      shadows: [
                        Shadow(
                          color: baseGlow.withValues(alpha: 0.8),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class LetterTile extends StatelessWidget {
  const LetterTile({super.key, required this.tile, required this.onTap});

  final LetterTileData tile;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: tile.used,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: tile.used ? 0.18 : 1,
        child: LongPressDraggable<int>(
          data: tile.id,
          feedback: Material(
            color: Colors.transparent,
            child: _LetterTileVisual(letter: tile.letter, dragging: true),
          ),
          childWhenDragging: _LetterTileVisual(
            letter: tile.letter,
            dimmed: true,
          ),
          child: GestureDetector(
            onTap: onTap,
            child: _LetterTileVisual(letter: tile.letter),
          ),
        ),
      ),
    );
  }
}

class _LetterTileVisual extends StatelessWidget {
  const _LetterTileVisual({
    required this.letter,
    this.dragging = false,
    this.dimmed = false,
  });

  final String letter;
  final bool dragging;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return Transform.scale(
      scale: dragging ? 1.06 : 1,
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dimmed
                ? [
                    Colors.white.withValues(alpha: 0.07),
                    Colors.white.withValues(alpha: 0.02),
                  ]
                : const [Color(0x3344E2FF), Color(0x335D7CFF)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          boxShadow: [
            BoxShadow(
              color: const Color(
                0xFF67E6FF,
              ).withValues(alpha: dimmed ? 0.08 : 0.26),
              blurRadius: dragging ? 30 : 18,
              spreadRadius: -8,
            ),
          ],
        ),
        child: Center(
          child: Text(
            letter,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: Colors.white.withValues(alpha: dimmed ? 0.36 : 0.96),
            ),
          ),
        ),
      ),
    );
  }
}

class ActionGlassButton extends StatelessWidget {
  const ActionGlassButton({
    super.key,
    required this.label,
    required this.icon,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final Color accent;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: InkWell(
        onTap: onPressed == null
            ? null
            : () {
                unawaited(GameFeedback.instance.tap());
                onPressed?.call();
              },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: Colors.white.withValues(alpha: 0.08),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.24),
                blurRadius: 20,
                spreadRadius: -8,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: accent),
              const SizedBox(width: 8),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        ),
      ),
    );
  }
}

class PauseOverlay extends StatelessWidget {
  const PauseOverlay({
    super.key,
    required this.settings,
    required this.onResume,
    required this.onRestart,
    required this.onBackToMenu,
    required this.onToggleSound,
    required this.onToggleMusic,
  });

  final AppSettings settings;
  final VoidCallback onResume;
  final VoidCallback onRestart;
  final VoidCallback onBackToMenu;
  final ValueChanged<bool> onToggleSound;
  final ValueChanged<bool> onToggleMusic;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.54),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: GlassPanel(
              width: 420,
              glowColor: const Color(0xFF62ECFF),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Paused',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Take a breath, then jump back into the puzzle.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    label: 'Resume',
                    icon: Icons.play_arrow_rounded,
                    onPressed: onResume,
                    primary: true,
                  ),
                  const SizedBox(height: 10),
                  MenuButton(
                    label: 'Restart Level',
                    icon: Icons.refresh_rounded,
                    onPressed: onRestart,
                  ),
                  const SizedBox(height: 10),
                  MenuButton(
                    label: 'Back to Menu',
                    icon: Icons.home_rounded,
                    onPressed: onBackToMenu,
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      FilterChip(
                        selected: settings.soundOn,
                        label: const Text('Sound'),
                        onSelected: onToggleSound,
                      ),
                      const SizedBox(width: 10),
                      FilterChip(
                        selected: settings.musicOn,
                        label: const Text('Music'),
                        onSelected: onToggleMusic,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CompletionOverlay extends StatelessWidget {
  const CompletionOverlay({
    super.key,
    required this.controller,
    required this.score,
    required this.timeBonus,
    required this.hintsUsed,
    required this.stars,
    required this.onReplay,
    required this.onNext,
  });

  final AnimationController controller;
  final int score;
  final int timeBonus;
  final int hintsUsed;
  final int stars;
  final VoidCallback onReplay;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.54),
        child: Stack(
          alignment: Alignment.center,
          children: [
            IgnorePointer(
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, child) {
                  return CustomPaint(
                    painter: CelebrationPainter(progress: controller.value),
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(22),
              child: GlassPanel(
                width: 430,
                glowColor: const Color(0xFF74FFD3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Level Complete',
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    StarRow(stars: stars, large: true),
                    const SizedBox(height: 18),
                    _SummaryLine(label: 'Final score', value: '$score'),
                    _SummaryLine(label: 'Time bonus', value: '$timeBonus'),
                    _SummaryLine(label: 'Hints used', value: '$hintsUsed'),
                    const SizedBox(height: 18),
                    MenuButton(
                      label: 'Next Level',
                      icon: Icons.navigate_next_rounded,
                      onPressed: onNext,
                      primary: true,
                    ),
                    const SizedBox(height: 10),
                    MenuButton(
                      label: 'Replay',
                      icon: Icons.replay_rounded,
                      onPressed: onReplay,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RewardedAdOverlay extends StatelessWidget {
  const RewardedAdOverlay({
    super.key,
    required this.isLoading,
    required this.adAvailable,
    required this.onClaim,
    required this.onSkip,
  });

  final bool isLoading;
  final bool adAvailable;
  final VoidCallback? onClaim;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.62),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: GlassPanel(
              width: 420,
              glowColor: const Color(0xFF7AE8FF),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 150,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF182A59), Color(0xFF2947A8)],
                      ),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          top: 14,
                          right: 14,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              color: Colors.black.withValues(alpha: 0.25),
                            ),
                            child: const Text(
                              'AD',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1.8,
                              ),
                            ),
                          ),
                        ),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 46,
                                color: Color(0xFF95F5FF),
                              ),
                              const SizedBox(height: 10),
                              const Text(
                                'RECHARGE PACK',
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                adAvailable
                                    ? 'Watch a rewarded ad to restore 3 lives.'
                                    : 'Preparing a rewarded ad for 3 extra lives.',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    isLoading
                        ? 'Loading rewarded ad...'
                        : adAvailable
                        ? 'Rewarded ad is ready. Watch it to continue.'
                        : 'Rewarded ad is unavailable right now.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      color: Colors.white.withValues(alpha: 0.82),
                    ),
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    label: isLoading
                        ? 'Loading...'
                        : adAvailable
                        ? 'Watch Ad'
                        : 'Close Run',
                    icon: isLoading
                        ? Icons.hourglass_bottom_rounded
                        : adAvailable
                        ? Icons.play_circle_fill_rounded
                        : Icons.block_rounded,
                    onPressed: onClaim ?? () {},
                    primary: true,
                  ),
                  const SizedBox(height: 10),
                  MenuButton(
                    label: 'Skip',
                    icon: Icons.close_rounded,
                    onPressed: onSkip,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FailureOverlay extends StatelessWidget {
  const FailureOverlay({
    super.key,
    required this.message,
    required this.onRetry,
    required this.canRetry,
    required this.onBackToLevels,
  });

  final String message;
  final VoidCallback? onRetry;
  final bool canRetry;
  final VoidCallback onBackToLevels;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.58),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: GlassPanel(
              width: 410,
              glowColor: const Color(0xFFFFB06E),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 52,
                    color: Color(0xFFFFB56B),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Puzzle Failed',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (canRetry) ...[
                    MenuButton(
                      label: 'Retry',
                      icon: Icons.replay_rounded,
                      onPressed: onRetry!,
                      primary: true,
                    ),
                    const SizedBox(height: 10),
                  ],
                  MenuButton(
                    label: 'Back to Levels',
                    icon: Icons.grid_view_rounded,
                    onPressed: onBackToLevels,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AdRecoveryOverlay extends StatelessWidget {
  const AdRecoveryOverlay({
    super.key,
    required this.message,
    required this.canRetryLoad,
    required this.canContinue,
    required this.onRetryLoad,
    required this.onContinue,
    required this.onBackToLevels,
  });

  final String message;
  final bool canRetryLoad;
  final bool canContinue;
  final VoidCallback onRetryLoad;
  final VoidCallback onContinue;
  final VoidCallback onBackToLevels;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.6),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: GlassPanel(
              width: 430,
              glowColor: const Color(0xFF72E8FF),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.signal_wifi_connected_no_internet_4_rounded,
                    size: 52,
                    color: Color(0xFF78EAFF),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Continue Options',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const SizedBox(height: 18),
                  MenuButton(
                    label: canRetryLoad ? 'Retry Ad' : 'Loading...',
                    icon: canRetryLoad
                        ? Icons.refresh_rounded
                        : Icons.hourglass_bottom_rounded,
                    onPressed: canRetryLoad ? onRetryLoad : null,
                    primary: true,
                  ),
                  const SizedBox(height: 10),
                  MenuButton(
                    label: canContinue ? 'Continue' : 'Continue Used',
                    icon: Icons.favorite_rounded,
                    onPressed: canContinue ? onContinue : null,
                  ),
                  const SizedBox(height: 10),
                  MenuButton(
                    label: 'Back to Levels',
                    icon: Icons.grid_view_rounded,
                    onPressed: onBackToLevels,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CelebrationPainter extends CustomPainter {
  CelebrationPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.36);
    for (var i = 0; i < 36; i++) {
      final angle = (pi * 2 / 36) * i;
      final distance =
          Curves.easeOut.transform(progress) * (140 + (i % 5) * 18);
      final particleCenter = Offset(
        center.dx + cos(angle) * distance,
        center.dy + sin(angle) * distance,
      );
      final color = [
        const Color(0xFF77FFD6),
        const Color(0xFF72EAFF),
        const Color(0xFFFFD57A),
      ][i % 3];
      final paint = Paint()
        ..color = color.withValues(alpha: 1 - progress)
        ..style = PaintingStyle.fill
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawCircle(particleCenter, 6 - (progress * 4), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CelebrationPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}

class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.stars, this.large = false});

  final int stars;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (index) {
        final earned = index < stars;
        return Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Icon(
            earned ? Icons.star_rounded : Icons.star_border_rounded,
            size: large ? 34 : 20,
            color: earned ? const Color(0xFFFFD56E) : Colors.white30,
          ),
        );
      }),
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
          ),
          const Spacer(),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}
