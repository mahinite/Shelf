import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/core/tabs/desktop_session.dart';
import 'package:shelf/core/tabs/desktop_session_store.dart';
import 'package:shelf/core/tabs/desktop_tab.dart';
import 'package:shelf/features/documents/models/document.dart';

Document _makeDoc({
  required String id,
  required String title,
  String chapterId = 'ch-1',
  String? filePath,
  int? pageCount = 12,
  DateTime? updatedAt,
}) {
  final ts = (updatedAt ?? DateTime.utc(2026, 5, 10, 8, 30)).toUtc();
  return Document(
    id: id,
    chapterId: chapterId,
    title: title,
    createdAt: DateTime.utc(2026, 1, 1),
    updatedAt: ts,
    filePath: filePath ?? 'documents/$id.pdf',
    pageCount: pageCount,
    position: 0,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DesktopSessionSnapshot serialization & validation', () {
    test('round-trips minimal PDF fields, duplicates, order, active tab, and rotation',
        () {
      final docA = _makeDoc(
        id: 'doc-a',
        title: 'Physics.pdf',
        chapterId: 'ch-phys',
        updatedAt: DateTime.utc(2026, 10, 2, 14, 15),
        pageCount: 42,
      );
      final docB = _makeDoc(
        id: 'doc-b',
        title: 'Chemistry.pdf',
        chapterId: 'ch-chem',
        filePath: 'custom/chem.pdf',
        pageCount: null,
      );

      final tabs = <DesktopTab>[
        const DesktopTab.home(id: 'home'),
        DesktopTab.pdf(
          id: 'pdf-1',
          document: docA,
          roomCreatedBy: 'owner-1',
          pdfState: const PdfReadingState(
            page: 7,
            fitMode: PdfFitMode.fitWidth,
            isManualZoom: true,
            zoom: 1.5,
            scrollX: 12.5,
            scrollY: 840.25,
            rotationQuarterTurns: 1,
          ),
        ),
        const DesktopTab.settings(id: 'settings'),
        DesktopTab.pdf(
          id: 'pdf-2',
          document: docA,
          roomCreatedBy: 'owner-1',
          pdfState: const PdfReadingState(
            page: 2,
            fitMode: PdfFitMode.fitPage,
            isManualZoom: false,
            zoom: 0.72,
            scrollX: 0.0,
            scrollY: 95.0,
            rotationQuarterTurns: 3,
          ),
        ),
        DesktopTab.pdf(
          id: 'pdf-3',
          document: docB,
          pdfState: const PdfReadingState(page: 4, rotationQuarterTurns: 2),
        ),
      ];

      // Active tab is Settings (index 2) -> excluded, falls back to pdf-1 (slot 1).
      final snapshot = DesktopSessionSnapshot.fromTabs(
        userId: 'user-1',
        tabs: tabs,
        activeTabId: 'settings',
        savedAt: DateTime.utc(2026, 12, 1),
      );

      expect(snapshot.schemaVersion, equals(kDesktopSessionSchemaVersion));
      expect(snapshot.tabs.length, equals(4)); // Home + 3 PDF tabs (no Settings)
      expect(snapshot.tabs[0].isHome, isTrue);
      expect(snapshot.tabs[1].documentId, equals('doc-a'));
      expect(snapshot.tabs[2].documentId, equals('doc-a'));
      expect(snapshot.tabs[3].documentId, equals('doc-b'));
      expect(snapshot.activeTabSlot, equals(1));

      final decoded = DesktopSessionSnapshot.tryDecode(
        snapshot.encode(),
        expectedUserId: 'user-1',
      )!;
      expect(decoded.userId, equals('user-1'));
      expect(decoded.activeTabSlot, equals(1));
      expect(decoded.tabs.length, equals(4));
      expect(decoded.tabs[1].chapterId, equals('ch-phys'));
      expect(decoded.tabs[1].updatedAt, equals(docA.updatedAt));
      expect(decoded.tabs[1].filePath, equals('documents/doc-a.pdf'));
      expect(decoded.tabs[1].pageCount, equals(42));
      expect(decoded.tabs[1].roomCreatedBy, equals('owner-1'));
      expect(decoded.tabs[1].pdfState, equals(tabs[1].pdfState));
      expect(decoded.tabs[2].pdfState, equals(tabs[3].pdfState));
      expect(decoded.tabs[3].filePath, equals('custom/chem.pdf'));
      expect(decoded.tabs[3].pageCount, isNull);
      expect(decoded.tabs[3].pdfState!.rotationQuarterTurns, equals(2));

      // Verify minimal schema omits full Document-only fields.
      final rawJson = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
      final rawTab = (rawJson['tabs'] as List<dynamic>)[1] as Map<String, dynamic>;
      expect(rawTab.containsKey('document'), isFalse);
      expect(rawTab.containsKey('createdBy'), isFalse);
      expect(rawTab.containsKey('fileSize'), isFalse);
      expect(rawTab.containsKey('position'), isFalse);
    });

    test('fallback document preserves cache key metadata', () {
      final updatedAt = DateTime.utc(2026, 11, 20, 9, 45);
      final saved = SavedDesktopTab.pdf(
        documentId: 'doc-9',
        chapterId: 'ch-9',
        title: 'Notes',
        updatedAt: updatedAt,
        filePath: 'documents/doc-9.pdf',
        pageCount: 18,
      );

      final fallback = saved.toFallbackDocument();
      expect(fallback.id, equals('doc-9'));
      expect(fallback.chapterId, equals('ch-9'));
      expect(fallback.title, equals('Notes'));
      expect(fallback.updatedAt, equals(updatedAt));
      expect(fallback.filePath, equals('documents/doc-9.pdf'));
      expect(fallback.pageCount, equals(18));
      expect(fallback.createdBy, isNull);
      expect(fallback.fileSize, isNull);
    });

    test('rejects corrupt JSON, wrong root, unknown version, and user mismatch', () {
      expect(
        DesktopSessionSnapshot.tryDecode(null, expectedUserId: 'u1'),
        isNull,
      );
      expect(
        DesktopSessionSnapshot.tryDecode('', expectedUserId: 'u1'),
        isNull,
      );
      expect(
        DesktopSessionSnapshot.tryDecode('{not valid json', expectedUserId: 'u1'),
        isNull,
      );
      expect(
        DesktopSessionSnapshot.tryDecode('[]', expectedUserId: 'u1'),
        isNull,
      );
      expect(
        DesktopSessionSnapshot.tryDecode(
          jsonEncode({
            'schemaVersion': 99,
            'userId': 'u1',
            'activeTabSlot': 0,
            'tabs': [{'kind': 'home'}],
          }),
          expectedUserId: 'u1',
        ),
        isNull,
      );
      expect(
        DesktopSessionSnapshot.tryDecode(
          jsonEncode({
            'schemaVersion': kDesktopSessionSchemaVersion,
            'userId': 'other-user',
            'activeTabSlot': 0,
            'tabs': [{'kind': 'home'}],
          }),
          expectedUserId: 'u1',
        ),
        isNull,
      );
    });

    test('skips Settings, unknown kinds, and malformed entries while remapping active slot',
        () {
      final raw = jsonEncode({
        'schemaVersion': kDesktopSessionSchemaVersion,
        'userId': 'u1',
        'savedAt': '2026-12-01T00:00:00.000Z',
        'activeTabSlot': 3, // points to Settings -> falls back to valid doc-1 (slot 1)
        'tabs': [
          {'kind': 'home'},
          {'kind': 'unknownWidget'},
          {
            'kind': 'pdf',
            'documentId': 'doc-1',
            'chapterId': 'ch-1',
            'title': 'Valid.pdf',
            'updatedAt': '2026-10-01T00:00:00.000Z',
          },
          {'kind': 'settings'},
          {
            'kind': 'pdf',
            'documentId': '',
            'chapterId': 'ch-1',
            'title': 'Broken.pdf',
            'updatedAt': '2026-10-01T00:00:00.000Z',
          },
          {
            'kind': 'pdf',
            'documentId': 'doc-2',
            'chapterId': 'ch-1',
            'title': 'BadDate.pdf',
            'updatedAt': 'not-a-date',
          },
        ],
      });

      final parsed =
          DesktopSessionSnapshot.tryDecode(raw, expectedUserId: 'u1')!;
      expect(parsed.tabs.length, equals(2));
      expect(parsed.tabs[0].isHome, isTrue);
      expect(parsed.tabs[1].documentId, equals('doc-1'));
      expect(parsed.activeTabSlot, equals(1));
    });

    test('sanitizes invalid PdfReadingState values safely', () {
      final raw = jsonEncode({
        'schemaVersion': kDesktopSessionSchemaVersion,
        'userId': 'u1',
        'activeTabSlot': 1,
        'tabs': [
          {'kind': 'home'},
          {
            'kind': 'pdf',
            'documentId': 'doc-bad',
            'chapterId': 'ch-1',
            'title': 'Sanitize.pdf',
            'updatedAt': '2026-10-01T00:00:00.000Z',
            'pageCount': -3,
            'pdfState': {
              'page': 0,
              'fitMode': 'bogusMode',
              'isManualZoom': true,
              'zoom': -2.0,
              'scrollX': -15.0,
              'scrollY': 'NaN',
              'rotationQuarterTurns': 9,
            },
          },
        ],
      });

      final parsed =
          DesktopSessionSnapshot.tryDecode(raw, expectedUserId: 'u1')!;
      final tab = parsed.tabs[1];
      expect(tab.pageCount, isNull);
      expect(tab.pdfState!.page, equals(1));
      expect(tab.pdfState!.fitMode, equals(PdfFitMode.fitPage));
      expect(tab.pdfState!.zoom, isNull);
      expect(tab.pdfState!.isManualZoom, isFalse);
      expect(tab.pdfState!.scrollX, equals(0.0));
      expect(tab.pdfState!.scrollY, equals(0.0));
      expect(tab.pdfState!.rotationQuarterTurns, equals(1));
    });

    test('caps parsed tabs at kMaxSavedDesktopTabs', () {
      final rawTabs = <Map<String, Object?>>[
        const {'kind': 'home'},
        for (int i = 0; i < kMaxSavedDesktopTabs + 15; i++)
          {
            'kind': 'pdf',
            'documentId': 'doc-$i',
            'chapterId': 'ch-1',
            'title': 'Doc $i',
            'updatedAt': '2026-10-01T00:00:00.000Z',
          },
      ];
      final parsed = DesktopSessionSnapshot.tryDecode(
        jsonEncode({
          'schemaVersion': kDesktopSessionSchemaVersion,
          'userId': 'u1',
          'activeTabSlot': rawTabs.length - 1,
          'tabs': rawTabs,
        }),
        expectedUserId: 'u1',
      )!;

      expect(parsed.tabs.length, equals(kMaxSavedDesktopTabs));
      expect(parsed.activeTabSlot, equals(kMaxSavedDesktopTabs - 1));
    });

    test('contentSignature ignores savedAt and changes on content mutations', () {
      final docA = _makeDoc(id: 'doc-a', title: 'Alpha.pdf');
      final docB = _makeDoc(id: 'doc-b', title: 'Beta.pdf');

      DesktopSessionSnapshot build({
        DateTime? savedAt,
        String activeTabId = 'pdf-1',
        PdfReadingState stateA = const PdfReadingState(
          page: 3,
          fitMode: PdfFitMode.fitWidth,
          isManualZoom: true,
          zoom: 1.25,
          rotationQuarterTurns: 1,
        ),
        String titleA = 'Alpha.pdf',
        bool reverseOrder = false,
      }) {
        final tabA = DesktopTab.pdf(
          id: 'pdf-1',
          document: _makeDoc(id: docA.id, title: titleA),
          pdfState: stateA,
        );
        final tabB = DesktopTab.pdf(id: 'pdf-2', document: docB);
        return DesktopSessionSnapshot.fromTabs(
          userId: 'u-sig',
          tabs: reverseOrder
              ? [const DesktopTab.home(id: 'home'), tabB, tabA]
              : [const DesktopTab.home(id: 'home'), tabA, tabB],
          activeTabId: activeTabId,
          savedAt: savedAt,
        );
      }

      final base = build(savedAt: DateTime.utc(2026, 1, 1, 10, 0));
      final later = build(savedAt: DateTime.utc(2026, 12, 31, 23, 59));
      expect(base.encode(), isNot(equals(later.encode())));
      expect(base.contentSignature(), equals(later.contentSignature()));

      expect(
        build(activeTabId: 'pdf-2').contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(
          stateA: const PdfReadingState(
            page: 4,
            fitMode: PdfFitMode.fitWidth,
            isManualZoom: true,
            zoom: 1.25,
            rotationQuarterTurns: 1,
          ),
        ).contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(
          stateA: const PdfReadingState(
            page: 3,
            fitMode: PdfFitMode.fitPage,
            isManualZoom: true,
            zoom: 1.25,
            rotationQuarterTurns: 1,
          ),
        ).contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(
          stateA: const PdfReadingState(
            page: 3,
            fitMode: PdfFitMode.fitWidth,
            isManualZoom: true,
            zoom: 1.5,
            rotationQuarterTurns: 1,
          ),
        ).contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(
          stateA: const PdfReadingState(
            page: 3,
            fitMode: PdfFitMode.fitWidth,
            isManualZoom: true,
            zoom: 1.25,
            rotationQuarterTurns: 2,
          ),
        ).contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(titleA: 'Alpha Renamed.pdf').contentSignature(),
        isNot(equals(base.contentSignature())),
      );
      expect(
        build(reverseOrder: true).contentSignature(),
        isNot(equals(base.contentSignature())),
      );
    });
  });

  group('DesktopSessionStore', () {
    test('scopes sessions per user and supports clear', () async {
      final store = DesktopSessionStore();
      final snapA = DesktopSessionSnapshot.fromTabs(
        userId: 'user-a',
        tabs: [
          const DesktopTab.home(id: 'home'),
          DesktopTab.pdf(
            id: 'pdf-1',
            document: _makeDoc(id: 'doc-a', title: 'User A.pdf'),
          ),
        ],
        activeTabId: 'pdf-1',
      );
      final snapB = DesktopSessionSnapshot.fromTabs(
        userId: 'user-b',
        tabs: [
          const DesktopTab.home(id: 'home'),
          DesktopTab.pdf(
            id: 'pdf-1',
            document: _makeDoc(id: 'doc-b', title: 'User B.pdf'),
          ),
        ],
        activeTabId: 'pdf-1',
      );

      await store.save(snapA);
      await store.save(snapB);

      final loadedA = await store.load('user-a');
      final loadedB = await store.load('user-b');
      expect(loadedA!.tabs[1].documentId, equals('doc-a'));
      expect(loadedB!.tabs[1].documentId, equals('doc-b'));

      await store.clear('user-a');
      expect(await store.load('user-a'), isNull);
      expect((await store.load('user-b'))!.tabs[1].documentId, equals('doc-b'));
    });

    test('returns null on first launch and corrupt stored data', () async {
      final store = DesktopSessionStore();
      expect(await store.load('user-x'), isNull);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        DesktopSessionStore.keyForUser('user-x'),
        'corrupt{{{',
      );
      expect(await store.load('user-x'), isNull);
    });
  });
}
