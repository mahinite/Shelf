import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shelf/features/documents/utils/pdf_view_math.dart';

/// Builds a minimal valid single-page PDF with MediaBox `[0 0 width height]`
/// and exact xref byte offsets so PDFium parses it cleanly on Windows.
List<int> _buildMinimalPdf({double width = 300, double height = 600}) {
  final objects = <String>[
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n',
    '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${width.toInt()} ${height.toInt()}] /Contents 4 0 R >>\nendobj\n',
    '4 0 obj\n<< /Length 0 >>\nstream\n\nendstream\nendobj\n',
  ];

  final buffer = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (final obj in objects) {
    offsets.add(utf8.encode(buffer.toString()).length);
    buffer.write(obj);
  }

  final xrefOffset = utf8.encode(buffer.toString()).length;
  buffer.writeln('xref');
  buffer.writeln('0 ${objects.length + 1}');
  buffer.writeln('0000000000 65535 f ');
  for (int i = 1; i <= objects.length; i++) {
    buffer.writeln('${offsets[i].toString().padLeft(10, '0')} 00000 n ');
  }
  buffer.writeln('trailer');
  buffer.writeln('<< /Size ${objects.length + 1} /Root 1 0 R >>');
  buffer.writeln('startxref');
  buffer.writeln('$xrefOffset');
  buffer.writeln('%%EOF');

  return utf8.encode(buffer.toString());
}

String? _resolveLocalPdfiumPath() {
  final envPath = Platform.environment['PDFIUM_PATH'];
  if (envPath != null && envPath.isNotEmpty) {
    final envFile = File(envPath);
    if (envFile.existsSync()) {
      return envFile.absolute.path;
    }
  }

  final sep = Platform.pathSeparator;
  final candidates = <String>[
    if (Platform.isWindows) ...[
      'build${sep}windows${sep}x64${sep}runner${sep}Release${sep}pdfium.dll',
      'build${sep}windows${sep}x64${sep}runner${sep}Profile${sep}pdfium.dll',
      'build${sep}windows${sep}x64${sep}runner${sep}Debug${sep}pdfium.dll',
    ],
  ];

  for (final path in candidates) {
    final file = File(path);
    if (file.existsSync()) {
      return file.absolute.path;
    }
  }

  // Fallback: check Dart native-assets hook cache (populated by `flutter pub get`).
  final hookFileName = Platform.isWindows
      ? 'pdfium.dll'
      : Platform.isMacOS
          ? 'libpdfium.dylib'
          : 'libpdfium.so';
  final hooksDir = Directory(
    '.dart_tool${sep}hooks_runner${sep}shared${sep}pdfium_dart${sep}build',
  );
  if (hooksDir.existsSync()) {
    for (final entity in hooksDir.listSync(recursive: true)) {
      if (entity is File &&
          entity.path.toLowerCase().endsWith('$sep$hookFileName')) {
        return entity.absolute.path;
      }
    }
  }

  return null;
}

void main() {
  late Directory tempDir;
  late File pdfFile;
  final resolvedPdfiumPath = _resolveLocalPdfiumPath();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (resolvedPdfiumPath != null) {
      Pdfrx.pdfiumModulePath = resolvedPdfiumPath;
    }
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shelf_w5_dup_rot_');
    pdfFile = File('${tempDir.path}${Platform.pathSeparator}portrait.pdf');
    await pdfFile.writeAsBytes(_buildMinimalPdf(width: 300, height: 600));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      switch (call.method) {
        case 'getTemporaryDirectory':
        case 'getApplicationSupportDirectory':
        case 'getApplicationDocumentsDirectory':
        case 'getApplicationCacheDirectory':
          return tempDir.path;
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'unkeyed PdfDocumentRefFile shares listenable while keyed refs stay distinct',
    () {
      final plainA = PdfDocumentRefFile(pdfFile.path, autoDispose: true);
      final plainB = PdfDocumentRefFile(pdfFile.path, autoDispose: true);
      expect(
        identical(plainA.resolveListenable(), plainB.resolveListenable()),
        isTrue,
      );

      final keyedA = PdfDocumentRefFile(
        pdfFile.path,
        key: PdfDocumentRefKey(pdfFile.path, const ['tab-a', 0]),
        autoDispose: true,
      );
      final keyedB = PdfDocumentRefFile(
        pdfFile.path,
        key: PdfDocumentRefKey(pdfFile.path, const ['tab-b', 0]),
        autoDispose: true,
      );
      expect(
        identical(keyedA.resolveListenable(), keyedB.resolveListenable()),
        isFalse,
      );
    },
  );

  test(
    'duplicate PdfDocumentRefFile instances with distinct keys isolate rotation and restore identical base pages',
    () async {
      final refA = PdfDocumentRefFile(
        pdfFile.path,
        key: PdfDocumentRefKey(pdfFile.path, const ['tab-a', 0]),
        useProgressiveLoading: false,
        autoDispose: true,
      );
      final refB = PdfDocumentRefFile(
        pdfFile.path,
        key: PdfDocumentRefKey(pdfFile.path, const ['tab-b', 0]),
        useProgressiveLoading: false,
        autoDispose: true,
      );

      final listenableA = refA.resolveListenable();
      final listenableB = refB.resolveListenable();
      expect(identical(listenableA, listenableB), isFalse);

      await listenableA.load();
      await listenableB.load();

      final docA = listenableA.document;
      if (docA == null) {
        fail(
          'Failed to load docA via pdfrx: '
          'error=${listenableA.error}\n${listenableA.stackTrace}',
        );
      }
      final docB = listenableB.document;
      if (docB == null) {
        fail(
          'Failed to load docB via pdfrx: '
          'error=${listenableB.error}\n${listenableB.stackTrace}',
        );
      }
      expect(identical(docA, docB), isFalse);

      final basePagesA = List<PdfPage>.unmodifiable(docA.pages);
      final basePageA0 = basePagesA[0];
      expect(basePageA0.width, lessThan(basePageA0.height));
      expect(docB.pages[0].width, lessThan(docB.pages[0].height));

      // Rotate Tab A clockwise 90 deg -> Tab B must remain portrait (0 deg).
      docA.pages = [
        for (final base in basePagesA)
          base.rotatedTo(addQuarterTurnsToPdfPageRotation(base.rotation, 1)),
      ];
      expect(docA.pages[0].width, greaterThan(docA.pages[0].height));
      expect(docB.pages[0].width, lessThan(docB.pages[0].height));

      // Cycle Tab A through 180 -> 270 -> 0 and verify exact original instance.
      for (final turns in const [2, 3]) {
        docA.pages = [
          for (final base in basePagesA)
            base.rotatedTo(
              addQuarterTurnsToPdfPageRotation(base.rotation, turns),
            ),
        ];
      }
      expect(docA.pages[0].width, greaterThan(docA.pages[0].height));

      docA.pages = basePagesA;
      expect(identical(docA.pages[0], basePageA0), isTrue);
      expect(docA.pages[0].width, lessThan(docA.pages[0].height));

      // Rotate Tab B independently by 270 deg while Tab A stays at 0 deg.
      final basePagesB = List<PdfPage>.unmodifiable(docB.pages);
      docB.pages = [
        for (final base in basePagesB)
          base.rotatedTo(addQuarterTurnsToPdfPageRotation(base.rotation, 3)),
      ];
      expect(docB.pages[0].width, greaterThan(docB.pages[0].height));
      expect(docA.pages[0].width, lessThan(docA.pages[0].height));

      // Disposing Tab A must leave Tab B intact and readable.
      await docA.dispose();
      expect(docB.pages.length, equals(1));
      expect(docB.pages[0].width, greaterThan(docB.pages[0].height));
      await docB.dispose();
    },
    skip: resolvedPdfiumPath == null
        ? 'No local PDFium binary found (run `flutter build windows` or set PDFIUM_PATH).'
        : false,
  );
}
