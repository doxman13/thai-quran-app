// lib/models/playback_settings.dart
//
// Playback mode / speed / repeat-count / range settings for the Quran audio
// player. Mirrors `thai-quran-web/src/lib/audioPlayback.ts` so the phone app
// stays at feature parity with the web player.

import 'package:flutter/material.dart';

/// How the audio player behaves once the current verse / surah finishes.
enum PlaybackMode {
  /// Play the selected ayah once, then stop.
  once,

  /// Advance ayah by ayah until the end of the current surah, then stop.
  continuous,

  /// Keep advancing into the next surah automatically until the end of the Quran.
  continuousNextSurah,

  /// Repeat the current ayah (finite count or infinitely).
  repeatAyah,

  /// Repeat the entire surah (finite count or infinitely).
  repeatSurah,

  /// Repeat a verse-number range within a surah (finite count or infinitely).
  repeatRange,
}

/// A verse-number range used by [PlaybackMode.repeatRange]. Always resolved by
/// verse number within a single surah, never by Mushaf page number.
class PlaybackRange {
  final int surahId;
  final int startVerse;
  final int endVerse;

  const PlaybackRange({
    required this.surahId,
    required this.startVerse,
    required this.endVerse,
  });

  PlaybackRange copyWith({int? surahId, int? startVerse, int? endVerse}) {
    return PlaybackRange(
      surahId: surahId ?? this.surahId,
      startVerse: startVerse ?? this.startVerse,
      endVerse: endVerse ?? this.endVerse,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackRange &&
      other.surahId == surahId &&
      other.startVerse == startVerse &&
      other.endVerse == endVerse;

  @override
  int get hashCode => Object.hash(surahId, startVerse, endVerse);

  @override
  String toString() => 'PlaybackRange($surahId:$startVerse-$endVerse)';
}

/// Supported playback speeds (matches the web player).
const List<double> kPlaybackSpeeds = [0.75, 1.0, 1.25, 1.5, 2.0];

/// Supported repeat counts; `0` means infinite (`∞`).
const List<int> kRepeatCountOptions = [0, 1, 2, 3, 5, 10];
const int kInfiniteRepeatCount = 0;

const PlaybackMode kDefaultPlaybackMode = PlaybackMode.continuous;
const double kDefaultPlaybackSpeed = 1.0;

bool isLoopPlaybackMode(PlaybackMode mode) =>
    mode == PlaybackMode.repeatAyah ||
    mode == PlaybackMode.repeatSurah ||
    mode == PlaybackMode.repeatRange;

bool isContinuousPlaybackMode(PlaybackMode mode) =>
    mode == PlaybackMode.continuous || mode == PlaybackMode.continuousNextSurah;

/// Whether the mode advances across multiple verses (a "continuous" session).
bool isMultiVersePlaybackMode(PlaybackMode mode) =>
    isContinuousPlaybackMode(mode) ||
    mode == PlaybackMode.repeatSurah ||
    mode == PlaybackMode.repeatRange;

String formatRepeatCount(int count) => count > 0 ? '$count' : '∞';

/// Normalizes an unknown value back to a supported [PlaybackMode].
PlaybackMode normalizePlaybackMode(Object? value) {
  if (value is PlaybackMode) return value;
  if (value is String) {
    for (final mode in PlaybackMode.values) {
      if (mode.name == value) return mode;
    }
  }
  return kDefaultPlaybackMode;
}

double normalizePlaybackSpeed(Object? value) {
  final parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '');
  if (parsed == null || parsed <= 0) return kDefaultPlaybackSpeed;
  final clamped = parsed.clamp(0.5, 2.0);
  for (final speed in kPlaybackSpeeds) {
    if ((speed - clamped).abs() < 0.01) return speed;
  }
  return double.parse(clamped.toStringAsFixed(2));
}

int normalizeRepeatCount(Object? value) {
  final parsed = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
  if (parsed == null || parsed <= 0) return kInfiniteRepeatCount;
  return parsed.clamp(0, 999);
}

String playbackModeLabel(
  PlaybackMode mode, {
  required bool isThai,
  PlaybackRange? range,
  int repeatCount = kInfiniteRepeatCount,
}) {
  String label;
  switch (mode) {
    case PlaybackMode.once:
      label = isThai ? 'เล่นครั้งเดียว' : 'Play once';
      break;
    case PlaybackMode.continuous:
      label = isThai ? 'ต่อเนื่องจนจบซูเราะฮฺ' : 'Until end of surah';
      break;
    case PlaybackMode.continuousNextSurah:
      label = isThai ? 'ต่อเนื่องไปเรื่อย ๆ' : 'Continuous across surahs';
      break;
    case PlaybackMode.repeatAyah:
      label = isThai ? 'วนอายะฮฺนี้' : 'Repeat ayah';
      break;
    case PlaybackMode.repeatSurah:
      label = isThai ? 'วนซูเราะฮฺ' : 'Repeat surah';
      break;
    case PlaybackMode.repeatRange:
      label = range != null
          ? (isThai
              ? 'วนอายะฮฺ ${range.startVerse}–${range.endVerse}'
              : 'Repeat ayahs ${range.startVerse}–${range.endVerse}')
          : (isThai ? 'วนช่วงอายะฮฺ' : 'Repeat range');
      break;
  }
  return (isLoopPlaybackMode(mode) && repeatCount > 0)
      ? '$label ×$repeatCount'
      : label;
}

String playbackModeShortLabel(
  PlaybackMode mode,
  PlaybackRange? range,
  bool isThai, {
  int repeatCount = kInfiniteRepeatCount,
}) {
  String label;
  switch (mode) {
    case PlaybackMode.once:
      label = isThai ? 'ครั้งเดียว' : 'Once';
      break;
    case PlaybackMode.continuous:
      label = isThai ? 'จบซูเราะฮฺ' : 'Surah end';
      break;
    case PlaybackMode.continuousNextSurah:
      label = isThai ? 'ข้ามซูเราะฮฺ' : 'Next surah';
      break;
    case PlaybackMode.repeatAyah:
      label = isThai ? 'วนอายะฮฺ' : 'Ayah loop';
      break;
    case PlaybackMode.repeatSurah:
      label = isThai ? 'วนซูเราะฮฺ' : 'Surah loop';
      break;
    case PlaybackMode.repeatRange:
      label = range != null
          ? (isThai ? 'วน ${range.startVerse}–${range.endVerse}' : 'Loop ${range.startVerse}–${range.endVerse}')
          : (isThai ? 'วนช่วง' : 'Range loop');
      break;
  }
  return (isLoopPlaybackMode(mode) && repeatCount > 0)
      ? '$label ×$repeatCount'
      : label;
}

String playbackModeDescription(PlaybackMode mode, bool isThai) {
  switch (mode) {
    case PlaybackMode.once:
      return isThai
          ? 'เล่นอายะฮฺที่เลือกหนึ่งครั้งแล้วหยุด'
          : 'Play the selected ayah once, then stop';
    case PlaybackMode.continuous:
      return isThai
          ? 'เล่นต่อเนื่องทีละอายะฮฺจนจบซูเราะฮฺปัจจุบันแล้วหยุด'
          : 'Advance ayah by ayah until the end of the current surah, then stop';
    case PlaybackMode.continuousNextSurah:
      return isThai
          ? 'เล่นต่อเนื่องข้ามไปซูเราะฮฺถัดไปโดยอัตโนมัติจนจบอัลกุรอาน'
          : 'Keep advancing into the next surah automatically until the end of the Quran';
    case PlaybackMode.repeatAyah:
      return isThai
          ? 'เล่นซ้ำอายะฮฺเดิมตามจำนวนรอบที่กำหนด'
          : 'Repeat the current ayah for the selected number of times';
    case PlaybackMode.repeatSurah:
      return isThai
          ? 'เล่นซ้ำทั้งซูเราะฮฺตามจำนวนรอบที่กำหนด'
          : 'Repeat the entire surah for the selected number of rounds';
    case PlaybackMode.repeatRange:
      return isThai
          ? 'เล่นซ้ำเฉพาะช่วงเลขอายะฮฺตามจำนวนรอบที่กำหนด'
          : 'Repeat a verse-number range for the selected number of rounds';
  }
}

IconData playbackModeIcon(PlaybackMode mode) {
  switch (mode) {
    case PlaybackMode.once:
      return Icons.play_arrow_rounded;
    case PlaybackMode.continuous:
      return Icons.format_list_numbered_rounded;
    case PlaybackMode.continuousNextSurah:
      return Icons.arrow_forward_rounded;
    case PlaybackMode.repeatAyah:
      return Icons.repeat_one_rounded;
    case PlaybackMode.repeatSurah:
    case PlaybackMode.repeatRange:
      return Icons.repeat_rounded;
  }
}
