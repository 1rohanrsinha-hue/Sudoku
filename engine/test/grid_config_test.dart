import 'package:engine/src/grid_config.dart';
import 'package:test/test.dart';

void main() {
  group('GridConfig.six (6x6, 2x3 boxes)', () {
    late GridConfig cfg;
    setUp(() => cfg = GridConfig.six());

    test('size is 6', () => expect(cfg.size, 6));
    test('digits are 1..6', () => expect(cfg.digits, [1, 2, 3, 4, 5, 6]));
    test('totalCells is 36', () => expect(cfg.totalCells, 36));
    test('boxRows/boxCols', () {
      expect(cfg.boxRows, 2);
      expect(cfg.boxCols, 3);
    });

    group('boxIndex', () {
      // Box layout for 6x6 with 2-row × 3-col boxes:
      // +-------+-------+
      // | 0 0 0 | 1 1 1 |  rows 0-1
      // +-------+-------+
      // | 2 2 2 | 3 3 3 |  rows 2-3
      // +-------+-------+
      // | 4 4 4 | 5 5 5 |  rows 4-5
      // +-------+-------+
      test('top-left corner (0,0) → box 0', () => expect(cfg.boxIndex(0, 0), 0));
      test('top-right corner (0,5) → box 1', () => expect(cfg.boxIndex(0, 5), 1));
      test('within first box (1,2) → box 0', () => expect(cfg.boxIndex(1, 2), 0));
      test('box boundary col (0,3) → box 1', () => expect(cfg.boxIndex(0, 3), 1));
      test('box boundary row (2,0) → box 2', () => expect(cfg.boxIndex(2, 0), 2));
      test('box boundary row+col (2,3) → box 3', () => expect(cfg.boxIndex(2, 3), 3));
      test('(4,0) → box 4', () => expect(cfg.boxIndex(4, 0), 4));
      test('bottom-right corner (5,5) → box 5', () => expect(cfg.boxIndex(5, 5), 5));
    });

    group('boxOriginRow / boxOriginCol', () {
      test('(0,0) → origin (0,0)', () {
        expect(cfg.boxOriginRow(0, 0), 0);
        expect(cfg.boxOriginCol(0, 0), 0);
      });
      test('(1,2) → origin (0,0)', () {
        expect(cfg.boxOriginRow(1, 2), 0);
        expect(cfg.boxOriginCol(1, 2), 0);
      });
      test('(2,3) → origin (2,3)', () {
        expect(cfg.boxOriginRow(2, 3), 2);
        expect(cfg.boxOriginCol(2, 3), 3);
      });
      test('(5,5) → origin (4,3)', () {
        expect(cfg.boxOriginRow(5, 5), 4);
        expect(cfg.boxOriginCol(5, 5), 3);
      });
    });
  });

  group('GridConfig.classic9 (9x9, 3x3 boxes)', () {
    late GridConfig cfg;
    setUp(() => cfg = GridConfig.classic9());

    test('size is 9', () => expect(cfg.size, 9));
    test('digits are 1..9', () => expect(cfg.digits, [1, 2, 3, 4, 5, 6, 7, 8, 9]));
    test('totalCells is 81', () => expect(cfg.totalCells, 81));
    test('boxRows/boxCols', () {
      expect(cfg.boxRows, 3);
      expect(cfg.boxCols, 3);
    });

    group('boxIndex', () {
      test('top-left corner (0,0) → box 0', () => expect(cfg.boxIndex(0, 0), 0));
      test('top-right corner (0,8) → box 2', () => expect(cfg.boxIndex(0, 8), 2));
      test('center (4,4) → box 4', () => expect(cfg.boxIndex(4, 4), 4));
      test('bottom-left corner (8,0) → box 6', () => expect(cfg.boxIndex(8, 0), 6));
      test('bottom-right corner (8,8) → box 8', () => expect(cfg.boxIndex(8, 8), 8));
      test('within box (2,2) → box 0', () => expect(cfg.boxIndex(2, 2), 0));
      test('box boundary (3,3) → box 4', () => expect(cfg.boxIndex(3, 3), 4));
      test('(6,6) → box 8', () => expect(cfg.boxIndex(6, 6), 8));
    });

    group('boxOriginRow / boxOriginCol', () {
      test('(0,0) → origin (0,0)', () {
        expect(cfg.boxOriginRow(0, 0), 0);
        expect(cfg.boxOriginCol(0, 0), 0);
      });
      test('(4,4) → origin (3,3)', () {
        expect(cfg.boxOriginRow(4, 4), 3);
        expect(cfg.boxOriginCol(4, 4), 3);
      });
      test('(8,8) → origin (6,6)', () {
        expect(cfg.boxOriginRow(8, 8), 6);
        expect(cfg.boxOriginCol(8, 8), 6);
      });
      test('(2,7) → origin (0,6)', () {
        expect(cfg.boxOriginRow(2, 7), 0);
        expect(cfg.boxOriginCol(2, 7), 6);
      });
    });
  });

  group('equality and hashCode', () {
    test('classic9 == GridConfig(3,3)', () {
      expect(GridConfig.classic9(), equals(GridConfig(3, 3)));
    });
    test('six == GridConfig(2,3)', () {
      expect(GridConfig.six(), equals(GridConfig(2, 3)));
    });
    test('classic9 != six', () {
      expect(GridConfig.classic9(), isNot(equals(GridConfig.six())));
    });
    test('equal configs have equal hashCodes', () {
      expect(GridConfig.classic9().hashCode, GridConfig(3, 3).hashCode);
    });
  });

  group('toString', () {
    test('classic9', () => expect(GridConfig.classic9().toString(), 'GridConfig(9x9, box=3x3)'));
    test('six', () => expect(GridConfig.six().toString(), 'GridConfig(6x6, box=2x3)'));
  });
}
