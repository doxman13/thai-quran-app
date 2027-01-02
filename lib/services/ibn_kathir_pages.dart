import 'ibn_kathir_episodes.dart' show isRevelationOnlyHeading;
import 'ibn_kathir_tafsir_service.dart';

enum IbnKathirUnitKind { heading, arCard, paragraph }

/// Atomic display unit so Arabic quote cards are never separated from their
/// immediately following paired translation across book pages.
class IbnKathirUnit {
  final IbnKathirUnitKind kind;
  final IbnKathirBlock primaryBlock;
  final int primaryIndex;
  final IbnKathirBlock? pairedBlock;
  final int? pairedIndex;
  final IbnKathirTranslationSplit? pairedTranslation;
  final String anchorId;
  final List<String> blockIds;
  final int charCount;

  const IbnKathirUnit({
    required this.kind,
    required this.primaryBlock,
    required this.primaryIndex,
    this.pairedBlock,
    this.pairedIndex,
    this.pairedTranslation,
    required this.anchorId,
    required this.blockIds,
    required this.charCount,
  });
}

class IbnKathirBookPage {
  final int pageIndex;
  final int pageNumber;
  final String sectionTitle;
  final List<String> sectionHeadings;
  final bool isContinuation;
  final List<IbnKathirUnit> units;
  final Set<String> blockIds;
  final Set<int> blockIndices;
  final String? firstBlockId;
  final int firstBlockIndex;
  final int charCount;
  final int estMinutes;

  const IbnKathirBookPage({
    required this.pageIndex,
    required this.pageNumber,
    required this.sectionTitle,
    required this.sectionHeadings,
    required this.isContinuation,
    required this.units,
    required this.blockIds,
    required this.blockIndices,
    required this.firstBlockId,
    required this.firstBlockIndex,
    required this.charCount,
    required this.estMinutes,
  });
}

/// Group raw Ibn Kathir blocks into atomic display units.
/// Matches Web `src/lib/ibnKathirPages.ts` 1:1.
List<IbnKathirUnit> buildIbnKathirUnits(List<IbnKathirBlock> blocks) {
  final units = <IbnKathirUnit>[];
  var i = 0;

  while (i < blocks.length) {
    final b = blocks[i];
    final anchorId =
        (b.blockId != null && b.blockId!.isNotEmpty) ? b.blockId! : 'idx-$i';

    if (b.type == 'h1' || b.type == 'h2') {
      units.add(
        IbnKathirUnit(
          kind: IbnKathirUnitKind.heading,
          primaryBlock: b,
          primaryIndex: i,
          anchorId: anchorId,
          blockIds: <String>[anchorId],
          charCount: b.text.length,
        ),
      );
      i += 1;
      continue;
    }

    if (b.type == 'ar') {
      final next = (i + 1 < blocks.length) ? blocks[i + 1] : null;
      final paired = (next != null && next.type == 'p')
          ? splitIbnKathirLeadingTranslation(next.text)
          : null;
      if (paired != null && next != null) {
        final nextAnchor = (next.blockId != null && next.blockId!.isNotEmpty)
            ? next.blockId!
            : 'idx-${i + 1}';
        units.add(
          IbnKathirUnit(
            kind: IbnKathirUnitKind.arCard,
            primaryBlock: b,
            primaryIndex: i,
            pairedBlock: next,
            pairedIndex: i + 1,
            pairedTranslation: paired,
            anchorId: anchorId,
            blockIds: <String>[anchorId, nextAnchor],
            charCount: b.text.length + next.text.length + 140,
          ),
        );
        i += 2;
      } else {
        units.add(
          IbnKathirUnit(
            kind: IbnKathirUnitKind.arCard,
            primaryBlock: b,
            primaryIndex: i,
            anchorId: anchorId,
            blockIds: <String>[anchorId],
            charCount: b.text.length + 120,
          ),
        );
        i += 1;
      }
      continue;
    }

    units.add(
      IbnKathirUnit(
        kind: IbnKathirUnitKind.paragraph,
        primaryBlock: b,
        primaryIndex: i,
        anchorId: anchorId,
        blockIds: <String>[anchorId],
        charCount: b.text.length,
      ),
    );
    i += 1;
  }

  return units;
}

const int _kTargetPageChars = 3400;
const int _kMaxPageUnits = 14;
const int _kMinCharsBeforeH2Break = 1600;
const int _kMinBodyUnitsBeforeH2Break = 4;
const int _kTinyTailMaxChars = 1000;
const int _kTinyTailMaxUnits = 4;
const int _kMaxMergedPageChars = 4600;

class _DraftPage {
  String sectionTitle;
  final List<String> sectionHeadings;
  bool isContinuation;
  final bool hasExplicitTopic;
  final List<IbnKathirUnit> units;
  int charCount;

  _DraftPage({
    required this.sectionTitle,
    required this.sectionHeadings,
    required this.isContinuation,
    required this.hasExplicitTopic,
    required this.units,
    required this.charCount,
  });
}

/// Split a passage's blocks into balanced semantic book pages (~2–3 min each).
/// Exact 1:1 port of Web `src/lib/ibnKathirPages.ts` (`paginateIbnKathirBlocks`).
List<IbnKathirBookPage> paginateIbnKathirBlocks(
  List<IbnKathirBlock> blocks, {
  required String fallbackTitle,
  required int totalEstMinutes,
  bool isThai = true,
}) {
  final units = buildIbnKathirUnits(blocks);
  if (units.isEmpty) return const <IbnKathirBookPage>[];

  final pages = <_DraftPage>[];
  var activeSectionTitle = fallbackTitle;
  var activeHasTopic = false;
  var currentUnits = <IbnKathirUnit>[];
  var currentHeadings = <String>[];
  var currentChars = 0;
  var currentBodyUnits = 0;
  var currentPageTitle = fallbackTitle;
  var currentPageHasTopic = false;
  var currentIsContinuation = false;

  void flushPage() {
    if (currentUnits.isEmpty) return;
    pages.add(
      _DraftPage(
        sectionTitle: currentPageTitle,
        sectionHeadings: currentHeadings,
        isContinuation: currentIsContinuation,
        hasExplicitTopic: currentPageHasTopic,
        units: currentUnits,
        charCount: currentChars,
      ),
    );
    currentUnits = <IbnKathirUnit>[];
    currentHeadings = <String>[];
    currentChars = 0;
    currentBodyUnits = 0;
  }

  for (var idx = 0; idx < units.length; idx++) {
    final unit = units[idx];

    if (unit.kind == IbnKathirUnitKind.heading) {
      final headingText = unit.primaryBlock.text.trim();
      final isRevOnly = isRevelationOnlyHeading(headingText);

      // Revelation-place lines are metadata, not topical sections.
      if (isRevOnly) {
        currentUnits.add(unit);
        currentChars += unit.charCount;
        continue;
      }

      final shouldStartNewPage = currentUnits.isNotEmpty &&
          currentBodyUnits > 0 &&
          (currentChars >= _kMinCharsBeforeH2Break ||
              currentBodyUnits >= _kMinBodyUnitsBeforeH2Break);

      if (shouldStartNewPage) {
        flushPage();
        currentPageTitle =
            headingText.isNotEmpty ? headingText : activeSectionTitle;
        currentPageHasTopic = headingText.isNotEmpty || activeHasTopic;
        currentIsContinuation = false;
      } else if (!currentPageHasTopic && headingText.isNotEmpty) {
        currentPageTitle = headingText;
        currentPageHasTopic = true;
      }

      if (headingText.isNotEmpty) {
        activeSectionTitle = headingText;
        activeHasTopic = true;
        if (!currentHeadings.contains(headingText)) {
          currentHeadings.add(headingText);
        }
      }
      currentUnits.add(unit);
      currentChars += unit.charCount;
      continue;
    }

    var unitsRemainingBeforeNextHeading = 0;
    for (var j = idx; j < units.length; j++) {
      final nextU = units[j];
      if (nextU.kind == IbnKathirUnitKind.heading &&
          !isRevelationOnlyHeading(nextU.primaryBlock.text)) {
        break;
      }
      unitsRemainingBeforeNextHeading++;
    }

    final wouldExceedBudget = currentBodyUnits > 0 &&
        (currentChars >= _kTargetPageChars ||
            currentUnits.length >= _kMaxPageUnits);

    if (wouldExceedBudget && unitsRemainingBeforeNextHeading >= 3) {
      flushPage();
      currentPageTitle = activeHasTopic ? activeSectionTitle : fallbackTitle;
      currentPageHasTopic = activeHasTopic;
      currentIsContinuation = activeHasTopic;
    }

    currentUnits.add(unit);
    currentChars += unit.charCount;
    currentBodyUnits += 1;
  }

  flushPage();

  if (pages.length >= 2) {
    final last = pages.last;
    final prev = pages[pages.length - 2];
    if (last.charCount <= _kTinyTailMaxChars &&
        last.units.length <= _kTinyTailMaxUnits &&
        prev.charCount + last.charCount <= _kMaxMergedPageChars) {
      prev.units.addAll(last.units);
      prev.charCount += last.charCount;
      for (final h in last.sectionHeadings) {
        if (!prev.sectionHeadings.contains(h)) prev.sectionHeadings.add(h);
      }
      pages.removeLast();
    }
  }

  var untitledPartNum = 0;
  for (final page in pages) {
    if (!page.hasExplicitTopic) {
      untitledPartNum += 1;
      if (pages.length > 1) {
        page.sectionTitle =
            isThai ? 'ตอนที่ $untitledPartNum' : 'Part $untitledPartNum';
        page.isContinuation = false;
      }
    }
  }

  var totalChars = 0;
  for (final p in pages) {
    totalChars += p.charCount;
  }
  if (totalChars <= 0) totalChars = 1;
  final safeTotalMinutes = totalEstMinutes > 0 ? totalEstMinutes : 1;

  final out = <IbnKathirBookPage>[];
  for (var pageIndex = 0; pageIndex < pages.length; pageIndex++) {
    final page = pages[pageIndex];
    final blockIds = <String>{};
    final blockIndices = <int>{};
    String? firstBlockId;
    var firstBlockIndex = 0;

    for (final u in page.units) {
      blockIds.addAll(u.blockIds);
      blockIndices.add(u.primaryIndex);
      if (u.pairedIndex != null) blockIndices.add(u.pairedIndex!);
      if (firstBlockId == null) {
        firstBlockId = u.primaryBlock.blockId;
        firstBlockIndex = u.primaryIndex;
      }
    }

    final estMin = ((page.charCount / totalChars) * safeTotalMinutes).round();
    out.add(
      IbnKathirBookPage(
        pageIndex: pageIndex,
        pageNumber: pageIndex + 1,
        sectionTitle: page.sectionTitle,
        sectionHeadings: List<String>.unmodifiable(page.sectionHeadings),
        isContinuation: page.isContinuation,
        units: List<IbnKathirUnit>.unmodifiable(page.units),
        blockIds: Set<String>.unmodifiable(blockIds),
        blockIndices: Set<int>.unmodifiable(blockIndices),
        firstBlockId: firstBlockId,
        firstBlockIndex: firstBlockIndex,
        charCount: page.charCount,
        estMinutes: estMin > 0 ? estMin : 1,
      ),
    );
  }
  return out;
}

int findPageIndexForBlock(
  List<IbnKathirBookPage> pages,
  String? blockId, {
  int? blockIndex,
}) {
  if (pages.isEmpty) return -1;
  final trimmed = blockId?.trim();
  if (trimmed != null && trimmed.isNotEmpty) {
    final byId = pages.indexWhere((p) => p.blockIds.contains(trimmed));
    if (byId >= 0) return byId;
  }
  if (blockIndex != null && blockIndex >= 0) {
    return pages.indexWhere((p) => p.blockIndices.contains(blockIndex));
  }
  return -1;
}
