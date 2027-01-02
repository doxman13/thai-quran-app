import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const String kDefaultTafsirId = '169';

/// Per-user standalone Tafsir book & audiobook state synced with Web via
/// `public.user_tafsir_state` (keyed by `user_id, tafsir_id`).
class TafsirBookState {
  final String tafsirId;
  final int? lastSurahId;
  final String? lastPassageKey;
  final String? lastVerseRange;
  final String? lastBlockId;
  final int? lastBlockIndex;
  final double scrollRatio;
  final int? audioSurahId;
  final String? audioPassageKey;
  final double audioPositionSec;
  final double audioSpeed;
  final String audioQariId;
  final String audioPlayMode; // 'interleaved_ayah' | 'tafsir_only'
  final String paperTone; // 'system' | 'light' | 'sepia' | 'dark'
  final String fontScale; // 'sm' | 'md' | 'lg'
  final String tafsirLang; // 'th' | 'en'
  final String updatedAt;

  const TafsirBookState({
    this.tafsirId = kDefaultTafsirId,
    this.lastSurahId,
    this.lastPassageKey,
    this.lastVerseRange,
    this.lastBlockId,
    this.lastBlockIndex,
    this.scrollRatio = 0.0,
    this.audioSurahId,
    this.audioPassageKey,
    this.audioPositionSec = 0.0,
    this.audioSpeed = 1.0,
    this.audioQariId = 'MaherAlMuaiqly128kbps',
    this.audioPlayMode = 'interleaved_ayah',
    this.paperTone = 'system',
    this.fontScale = 'md',
    this.tafsirLang = 'th',
    this.updatedAt = '',
  });

  TafsirBookState copyWith({
    int? lastSurahId,
    String? lastPassageKey,
    String? lastVerseRange,
    String? lastBlockId,
    int? lastBlockIndex,
    double? scrollRatio,
    int? audioSurahId,
    String? audioPassageKey,
    double? audioPositionSec,
    double? audioSpeed,
    String? audioQariId,
    String? audioPlayMode,
    String? paperTone,
    String? fontScale,
    String? tafsirLang,
    String? updatedAt,
  }) {
    return TafsirBookState(
      tafsirId: tafsirId,
      lastSurahId: lastSurahId ?? this.lastSurahId,
      lastPassageKey: lastPassageKey ?? this.lastPassageKey,
      lastVerseRange: lastVerseRange ?? this.lastVerseRange,
      lastBlockId: lastBlockId ?? this.lastBlockId,
      lastBlockIndex: lastBlockIndex ?? this.lastBlockIndex,
      scrollRatio: (scrollRatio ?? this.scrollRatio).clamp(0.0, 1.0),
      audioSurahId: audioSurahId ?? this.audioSurahId,
      audioPassageKey: audioPassageKey ?? this.audioPassageKey,
      audioPositionSec:
          (audioPositionSec ?? this.audioPositionSec).clamp(0.0, 86400.0),
      audioSpeed: (audioSpeed ?? this.audioSpeed).clamp(0.5, 2.5),
      audioQariId: audioQariId ?? this.audioQariId,
      audioPlayMode: audioPlayMode ?? this.audioPlayMode,
      paperTone: paperTone ?? this.paperTone,
      fontScale: fontScale ?? this.fontScale,
      tafsirLang: tafsirLang ?? this.tafsirLang,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'tafsir_id': tafsirId,
        'last_surah_id': lastSurahId,
        'last_passage_key': lastPassageKey,
        'last_verse_range': lastVerseRange,
        'last_block_id': lastBlockId,
        'last_block_index': lastBlockIndex,
        'scroll_ratio': scrollRatio,
        'audio_surah_id': audioSurahId,
        'audio_passage_key': audioPassageKey,
        'audio_position_sec': audioPositionSec,
        'audio_speed': audioSpeed,
        'audio_qari_id': audioQariId,
        'audio_play_mode': audioPlayMode,
        'paper_tone': paperTone,
        'font_scale': fontScale,
        'tafsir_lang': tafsirLang,
        'updated_at': updatedAt,
      };

  factory TafsirBookState.fromJson(Map<String, dynamic> json) {
    return TafsirBookState(
      tafsirId: json['tafsir_id']?.toString() ?? kDefaultTafsirId,
      lastSurahId: (json['last_surah_id'] as num?)?.toInt(),
      lastPassageKey: json['last_passage_key']?.toString(),
      lastVerseRange: json['last_verse_range']?.toString(),
      lastBlockId: json['last_block_id']?.toString(),
      lastBlockIndex: (json['last_block_index'] as num?)?.toInt(),
      scrollRatio: ((json['scroll_ratio'] as num?)?.toDouble() ?? 0.0)
          .clamp(0.0, 1.0),
      audioSurahId: (json['audio_surah_id'] as num?)?.toInt(),
      audioPassageKey: json['audio_passage_key']?.toString(),
      audioPositionSec:
          ((json['audio_position_sec'] as num?)?.toDouble() ?? 0.0)
              .clamp(0.0, 86400.0),
      audioSpeed:
          ((json['audio_speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.5),
      audioQariId:
          json['audio_qari_id']?.toString() ?? 'MaherAlMuaiqly128kbps',
      audioPlayMode:
          json['audio_play_mode']?.toString() == 'tafsir_only'
              ? 'tafsir_only'
              : 'interleaved_ayah',
      paperTone: json['paper_tone']?.toString() ?? 'system',
      fontScale: json['font_scale']?.toString() ?? 'md',
      tafsirLang: json['tafsir_lang']?.toString() == 'en' ? 'en' : 'th',
      updatedAt: json['updated_at']?.toString() ?? '',
    );
  }
}

class TafsirBookmarkEntry {
  final String id;
  final int surahId;
  final String passageKey;
  final String verseRange;
  final String? blockId;
  final int? blockIndex;
  final double? audioSec;
  final String? excerpt;
  final String? note;
  final String createdAt;

  const TafsirBookmarkEntry({
    required this.id,
    required this.surahId,
    required this.passageKey,
    required this.verseRange,
    this.blockId,
    this.blockIndex,
    this.audioSec,
    this.excerpt,
    this.note,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'surah_id': surahId,
        'passage_key': passageKey,
        'verse_range': verseRange,
        'block_id': blockId,
        'block_index': blockIndex,
        'audio_sec': audioSec,
        'excerpt': excerpt,
        'note': note,
        'created_at': createdAt,
      };

  factory TafsirBookmarkEntry.fromJson(Map<String, dynamic> json) {
    return TafsirBookmarkEntry(
      id: json['id']?.toString() ?? '',
      surahId: (json['surah_id'] as num?)?.toInt() ?? 1,
      passageKey: json['passage_key']?.toString() ?? '',
      verseRange: json['verse_range']?.toString() ?? '',
      blockId: json['block_id']?.toString(),
      blockIndex: (json['block_index'] as num?)?.toInt(),
      audioSec: (json['audio_sec'] as num?)?.toDouble(),
      excerpt: json['excerpt']?.toString(),
      note: json['note']?.toString(),
      createdAt: json['created_at']?.toString() ?? '',
    );
  }
}

/// Offline-first sync service mirroring Web's `src/lib/supabase/tafsirBook.ts`
/// against the exact same 3 live Supabase tables:
/// - `public.user_tafsir_state`
/// - `public.user_tafsir_completed_passages`
/// - `public.user_tafsir_bookmarks`
class TafsirBookSyncService extends ChangeNotifier {
  static const String _stateStorageKey = 'iqra_tafsir_169_state_v1';
  static const String _completedStorageKey = 'iqra_tafsir_169_completed_v1';
  static const String _bookmarksStorageKey = 'iqra_tafsir_169_bookmarks_v1';

  TafsirBookState _state = const TafsirBookState();
  Set<String> _completedKeys = <String>{};
  List<TafsirBookmarkEntry> _bookmarks = <TafsirBookmarkEntry>[];

  String _userId = '';
  bool _hydrated = false;
  bool _disposed = false;
  Timer? _syncDebounce;

  TafsirBookState get state => _state;
  Set<String> get completedKeys => Set<String>.unmodifiable(_completedKeys);
  List<TafsirBookmarkEntry> get bookmarks =>
      List<TafsirBookmarkEntry>.unmodifiable(_bookmarks);
  bool get hydrated => _hydrated;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _syncDebounce?.cancel();
    super.dispose();
  }

  /// Lazily loads local cache & pulls Supabase state when [userId] changes.
  Future<void> ensureHydrated({String userId = ''}) async {
    final userChanged = userId != _userId;
    _userId = userId;
    if (!_hydrated) {
      await _loadLocal();
      _hydrated = true;
      notifyListeners();
    }
    if (_userId.isNotEmpty && (userChanged || _state.updatedAt.isEmpty)) {
      await pullFromSupabase();
    }
  }

  Future<void> _loadLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawState = prefs.getString(_stateStorageKey);
      if (rawState != null && rawState.isNotEmpty) {
        final decoded = json.decode(rawState);
        if (decoded is Map) {
          _state = TafsirBookState.fromJson(Map<String, dynamic>.from(decoded));
        }
      }
      final rawCompleted = prefs.getStringList(_completedStorageKey);
      if (rawCompleted != null) {
        _completedKeys = rawCompleted.toSet();
      }
      final rawBookmarks = prefs.getString(_bookmarksStorageKey);
      if (rawBookmarks != null && rawBookmarks.isNotEmpty) {
        final decoded = json.decode(rawBookmarks);
        if (decoded is List) {
          _bookmarks = decoded
              .whereType<Map>()
              .map(
                (m) =>
                    TafsirBookmarkEntry.fromJson(Map<String, dynamic>.from(m)),
              )
              .toList();
        }
      }
    } catch (err) {
      debugPrint('TafsirBookSyncService._loadLocal failed: $err');
    }
  }

  Future<void> _saveLocalState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_stateStorageKey, json.encode(_state.toJson()));
    } catch (err) {
      debugPrint('TafsirBookSyncService._saveLocalState failed: $err');
    }
  }

  Future<void> _saveLocalCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _completedStorageKey,
        _completedKeys.toList(growable: false),
      );
    } catch (err) {
      debugPrint('TafsirBookSyncService._saveLocalCompleted failed: $err');
    }
  }

  Future<void> _saveLocalBookmarks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _bookmarksStorageKey,
        json.encode(_bookmarks.map((b) => b.toJson()).toList(growable: false)),
      );
    } catch (err) {
      debugPrint('TafsirBookSyncService._saveLocalBookmarks failed: $err');
    }
  }

  Future<void> pullFromSupabase() async {
    if (_userId.isEmpty) return;
    try {
      final client = Supabase.instance.client;
      final stateRow = await client
          .from('user_tafsir_state')
          .select()
          .eq('user_id', _userId)
          .eq('tafsir_id', kDefaultTafsirId)
          .maybeSingle();

      if (stateRow != null) {
        final remote = TafsirBookState.fromJson(
          Map<String, dynamic>.from(stateRow),
        );
        final localTs = DateTime.tryParse(_state.updatedAt);
        final remoteTs = DateTime.tryParse(remote.updatedAt);
        final useRemote =
            localTs == null || (remoteTs != null && !remoteTs.isBefore(localTs));
        if (useRemote) {
          _state = remote;
          unawaited(_saveLocalState());
        }
      }

      final completedRows = await client
          .from('user_tafsir_completed_passages')
          .select('passage_key')
          .eq('user_id', _userId)
          .eq('tafsir_id', kDefaultTafsirId);

      for (final row in completedRows) {
        final pk = row['passage_key']?.toString();
        if (pk != null && pk.isNotEmpty) {
          _completedKeys.add(pk);
        }
      }
      unawaited(_saveLocalCompleted());

      final bookmarkRows = await client
          .from('user_tafsir_bookmarks')
          .select()
          .eq('user_id', _userId)
          .eq('tafsir_id', kDefaultTafsirId)
          .order('created_at', ascending: false);

      _bookmarks = bookmarkRows
          .map((row) =>
              TafsirBookmarkEntry.fromJson(Map<String, dynamic>.from(row)))
          .toList();
      unawaited(_saveLocalBookmarks());

      notifyListeners();
    } catch (err) {
      debugPrint('TafsirBookSyncService.pullFromSupabase failed: $err');
    }
  }

  void updateState({
    int? lastSurahId,
    String? lastPassageKey,
    String? lastVerseRange,
    String? lastBlockId,
    int? lastBlockIndex,
    double? scrollRatio,
    int? audioSurahId,
    String? audioPassageKey,
    double? audioPositionSec,
    double? audioSpeed,
    String? audioQariId,
    String? audioPlayMode,
    String? paperTone,
    String? fontScale,
    String? tafsirLang,
    Duration debounce = const Duration(milliseconds: 500),
  }) {
    _state = _state.copyWith(
      lastSurahId: lastSurahId,
      lastPassageKey: lastPassageKey,
      lastVerseRange: lastVerseRange,
      lastBlockId: lastBlockId,
      lastBlockIndex: lastBlockIndex,
      scrollRatio: scrollRatio,
      audioSurahId: audioSurahId,
      audioPassageKey: audioPassageKey,
      audioPositionSec: audioPositionSec,
      audioSpeed: audioSpeed,
      audioQariId: audioQariId,
      audioPlayMode: audioPlayMode,
      paperTone: paperTone,
      fontScale: fontScale,
      tafsirLang: tafsirLang,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    unawaited(_saveLocalState());
    notifyListeners();

    if (_userId.isEmpty) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(debounce, () => unawaited(_pushState()));
  }

  Future<void> _pushState() async {
    if (_userId.isEmpty) return;
    try {
      final payload = _state.toJson()
        ..['user_id'] = _userId
        ..remove('updated_at');
      await Supabase.instance.client
          .from('user_tafsir_state')
          .upsert(payload, onConflict: 'user_id,tafsir_id');
    } catch (err) {
      debugPrint('TafsirBookSyncService._pushState failed: $err');
    }
  }

  Future<void> markPassageCompleted({
    required String passageKey,
    required int surahId,
    required String verseRange,
    String completedVia = 'audio',
  }) async {
    final added = _completedKeys.add(passageKey);
    if (!added) return;
    unawaited(_saveLocalCompleted());
    notifyListeners();

    if (_userId.isEmpty) return;
    try {
      await Supabase.instance.client
          .from('user_tafsir_completed_passages')
          .upsert(
            <String, dynamic>{
              'user_id': _userId,
              'tafsir_id': kDefaultTafsirId,
              'passage_key': passageKey,
              'surah_id': surahId,
              'verse_range': verseRange,
              'completed_via': completedVia,
            },
            onConflict: 'user_id,tafsir_id,passage_key',
          );
    } catch (err) {
      debugPrint('TafsirBookSyncService.markPassageCompleted failed: $err');
    }
  }

  Future<void> unmarkPassageCompleted(String passageKey) async {
    final removed = _completedKeys.remove(passageKey);
    if (!removed) return;
    unawaited(_saveLocalCompleted());
    notifyListeners();

    if (_userId.isEmpty) return;
    try {
      await Supabase.instance.client
          .from('user_tafsir_completed_passages')
          .delete()
          .eq('user_id', _userId)
          .eq('tafsir_id', kDefaultTafsirId)
          .eq('passage_key', passageKey);
    } catch (err) {
      debugPrint('TafsirBookSyncService.unmarkPassageCompleted failed: $err');
    }
  }

  Future<void> addAudioBookmark({
    required int surahId,
    required String passageKey,
    required String verseRange,
    String? blockId,
    required double audioSec,
    String? excerpt,
    String? note,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final localId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    final entry = TafsirBookmarkEntry(
      id: localId,
      surahId: surahId,
      passageKey: passageKey,
      verseRange: verseRange,
      blockId: blockId,
      audioSec: audioSec,
      excerpt: excerpt,
      note: note,
      createdAt: nowIso,
    );
    _bookmarks.insert(0, entry);
    unawaited(_saveLocalBookmarks());
    notifyListeners();

    if (_userId.isEmpty) return;
    try {
      final row = await Supabase.instance.client
          .from('user_tafsir_bookmarks')
          .insert(<String, dynamic>{
            'user_id': _userId,
            'tafsir_id': kDefaultTafsirId,
            'surah_id': surahId,
            'passage_key': passageKey,
            'verse_range': verseRange,
            'block_id': blockId,
            'audio_sec': audioSec,
            'excerpt': excerpt,
            'note': note,
          })
          .select()
          .single();
      final idx = _bookmarks.indexWhere((b) => b.id == localId);
      if (idx >= 0) {
        _bookmarks[idx] =
            TafsirBookmarkEntry.fromJson(Map<String, dynamic>.from(row));
        unawaited(_saveLocalBookmarks());
        notifyListeners();
      }
    } catch (err) {
      debugPrint('TafsirBookSyncService.addAudioBookmark failed: $err');
    }
  }

  TafsirBookmarkEntry? findBlockBookmark(String passageKey, String blockId) {
    for (final b in _bookmarks) {
      if (b.passageKey == passageKey && b.blockId == blockId && b.audioSec == null) {
        return b;
      }
    }
    return null;
  }

  Future<TafsirBookmarkEntry> upsertBlockBookmark({
    required int surahId,
    required String passageKey,
    required String verseRange,
    required String blockId,
    int? blockIndex,
    String? excerpt,
    String? note,
  }) async {
    final existing = findBlockBookmark(passageKey, blockId);
    final trimmedNote = note?.trim();
    final finalNote = (trimmedNote != null && trimmedNote.isNotEmpty)
        ? trimmedNote
        : (note == null ? existing?.note : null);
    final finalExcerpt = excerpt ?? existing?.excerpt;

    if (existing != null) {
      final updated = TafsirBookmarkEntry(
        id: existing.id,
        surahId: existing.surahId,
        passageKey: existing.passageKey,
        verseRange: existing.verseRange,
        blockId: existing.blockId,
        blockIndex: blockIndex ?? existing.blockIndex,
        audioSec: existing.audioSec,
        excerpt: finalExcerpt,
        note: finalNote,
        createdAt: existing.createdAt,
      );
      final idx = _bookmarks.indexWhere((b) => b.id == existing.id);
      if (idx >= 0) _bookmarks[idx] = updated;
      unawaited(_saveLocalBookmarks());
      notifyListeners();

      if (_userId.isNotEmpty && !existing.id.startsWith('local_')) {
        try {
          await Supabase.instance.client
              .from('user_tafsir_bookmarks')
              .update(<String, dynamic>{
                'note': finalNote,
                'excerpt': finalExcerpt,
                'block_index': ?blockIndex,
              })
              .eq('id', existing.id)
              .eq('user_id', _userId);
        } catch (err) {
          debugPrint('TafsirBookSyncService.upsertBlockBookmark update failed: $err');
        }
      }
      return updated;
    }

    final nowIso = DateTime.now().toUtc().toIso8601String();
    final localId = 'local_${DateTime.now().microsecondsSinceEpoch}';
    final entry = TafsirBookmarkEntry(
      id: localId,
      surahId: surahId,
      passageKey: passageKey,
      verseRange: verseRange,
      blockId: blockId,
      blockIndex: blockIndex,
      excerpt: finalExcerpt,
      note: finalNote,
      createdAt: nowIso,
    );
    _bookmarks.insert(0, entry);
    unawaited(_saveLocalBookmarks());
    notifyListeners();

    if (_userId.isEmpty) return entry;
    try {
      final row = await Supabase.instance.client
          .from('user_tafsir_bookmarks')
          .insert(<String, dynamic>{
            'user_id': _userId,
            'tafsir_id': kDefaultTafsirId,
            'surah_id': surahId,
            'passage_key': passageKey,
            'verse_range': verseRange,
            'block_id': blockId,
            'block_index': blockIndex,
            'excerpt': finalExcerpt,
            'note': finalNote,
          })
          .select()
          .single();
      final saved =
          TafsirBookmarkEntry.fromJson(Map<String, dynamic>.from(row));
      final idx = _bookmarks.indexWhere((b) => b.id == localId);
      if (idx >= 0) {
        _bookmarks[idx] = saved;
        unawaited(_saveLocalBookmarks());
        notifyListeners();
      }
      return saved;
    } catch (err) {
      debugPrint('TafsirBookSyncService.upsertBlockBookmark insert failed: $err');
      return entry;
    }
  }

  Future<void> removeBookmark(String id) async {
    final before = _bookmarks.length;
    _bookmarks.removeWhere((b) => b.id == id);
    if (_bookmarks.length == before) return;
    unawaited(_saveLocalBookmarks());
    notifyListeners();

    if (_userId.isEmpty || id.startsWith('local_')) return;
    try {
      await Supabase.instance.client
          .from('user_tafsir_bookmarks')
          .delete()
          .eq('id', id)
          .eq('user_id', _userId);
    } catch (err) {
      debugPrint('TafsirBookSyncService.removeBookmark failed: $err');
    }
  }
}
