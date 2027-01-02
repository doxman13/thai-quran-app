import 'package:flutter_test/flutter_test.dart';
import 'package:thai_quran_app/services/ibn_kathir_pages.dart';
import 'package:thai_quran_app/services/ibn_kathir_tafsir_service.dart';

void main() {
  test('buildIbnKathirUnits pairs Arabic block with leading translation paragraph', () {
    const blocks = <IbnKathirBlock>[
      IbnKathirBlock(type: 'h2', text: 'หัวข้อทดสอบ', blockId: 'B1'),
      IbnKathirBlock(type: 'ar', text: 'قُلْ هُوَ اللَّهُ أَحَدٌ', blockId: 'B2'),
      IbnKathirBlock(
        type: 'p',
        text: '(จงกล่าวเถิด พระองค์คืออัลลอฮฺผู้ทรงเอกะ) อิบนุกะษีรอธิบายว่า...',
        blockId: 'B3',
      ),
      IbnKathirBlock(type: 'p', text: 'ย่อหน้าถัดไป', blockId: 'B4'),
    ];

    final units = buildIbnKathirUnits(blocks);
    expect(units.length, 3);
    expect(units[0].kind, IbnKathirUnitKind.heading);
    expect(units[1].kind, IbnKathirUnitKind.arCard);
    expect(units[1].pairedBlock?.blockId, 'B3');
    expect(units[1].blockIds, <String>['B2', 'B3']);
    expect(units[2].kind, IbnKathirUnitKind.paragraph);
  });

  test('paginateIbnKathirBlocks ignores revelation headings, splits cleanly, and names untitled parts', () {
    final longText = 'ก' * 1200;
    final blocks = <IbnKathirBlock>[
      const IbnKathirBlock(
        type: 'h2',
        text: 'ซูเราะฮฺอันนาส ซึ่งถูกประทานลงมา ณ นครมักกะฮฺ',
        blockId: 'B0',
      ),
      for (var i = 1; i <= 10; i++)
        IbnKathirBlock(type: 'p', text: longText, blockId: 'B$i'),
    ];

    final pages = paginateIbnKathirBlocks(
      blocks,
      fallbackTitle: 'อันนาส',
      totalEstMinutes: 9,
      isThai: true,
    );

    expect(pages.length, greaterThanOrEqualTo(3));
    expect(pages[0].sectionTitle, 'ตอนที่ 1');
    expect(pages[1].sectionTitle, 'ตอนที่ 2');
    expect(pages[0].sectionHeadings, isEmpty);
    expect(findPageIndexForBlock(pages, 'B0'), 0);
    expect(findPageIndexForBlock(pages, 'B10'), pages.length - 1);
    expect(findPageIndexForBlock(pages, null, blockIndex: 10), pages.length - 1);
  });

  test('paginateIbnKathirBlocks merges tiny trailing tail into previous page', () {
    final blocks = <IbnKathirBlock>[
      const IbnKathirBlock(type: 'h2', text: 'บทที่หนึ่ง', blockId: 'H1'),
      IbnKathirBlock(type: 'p', text: 'ก' * 1100, blockId: 'P1'),
      IbnKathirBlock(type: 'p', text: 'ข' * 1100, blockId: 'P2'),
      IbnKathirBlock(type: 'p', text: 'ค' * 1100, blockId: 'P3'),
      const IbnKathirBlock(type: 'h2', text: 'บทส่งท้ายสั้น', blockId: 'H2'),
      IbnKathirBlock(type: 'p', text: 'ง' * 300, blockId: 'P4'),
    ];

    final pages = paginateIbnKathirBlocks(
      blocks,
      fallbackTitle: 'ทดสอบ',
      totalEstMinutes: 6,
      isThai: true,
    );

    expect(pages.length, 1);
    expect(pages.first.blockIds, containsAll(<String>['H1', 'H2', 'P4']));
    expect(pages.first.sectionHeadings, <String>['บทที่หนึ่ง', 'บทส่งท้ายสั้น']);
  });
}
